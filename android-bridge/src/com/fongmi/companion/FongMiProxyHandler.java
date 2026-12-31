package com.fongmi.companion;

import com.fongmi.quickjs.compat.FongMiProxies;
import com.fongmi.quickjs.compat.FongMiQuickJsSpider;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;

import java.io.IOException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** Same-port, local-only HTTP bridge for FongMi type3 scripts that return {@code spider.proxy(params)}. */
public final class FongMiProxyHandler implements HttpHandler {
    private static final Set<String> HOP_HEADERS = Set.of("connection", "keep-alive", "proxy-authenticate",
            "proxy-authorization", "te", "trailer", "transfer-encoding", "upgrade", "content-length", "content-type");
    private final ExecutorService workers;

    public FongMiProxyHandler(ExecutorService workers) {
        this.workers = workers;
    }

    @Override
    public void handle(HttpExchange exchange) throws IOException {
        Future<FongMiQuickJsSpider.ProxyResponse> pending = null;
        try {
            String method = exchange.getRequestMethod();
            if (!method.equals("GET") && !method.equals("HEAD")) {
                exchange.getResponseHeaders().set("Allow", "GET, HEAD");
                error(exchange, 405, "method not allowed");
                return;
            }
            Map<String, String> params = query(exchange.getRequestURI().getRawQuery());
            String kind = params.remove("do");
            String siteKey = params.remove("siteKey");
            FongMiQuickJsSpider spider = "js".equals(kind) ? FongMiProxies.find(siteKey) : null;
            if (spider == null) {
                error(exchange, 404, "FongMi proxy not registered");
                return;
            }
            pending = workers.submit(() -> spider.invokeProxy(params));
            FongMiQuickJsSpider.ProxyResponse response = pending.get(30, TimeUnit.SECONDS);
            if (FongMiProxies.find(siteKey) != spider) {
                error(exchange, 404, "FongMi proxy not registered");
                return;
            }
            for (Map.Entry<String, String> header : response.headers().entrySet()) {
                if (!HOP_HEADERS.contains(header.getKey().toLowerCase(Locale.ROOT))) {
                    exchange.getResponseHeaders().set(header.getKey(), header.getValue());
                }
            }
            exchange.getResponseHeaders().set("Content-Type", response.mime());
            byte[] body = response.body();
            boolean noEntity = method.equals("HEAD") || response.status() == 204 || response.status() == 304 || body.length == 0;
            if (noEntity) {
                exchange.sendResponseHeaders(response.status(), -1);
            } else {
                exchange.sendResponseHeaders(response.status(), body.length);
                exchange.getResponseBody().write(body);
            }
        } catch (TimeoutException error) {
            if (pending != null) pending.cancel(true);
            error(exchange, 502, "FongMi proxy timed out");
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            if (pending != null) pending.cancel(true);
            error(exchange, 502, "FongMi proxy interrupted");
        } catch (ExecutionException | IOException error) {
            if (exchange.getResponseCode() == -1) error(exchange, 502, "FongMi proxy failed");
        } catch (RuntimeException error) {
            if (exchange.getResponseCode() == -1) error(exchange, 400, "invalid FongMi proxy request");
        } finally {
            exchange.close();
        }
    }

    private static Map<String, String> query(String raw) {
        Map<String, String> params = new HashMap<>();
        if (raw == null || raw.isEmpty()) return params;
        for (String part : raw.split("&")) {
            String[] pair = part.split("=", 2);
            String key = URLDecoder.decode(pair[0], StandardCharsets.UTF_8);
            String value = pair.length == 1 ? "" : URLDecoder.decode(pair[1], StandardCharsets.UTF_8);
            if (params.putIfAbsent(key, value) != null) throw new IllegalArgumentException("duplicate parameter");
        }
        return params;
    }

    private static void error(HttpExchange exchange, int status, String message) throws IOException {
        byte[] bytes = message.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "text/plain; charset=utf-8");
        if (exchange.getRequestMethod().equals("HEAD")) {
            exchange.sendResponseHeaders(status, -1);
        } else {
            exchange.sendResponseHeaders(status, bytes.length);
            exchange.getResponseBody().write(bytes);
        }
    }
}
