package eu.tneitzel.beanshooter.utils;

/**
 * Result of a payload generation attempt against a single ysoserial library.
 *
 * A generation attempt either produces a payload object or fails. Failures are returned as
 * values instead of being thrown, so that the caller can decide whether another library
 * should be tried. Failures that must not be retried are marked as fatal.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoGenerationResult
{
    private final Object payload;
    private final String failureType;
    private final String failureMessage;
    private final boolean fatal;

    /**
     * Creates a successful result.
     *
     * @param payload the generated payload object
     */
    private YsoGenerationResult(Object payload)
    {
        this.payload = payload;
        this.failureType = null;
        this.failureMessage = null;
        this.fatal = false;
    }

    /**
     * Creates a failed result.
     *
     * @param failureType class name of the failure
     * @param failureMessage message of the failure
     * @param fatal whether another library may be tried
     */
    private YsoGenerationResult(String failureType, String failureMessage, boolean fatal)
    {
        this.payload = null;
        this.failureType = failureType;
        this.failureMessage = failureMessage;
        this.fatal = fatal;
    }

    /**
     * Creates a successful result for the specified payload.
     *
     * @param payload the generated payload object
     * @return successful result
     */
    public static YsoGenerationResult success(Object payload)
    {
        return new YsoGenerationResult(payload);
    }

    /**
     * Creates a failed result that may be retried with another library.
     *
     * @param type class name of the failure
     * @param message message of the failure
     * @return retryable failure
     */
    public static YsoGenerationResult retryable(String type, String message)
    {
        return new YsoGenerationResult(type, message, false);
    }

    /**
     * Creates a failed result that must not be retried. Used for failures that occur after
     * the library may have modified process state.
     *
     * @param type class name of the failure
     * @param message message of the failure
     * @return fatal failure
     */
    public static YsoGenerationResult fatal(String type, String message)
    {
        return new YsoGenerationResult(type, message, true);
    }

    /**
     * @return true if a payload object was created
     */
    public boolean isSuccess()
    {
        return payload != null;
    }

    /**
     * @return the generated payload object or null
     */
    public Object getPayload()
    {
        return payload;
    }

    /**
     * @return class name of the failure or null
     */
    public String getFailureType()
    {
        return failureType;
    }

    /**
     * @return message of the failure or null
     */
    public String getFailureMessage()
    {
        return failureMessage;
    }

    /**
     * @return true if another library must not be tried
     */
    public boolean isFatal()
    {
        return fatal;
    }
}
