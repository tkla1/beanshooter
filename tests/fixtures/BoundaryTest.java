import eu.tneitzel.beanshooter.utils.YsoGenerationResult;
import eu.tneitzel.beanshooter.utils.YsoJar;

import java.io.File;

public class BoundaryTest
{
    public static void main(String[] args) throws Exception
    {
        YsoJar jar = new YsoJar(new File(args[0]), YsoJar.deriveId(new File(args[0])));

        try
        {
            YsoGenerationResult result = jar.generate("CommonsCollections6", "id");
            System.out.println("RETURNED: success=" + result.isSuccess()
                    + " type=" + result.getFailureType()
                    + " message=" + result.getFailureMessage());
        }

        catch (Throwable t)
        {
            System.out.println("ESCAPED: " + t.getClass().getName() + ": " + t.getMessage());
        }
    }
}
