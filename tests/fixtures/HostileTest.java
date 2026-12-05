package fixtures;

/**
 * Entry point used by the boundary harness. Calls YsoJar.generate reflectively so that the
 * hostile throwable is raised from inside the library boundary and the harness can observe
 * whether it escaped.
 *
 * args: <jar> <mode: hostile-message>
 */
public class HostileTest
{
    public static void main(String[] args) throws Exception
    {
        java.io.File jar = new java.io.File(args[0]);
        Class<?> cls = Class.forName("eu.tneitzel.beanshooter.utils.YsoJar");
        Object instance = cls.getConstructor(java.io.File.class).newInstance(jar);
        java.lang.reflect.Method generate = cls.getMethod("generate", String.class, String.class);

        try
        {
            Object result = generate.invoke(instance, "CommonsCollections6", "id");
            Object success = result.getClass().getMethod("isSuccess").invoke(result);
            String type = (String) result.getClass().getMethod("getFailureType").invoke(result);
            String message = (String) result.getClass().getMethod("getFailureMessage").invoke(result);
            System.out.println("RETURNED success=" + success + " type=" + type + " message=" + message);
        }

        catch (Throwable t)
        {
            Throwable c = t instanceof java.lang.reflect.InvocationTargetException && t.getCause() != null ? t.getCause() : t;
            System.out.println("ESCAPED " + c.getClass().getName());
        }
    }
}
