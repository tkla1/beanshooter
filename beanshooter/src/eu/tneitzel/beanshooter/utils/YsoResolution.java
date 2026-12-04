package eu.tneitzel.beanshooter.utils;

import java.util.Collections;
import java.util.List;

/**
 * Describes the outcome of resolving a payload request against the configured ysoserial
 * libraries.
 *
 * The class is a plain value object. It does not print or exit; reporting is the
 * responsibility of the caller, so that the decision logic stays testable.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoResolution
{
    private enum State
    {
        SUCCESS,
        FAILED,
        FATAL,
        NO_CANDIDATE
    }

    private final State state;
    private final YsoJar jar;
    private final Object payload;
    private final List<YsoJar> jars;
    private final List<YsoGenerationResult> failures;
    private final String gadget;

    private YsoResolution(State state, YsoJar jar, Object payload, List<YsoJar> jars,
                          List<YsoGenerationResult> failures, String gadget)
    {
        this.state = state;
        this.jar = jar;
        this.payload = payload;
        this.jars = jars == null ? Collections.<YsoJar>emptyList() : jars;
        this.failures = failures == null ? Collections.<YsoGenerationResult>emptyList() : failures;
        this.gadget = gadget;
    }

    /**
     * @param jar jar that created the payload
     * @param payload created payload object
     * @param tried jars that were attempted before and including the successful one
     * @param failures failures reported by earlier jars
     * @return successful resolution
     */
    public static YsoResolution success(YsoJar jar, Object payload, List<YsoJar> tried, List<YsoGenerationResult> failures)
    {
        return new YsoResolution(State.SUCCESS, jar, payload, tried, failures, null);
    }

    /**
     * @param jars jars that were tried
     * @param failures failures reported by the jars
     * @return resolution where every candidate failed
     */
    public static YsoResolution failed(List<YsoJar> jars, List<YsoGenerationResult> failures)
    {
        return new YsoResolution(State.FAILED, null, null, jars, failures, null);
    }

    /**
     * @param jar jar that reported a fatal failure
     * @param failure the reported failure
     * @return resolution that must stop further attempts
     */
    public static YsoResolution fatal(YsoJar jar, YsoGenerationResult failure)
    {
        return new YsoResolution(State.FATAL, jar, null, null, Collections.singletonList(failure), null);
    }

    /**
     * @param jars all configured jars
     * @param gadget requested gadget
     * @return resolution where no configured jar provides the gadget
     */
    public static YsoResolution noCandidate(List<YsoJar> jars, String gadget)
    {
        return new YsoResolution(State.NO_CANDIDATE, null, null, jars, null, gadget);
    }

    public boolean isSuccess()
    {
        return state == State.SUCCESS;
    }

    public boolean isFatal()
    {
        return state == State.FATAL;
    }

    public boolean isNoCandidate()
    {
        return state == State.NO_CANDIDATE;
    }

    /**
     * @return jar that created the payload or reported the fatal failure
     */
    public YsoJar getJar()
    {
        return jar;
    }

    /**
     * @return created payload object or null
     */
    public Object getPayload()
    {
        return payload;
    }

    /**
     * @return jars that were tried
     */
    public List<YsoJar> getJars()
    {
        return jars;
    }

    /**
     * @return reported failures
     */
    public List<YsoGenerationResult> getFailures()
    {
        return failures;
    }

    /**
     * @return requested gadget
     */
    public String getGadget()
    {
        return gadget;
    }

    /**
     * @return class name of the fatal failure or null
     */
    public String getFailureType()
    {
        return failures.isEmpty() ? null : failures.get(0).getFailureType();
    }

    /**
     * @return message of the fatal failure or null
     */
    public String getFailureMessage()
    {
        return failures.isEmpty() ? null : failures.get(0).getFailureMessage();
    }
}
