package org.example;

import java.io.File;
import java.net.URI;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/** Normalize shell-launch arguments without splitting a quoted Windows path on spaces. */
public final class StartupFiles {
    private StartupFiles() {}

    public static List<File> parse(List<String> arguments) {
        List<File> files = new ArrayList<>();
        for (String raw : arguments) {
            if (raw == null || raw.isBlank() || raw.equals("--open") || raw.equals("--")) continue;
            String value = raw;
            if (value.length() >= 2 && value.startsWith("\"") && value.endsWith("\"")) {
                value = value.substring(1, value.length() - 1);
            }
            if (value.isBlank()) continue;
            if (value.regionMatches(true, 0, "file:", 0, 5)) {
                try {
                    files.add(Path.of(URI.create(value)).toFile());
                    continue;
                } catch (IllegalArgumentException ignored) {
                    // Preserve the actual argument so the UI can report the invalid path.
                }
            }
            files.add(new File(value));
        }
        return List.copyOf(files);
    }
}
