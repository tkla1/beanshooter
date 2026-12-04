package eu.tneitzel.beanshooter.utils;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * Normalizes the different value shapes that can be obtained for the --yso option.
 *
 * The value can originate from three different places:
 *
 *  - The command line, where the option was specified one or more times. argparse4j then
 *    returns a java.util.List.
 *  - The configuration file, where the option is stored as a single string. In this case a
 *    java.lang.String is obtained.
 *  - Nowhere. In this case null is returned.
 *
 * All downstream code should use this class instead of casting the raw option value. A cast
 * to String would fail as soon as the option is specified multiple times on the command line.
 *
 * @author Tobias Neitzel (@qtc_de)
 */
public class YsoOptions
{
    /**
     * Normalize the raw --yso option value into a list of jar paths.
     *
     * @param raw the value obtained from the argument handler, may be null, a String or a List
     * @return ordered list of distinct jar paths, never null
     */
    public static List<String> paths(Object raw)
    {
        List<String> paths = new ArrayList<>();

        if (raw == null)
            return paths;

        if (raw instanceof String)
        {
            addPath(paths, (String) raw);
            return paths;
        }

        if (raw instanceof List)
        {
            for (Object item : (List<?>) raw)
            {
                if (item == null)
                    continue;

                addPath(paths, item.toString());
            }

            return paths;
        }

        addPath(paths, raw.toString());
        return paths;
    }

    /**
     * Splits a single option value on commas and appends the results to the specified list.
     * Empty entries are ignored. Duplicates are removed by their normalized absolute path.
     *
     * @param paths list to append to
     * @param value single option value, potentially containing multiple comma separated paths
     */
    private static void addPath(List<String> paths, String value)
    {
        Set<String> known = new LinkedHashSet<>();

        for (String existing : paths)
            known.add(key(existing));

        // A Windows path may legitimately contain a comma. When the complete value names an
        // existing file, it is a single path and must not be split.
        String[] parts = new java.io.File(value.trim()).isFile()
                ? new String[] {value}
                : value.split(",");

        for (String part : parts)
        {
            String trimmed = part.trim();

            if (trimmed.length() == 0)
                continue;

            if (known.add(key(trimmed)))
                paths.add(trimmed);
        }
    }

    /**
     * Builds the key that is used to detect duplicate entries. Two different spellings of the
     * same file should be treated as one jar.
     *
     * @param path path to normalize
     * @return normalized path
     */
    private static String key(String path)
    {
        try
        {
            return new java.io.File(path).getCanonicalPath();
        }

        catch (java.io.IOException e)
        {
            return new java.io.File(path).getAbsolutePath();
        }
    }
}
