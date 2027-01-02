package org.example;

import com.sun.jna.Function;
import com.sun.jna.NativeLibrary;
import com.sun.jna.Pointer;
import com.sun.jna.platform.win32.Shell32Util;
import java.util.Arrays;

/** Recover the original UTF-16 shell arguments before the jpackage/JVM ANSI conversion. */
final class WindowsLaunchArguments {
    private WindowsLaunchArguments() {}

    static String[] recover(String[] javaArgs) {
        if (!WindowsIntegration.isWindows()) return javaArgs;
        try {
            // GetCommandLineW returns system-owned memory: do not free or modify it.
            Function getCommandLine = NativeLibrary.getInstance("kernel32")
                    .getFunction("GetCommandLineW", Function.ALT_CONVENTION);
            Pointer commandLine = getCommandLine.invokePointer(new Object[0]);
            if (commandLine == null) return javaArgs;
            return preferPackagedArguments(javaArgs, Shell32Util.CommandLineToArgv(commandLine.getWideString(0)));
        } catch (RuntimeException | LinkageError failure) {
            System.err.println("Cannot recover Windows Unicode startup arguments: " + failure);
            return javaArgs;
        }
    }

    static String[] preferPackagedArguments(String[] javaArgs, String[] nativeArgv) {
        if (nativeArgv == null || nativeArgv.length < 2) return javaArgs;
        String exe = nativeArgv[0];
        int slash = Math.max(exe.lastIndexOf('\\'), exe.lastIndexOf('/'));
        // Never reinterpret java.exe/Gradle command lines as document paths.
        if (!exe.substring(slash + 1).equalsIgnoreCase("G134Office.exe")) return javaArgs;
        return Arrays.copyOfRange(nativeArgv, 1, nativeArgv.length);
    }
}
