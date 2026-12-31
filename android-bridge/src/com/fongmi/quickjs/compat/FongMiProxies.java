package com.fongmi.quickjs.compat;

import java.util.concurrent.ConcurrentHashMap;

/** Local-only lookup for FongMi {@code proxyUrl()} requests. Callers never supply script URLs. */
public final class FongMiProxies {
    private static final ConcurrentHashMap<String, FongMiQuickJsSpider> ACTIVE = new ConcurrentHashMap<>();

    private FongMiProxies() {}

    static void register(String siteKey, FongMiQuickJsSpider spider) {
        if (siteKey != null && !siteKey.isEmpty()) ACTIVE.put(siteKey, spider);
    }

    static void unregister(String siteKey, FongMiQuickJsSpider spider) {
        if (siteKey != null) ACTIVE.remove(siteKey, spider);
    }

    public static FongMiQuickJsSpider find(String siteKey) {
        return siteKey == null ? null : ACTIVE.get(siteKey);
    }
}
