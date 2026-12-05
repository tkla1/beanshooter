package eu.tneitzel.beanshooter.utils;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;

import eu.tneitzel.beanshooter.io.Logger;
import eu.tneitzel.beanshooter.operation.BeanshooterOption;

/**
 * Translates the outcome of a payload resolution into user facing output.
 *
 * Reporting is separated from the resolution itself so that the decision logic does not
 * depend on the terminal layout.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoReporter
{
    private YsoReporter()
    {
    }

    /**
     * Prints the success message for the resolution. When only a single library is configured
     * the output is identical to previous versions of beanshooter.
     *
     * @param resolution successful resolution
     */
    public static void success(YsoResolution resolution)
    {
        int configured = YsoOptions.paths(BeanshooterOption.YSO.getValue()).size();

        if (configured > 1)
            Logger.printlnPlain(" done. (" + resolution.getJar().getId() + ")");

        else
            Logger.printlnPlain(" done.");

        // When an earlier candidate failed and a later one succeeded, say so. Otherwise the
        // user only sees a payload that came from a library they did not expect.
        List<YsoJar> tried = resolution.getJars();
        List<YsoGenerationResult> failures = resolution.getFailures();

        for (int i = 0; i < failures.size() && i < tried.size(); i++)
        {
            YsoGenerationResult failure = failures.get(i);

            Logger.eprintlnMixedYellow("The ysoserial library", tried.get(i).describe(),
                    "failed to generate the payload: " + failure.getFailureType() + ": "
                    + (failure.getFailureMessage() == null ? "no message" : failure.getFailureMessage()));
        }
    }

    /**
     * Reports that no configured library provides the requested payload.
     *
     * @param resolution resolution without candidates
     */
    public static void noCandidate(YsoResolution resolution)
    {
        Logger.eprintlnMixedYellow("None of the configured ysoserial libraries provides the gadget", resolution.getGadget() + ".");
        Logger.eprintlnMixedBlue("Use the", "yso", "action to display the payloads of the configured libraries.");
    }

    /**
     * Reports that every candidate failed to create the requested payload.
     *
     * @param resolution failed resolution
     */
    public static void failed(YsoResolution resolution)
    {
        List<YsoJar> jars = resolution.getJars();
        List<YsoGenerationResult> failures = resolution.getFailures();

        if (jars.size() == 1)
            Logger.eprintlnMixedYellow("The ysoserial library failed to generate", "the requested payload.");

        else
            Logger.eprintlnMixedYellow("All ysoserial libraries failed to generate", "the requested payload.");

        for (int i = 0; i < jars.size() && i < failures.size(); i++)
        {
            Logger.eprintlnMixedYellow("  " + jars.get(i).describe() + ":", failures.get(i).getFailureType(), failures.get(i).getFailureMessage());
        }

        Logger.eprintMixedBlue("You probably specified", "a wrong gadget name", "or an ");
        Logger.eprintlnPlainBlue("invalid gadget argument.");
    }

    /**
     * Reports a fatal failure. No further candidate is tried after this.
     *
     * @param resolution fatal resolution
     */
    public static void fatal(YsoResolution resolution)
    {
        Logger.eprintlnMixedYellow("The ysoserial library", resolution.getJar().describe(), "failed after it may have modified state.");
        Logger.eprintlnMixedYellow("The library reported:", resolution.getFailureType(), resolution.getFailureMessage());
    }

    /**
     * Prints the payload inventory. The payload names are obtained from the libraries
     * themselves, so the table reflects what the jars actually contain.
     *
     * @param registry registry containing the configured jars
     */
    public static void inventory(YsoRegistry registry)
    {
        List<YsoJar> jars = registry.getJars();
        List<YsoJar> compatible = new ArrayList<>();

        for (YsoJar jar : jars)
        {
            if (jar.isCompatible())
                compatible.add(jar);
        }

        int width = 0;

        for (YsoJar jar : jars)
        {
            String label = jar.isCompatible() ? jar.describe() : jar.getId() + " (incompatible)";
            width = Math.max(width, label.length());
        }

        Logger.printCount = 0;
        Logger.println("Configured ysoserial libraries:");
        Logger.increaseIndent();

        // Incompatible jars are listed together with the compatible ones, including the reason,
        // so that the user sees every configured path in one place. The version is taken from
        // the manifest, because an identifier alone does not tell two builds of a fork apart.
        // The index is printed because --yso-prefer accepts it, and because it addresses the
        // configured order rather than the candidate list of a single gadget.
        for (int i = 0; i < jars.size(); i++)
        {
            YsoJar jar = jars.get(i);

            if (jar.isCompatible())
                Logger.printlnMixedBlue(pad("[" + i + "]", 4) + pad(jar.describe(), width), jar.getFile().getPath());

            else
                Logger.printlnMixedYellow(pad("[" + i + "]", 4) + pad(jar.getId() + " (incompatible)", width), jar.getFile().getPath() + " - " + jar.getFailureMessage());
        }

        Logger.decreaseIndent();
        Logger.lineBreak();

        if (compatible.isEmpty())
        {
            Logger.eprintlnMixedYellow("None of the configured ysoserial libraries is compatible with", "beanshooter.");
            return;
        }

        Set<String> payloadNames = registry.getPayloadNames();
        int payloadWidth = 32;

        for (String payload : payloadNames)
            payloadWidth = Math.max(payloadWidth, payload.length() + 2);

        List<String> header = new ArrayList<>();
        header.add(pad("PAYLOAD", payloadWidth));

        for (YsoJar jar : compatible)
            header.add(pad(jar.isTemplateStyle() ? jar.getId() + "*" : jar.getId(), width + 2));

        StringBuilder headerLine = new StringBuilder();

        for (String column : header)
            headerLine.append(column);

        Logger.println(headerLine.toString().trim());
        Logger.println(repeat('-', headerLine.length()));

        for (String payload : payloadNames)
        {
            StringBuilder row = new StringBuilder();
            row.append(pad(payload, payloadWidth));

            for (YsoJar jar : compatible)
            {
                String cell;

                if (jar.isIndexingFailed())
                {
                    cell = "?";
                }

                else
                {
                    // The cell must agree with the resolver, which treats the jar entry as
                    // authoritative because the Reflections index can omit a class that is
                    // physically present. Deriving the cell from the index alone would print
                    // "-" for a payload the tool can actually generate.
                    boolean present = jar.containsPayloadClass(payload) || jar.getPayloadNames().contains(payload);
                    cell = present ? "+" : "-";
                }

                row.append(pad(cell, width + 2));
            }

            Logger.println(row.toString().trim());
        }

        boolean anyIndexingFailed = false;
        boolean anyTemplate = false;

        for (YsoJar jar : compatible)
        {
            anyIndexingFailed |= jar.isIndexingFailed();
            anyTemplate |= jar.isTemplateStyle();
        }

        if (anyIndexingFailed || anyTemplate)
            Logger.lineBreak();

        if (anyIndexingFailed)
            Logger.eprintlnMixedYellow("A", "?", "marks a library whose payload index could not be built. Such a library is still used for payload creation.");

        if (anyTemplate)
        {
            Logger.eprintlnMixedYellow("*", "marks libraries that embed commands into generated Java source without escaping double quotes.");
            Logger.eprintlnMixedBlue("Commands containing", "\"", "are therefore tried with the other libraries first.");
        }
    }

    /**
     * Pads a string with spaces to the requested length.
     *
     * @param value value to pad
     * @param length target length
     * @return padded string
     */
    private static String pad(String value, int length)
    {
        StringBuilder builder = new StringBuilder(value);

        while (builder.length() < length)
            builder.append(' ');

        return builder.toString();
    }

    /**
     * Creates a line of the specified character.
     *
     * @param character character to repeat
     * @param length number of characters
     * @return repeated string
     */
    private static String repeat(char character, int length)
    {
        StringBuilder builder = new StringBuilder();

        for (int i = 0; i < length; i++)
            builder.append(character);

        return builder.toString();
    }
}
