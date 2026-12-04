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
            fail("MalformedURLException", e.getMessage());
        }

        catch (Exception | LinkageError e)
        {
            fail(e.getClass().getName(), e.getMessage());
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
            Set<?> classes = (Set<?>) method.invoke(null, new Object[] {});

            for (Object payloadClass : classes)
            {
                Class<?> clazz = (Class<?>) payloadClass;
                payloadNames.add(clazz.getSimpleName());
            }
        }

        catch (Exception | LinkageError e)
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
        if (!isCompatible())
            return YsoGenerationResult.retryable(failureType, failureMessage);

        Thread currentThread = Thread.currentThread();
        ClassLoader previousClassLoader = currentThread.getContextClassLoader();

        try
        {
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

        catch (InvocationTargetException e)
        {
            Throwable cause = e.getCause() != null ? e.getCause() : e;
            String type = cause.getClass().getName();

            if (isRetryableCause(type))
                return YsoGenerationResult.retryable(type, cause.getMessage());

            return YsoGenerationResult.fatal(type, cause.getMessage());
        }

        catch (Exception | LinkageError e)
        {
            return YsoGenerationResult.retryable(e.getClass().getName(), e.getMessage());
        }
    }

    /**
     * Decides whether a failure that was raised by the library itself is a construction
     * failure that allows another library to be tried.
     *
     * The comparison is performed by class name, because exception classes of the library
     * are loaded by a different class loader and are therefore not the same classes as the
     * exceptions beanshooter knows.
     *
     * @param type class name of the failure
     * @return true if another library may be tried
     */
    private static boolean isRetryableCause(String type)
    {
        return type.equals("javassist.CannotCompileException")
            || type.equals("javassist.NotFoundException")
            || type.equals("java.lang.IllegalArgumentException")
            || type.equals("java.lang.ClassNotFoundException")
            || type.equals("java.lang.NoClassDefFoundError")
            || type.equals("java.lang.RuntimeException");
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

        if (version == null)
            return id;

        return id + " (" + version + ")";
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
