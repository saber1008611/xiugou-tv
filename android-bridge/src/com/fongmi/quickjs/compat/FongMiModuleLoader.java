package com.fongmi.quickjs.compat;

import com.fongmi.quickjs.QuickJS;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/** Source loader for the unmodified FongMi catvod:host ES-module graph. */
final class FongMiModuleLoader implements QuickJS.ModuleLoader {
    private static final String ASSETS = "assets://";
    private final Map<String, String> memory = new ConcurrentHashMap<>();

    void put(String name, String source) {
        memory.put(name, source);
    }

    @Override
    public String normalize(String base, String name) {
        if ("catvod".equals(name)) return "assets://js/lib/catvod.js";
        if (name.startsWith("assets://") || name.startsWith("memory://") || name.startsWith("file:") || name.startsWith("http://") || name.startsWith("https://")) return name;
        if (base != null && !base.isEmpty()) {
            try { return URI.create(base).resolve(name).toString(); }
            catch (IllegalArgumentException error) { throw new IllegalArgumentException("Invalid module import " + name + " from " + base, error); }
        }
        return name;
    }

    @Override
    public String load(String name) {
        if (memory.containsKey(name)) return memory.get(name);
        try {
            if (name.startsWith(ASSETS)) {
                String relative = name.substring(ASSETS.length());
                if (relative.contains("..") || relative.startsWith("/")) throw new IllegalArgumentException("Invalid runtime asset " + name);
                try (InputStream in = FongMiModuleLoader.class.getResourceAsStream("/fongmi/" + relative)) {
                    if (in == null) throw new IllegalStateException("FongMi runtime asset is missing: " + name);
                    return new String(readAll(in), StandardCharsets.UTF_8);
                }
            }
            if (name.startsWith("memory://")) throw new IllegalStateException("Unknown in-memory module " + name);
            if (name.startsWith("file:")) return Files.readString(Path.of(URI.create(name)), StandardCharsets.UTF_8);
            if (name.startsWith("http://") || name.startsWith("https://")) return fetch(name);
            throw new IllegalStateException("Unsupported module specifier " + name);
        } catch (IOException error) {
            throw new IllegalStateException("Unable to load JS module " + name + ": " + error.getMessage(), error);
        }
    }

    private static String fetch(String address) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
        connection.setInstanceFollowRedirects(true);
        connection.setConnectTimeout(12_000);
        connection.setReadTimeout(20_000);
        connection.setRequestProperty("User-Agent", FongMiQuickJsSpider.USER_AGENT);
        int code = connection.getResponseCode();
        if (code < 200 || code >= 300) throw new IOException("HTTP " + code + " for " + address);
        try (InputStream in = connection.getInputStream()) { return new String(readAll(in), StandardCharsets.UTF_8); }
        finally { connection.disconnect(); }
    }

    private static byte[] readAll(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        for (int n; (n = in.read(buffer)) != -1;) {
            out.write(buffer, 0, n);
            if (out.size() > 8 * 1024 * 1024) throw new IOException("JS module exceeds 8 MiB");
        }
        return out.toByteArray();
    }
}
