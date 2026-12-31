package com.fongmi.quickjs.compat;

import android.content.Context;

import com.fongmi.quickjs.Console;
import com.fongmi.quickjs.QuickJS;
import com.github.catvod.crawler.Spider;
import com.google.gson.Gson;

import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Runs FongMi TV type3 JavaScript modules with FongMi's QuickJS engine and official catvod JS facade.
 * This is intentionally separate from the legacy GraalJS extra.js/drpy/XPTV adapters.
 */
public class FongMiQuickJsSpider extends Spider {
    public static final String USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36";
    private static final Gson GSON = new Gson();
    private final String api;
    private final String siteKey;
    private final String proxyBase;
    private QuickJS ctx;
    private FongMiModuleLoader modules;
    private FongMiHost host;
    private volatile boolean closed;

    public FongMiQuickJsSpider(String api, String ext) {
        this(api, ext, "", "");
    }

    public FongMiQuickJsSpider(String api, String ext, String proxyBase) {
        this(api, ext, "", proxyBase);
    }

    public FongMiQuickJsSpider(String api, String ext, String siteKey, String proxyBase) {
        this.api = api == null ? "" : api.trim();
        this.siteKey = siteKey == null ? "" : siteKey;
        this.proxyBase = proxyBase == null ? "" : proxyBase;
    }

    /** Type3 JavaScript entry; legacy drpy/GM/XPTV factories run earlier and retain precedence. */
    public static boolean supports(String api) {
        if (api == null) return false;
        String value = api.trim().toLowerCase(Locale.ROOT);
        int query = value.indexOf('?');
        if (query >= 0) value = value.substring(0, query);
        return (value.startsWith("http://") || value.startsWith("https://") || value.startsWith("file://"))
                && (value.endsWith(".js") || value.endsWith(".mjs"));
    }

    @Override
    public void init(Context context, String extend) throws Exception {
        if (api.isEmpty()) throw new IllegalArgumentException("FongMi JS entry URL is empty");
        ctx = new QuickJS(FongMiNative::load);
        try {
            ctx.setLimits(128L * 1024 * 1024, 2L * 1024 * 1024).join();
            Console.install(ctx).join();
            modules = new FongMiModuleLoader();
            ctx.setModuleLoader(modules).join();
            host = new FongMiHost(ctx, siteKey, proxyBase);
            String source = modules.load(api);
            ctx.evaluateModule(source, api).join();
            String facade = resource("/fongmi/js/lib/spider.js").replace("%s", GSON.toJson(api));
            ctx.evaluateModule(facade, api + "#spider").join();
            if (host.spider() == null) throw new IllegalStateException("FongMi JS module did not register a Spider");
            ctx.invoke(host.spider(), "init", extend == null ? "" : extend).join();
            FongMiProxies.register(siteKey, this);
        } catch (Exception | Error error) {
            closeRuntime();
            throw error;
        }
    }

    private static String resource(String name) throws Exception {
        try (InputStream in = FongMiQuickJsSpider.class.getResourceAsStream(name)) {
            if (in == null) throw new IllegalStateException("Missing bundled FongMi asset " + name);
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
    }

    private Object invoke(String method, Object... args) throws Exception {
        if (closed || ctx == null || host == null || host.spider() == null) throw new IllegalStateException("FongMi JS spider is not initialized");
        return ctx.invoke(host.spider(), method, args).join();
    }

    private String json(String method, Object... args) throws Exception {
        Object value = invoke(method, args);
        return value instanceof String text ? text : String.valueOf(value);
    }

    @Override
    public String homeContent(boolean filter) throws Exception {
        return json("homeContent", filter);
    }

    @Override
    public String homeVideoContent() throws Exception {
        return json("homeVideoContent");
    }

    @Override
    public String categoryContent(String tid, String pg, boolean filter, HashMap<String, String> extend) throws Exception {
        return json("categoryContent", tid, pg, filter, new QuickJS.Json(new org.json.JSONObject(extend == null ? Map.of() : extend).toString()));
    }

    @Override
    public String detailContent(List<String> ids) throws Exception {
        return json("detailContent", (Object) ids.toArray());
    }

    @Override
    public String searchContent(String key, boolean quick) throws Exception {
        return searchContent(key, quick, "1");
    }

    @Override
    public String searchContent(String key, boolean quick, String pg) throws Exception {
        return json("searchContent", key, quick, pg);
    }

    @Override
    public String playerContent(String flag, String id, List<String> vipFlags) throws Exception {
        return json("playerContent", flag, id, vipFlags == null ? new Object[0] : vipFlags.toArray());
    }

    @Override
    public String liveContent(String url) throws Exception {
        Object value = invoke("liveContent", url);
        return value == null ? "" : String.valueOf(value);
    }

    @Override
    public boolean manualVideoCheck() throws Exception {
        return Boolean.TRUE.equals(invoke("manualVideoCheck"));
    }

    @Override
    public boolean isVideoFormat(String url) throws Exception {
        return Boolean.TRUE.equals(invoke("isVideoFormat", url));
    }

    @Override
    public String action(String action) throws Exception {
        Object value = invoke("action", action);
        return value == null ? "{}" : String.valueOf(value);
    }

    /** Result of a FongMi {@code proxy(params)} invocation, already decoded from its JS tuple. */
    public record ProxyResponse(int status, String mime, byte[] body, Map<String, String> headers) {}

    public ProxyResponse invokeProxy(Map<String, String> params) throws Exception {
        Object value = invoke("proxy", new QuickJS.Json(new org.json.JSONObject(params == null ? Map.of() : params).toString()));
        if (!(value instanceof Object[] array) || array.length < 3)
            throw new IllegalArgumentException("Proxy response requires status, MIME and body");
        if (!(array[0] instanceof Number code) || code.doubleValue() != code.intValue() || code.intValue() < 100 || code.intValue() > 599)
            throw new IllegalArgumentException("Proxy response status requires an integer from 100 to 599");
        if (!(array[1] instanceof String mime)) throw new IllegalArgumentException("Proxy response MIME requires a string");
        byte[] body;
        if (array[2] instanceof byte[] bytes) body = bytes;
        else if (array[2] instanceof String text) body = text.getBytes(StandardCharsets.UTF_8);
        else if (array[2] instanceof Object[] items) {
            body = new byte[items.length];
            for (int i = 0; i < items.length; i++) {
                if (!(items[i] instanceof Number number) || number.doubleValue() != number.intValue() || number.intValue() < 0 || number.intValue() > 255)
                    throw new IllegalArgumentException("Proxy bytes must be integers from 0 to 255");
                body[i] = (byte) number.intValue();
            }
        } else throw new IllegalArgumentException("Proxy response body requires text or bytes");
        Map<String, String> headers = new LinkedHashMap<>();
        if (array.length > 3 && array[3] != null) {
            if (!(array[3] instanceof QuickJS.Json json)) throw new IllegalArgumentException("Proxy response headers require an object");
            org.json.JSONObject values = new org.json.JSONObject(json.text());
            for (java.util.Iterator<String> keys = values.keys(); keys.hasNext(); ) {
                String key = keys.next();
                Object header = values.get(key);
                if (header instanceof String text) headers.put(key, text);
                else if (header instanceof org.json.JSONArray list) headers.put(key, list.join(", "));
                else throw new IllegalArgumentException("Invalid proxy response header");
            }
        }
        return new ProxyResponse(code.intValue(), mime, body, headers);
    }

    @Override
    public void destroy() {
        closeRuntime();
        super.destroy();
    }

    private synchronized void closeRuntime() {
        if (closed) return;
        closed = true;
        FongMiProxies.unregister(siteKey, this);
        QuickJS runtime = ctx;
        if (runtime != null) {
            try { if (host != null && host.spider() != null) runtime.invoke(host.spider(), "destroy").get(); }
            catch (Exception ignored) {}
        }
        if (host != null) host.close();
        if (runtime != null) {
            try { runtime.close(); } catch (RuntimeException ignored) {}
        }
    }
}
