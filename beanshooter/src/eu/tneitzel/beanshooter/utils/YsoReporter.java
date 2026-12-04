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

            else
                Logger.eprintlnMixedYellow("Skipping incompatible library", jar.getFile().getPath(), jar.getFailureMessage());
        }

        if (compatible.isEmpty())
        {
            Logger.eprintlnMixedYellow("None of the configured ysoserial libraries is compatible with", "beanshooter.");
            return;
        }

        int width = 0;

        for (YsoJar jar : compatible)
            width = Math.max(width, jar.getId().length());

        Set<String> payloadNames = registry.getPayloadNames();
        int payloadWidth = 32;

        for (String payload : payloadNames)
            payloadWidth = Math.max(payloadWidth, payload.length() + 2);

        Logger.printCount = 0;
        Logger.println("Configured ysoserial libraries:");
        Logger.increaseIndent();

        for (YsoJar jar : compatible)
            Logger.printlnMixedBlue(pad(jar.getId(), width), jar.getFile().getPath());

        Logger.decreaseIndent();
        Logger.lineBreak();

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
                row.append(pad(jar.isIndexingFailed() ? "?" : (jar.getPayloadNames().contains(payload) ? "+" : "-"), width + 2));

            Logger.println(row.toString().trim());
        }

        boolean anyTemplate = false;

        for (YsoJar jar : compatible)
            anyTemplate |= jar.isTemplateStyle();

        if (anyTemplate)
        {
            Logger.lineBreak();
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
