package com.fongmi.quickjs.compat;

import com.fongmi.quickjs.QuickJS;
import com.fongmi.quickjs.utils.HtmlQuery;
import com.github.catvod.net.Net;
import com.google.gson.Gson;

import org.json.JSONObject;

import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

/** Desktop implementation of the catvod:host surface consumed by FongMi's official JS libraries. */
final class FongMiHost implements AutoCloseable {
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final Gson GSON = new Gson();
    private final QuickJS ctx;
    private final Net root = new Net();
    private final String siteKey;
    private final String proxyBase;
    private final Map<Integer, Net> sessions = new ConcurrentHashMap<>();
    private final Map<String, String> local = new ConcurrentHashMap<>();
    private final Map<String, CacheEntry> cache = new ConcurrentHashMap<>();
    private final Map<Integer, CompletableFuture<String>> pendingCache = new ConcurrentHashMap<>();
    private record CacheEntry(String value, long expires) {}
    private final AtomicInteger nextSession = new AtomicInteger();
    private final AtomicInteger nextCacheTicket = new AtomicInteger();
    private final ExecutorService io = Executors.newFixedThreadPool(4, runnable -> {
        Thread thread = new Thread(runnable, "xiugou-fongmi-net");
        thread.setDaemon(true);
        return thread;
    });
    private final QuickJS.Reference bridge;
    private final QuickJS.Reference wasm;
    private volatile QuickJS.Reference spider;
    private volatile QuickJS.Reference dialogActions;
    private volatile boolean closed;

    FongMiHost(QuickJS ctx, String siteKey, String proxyBase) {
        this.ctx = ctx;
        this.siteKey = siteKey == null ? "" : siteKey;
        this.proxyBase = proxyBase == null ? "" : proxyBase;
        bridge = (QuickJS.Reference) ctx.reference("newObject").join();
        wasm = (QuickJS.Reference) ctx.reference("newObject").join();
        ctx.reference("set", bridge, "siteKey", siteKey == null ? "" : siteKey).join();
        ctx.reference("set", bridge, "wasm", wasm).join();
        ctx.registerModule("catvod:host", bridge).join();
        bind();
    }

    QuickJS.Reference spider() { return spider; }

    private static String str(Object[] args, int index) {
        if (index >= args.length || args[index] == null) return null;
        return String.valueOf(args[index]);
    }

    private static String jsonText(Object value) {
        if (value == null) return "{}";
        if (value instanceof QuickJS.Json json) return json.text();
        return String.valueOf(value);
    }

    private static int integer(Object[] args, int index, int fallback) {
        if (index >= args.length || args[index] == null) return fallback;
        Object value = args[index];
        return value instanceof Number n ? n.intValue() : Integer.parseInt(String.valueOf(value));
    }

    private static boolean bool(Object[] args, int index, boolean fallback) {
        if (index >= args.length || args[index] == null) return fallback;
        Object value = args[index];
        return value instanceof Boolean b ? b : Boolean.parseBoolean(String.valueOf(value));
    }

    private static CompletableFuture<Object> failed(Throwable error) {
        return CompletableFuture.failedFuture(error);
    }

    private void bind() {
        ctx.bindReference(bridge, "attach", args -> {
            if (args.length < 2) throw new IllegalArgumentException("attach requires spider and dialog actions");
            spider = (QuickJS.Reference) args[0];
            dialogActions = (QuickJS.Reference) args[1];
            return null;
        }).join();
        ctx.bind(bridge, "getUserAgent", args -> FongMiQuickJsSpider.USER_AGENT).join();
        ctx.bind(bridge, "session", args -> {
            ensureOpen();
            int id = nextSession.incrementAndGet();
            sessions.put(id, root.session());
            return id;
        }).join();
        ctx.bind(bridge, "closeSession", args -> {
            int id = integer(args, 0, -1);
            Net net = sessions.remove(id);
            if (net != null) net.close();
            cache.keySet().removeIf(key -> key.startsWith(id + ":"));
            return null;
        }).join();
        ctx.bindAsync(bridge, "req", args -> {
            String url = str(args, 0);
            String options = args.length > 1 ? jsonText(args[1]) : "{}";
            return CompletableFuture.supplyAsync(() -> {
                ensureOpen();
                try {
                    JSONObject object = new JSONObject(options);
                    int id = object.optInt("netId", -1);
                    object.remove("netId");
                    object.remove("toJSON");
                    int buffer = object.optInt("buffer", 0);
                    if (buffer == 3) object.put("buffer", 1);
                    Net net = id < 0 ? root : sessions.get(id);
                    if (net == null) throw new IllegalStateException("Network session is closed");
                    JSONObject response = new JSONObject(net.req(url, object.toString()));
                    if (buffer == 0 || buffer == 2) {
                        return new QuickJS.Text(response.toString(), "content", response.optString("content", ""));
                    }
                    org.json.JSONArray raw = response.optJSONArray("content");
                    byte[] bytes = new byte[raw == null ? 0 : raw.length()];
                    for (int i = 0; i < bytes.length; i++) bytes[i] = (byte) raw.optInt(i);
                    return buffer == 1 ? new QuickJS.ByteArray(response.toString(), "content", bytes)
                            : new QuickJS.Binary(response.toString(), "content", bytes);
                } catch (Exception error) {
                    throw new java.util.concurrent.CompletionException(error);
                }
            }, io);
        }).join();
        ctx.bindAsync(bridge, "sleep", args -> {
            long millis = ((Number) args[0]).longValue();
            if (millis < 0 || millis > 120_000) return failed(new IllegalArgumentException("Invalid sleep duration"));
            return CompletableFuture.runAsync(() -> {
                try { Thread.sleep(millis); }
                catch (InterruptedException error) { Thread.currentThread().interrupt(); throw new java.util.concurrent.CompletionException(error); }
            }, io).thenApply(ignored -> null);
        }).join();
        ctx.bind(bridge, "local", args -> local(str(args, 0), str(args, 1), str(args, 2))).join();
        ctx.bindReference(bridge, "cached", args -> {
            if (args.length < 5 || !(args[3] instanceof QuickJS.Reference loader) || !(args[4] instanceof QuickJS.Reference callback))
                throw new IllegalArgumentException("cached requires loader and callback functions");
            String key = str(args, 0);
            String options = jsonText(args[1]);
            int id = integer(args, 2, -1);
            boolean background = bool(args, 5, false);
            if (key == null || key.isEmpty()) throw new IllegalArgumentException("Invalid cache key");
            long ttl;
            try { ttl = new JSONObject(options).getLong("ttl"); }
            catch (Exception error) { throw new IllegalArgumentException("Invalid cache options", error); }
            if (ttl < 0) throw new IllegalArgumentException("Invalid cache TTL");
            ensureOpen();
            io.execute(() -> loadCache(id, key, ttl, loader, callback, background));
            return Boolean.TRUE;
        }).join();
        ctx.bind(bridge, "peek", args -> peekCache(integer(args, 1, -1), str(args, 0))).join();
        ctx.bind(bridge, "cacheResolve", args -> {
            int ticket = integer(args, 0, -1);
            CompletableFuture<String> pending = pendingCache.remove(ticket);
            if (pending != null) {
                if (args.length > 2 && args[2] != null) pending.completeExceptionally(new IllegalStateException("Cache loader failed: " + jsonText(args[2])));
                else pending.complete(str(args, 1));
            }
            return null;
        }).join();
        ctx.bind(bridge, "clearCache", args -> {
            int id = integer(args, 1, -1);
            String key = str(args, 0);
            if (key == null) cache.keySet().removeIf(candidate -> candidate.startsWith(id + ":"));
            else cache.remove(id + ":" + key);
            return "";
        }).join();
        ctx.bind(bridge, "htmlQuery", args -> {
            if (closed) throw new IllegalStateException("FongMi runtime is closed");
            QuickJS.Json plan = (QuickJS.Json) args[1];
            return new QuickJS.Json(HtmlQuery.query(str(args, 0), plan == null ? null : plan.text()));
        }).join();
        ctx.bind(bridge, "md5X", args -> digest("MD5", str(args, 0))).join();
        ctx.bind(bridge, "sha256X", args -> digest("SHA-256", str(args, 0))).join();
        ctx.bind(bridge, "randomX", args -> {
            int length = integer(args, 0, 16);
            if (length < 0 || length > 4096) throw new IllegalArgumentException("Invalid random length");
            byte[] bytes = new byte[(length * 3 + 3) / 4];
            RANDOM.nextBytes(bytes);
            return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes).substring(0, length);
        }).join();
        ctx.bind(bridge, "joinUrl", args -> joinUrl(str(args, 0), str(args, 1))).join();
        ctx.bind(bridge, "getCookie", args -> "").join();
        ctx.bind(bridge, "setCookie", args -> Boolean.TRUE).join();
        ctx.bind(bridge, "s2t", args -> str(args, 0)).join();
        ctx.bind(bridge, "t2s", args -> str(args, 0)).join();
        ctx.bind(bridge, "openWeb", args -> null).join();
        ctx.bind(bridge, "danmakuUrl", args -> "").join();
        ctx.bind(bridge, "emitDanmaku", args -> null).join();
        ctx.bind(bridge, "proxyUrl", args -> {
            if (proxyBase.isEmpty()) throw new UnsupportedOperationException("FongMi proxy endpoint is not available");
            if (!(args[0] instanceof QuickJS.Json json)) throw new IllegalArgumentException("proxyUrl requires an object");
            try {
                JSONObject values = new JSONObject(json.text());
                StringBuilder url = new StringBuilder(proxyBase).append("?do=js&siteKey=")
                        .append(java.net.URLEncoder.encode(this.siteKey, StandardCharsets.UTF_8));
                for (java.util.Iterator<String> keys = values.keys(); keys.hasNext(); ) {
                    String key = keys.next();
                    if (key.equals("do") || key.equals("siteKey")) throw new IllegalArgumentException("proxyUrl cannot override routing");
                    url.append('&').append(java.net.URLEncoder.encode(key, StandardCharsets.UTF_8)).append('=')
                            .append(java.net.URLEncoder.encode(values.getString(key), StandardCharsets.UTF_8));
                }
                return url.toString();
            } catch (org.json.JSONException error) {
                throw new IllegalArgumentException("proxyUrl requires string keys and values", error);
            }
        }).join();
        ctx.bindAsync(bridge, "eval", args -> failed(new UnsupportedOperationException("host.eval is not enabled in this desktop build"))).join();
        ctx.bindAsync(bridge, "stream", args -> failed(new UnsupportedOperationException("Streaming responses are not enabled in this desktop build"))).join();
        ctx.bindAsync(bridge, "openStream", args -> failed(new UnsupportedOperationException("Streaming responses are not enabled in this desktop build"))).join();
    }

    private String local(String operation, String key, String value) {
        try {
            if (key == null || key.isEmpty()) throw new IllegalArgumentException("Invalid Local key");
            switch (operation == null ? "" : operation) {
                case "get" -> {
                    String stored = local.get(key);
                    JSONObject result = new JSONObject().put("found", stored != null);
                    if (stored != null) result.put("value", new org.json.JSONTokener(stored).nextValue());
                    return result.toString();
                }
                case "set" -> { if (value == null) throw new IllegalArgumentException("Local value is required"); local.put(key, value); }
                case "delete" -> local.remove(key);
                default -> throw new IllegalArgumentException("Unknown Local operation");
            }
            return new JSONObject().put("ok", true).toString();
        } catch (Exception error) {
            return GSON.toJson(Map.of("error", error.getMessage() == null ? error.toString() : error.getMessage()));
        }
    }

    private void loadCache(int id, String key, long ttl, QuickJS.Reference loader, QuickJS.Reference callback, boolean background) {
        String value = null;
        String error = null;
        try {
            ensureOpen();
            String storageKey = id + ":" + key;
            CacheEntry existing = cache.get(storageKey);
            if (!background && existing != null && existing.expires() > System.nanoTime()) {
                value = existing.value();
            } else {
                int ticket = nextCacheTicket.incrementAndGet();
                CompletableFuture<String> pending = new CompletableFuture<>();
                pendingCache.put(ticket, pending);
                try {
                    ctx.callFunction(loader, null, ticket).whenComplete((ignored, failure) -> {
                        if (failure != null) {
                            CompletableFuture<String> waiting = pendingCache.remove(ticket);
                            if (waiting != null) waiting.completeExceptionally(failure);
                        }
                    });
                    value = pending.get(60, java.util.concurrent.TimeUnit.SECONDS);
                } finally {
                    pendingCache.remove(ticket);
                }
                if (value == null) throw new IllegalStateException("Cache loader returned no JSON");
                long lifetime = Math.min(ttl, 86_400_000L);
                if (lifetime > 0 && value.length() <= 8 * 1024 * 1024) {
                    cache.put(storageKey, new CacheEntry(value, System.nanoTime() + lifetime * 1_000_000L));
                }
            }
        } catch (Throwable failure) {
            error = failure.getMessage() == null ? failure.toString() : failure.getMessage();
        }
        try {
            Object[] arguments = error == null ? new Object[]{value, null, null} : new Object[]{null, error, null};
            ctx.callFunction(callback, null, arguments).join();
        } catch (Throwable failure) {
            if (!closed) System.err.println("[FongMiHost] cache callback failed: " + failure.getMessage());
        }
    }

    private String peekCache(int id, String key) {
        if (key == null || key.isEmpty()) return GSON.toJson(Map.of("error", "Invalid cache key"));
        CacheEntry entry = cache.get(id + ":" + key);
        if (entry != null && entry.expires() <= System.nanoTime()) {
            cache.remove(id + ":" + key, entry);
            entry = null;
        }
        try {
            JSONObject result = new JSONObject().put("found", entry != null);
            if (entry != null) result.put("value", new org.json.JSONTokener(entry.value()).nextValue());
            return result.toString();
        } catch (Exception error) {
            return GSON.toJson(Map.of("error", error.getMessage() == null ? error.toString() : error.getMessage()));
        }
    }

    private static String digest(String algorithm, String value) {
        try {
            byte[] hash = MessageDigest.getInstance(algorithm).digest((value == null ? "" : value).getBytes(StandardCharsets.UTF_8));
            StringBuilder hex = new StringBuilder(hash.length * 2);
            for (byte b : hash) hex.append(String.format("%02x", b & 0xff));
            return hex.toString();
        } catch (Exception error) { throw new IllegalStateException(error); }
    }

    private static String joinUrl(String base, String relative) {
        if (base == null) return relative;
        if (relative == null) return base;
        try { return URI.create(base).resolve(relative).toString(); }
        catch (IllegalArgumentException ignored) {
            if (base.endsWith("/") && relative.startsWith("/")) return base + relative.substring(1);
            if (!base.endsWith("/") && !relative.startsWith("/")) return base + "/" + relative;
            return base + relative;
        }
    }

    private void ensureOpen() {
        if (closed) throw new IllegalStateException("FongMi runtime is closed");
    }

    @Override
    public void close() {
        if (closed) return;
        closed = true;
        for (Net net : sessions.values()) {
            try { net.close(); } catch (RuntimeException ignored) {}
        }
        sessions.clear();
        cache.clear();
        pendingCache.values().forEach(pending -> pending.completeExceptionally(new IllegalStateException("FongMi runtime is closed")));
        pendingCache.clear();
        try { root.close(); } catch (RuntimeException ignored) {}
        io.shutdownNow();
    }
}
