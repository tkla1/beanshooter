package eu.tneitzel.beanshooter.matrix;

import java.io.File;
import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.net.URL;
import java.net.URLClassLoader;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;

import javax.management.MBeanServer;
import javax.management.remote.JMXConnectorServer;
import javax.management.remote.JMXConnectorServerFactory;
import javax.management.remote.JMXServiceURL;

import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.io.ObjectInputStream;

/**
 * Parameterised JMX target used by the payload matrix.
 *
 * Unlike docker/jmx-example-server this server takes every port from a system property,
 * so several instances can run side by side, and it loads gadget libraries from a
 * directory instead of baking them in. Both properties have defaults so an invocation
 * with no arguments still behaves like a plain JMX server.
 *
 * Supported properties:
 *   matrix.port      plain RMI registry port            (default 9010)
 *   matrix.jmxmp     JMXMP port, 0 disables             (default 4444)
 *   matrix.raw       raw deserialisation socket, 0 off  (default 0)
 *   matrix.libs      directory of gadget jars           (default /opt/libs)
 *   matrix.marker    directory the payload writes to    (default /markers)
 *   matrix.tag       tag written into the ready file    (default "matrix")
 *   matrix.ready     file touched once every listener is up
 *
 * The raw socket exists because it is the only listener that reaches
 * ObjectInputStream without any protocol handshake in front of it, which is how a
 * read-side probe is delivered before authentication.
 */
public class MatrixServer
{
    private static final List<JMXConnectorServer> connectors = new ArrayList<JMXConnectorServer>();
    private static final List<ServerSocket> rawSockets = new ArrayList<ServerSocket>();

    public static void main(String[] args) throws Exception
    {
        int port = Integer.getInteger("matrix.port", 9010).intValue();
        int jmxmp = Integer.getInteger("matrix.jmxmp", 4444).intValue();
        int raw = Integer.getInteger("matrix.raw", 0).intValue();
        String libs = System.getProperty("matrix.libs", "/opt/libs");
        String marker = System.getProperty("matrix.marker", "/markers");
        String tag = System.getProperty("matrix.tag", "matrix");
        String host = resolveHost();

        // The RMI and JMXMP stubs embed a host name that the client will dial. If the
        // server advertises 127.0.0.1 the client connects to itself, which is exactly
        // what happens when both ends are separate containers. Announcing the address
        // this JVM is actually reachable on is the difference between a working matrix
        // and 25 identical delivery failures.
        System.setProperty("java.rmi.server.hostname", host);

        loadLibraries(new File(libs));

        new File(marker).mkdirs();
        System.out.println("READY-LIBS " + libs + " " + describePath());
        System.out.println("READY-MARKER " + marker);
        System.out.println("READY-TAG " + tag);

        if (port > 0) {
            startRmi(port, host);
            System.out.println("READY-RMI " + port);
        }

        if (jmxmp > 0) {
            startJmxmp(jmxmp, host);
            System.out.println("READY-JMXMP " + jmxmp);
        }

        if (raw > 0) {
            startRaw(raw);
            System.out.println("READY-RAW " + raw);
        }

        String ready = System.getProperty("matrix.ready", "");
        if (!ready.isEmpty()) {
            new File(ready).createNewFile();
        }

        System.out.println("READY-ALL");

        // Keep the JVM alive; the listeners hold no non-daemon threads on their own.
        Thread.sleep(Long.MAX_VALUE);
    }

    /**
     * Loads every jar in the directory into a context class loader. The loader is kept
     * reachable for the lifetime of the JVM on purpose: gadget classes resolved during
     * deserialisation must not be unloaded between payloads.
     */
    private static void loadLibraries(File dir) throws IOException
    {
        if (!dir.isDirectory()) {
            System.out.println("READY-LIBS-ABSENT " + dir.getPath());
            return;
        }

        File[] files = dir.listFiles();
        if (files == null) {
            return;
        }

        List<URL> urls = new ArrayList<URL>();
        for (int i = 0; i < files.length; i++) {
            if (files[i].getName().endsWith(".jar")) {
                urls.add(files[i].toURI().toURL());
            }
        }

        if (urls.isEmpty()) {
            System.out.println("READY-LIBS-EMPTY " + dir.getPath());
            return;
        }

        URLClassLoader loader = new URLClassLoader(urls.toArray(new URL[urls.size()]),
                MatrixServer.class.getClassLoader());
        Thread.currentThread().setContextClassLoader(loader);
    }

    private static String describePath()
    {
        String path = System.getProperty("java.class.path", "");
        return path.length() > 200 ? path.substring(0, 200) + "..." : path;
    }

    private static void startRmi(int port, String host) throws Exception
    {
        java.rmi.registry.LocateRegistry.createRegistry(port);

        MBeanServer mbeanServer = ManagementFactory.getPlatformMBeanServer();
        JMXServiceURL url = new JMXServiceURL(
                "service:jmx:rmi:///jndi/rmi://" + host + ":" + port + "/jmxrmi");

        JMXConnectorServer server = JMXConnectorServerFactory.newJMXConnectorServer(
                url, new HashMap<String, Object>(), mbeanServer);
        server.start();
        connectors.add(server);
    }

    private static void startJmxmp(int port, String host) throws Exception
    {
        MBeanServer mbeanServer = ManagementFactory.getPlatformMBeanServer();
        JMXServiceURL url = new JMXServiceURL("service:jmx:jmxmp://" + host + ":" + port);

        JMXConnectorServer server = JMXConnectorServerFactory.newJMXConnectorServer(
                url, new HashMap<String, Object>(), mbeanServer);
        server.start();
        connectors.add(server);
    }

    /**
     * Returns the address this JVM can be reached on by another container. An explicit
     * matrix.host wins, which is what the matrix driver passes so the advertised URL
     * does not depend on name resolution inside the container.
     */
    private static String resolveHost()
    {
        String explicit = System.getProperty("matrix.host", "");
        if (!explicit.isEmpty()) {
            return explicit;
        }
        return java.net.InetAddress.getLoopbackAddress().getHostAddress();
    }

    /**
     * Accepts one serialised object per connection and reads it with a plain
     * ObjectInputStream, exactly as SerialHelper.serialJMXMP writes it.
     */
    private static void startRaw(final int port) throws IOException
    {
        final ServerSocket socket = new ServerSocket();
        socket.setReuseAddress(true);
        socket.bind(new InetSocketAddress("0.0.0.0", port));
        rawSockets.add(socket);

        Thread thread = new Thread(new Runnable() {
            public void run()
            {
                while (!socket.isClosed()) {
                    try {
                        java.net.Socket client = socket.accept();
                        handleRaw(client);
                    } catch (IOException e) {
                        if (!socket.isClosed()) {
                            System.out.println("RAW-ACCEPT-FAIL " + e.getClass().getName()
                                    + " " + e.getMessage());
                        }
                    }
                }
            }
        });
        thread.setDaemon(true);
        thread.start();
    }

    private static void handleRaw(java.net.Socket client)
    {
        try {
            ObjectInputStream in = new ObjectInputStream(client.getInputStream());
            Object obj = in.readObject();
            System.out.println("RAW-READ " + (obj == null ? "null" : obj.getClass().getName()));
        } catch (Throwable t) {
            System.out.println("RAW-FAIL " + t.getClass().getName() + " " + safeMessage(t));
        } finally {
            try {
                client.close();
            } catch (IOException ignored) {
            }
        }
    }

    private static String safeMessage(Throwable t)
    {
        try {
            return t.getMessage();
        } catch (Throwable ignored) {
            return "(message unavailable)";
        }
    }
}
