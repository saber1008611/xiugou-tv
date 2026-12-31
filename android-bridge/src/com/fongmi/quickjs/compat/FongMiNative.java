package com.fongmi.quickjs.compat;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;

/** Loads the desktop QuickJS native library from the companion's bundled resources. */
final class FongMiNative {
    private static boolean loaded;

    private FongMiNative() {}

    static synchronized void load() {
        if (loaded) return;
        String os = System.getProperty("os.name", "").toLowerCase();
        String arch = System.getProperty("os.arch", "").toLowerCase();
        if (!os.contains("win") || !(arch.equals("amd64") || arch.equals("x86_64")))
            throw new UnsatisfiedLinkError("FongMi QuickJS currently bundles Windows x64 native code only");
        String resource = "/fongmi/native/windows-x64/quickjs-wrapper.dll";
        try {
            Path dir = Files.createTempDirectory("xiugou-fongmi-quickjs-");
            Path dll = dir.resolve("quickjs-wrapper.dll");
            try (InputStream in = FongMiNative.class.getResourceAsStream(resource)) {
                if (in == null) throw new UnsatisfiedLinkError("Bundled native library is missing: " + resource);
                Files.copy(in, dll, StandardCopyOption.REPLACE_EXISTING);
            }
            dir.toFile().deleteOnExit();
            dll.toFile().deleteOnExit();
            System.load(dll.toAbsolutePath().toString());
            loaded = true;
        } catch (IOException error) {
            throw new UnsatisfiedLinkError("Unable to extract FongMi QuickJS native library: " + error);
        }
    }
}
