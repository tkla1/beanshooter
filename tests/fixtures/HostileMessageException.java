package fixtures;

/**
 * An exception whose getMessage() itself throws. This is legal Java and a payload library
 * is free to do it. Reporting a failure must not fail.
 */
public class HostileMessageException extends RuntimeException
{
    private static final long serialVersionUID = 1L;

    @Override
    public String getMessage()
    {
        throw new IllegalStateException("getMessage is hostile");
    }
}
