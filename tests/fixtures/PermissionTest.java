import eu.tneitzel.beanshooter.utils.YsoJar;

import java.io.File;
import java.security.Permission;

/**
 * Proves that inspection survives a class loader that refuses to close.
 *
 * The loader cleanup in YsoJar.fail() is best effort: close() is foreign code and can throw
 * (a security manager can deny it, a jar can still be locked by a gadget thread). If that
 * throwable escaped, the CLI would die while reporting an incompatibility, before generation
 * was ever attempted.
 */
public class PermissionTest
{
    public static void main(String[] args) throws Exception
    {
        YsoJar jar = new YsoJar(new File(args[0]), "inert");

        try
        {
            System.setSecurityManager(new SecurityManager()
            {
                @Override
                public void checkPermission(Permission permission)
                {
                    if ("closeClassLoader".equals(permission.getName()))
                        throw new SecurityException("fixture denied loader close");
                }
            });
        }

        catch (Throwable t)
        {
            System.out.println("SKIP: security manager unavailable: " + t.getClass().getName());
            return;
        }

        try
        {
            System.out.println("INSPECTED: compatible=" + jar.isCompatible());
        }

        catch (Throwable t)
        {
            System.out.println("ESCAPED: " + t.getClass().getName() + ": " + t.getMessage());
        }

        try
        {
            System.out.println("GENERATED: success=" + jar.generate("CommonsCollections6", "id").isSuccess());
        }

        catch (Throwable t)
        {
            System.out.println("ESCAPED: " + t.getClass().getName() + ": " + t.getMessage());
        }
    }
}
