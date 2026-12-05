package eu.tneitzel.beanshooter.utils;

import java.io.File;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.net.MalformedURLException;
import java.net.URL;
import java.net.URLClassLoader;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.jar.Attributes;
import java.util.jar.JarFile;
import java.util.jar.Manifest;
import java.util.zip.ZipEntry;

/**
 * Represents a single ysoserial library that was specified via the --yso option.
 *
 * The class wraps the URLClassLoader around the library and provides access to the payloads
 * it contains. Payload names are obtained through the libraries own getPayloadClasses
 * function. This means that the inventory always reflects the actual content of the jar and
 * cannot drift from a hardcoded list.
 *
 * The class loader is created lazily and kept open for the process lifetime. Several
 * ysoserial gadgets spawn threads that are held by the class loader, so closing it could
 * break a payload that is still being serialized.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoJar
{
    private static final String UTILS_CLASS = "ysoserial.payloads.ObjectPayload$Utils";
    private static final String TEMPLATE_PREFIX = "ysoserial/payloads/templates/";
    private static final String TEMPLATE_MARKER = TEMPLATE_PREFIX + "TomcatCmdEcho.class";

    private final File file;
    private final String id;

    private URLClassLoader loader;
    private String failureType;
    private String failureMessage;

    private Set<String> payloadNames;
    private boolean indexingFailed;
    private boolean templateStyle;
    private boolean inspected;
    private boolean digestComputed;
    private String digest;

    /**
     * Creates a new library representation for the specified jar.
     *
     * @param file path to the ysoserial jar
     * @param id short identifier that is used within messages
     */
    public YsoJar(File file, String id)
    {
        this.file = file;
        this.id = id;
    }

    /**
     * Creates the class loader for the library and verifies that the expected entry point is
     * present. The result is cached, so this is only performed once per jar.
     */
    private void inspect()
    {
        if (inspected)
            return;

        inspected = true;

        try
        {
            loader = new URLClassLoader(new URL[] {file.toURI().toURL()});
            Class<?> utils = Class.forName(UTILS_CLASS, true, loader);
            utils.getDeclaredMethod("makePayloadObject", new Class[] {String.class, String.class});

            templateStyle = hasTemplateMarker();
        }

        catch (ClassNotFoundException e)
        {
            fail("ClassNotFoundException", UTILS_CLASS + " is missing.");
        }

        catch (NoSuchMethodException e)
        {
            fail("NoSuchMethodException", "makePayloadObject(String, String) is missing.");
        }

        catch (MalformedURLException e)
        {
            fail("MalformedURLException", messageOf(e));
        }

        catch (Throwable t)
        {
            fail(t.getClass().getName(), messageOf(t));
        }
    }

    /**
     * Reads the message of an arbitrary throwable without letting the throwable decide
     * whether that succeeds.
     *
     * The throwable may come from a foreign class loader, and an exception class is free to
     * override getMessage() with an implementation that throws. Reporting a failure must not
     * turn into a second failure, so this is the only place a message is read.
     *
     * @param t throwable to describe
     * @return the message, or a placeholder when it cannot be obtained
     */
    private static String messageOf(Throwable t)
    {
        if (t == null)
            return "(no exception)";

        try
        {
            String message = t.getMessage();
            return message == null ? "(no message)" : message;
        }

        catch (Throwable ignored)
        {
            return "(message unavailable)";
        }
    }

    /**
     * Records an incompatibility and releases the class loader if it was already created.
     *
     * @param type class name of the failure
     * @param message description of the failure
     */
    private void fail(String type, String message)
    {
        this.failureType = type;
        this.failureMessage = message;

        if (this.loader != null)
        {
            try
            {
                this.loader.close();
            }

            catch (Throwable ignored)
            {
                // Closing is best effort. A security manager or a jar still locked by a
                // running gadget can make close() throw, and inspection must not be aborted
                // because cleanup failed.
            }
        }

        this.loader = null;
    }

    /**
     * Checks whether the jar contains the template classes that are specific to ysoserial
     * forks that implement CLASS:/FILE: based payloads. Used as a structural fingerprint that
     * does not depend on a release tag.
     *
     * @return true if the jar contains the template marker
     */
    private boolean hasTemplateMarker()
    {
        try
        {
            java.util.jar.JarFile jar = new JarFile(file);

            try
            {
                ZipEntry entry = jar.getEntry(TEMPLATE_MARKER);
                return entry != null;
            }

            finally
            {
                jar.close();
            }
        }

        catch (Exception e)
        {
            return false;
        }
    }

    /**
     * @return true if the jar provides the entry point beanshooter requires
     */
    public boolean isCompatible()
    {
        inspect();
        return failureType == null;
    }

    /**
     * @return class name of the incompatibility or null
     */
    public String getFailureType()
    {
        inspect();
        return failureType;
    }

    /**
     * @return description of the incompatibility or null
     */
    public String getFailureMessage()
    {
        inspect();
        return failureMessage;
    }

    /**
     * @return path of the jar file
     */
    public File getFile()
    {
        return file;
    }

    /**
     * @return short identifier of the jar
     */
    public String getId()
    {
        return id;
    }

    /**
     * @return true if the payload index of the jar could not be built. Such a jar is still
     *         used for generation, but its payloads cannot be listed.
     */
    public boolean isIndexingFailed()
    {
        return indexingFailed;
    }

    /**
     * @return true if the jar implements CLASS:/FILE: based templates
     */
    public boolean isTemplateStyle()
    {
        inspect();
        return templateStyle;
    }

    /**
     * Returns the names of all payloads provided by this jar. The names are obtained from the
     * libraries own getPayloadClasses function and are cached.
     *
     * @return set of payload names, empty if the jar is incompatible
     */
    public Set<String> getPayloadNames()
    {
        if (payloadNames != null)
            return payloadNames;

        payloadNames = new LinkedHashSet<>();

        if (!isCompatible())
            return payloadNames;

        // The payload index is built by the Reflections library, which writes an INFO line to
        // the console on the first scan. The line would break up beanshooter's own output, so
        // the level of that single logger is raised for the duration of the indexing.
        java.util.logging.Logger reflections = java.util.logging.Logger.getLogger("org.reflections.Reflections");
        java.util.logging.Level previousLevel = reflections.getLevel();
        reflections.setLevel(java.util.logging.Level.WARNING);

        try
        {
            Class<?> utils = Class.forName(UTILS_CLASS, true, loader);
            Method method = utils.getDeclaredMethod("getPayloadClasses", new Class[] {});

            // Some libraries resolve their payload classes through the thread context class
            // loader, so it has to point at this library while the index is built.
            Thread currentThread = Thread.currentThread();
            ClassLoader previousClassLoader = currentThread.getContextClassLoader();
            Set<?> classes;

            try
            {
                currentThread.setContextClassLoader(loader);
                classes = (Set<?>) method.invoke(null, new Object[] {});
            }

            finally
            {
                currentThread.setContextClassLoader(previousClassLoader);
            }

            // The iteration is inside the guarded block on purpose: the returned set comes from
            // the foreign class loader, and its iterator can throw an Error as well as any
            // exception. Indexing must never be able to escape into the caller.
            for (Object payloadClass : classes)
            {
                Class<?> clazz = (Class<?>) payloadClass;
                payloadNames.add(clazz.getSimpleName());
            }

            // Some libraries return an empty set without raising an error, although the jar
            // clearly contains payload classes. That is a broken index, not an empty library,
            // and it must not silently exclude the jar from payload resolution.
            if (payloadNames.isEmpty() && containsPayloadClasses())
                indexingFailed = true;
        }

        catch (Throwable t)
        {
            // A jar that cannot be indexed still remains usable for generation, so this is
            // deliberately not treated as an incompatibility. The jar is also not excluded
            // from candidate lists, which is why indexingFailed is tracked separately.
            indexingFailed = true;
            payloadNames = Collections.emptySet();
        }

        finally
        {
            reflections.setLevel(previousLevel);
        }

        return payloadNames;
    }

    /**
     * Checks whether the jar physically contains any payload class. Used to detect libraries
     * whose payload index is broken but which can still generate payloads.
     *
     * @return true if the jar contains at least one payload class
     */
    private boolean containsPayloadClasses()
    {
        try
        {
            JarFile jar = new JarFile(file);

            try
            {
                java.util.Enumeration<ZipEntry> entries = (java.util.Enumeration<ZipEntry>) (java.util.Enumeration<?>) jar.entries();

                while (entries.hasMoreElements())
                {
                    ZipEntry entry = entries.nextElement();

                    if (entry.getName().startsWith("ysoserial/payloads/") && entry.getName().endsWith(".class"))
                        return true;
                }
            }

            finally
            {
                jar.close();
            }
        }

        catch (Exception e)
        {
        }

        return false;
    }

    /**
     * Checks whether the jar physically contains the class file of the specified payload.
     *
     * The payload index built by Reflections is not always complete, so a class that is missing
     * from the index may still exist within the jar. This method is the authoritative check and
     * is used to never exclude a library that can actually generate the requested payload.
     *
     * @param gadget name of the payload
     * @return true if the jar contains the payload class
     */
    public boolean containsPayloadClass(String gadget)
    {
        if (gadget == null || gadget.length() == 0)
            return false;

        // Reject names that could escape the payload package before they reach the jar index.
        for (int i = 0; i < gadget.length(); i++)
        {
            char c = gadget.charAt(i);

            if (!Character.isJavaIdentifierPart(c))
                return false;
        }

        try
        {
            JarFile jar = new JarFile(file);

            try
            {
                return jar.getEntry("ysoserial/payloads/" + gadget + ".class") != null;
            }

            finally
            {
                jar.close();
            }
        }

        catch (Exception e)
        {
            return false;
        }
    }

    /**
     * Attempts to create the requested payload with this library.
     *
     * Only failures that occur before an object was constructed are reported as retryable.
     * Any other failure is reported as fatal, because the library may have modified process
     * state before failing.
     *
     * @param gadget name of the requested gadget
     * @param command command specification for the gadget
     * @return generation result
     */
    public YsoGenerationResult generate(String gadget, String command)
    {
        Thread currentThread = Thread.currentThread();
        ClassLoader previousClassLoader = currentThread.getContextClassLoader();

        try
        {
            // The compatibility check is inside the boundary on purpose: inspection loads
            // classes from the jar, and a static initialiser in a hostile or broken jar can
            // throw an Error that must not escape into the caller.
            if (!isCompatible())
                return YsoGenerationResult.retryable(failureType, failureMessage);

            Class<?> utils = Class.forName(UTILS_CLASS, true, loader);
            Method method = utils.getDeclaredMethod("makePayloadObject", new Class[] {String.class, String.class});

            currentThread.setContextClassLoader(loader);

            try
            {
                Object payload = method.invoke(null, new Object[] {gadget, command});

                if (payload == null)
                    return YsoGenerationResult.fatal("NullPayload", "the library returned no payload object.");

                return YsoGenerationResult.success(payload);
            }

            finally
            {
                currentThread.setContextClassLoader(previousClassLoader);
            }
        }

        catch (Throwable t)
        {
            Throwable cause = t;
            Throwable unwrapped = causeOrNull(t);

            if (t instanceof InvocationTargetException && unwrapped != null)
                cause = unwrapped;

            cause = unwrapWrapper(cause);

            if (isRetryableCause(cause))
                return YsoGenerationResult.retryable(cause.getClass().getName(), messageOf(cause));

            return YsoGenerationResult.fatal(cause.getClass().getName(), messageOf(cause));
        }
    }

    /**
     * Replaces a library wrapper exception by the exception that actually describes the
     * failure.
     *
     * The supported libraries implement makePayloadObject as
     *
     *     try { payload.getObject(arg); }
     *     catch (Exception e) { throw new IllegalArgumentException("Failed to construct payload", e); }
     *
     * so every construction failure reaches us as an IllegalArgumentException with a cause.
     * Classifying that wrapper would report the same type for every failure and would make the
     * retry decision meaningless. The cause is therefore inspected instead.
     *
     * Only the wrapper used by the payload libraries is unwrapped, and only once, so that a
     * genuine IllegalArgumentException that carries another exception as its cause is still
     * classified by its own type.
     *
     * @param cause throwable reported by the library
     * @return the underlying cause if the throwable is a library wrapper, the throwable itself otherwise
     */
    private static Throwable unwrapWrapper(Throwable cause)
    {
        Throwable nested = causeOrNull(cause);

        if (cause instanceof IllegalArgumentException
                && nested != null
                && "Failed to construct payload".equals(messageOrNull(cause)))
        {
            return nested;
        }

        return cause;
    }

    /**
     * Reads the cause of an arbitrary throwable without letting the throwable decide whether
     * that succeeds.
     *
     * getCause() is foreign code for the same reason getMessage() is: a payload library can
     * ship an exception class that throws from it. Classification runs inside the catch block
     * that is supposed to guarantee nothing escapes, so an unguarded getCause() would turn a
     * caught failure into an escaping one.
     *
     * @param t throwable to inspect
     * @return the cause, or null when there is none or it cannot be read
     */
    private static Throwable causeOrNull(Throwable t)
    {
        if (t == null)
            return null;

        try
        {
            return t.getCause();
        }

        catch (Throwable ignored)
        {
            return null;
        }
    }

    /**
     * Like messageOf, but returns null instead of a placeholder so that a message comparison
     * cannot accidentally match a placeholder.
     *
     * @param t throwable to describe
     * @return the message, or null when it is absent or cannot be obtained
     */
    private static String messageOrNull(Throwable t)
    {
        try
        {
            return t.getMessage();
        }

        catch (Throwable ignored)
        {
            return null;
        }
    }

    /**
     * Decides whether a failure allows another library to be tried.
     *
     * The decision is a heuristic, not a proof: an exception does not tell us whether the
     * library already created an object or modified process state before it failed. The
     * heuristic therefore only retries exceptions that are raised while a payload is being
     * assembled from its arguments (missing class, missing dependency, bytecode that does not
     * compile, a rejected argument). Every other throwable, including every java.lang.Error
     * that is not a missing-class error, stops the resolution.
     *
     * JDK exception types are compared with instanceof, which is reliable because they are
     * loaded by the bootstrap loader and are therefore the same classes for every library.
     * Library specific types such as javassist are compared by their class name hierarchy,
     * because each library loads its own copy.
     *
     * @param cause throwable reported by the library
     * @return true if another library may be tried
     */
    private static boolean isRetryableCause(Throwable cause)
    {
        if (cause instanceof IllegalArgumentException
                || cause instanceof IllegalStateException
                || cause instanceof UnsupportedOperationException
                || cause instanceof ClassNotFoundException
                || cause instanceof NoClassDefFoundError
                || cause instanceof java.lang.TypeNotPresentException)
        {
            return true;
        }

        return hasTypeInHierarchy(cause.getClass(), "javassist.CannotCompileException")
                || hasTypeInHierarchy(cause.getClass(), "javassist.NotFoundException");
    }

    /**
     * Walks the superclass chain of a class and checks whether one of the names occurs.
     *
     * @param type class to inspect
     * @param name fully qualified class name to look for
     * @return true if the class or one of its superclasses has the specified name
     */
    private static boolean hasTypeInHierarchy(Class<?> type, String name)
    {
        for (Class<?> current = type; current != null; current = current.getSuperclass())
        {
            if (current.getName().equals(name))
                return true;
        }

        return false;
    }

    /**
     * Returns a short description that is used within the inventory and within error
     * messages. The implementation version is read from the jar manifest if present.
     *
     * @return description of the jar
     */
    public String describe()
    {
        String version = getImplementationVersion();

        if (version != null)
            return id + " (" + version + ")";

        String hash = getDigest();

        if (hash != null)
            return id + " (" + hash + ")";

        return id;
    }

    /**
     * Reads the implementation version from the jar manifest.
     *
     * @return version string or null
     */
    private String getImplementationVersion()
    {
        try
        {
            JarFile jar = new JarFile(file);

            try
            {
                Manifest manifest = jar.getManifest();

                if (manifest == null)
                    return null;

                Attributes attributes = manifest.getMainAttributes();
                return attributes.getValue(Attributes.Name.IMPLEMENTATION_VERSION);
            }

            finally
            {
                jar.close();
            }
        }

        catch (Exception e)
        {
            return null;
        }
    }

    /**
     * Returns a short digest of the jar file. Release tags can be moved, and none of the known
     * forks sets an Implementation-Version, so the digest is the only reliable way to record
     * which binary is actually configured.
     *
     * @return first 12 hex characters of the SHA-256 digest, or null if it cannot be computed
     */
    public String getDigest()
    {
        if (digestComputed)
            return digest;

        digestComputed = true;

        try
        {
            java.io.InputStream stream = new java.io.FileInputStream(file);

            try
            {
                java.security.MessageDigest sha = java.security.MessageDigest.getInstance("SHA-256");
                byte[] buffer = new byte[65536];
                int read;

                while ((read = stream.read(buffer)) > 0)
                    sha.update(buffer, 0, read);

                byte[] hash = sha.digest();
                StringBuilder builder = new StringBuilder();

                for (int i = 0; i < 6 && i < hash.length; i++)
                    builder.append(String.format("%02x", hash[i]));

                digest = builder.toString();
            }

            finally
            {
                stream.close();
            }
        }

        catch (Exception e)
        {
            digest = null;
        }

        return digest;
    }

    /**
     * Derives a short identifier for a jar from its file name. Used when the user did not
     * specify an explicit identifier.
     *
     * @param file jar file
     * @return short identifier
     */
    public static String deriveId(File file)
    {
        String name = file.getName();

        if (name.toLowerCase().endsWith(".jar"))
            name = name.substring(0, name.length() - 4);

        String stripped = name.replaceAll("(?i)^ysoserial[-_.]?", "");

        // A remainder that starts with a digit is a version number, not a fork name. Keeping
        // the original file name is more informative in that case.
        if (stripped.length() > 0 && !Character.isDigit(stripped.charAt(0)))
            name = stripped;

        if (name.length() == 0)
            name = "ysoserial";

        return name;
    }
}
