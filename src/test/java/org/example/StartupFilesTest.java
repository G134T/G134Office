package org.example;

import org.junit.jupiter.api.Test;
import java.io.File;
import java.nio.file.Path;
import java.util.List;
import static org.junit.jupiter.api.Assertions.assertEquals;

class StartupFilesTest {
    @Test
    void opensQuotedUnicodePathsAndFileUris() {
        File file = Path.of("Папка с пробелами", "Текст.txt").toAbsolutePath().toFile();
        assertEquals(List.of(file), StartupFiles.parse(List.of("--open", file.getPath())));
        assertEquals(List.of(file), StartupFiles.parse(List.of("--open", "\"" + file.getPath() + "\"")));
        assertEquals(List.of(file), StartupFiles.parse(List.of(file.toURI().toASCIIString())));
        assertEquals(List.of(file, new File("second.docx")), StartupFiles.parse(List.of("--open", file.getPath(), "second.docx")));
        assertEquals(List.of(), StartupFiles.parse(List.of("--open", "--", "")));
    }
}
