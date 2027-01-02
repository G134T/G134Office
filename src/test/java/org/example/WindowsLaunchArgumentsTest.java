package org.example;

import com.sun.jna.platform.win32.Shell32Util;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

class WindowsLaunchArgumentsTest {
    @Test
    void restoresUnicodePathsFromTheNativePackagedCommandLine() {
        String file = "C:\\Данные с пробелами\\тест 📄.txt";
        assertArrayEquals(new String[]{"--open", file}, WindowsLaunchArguments.preferPackagedArguments(
                new String[]{"--open", "C:\\?????? ? ?????????\\???? ??.txt"},
                new String[]{"C:\\Program Files\\WindowsApps\\G134Office.exe", "--open", file}));
    }

    @Test
    void preservesJavaOrGradleArgumentsAndDefaultArguments() {
        String[] fallback = {"document.txt"};
        assertArrayEquals(fallback, WindowsLaunchArguments.preferPackagedArguments(fallback,
                new String[]{"C:\\jdk\\bin\\java.exe", "-classpath", "test", "org.example.Launcher"}));
        assertArrayEquals(fallback, WindowsLaunchArguments.preferPackagedArguments(fallback,
                new String[]{"G134Office.exe"}));
        assertArrayEquals(fallback, WindowsLaunchArguments.preferPackagedArguments(fallback, null));
    }

    @Test
    void windowsNativeParserPreservesQuotedNonAsciiFileNames() {
        assumeTrue(WindowsIntegration.isWindows());
        String file = "C:\\Папка с пробелами\\тест 📄.txt";
        String[] nativeArgv = Shell32Util.CommandLineToArgv("\"C:\\Program Files\\G134Office.exe\" --open \"" + file + "\"");
        assertArrayEquals(new String[]{"--open", file}, WindowsLaunchArguments.preferPackagedArguments(
                new String[]{"--open", "????.txt"}, nativeArgv));
    }
}
