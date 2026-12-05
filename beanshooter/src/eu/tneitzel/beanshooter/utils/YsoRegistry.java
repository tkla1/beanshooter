package eu.tneitzel.beanshooter.utils;

import java.io.File;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;

import eu.tneitzel.beanshooter.exceptions.ExceptionHandler;
import eu.tneitzel.beanshooter.io.Logger;
import eu.tneitzel.beanshooter.operation.BeanshooterOption;

/**
 * Holds all ysoserial libraries that were configured for the current invocation and decides
 * which of them is used to create a requested payload.
 *
 * The registry is created lazily, so that actions that never create a payload do not pay the
 * cost of indexing the configured jars.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoRegistry
{
    private static YsoRegistry instance;

    private final List<YsoJar> jars = new ArrayList<>();
    private boolean warnedIncompatible;

    /**
     * Returns the registry for the current invocation. The registry is created on first use
     * and reads the --yso option at that point.
     *
     * @return registry for the current invocation
     */
    public static YsoRegistry getInstance()
    {
        if (instance == null)
            instance = fromOptions();

        return instance;
    }

    /**
     * Creates a registry from the configured --yso option. The option may have been specified
     * on the command line, within the configuration file, or not at all.
     *
     * @return registry containing the configured jars
     */
    public static YsoRegistry fromOptions()
    {
        YsoRegistry registry = new YsoRegistry();
        Object option = BeanshooterOption.YSO.getValue();
        List<String> paths = YsoOptions.paths(option);

        // An explicitly supplied but empty value is a usage error, not a missing configuration.
        if (option != null && paths.isEmpty())
            ExceptionHandler.ysoEmpty();

        if (paths.isEmpty())
            ExceptionHandler.ysoNotPresent(option == null ? "(not set)" : option.toString());

        for (String path : paths)
            registry.add(new File(path));

        return registry;
    }

    /**
     * Creates a registry from an explicit list of jar paths. Used by the inventory action,
     * which works without a target.
     *
     * @param paths paths to ysoserial jars
     * @return registry containing the specified jars
     */
    public static YsoRegistry fromPaths(List<String> paths)
    {
        YsoRegistry registry = new YsoRegistry();

        for (String path : paths)
            registry.add(new File(path));

        return registry;
    }

    /**
     * Adds a jar to the registry. The identifier is derived from the file name and made
     * unique if a jar with the same identifier was already added.
     *
     * @param file jar to add
     */
    public void add(File file)
    {
        if (!file.exists())
            ExceptionHandler.ysoNotPresent(file.getPath());

        String id = YsoJar.deriveId(file);
        String unique = id;
        int suffix = 2;

        while (idInUse(unique))
        {
            unique = id + "-" + suffix;
            suffix++;
        }

        jars.add(new YsoJar(file, unique));
    }

    /**
     * Checks whether the specified identifier is already used within the registry.
     *
     * @param id identifier to check
     * @return true if the identifier is already used
     */
    private boolean idInUse(String id)
    {
        for (YsoJar jar : jars)
        {
            if (jar.getId().equals(id))
                return true;
        }

        return false;
    }

    /**
     * @return all jars that were added to the registry, in configuration order
     */
    public List<YsoJar> getJars()
    {
        return Collections.unmodifiableList(jars);
    }

    /**
     * @return all jars that provide the entry point beanshooter requires
     */
    public List<YsoJar> getCompatibleJars()
    {
        List<YsoJar> compatible = new ArrayList<>();

        for (YsoJar jar : jars)
        {
            if (jar.isCompatible())
                compatible.add(jar);
        }

        return compatible;
    }

    /**
     * Returns the names of all payloads that are provided by at least one configured jar.
     *
     * @return sorted set of payload names
     */
    public Set<String> getPayloadNames()
    {
        Set<String> names = new TreeSet<>();

        for (YsoJar jar : jars)
            names.addAll(jar.getPayloadNames());

        return names;
    }

    /**
     * Returns the jars that provide the specified payload, ordered by preference.
     *
     * The order is the configuration order, with jars whose command handling is known to be
     * incompatible with the specified command moved to the end. A jar is never removed from
     * the list, so a demotion can only change which jar is tried first.
     *
     * @param gadget requested gadget
     * @param command command specification for the gadget
     * @return ordered list of jars that provide the gadget
     */
    public List<YsoJar> getCandidates(String gadget, String command)
    {
        List<YsoJar> preferred = new ArrayList<>();
        List<YsoJar> demoted = new ArrayList<>();

        for (YsoJar jar : jars)
        {
            if (!jar.isCompatible())
                continue;

            // The class file within the jar is authoritative. The payload index built through
            // getPayloadClasses is not always complete (some libraries report too few entries
            // or none at all), so the index is only used as a secondary source.
            if (!jar.containsPayloadClass(gadget) && !jar.getPayloadNames().contains(gadget))
                continue;

            if (isDemoted(jar, command))
                demoted.add(jar);

            else
                preferred.add(jar);
        }

        preferred.addAll(demoted);
        return preferred;
    }

    /**
     * Decides whether a jar should be tried after the other candidates.
     *
     * Currently there is exactly one rule: ysoserial forks that implement CLASS:/FILE: based
     * templates embed the command into generated Java source without escaping it, so commands
     * that contain a double quote fail to compile. Other forks escape correctly, which is why
     * the affected jar is only demoted instead of being removed.
     *
     * @param jar jar to check
     * @param command command specification for the gadget
     * @return true if the jar should be tried last
     */
    private boolean isDemoted(YsoJar jar, String command)
    {
        return jar.isTemplateStyle() && command.indexOf('"') >= 0;
    }

    /**
     * Reports the incompatible libraries that were skipped during resolution. Called once
     * before the first payload request, so that the warning does not interrupt the progress
     * output.
     */
    public void warnIncompatible()
    {
        if (warnedIncompatible)
            return;

        warnedIncompatible = true;

        for (YsoJar jar : jars)
        {
            if (!jar.isCompatible())
            {
                Logger.eprintlnMixedYellow("Ignoring incompatible ysoserial library", jar.getFile().getPath(), jar.getFailureMessage());
                Logger.eprintlnMixedYellow("beanshooter", ExceptionHandler.ysoRequirement());
            }
        }
    }

    /**
     * Attempts to create the requested payload with the configured libraries.
     *
     * Candidates are tried in order until one of them produces a payload. A candidate that
     * reports a fatal failure stops the resolution, because the library may have modified
     * shared state before failing.
     *
     * @param gadget requested gadget
     * @param command command specification for the gadget
     * @return resolution describing the outcome
     */
    public YsoResolution resolve(String gadget, String command)
    {
        List<YsoJar> candidates = getCandidates(gadget, command);

        if (candidates.isEmpty())
            return YsoResolution.noCandidate(jars, gadget);

        String preference = BeanshooterOption.YSO_PREFER.notNull() ? BeanshooterOption.YSO_PREFER.getValue().toString() : null;

        if (preference != null && !applyPreference(candidates, preference))
            Logger.eprintlnMixedYellow("The specified preference", preference, "does not match a configured ysoserial library.");

        boolean noFallback = BeanshooterOption.YSO_NO_FALLBACK.getBool();

        List<YsoJar> attempted = new ArrayList<>();
        List<YsoGenerationResult> failures = new ArrayList<>();

        for (YsoJar jar : candidates)
        {
            attempted.add(jar);

            YsoGenerationResult result = jar.generate(gadget, command);

            if (result.isSuccess())
                return YsoResolution.success(jar, result.getPayload(), attempted, failures);

            failures.add(result);

            if (result.isFatal())
                return YsoResolution.fatal(jar, result);

            if (noFallback)
                break;
        }

        return YsoResolution.failed(attempted, failures);
    }

    /**
     * Moves the jar that matches the specified preference to the front of the candidate list.
     * The remaining candidates keep their order, so fallback still works.
     *
     * A numeric preference addresses the configured library order that is displayed by the yso
     * action, not the filtered candidate list. This keeps the number stable across gadgets: it
     * always refers to the same library.
     *
     * @param candidates ordered candidate list, modified in place
     * @param preference identifier or index of the preferred jar
     * @return true if the preference matched a candidate
     */
    private boolean applyPreference(List<YsoJar> candidates, String preference)
    {
        for (int i = 0; i < candidates.size(); i++)
        {
            if (candidates.get(i).getId().equals(preference))
            {
                candidates.add(0, candidates.remove(i));
                return true;
            }
        }

        try
        {
            int index = Integer.parseInt(preference);

            if (index < 0 || index >= jars.size())
                return false;

            YsoJar preferred = jars.get(index);
            int candidateIndex = candidates.indexOf(preferred);

            // A configured library that does not provide the requested gadget is not a
            // candidate, so the preference cannot be honoured for this gadget.
            if (candidateIndex < 0)
                return false;

            candidates.add(0, candidates.remove(candidateIndex));
            return true;
        }

        catch (NumberFormatException e)
        {
        }

        return false;
    }
}
