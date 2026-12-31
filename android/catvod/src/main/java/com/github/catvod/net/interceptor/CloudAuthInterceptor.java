package com.github.catvod.net.interceptor;

import androidx.annotation.NonNull;

import com.google.common.net.HttpHeaders;

import java.io.IOException;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import okhttp3.Interceptor;
import okhttp3.Request;
import okhttp3.Response;

/**
 * Injects unified netdisk Cookie / Authorization headers and per-site
 * verification cookies into CatVod / FongMi OkHttp requests and ExoPlayer's
 * OkHttpDataSource. Site verification cookies take precedence over cloud
 * account entries and are tracked separately so refreshing either never wipes
 * the other.
 */
public class CloudAuthInterceptor implements Interceptor {

    private static final class CloudDomainAuth {
        final String cookie;
        final String authHeader;

        CloudDomainAuth(String cookie, String authHeader) {
            this.cookie = cookie == null ? "" : cookie.trim();
            this.authHeader = authHeader == null ? "" : authHeader.trim();
        }
    }

    private final ConcurrentHashMap<String, CloudDomainAuth> cloudAuths = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<String, String> siteCookies = new ConcurrentHashMap<>();

    public void setDomainAuth(String domain, String cookie, String authHeader) {
        String key = normalizeDomain(domain);
        if (key.isEmpty()) return;
        String cleanCookie = cookie == null ? "" : cookie.trim();
        String cleanAuth = authHeader == null ? "" : authHeader.trim();
        if (cleanCookie.isEmpty() && cleanAuth.isEmpty()) {
            cloudAuths.remove(key);
        } else {
            cloudAuths.put(key, new CloudDomainAuth(cleanCookie, cleanAuth));
        }
    }

    public void setSiteCookie(String host, String cookie) {
        String key = normalizeDomain(host);
        if (key.isEmpty()) return;
        String cleanCookie = cookie == null ? "" : cookie.trim();
        if (cleanCookie.isEmpty()) {
            siteCookies.remove(key);
        } else {
            siteCookies.put(key, cleanCookie);
        }
    }

    public void clearCloudAccounts() {
        cloudAuths.clear();
    }

    public void clear() {
        cloudAuths.clear();
        siteCookies.clear();
    }

    @NonNull
    @Override
    public Response intercept(@NonNull Chain chain) throws IOException {
        Request request = chain.request();
        String host = request.url().host().toLowerCase(Locale.ROOT);
        if (host.isEmpty()) return chain.proceed(request);

        String cookie = matchString(siteCookies, host);
        CloudDomainAuth cloud = matchCloud(host);
        if ((cookie == null || cookie.isEmpty()) && cloud != null) {
            cookie = cloud.cookie;
        }
        String authHeader = cloud != null ? cloud.authHeader : null;

        boolean addCookie = cookie != null && !cookie.isEmpty()
                && request.header(HttpHeaders.COOKIE) == null;
        boolean addAuth = authHeader != null && !authHeader.isEmpty()
                && request.header(HttpHeaders.AUTHORIZATION) == null;

        if (!addCookie && !addAuth) {
            return chain.proceed(request);
        }
        Request.Builder builder = request.newBuilder();
        if (addCookie) builder.header(HttpHeaders.COOKIE, cookie);
        if (addAuth) builder.header(HttpHeaders.AUTHORIZATION, authHeader);
        return chain.proceed(builder.build());
    }

    private String matchString(Map<String, String> map, String host) {
        if (map.isEmpty()) return null;
        String exact = map.get(host);
        if (exact != null) return exact;
        String bestDomain = "";
        String bestValue = null;
        for (Map.Entry<String, String> entry : map.entrySet()) {
            String domain = entry.getKey();
            if (host.endsWith("." + domain) && domain.length() > bestDomain.length()) {
                bestDomain = domain;
                bestValue = entry.getValue();
            }
        }
        return bestValue;
    }

    private CloudDomainAuth matchCloud(String host) {
        if (cloudAuths.isEmpty()) return null;
        CloudDomainAuth exact = cloudAuths.get(host);
        if (exact != null) return exact;
        String bestDomain = "";
        CloudDomainAuth bestValue = null;
        for (Map.Entry<String, CloudDomainAuth> entry : cloudAuths.entrySet()) {
            String domain = entry.getKey();
            if (host.endsWith("." + domain) && domain.length() > bestDomain.length()) {
                bestDomain = domain;
                bestValue = entry.getValue();
            }
        }
        return bestValue;
    }

    private static String normalizeDomain(String raw) {
        if (raw == null) return "";
        String s = raw.trim().toLowerCase(Locale.ROOT);
        while (s.startsWith(".")) s = s.substring(1);
        return s;
    }
}
