package com.xiugou.tv.fongmi

import android.content.Context
import android.net.Uri
import android.util.Base64
import android.util.Log
import android.webkit.CookieManager
import com.github.catvod.Proxy as CatVodProxy
import com.github.catvod.bean.Doh
import java.net.Proxy
import java.net.InetSocketAddress
import com.github.catvod.crawler.SpiderNull
import com.github.catvod.net.OkHttp
import com.github.catvod.utils.Path
import fi.iki.elonen.NanoHTTPD
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.File
import java.io.InputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicInteger

/**
 * In-process NanoHTTPD server implementing xiugou-tv's SpiderServer protocol
 * directly on top of FongMi's native :catvod, :quickjs, :chaquo, WebView sniffer,
 * and /proxy handler.
 */
class AndroidSpiderServer(
    private val context: Context,
    private val engine: FongMiEngine,
) : NanoHTTPD("127.0.0.1", 0) {
    private val callPool = Executors.newFixedThreadPool(MAX_CALLS)
    private val activeCalls = AtomicInteger(0)
    private val proxyGeneration = AtomicInteger(0)
    private val inflight = ConcurrentHashMap<String, Future<*>>()

    @Volatile
    private var cloudAccounts: JSONObject = JSONObject()

    fun startAndGetPort(): Int {
        start(SOCKET_READ_TIMEOUT, false)
        val port = listeningPort
        CatVodProxy.set(port)
        Log.i(TAG, "AndroidSpiderServer listening on http://127.0.0.1:$port")
        return port
    }

    fun shutdownServer() {
        inflight.values.forEach { it.cancel(true) }
        inflight.clear()
        engine.clear()
        stop()
        callPool.shutdownNow()
    }

    override fun serve(session: IHTTPSession): Response {
        val path = session.uri.orEmpty().trim()
        val files = HashMap<String, String>()
        if (session.method == Method.POST || session.method == Method.PUT) {
            runCatching { session.parseBody(files) }
        }
        return try {
            when {
                path == "/health" -> jsonResponse(
                    Response.Status.OK,
                    JSONObject()
                        .put("status", "ok")
                        .put("version", "2.0.0-android")
                        .put("port", listeningPort)
                        .put("activeCalls", activeCalls.get())
                        .put("maxCalls", MAX_CALLS)
                )
                path == "/config/proxy" -> handleConfigProxy(files)
                path == "/config/cloud-accounts" -> handleConfigCloudAccounts(files)
                path == "/config/site-cookie" -> handleConfigSiteCookie(files)
                path == "/spider/load" -> {
                    val (code, body) = spiderLoadInternal(readJsonBody(files))
                    newFixedLengthResponse(Response.Status.lookup(code) ?: Response.Status.OK, "application/json; charset=utf-8", body)
                }
                path == "/spider/call" -> {
                    val (code, body) = spiderCallInternal(readJsonBody(files))
                    newFixedLengthResponse(Response.Status.lookup(code) ?: Response.Status.OK, "application/json; charset=utf-8", body)
                }
                path == "/spider/cancel" -> {
                    val (code, body) = spiderCancelInternal(readJsonBody(files))
                    newFixedLengthResponse(Response.Status.lookup(code) ?: Response.Status.OK, "application/json; charset=utf-8", body)
                }
                path == "/spider/reset" -> {
                    engine.clear()
                    jsonResponse(Response.Status.OK, JSONObject().put("code", 0))
                }
                path.startsWith("/proxy") -> handleProxy(session, files)
                else -> jsonResponse(
                    Response.Status.NOT_FOUND,
                    JSONObject().put("code", -1).put("error", "Not Found: $path")
                )
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Request error path=$path", t)
            jsonResponse(
                Response.Status.INTERNAL_ERROR,
                JSONObject().put("code", -1).put("stage", "service").put("detail", t.message ?: t.javaClass.simpleName)
            )
        }
    }

    private fun readJsonBody(files: Map<String, String>): JSONObject {
        val raw = files["postData"]?.trim().orEmpty()
        if (raw.isEmpty()) return JSONObject()
        return try {
            JSONObject(raw)
        } catch (_: Throwable) {
            JSONObject()
        }
    }

    private fun handleConfigProxy(files: Map<String, String>): Response {
        val payload = readJsonBody(files)
        val gen = proxyGeneration.incrementAndGet()
        val resp = JSONObject()
        val keys = payload.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            resp.put(k, payload.opt(k))
        }
        resp.put("generation", gen)
        if (!resp.has("revision")) resp.put("revision", 0)

        try {
            val route = when (payload.optString("mode", "legacy")) {
                "direct" -> Proxy.NO_PROXY
                "manual" -> {
                    val endpoint = Uri.parse("http://" + payload.getString("http"))
                    val host = requireNotNull(endpoint.host)
                    require(host.isNotBlank() && endpoint.port in 1..65535)
                    Proxy(Proxy.Type.HTTP, InetSocketAddress.createUnresolved(host, endpoint.port))
                }
                "legacy", "system" -> null
                else -> error("Unknown proxy mode")
            }
            OkHttp.selector().setAppProxy(route)
            val dohUrl = payload.optString("doh").trim()
            if (dohUrl.isNotEmpty()) {
                OkHttp.dns().setDoh(Doh().name("custom").url(dohUrl))
            }
        } catch (e: Exception) {
            return jsonResponse(Response.Status.BAD_REQUEST, JSONObject().put("error", "invalid proxy policy"))
        }
        return jsonResponse(Response.Status.OK, resp)
    }

    @Synchronized
    private fun handleConfigCloudAccounts(files: Map<String, String>): Response {
        val payload = readJsonBody(files)
        val accounts = payload.optJSONObject("accounts") ?: payload
        val previous = cloudAccounts
        runCatching {
            val interceptor = OkHttp.cloudAuthInterceptor()
            interceptor.clearCloudAccounts()
            val tvDir = Path.tv()
            tvDir.mkdirs()
            // Clear only credentials that this service actually wrote. A
            // plugin may have independently installed a different account.
            for ((id, spec) in CLOUD_COOKIE_FILES) {
                val old = previous.optJSONObject(id) ?: continue
                val key = if (spec.useToken) "token" else "cookie"
                if (!accounts.optJSONObject(id)?.optString(key).isNullOrBlank()) continue
                val value = old.optString(key).trim()
                val file = File(tvDir, spec.fileName)
                if (value.isNotEmpty() && file.isFile &&
                    file.length() == value.toByteArray(Charsets.UTF_8).size.toLong() &&
                    file.readText(Charsets.UTF_8) == value) {
                    check(file.delete()) { "Cloud credential cleanup failed" }
                }
            }

            val keys = accounts.keys()
            while (keys.hasNext()) {
                val id = keys.next()
                val entry = accounts.optJSONObject(id) ?: continue
                val cookie = entry.optString("cookie").trim()
                val token = entry.optString("token").trim()
                val mountUrl = entry.optString("mountUrl").trim()
                val mountProtocol = entry.optString("mountProtocol").trim().lowercase()
                val username = entry.optString("username").trim()
                val password = entry.optString("password")

                val domains = if (id == "mount") {
                    listOfNotNull(Uri.parse(mountUrl).host?.lowercase()?.takeIf { it.isNotBlank() })
                } else {
                    CLOUD_DOMAINS[id].orEmpty()
                }
                val authHeader = when {
                    id == "mount" && mountProtocol == "webdav" && (username.isNotEmpty() || password.isNotEmpty()) -> {
                        val raw = "$username:$password".toByteArray(Charsets.UTF_8)
                        "Basic ${Base64.encodeToString(raw, Base64.NO_WRAP)}"
                    }
                    token.isNotEmpty() && (id == "p123" || id == "guangya") && !token.contains(' ') ->
                        "Bearer $token"
                    token.isNotEmpty() -> token
                    else -> ""
                }
                for (domain in domains) {
                    interceptor.setDomainAuth(domain, cookie, authHeader)
                    if (cookie.isNotEmpty()) {
                        syncCookieToWebView("https://$domain", cookie)
                    }
                }
                writeCloudCredentialFile(tvDir, id, cookie, token)
            }
        }.getOrElse {
            Log.w(TAG, "Failed to synchronize cloud account state")
            return jsonResponse(Response.Status.INTERNAL_ERROR,
                JSONObject().put("code", -1).put("stage", "cloud-accounts"))
        }
        cloudAccounts = accounts
        val gen = proxyGeneration.incrementAndGet()
        return jsonResponse(
            Response.Status.OK,
            JSONObject()
                .put("code", 0)
                .put("generation", gen)
                .put("revision", payload.optInt("revision", 0))
        )
    }

    private fun handleConfigSiteCookie(files: Map<String, String>): Response {
        val payload = readJsonBody(files)
        val url = payload.optString("url").trim()
        val host = payload.optString("host").trim()
            .ifBlank { Uri.parse(url).host.orEmpty() }
            .lowercase()
        val cookie = payload.optString("cookie").trim()
        if (host.isNotEmpty() && cookie.isNotEmpty()) {
            OkHttp.cloudAuthInterceptor().setSiteCookie(host, cookie)
            val targetUrl = url.ifBlank { "https://$host" }
            syncCookieToWebView(targetUrl, cookie)
        }
        return jsonResponse(Response.Status.OK, JSONObject().put("code", 0))
    }

    private fun syncCookieToWebView(url: String, cookie: String) {
        runCatching {
            val cm = CookieManager.getInstance()
            cm.setAcceptCookie(true)
            for (part in cookie.split(';')) {
                val trimmed = part.trim()
                if (trimmed.contains('=')) {
                    cm.setCookie(url, trimmed)
                }
            }
            cm.flush()
        }
    }

    private fun writeCloudCredentialFile(tvDir: File, id: String, cookie: String, token: String) {
        val spec = CLOUD_COOKIE_FILES[id] ?: return
        val value = if (spec.useToken) token else cookie
        if (value.isNotEmpty()) {
            File(tvDir, spec.fileName).writeText(value, Charsets.UTF_8)
        }
    }

    fun dispatchDirect(path: String, rawBody: String): Pair<Int, String> {
        val payload = if (rawBody.isBlank()) JSONObject() else runCatching { JSONObject(rawBody) }.getOrDefault(JSONObject())
        return when (path) {
            "/spider/load" -> spiderLoadInternal(payload)
            "/spider/call" -> spiderCallInternal(payload)
            "/spider/cancel" -> spiderCancelInternal(payload)
            "/spider/reset" -> {
                engine.clear()
                200 to "{\"code\":0}"
            }
            else -> 404 to JSONObject().put("code", -1).put("error", "Not Found: $path").toString()
        }
    }

    private fun spiderLoadInternal(payload: JSONObject): Pair<Int, String> {
        val siteKey = payload.optString("key")
        val api = payload.optString("api")
        val ext = payload.optString("ext")
        val jar = payload.optString("jar")
        val rpcId = payload.optString("rpcId", "load@$siteKey")
        val timeoutMs = payload.optString("timeoutMs").toLongOrNull()?.coerceIn(1000L, 90_000L) ?: 30_000L

        val result = runWithTimeout(rpcId, timeoutMs) {
            val spider = engine.getSpider(siteKey, api, ext, jar)
            if (spider is SpiderNull) {
                throw IllegalStateException("无法加载站源引擎: $api")
            }
            siteKey
        }
        return result.fold(
            onSuccess = {
                200 to JSONObject().put("code", 0).put("msg", "loaded").put("siteKey", it).toString()
            },
            onFailure = { err ->
                val stage = if (err is TimeoutException) "timeout" else "init"
                val status = if (stage == "timeout") 408 else 200
                status to JSONObject().put("code", -1).put("stage", stage).put("detail", err.message ?: stage).toString()
            }
        )
    }

    private fun spiderCallInternal(payload: JSONObject): Pair<Int, String> {
        val siteKey = payload.optString("siteKey")
        val api = payload.optString("api")
        val ext = payload.optString("ext")
        val jar = payload.optString("jar")
        val method = payload.optString("method", "homeContent")
        val rpcId = payload.optString("rpcId", "$method@$siteKey")
        val timeoutMs = payload.optString("timeoutMs").toLongOrNull()?.coerceIn(1000L, 300_000L) ?: 30_000L

        if (method == "setSelfCheck" || method == "selfCheckConfig") {
            return 200 to JSONObject().put("code", 0).put("data", JSONObject().put("enabled", false)).toString()
        }
        if (method == "selfCheck") {
            return 200 to JSONObject().put("code", -1).put("stage", "disabled").put("detail", "self-check disabled").toString()
        }

        val callRes = runWithTimeout(rpcId, timeoutMs) {
            val spider = engine.getSpider(siteKey, api, ext, jar)
            if (spider is SpiderNull) {
                throw IllegalStateException("站源加载失败: $api")
            }
            when (method) {
                "homeContent" -> {
                    val filter = payload.optString("filter", "true").toBooleanStrictOrNull() ?: true
                    val home = spider.homeContent(filter).orEmpty()
                    val merged = mergeHomeVideoIfNeeded(home, spider)
                    merged
                }
                "homeVideoContent" -> spider.homeVideoContent().orEmpty()
                "categoryContent" -> {
                    val tid = payload.optString("tid")
                    val pg = payload.optString("pg", "1")
                    val filter = payload.optString("filter", "true").toBooleanStrictOrNull() ?: true
                    val extend = parseExtendMap(payload.optString("extend"))
                    spider.categoryContent(tid, pg, filter, extend).orEmpty()
                }
                "detailContent" -> {
                    val id = payload.optString("id")
                    spider.detailContent(mutableListOf(id)).orEmpty()
                }
                "searchContent" -> {
                    val wd = payload.optString("wd", payload.optString("key"))
                    val quick = payload.optString("quick", "false").toBooleanStrictOrNull() ?: false
                    val pg = payload.optString("pg", "1")
                    val res = if (pg == "1") {
                        spider.searchContent(wd, quick).takeIf { !it.isNullOrBlank() }
                            ?: spider.searchContent(wd, quick, pg)
                    } else {
                        spider.searchContent(wd, quick, pg).takeIf { !it.isNullOrBlank() }
                            ?: spider.searchContent(wd, quick)
                    }
                    res.orEmpty()
                }
                "playerContent" -> {
                    val flag = payload.optString("flag")
                    val id = payload.optString("id")
                    val flags = parseStringList(payload.optString("flags", "[]"))
                    val raw = spider.playerContent(flag, id, flags).orEmpty()
                    postProcessPlayerResult(raw, spider)
                }
                "liveContent" -> spider.liveContent(payload.optString("url", payload.optString("id"))).orEmpty()
                "action" -> spider.action(payload.optString("action")).orEmpty()
                else -> "{}"
            }
        }

        return callRes.fold(
            onSuccess = { raw ->
                val trimmed = raw.trim()
                val mustHaveContent = method == "detailContent" || method == "playerContent"
                if (mustHaveContent && (trimmed.isEmpty() || trimmed == "{}" || trimmed == "[]")) {
                    200 to JSONObject().put("code", -1).put("stage", "empty").put("detail", "站点未返回内容").toString()
                } else {
                    val body = StringBuilder("{\"code\":0,\"data\":")
                    if (isJsonLiteral(trimmed)) {
                        body.append(trimmed)
                    } else {
                        body.append(JSONObject.quote(raw))
                    }
                    body.append("}")
                    200 to body.toString()
                }
            },
            onFailure = { err ->
                val stage = if (err is TimeoutException) "timeout" else "call"
                val status = if (stage == "timeout") 408 else 200
                Log.w(TAG, "RPC failed $method@$siteKey: ${err.message}")
                status to JSONObject().put("code", -1).put("stage", stage).put("detail", err.message ?: stage).toString()
            }
        )
    }

    private fun mergeHomeVideoIfNeeded(home: String, spider: com.github.catvod.crawler.Spider): String {
        if (home.isBlank()) return spider.homeVideoContent().orEmpty()
        return try {
            val obj = JSONObject(home)
            val list = obj.optJSONArray("list")
            if (list == null || list.length() == 0) {
                val videoRaw = spider.homeVideoContent().orEmpty()
                if (videoRaw.isNotBlank()) {
                    val videoList = JSONObject(videoRaw).optJSONArray("list")
                    if (videoList != null && videoList.length() > 0) {
                        obj.put("list", videoList)
                        return obj.toString()
                    }
                }
            }
            home
        } catch (_: Throwable) {
            home
        }
    }

    private fun postProcessPlayerResult(raw: String, spider: com.github.catvod.crawler.Spider): String {
        if (raw.isBlank()) return raw
        return try {
            val obj = JSONObject(raw)
            val rawUrl = obj.optString("url")
            val parse = obj.optInt("parse", 0)
            if (rawUrl.isNotBlank()) {
                if (FongMiSourceExtractors.needsExtraction(rawUrl)) {
                    val resolved = FongMiSourceExtractors.fetch(rawUrl)
                    obj.put("url", resolved)
                    obj.put("parse", 0)
                    return obj.toString()
                }
                if (parse == 1 && !FongMiWebSniffer.isVideoFormat(rawUrl, spider)) {
                    val sniffHeaders = LinkedHashMap<String, String>()
                    obj.optJSONObject("header")?.let { h ->
                        val keys = h.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            sniffHeaders[k] = h.optString(k)
                        }
                    }
                    val sniffed = FongMiWebSniffer.sniff(context, rawUrl, sniffHeaders, spider)
                    if (sniffed != null) {
                        obj.put("url", sniffed.url)
                        obj.put("parse", 0)
                        val mergedHeaders = JSONObject()
                        sniffed.headers.forEach { (k, v) -> mergedHeaders.put(k, v) }
                        obj.put("header", mergedHeaders)
                        return obj.toString()
                    }
                }
            }
            raw
        } catch (_: Throwable) {
            raw
        }
    }

    private fun spiderCancelInternal(payload: JSONObject): Pair<Int, String> {
        val rpcId = payload.optString("rpcId").ifBlank { payload.optString("tag") }
        var cancelled = 0
        if (rpcId.isNotBlank()) {
            inflight.remove(rpcId)?.let {
                if (it.cancel(true)) cancelled++
            }
        }
        return 200 to JSONObject().put("code", 0).put("cancelled", cancelled).toString()
    }

    @Suppress("UNCHECKED_CAST")
    private fun handleProxy(session: IHTTPSession, files: Map<String, String>): Response {
        return try {
            val params = LinkedHashMap<String, String>()
            session.parms?.let { params.putAll(it) }
            session.headers?.let { headers ->
                params.putAll(headers)
                val range = headers.entries.firstOrNull { it.key.equals("range", ignoreCase = true) }?.value
                if (!range.isNullOrBlank()) {
                    params["range"] = range
                    params["Range"] = range
                }
            }
            params.putAll(files)
            val rs = engine.proxy(params)
                ?: return newFixedLengthResponse(Response.Status.NOT_FOUND, MIME_PLAINTEXT, "No proxy handler")
            if (rs[0] is Response) return rs[0] as Response
            val statusCode = (rs[0] as? Int) ?: 200
            val mime = (rs.getOrNull(1) as? String) ?: "application/octet-stream"
            val stream = rs.getOrNull(2) as? InputStream
                ?: return newFixedLengthResponse(Response.Status.NO_CONTENT, mime, "")
            val status = Response.Status.lookup(statusCode) ?: Response.Status.OK
            val extraHeaders = rs.getOrNull(3) as? Map<String, String>
            val contentLength = extraHeaders?.entries
                ?.firstOrNull { it.key.equals("Content-Length", ignoreCase = true) }
                ?.value
                ?.trim()
                ?.toLongOrNull()
                ?.takeIf { it >= 0L }
            val response = if (contentLength != null) {
                newFixedLengthResponse(status, mime, stream, contentLength)
            } else {
                newChunkedResponse(status, mime, stream)
            }
            extraHeaders?.forEach { (k, v) -> response.addHeader(k, v) }
            response
        } catch (t: Throwable) {
            Log.e(TAG, "Proxy handler error", t)
            newFixedLengthResponse(Response.Status.INTERNAL_ERROR, MIME_PLAINTEXT, t.message ?: "proxy error")
        }
    }

    private fun <T> runWithTimeout(rpcId: String, timeoutMs: Long, block: () -> T): Result<T> {
        activeCalls.incrementAndGet()
        val future = callPool.submit<T> { block() }
        inflight[rpcId] = future
        return try {
            Result.success(future.get(timeoutMs, TimeUnit.MILLISECONDS))
        } catch (e: TimeoutException) {
            future.cancel(true)
            Result.failure(e)
        } catch (e: Throwable) {
            Result.failure(e.cause ?: e)
        } finally {
            inflight.remove(rpcId, future)
            activeCalls.decrementAndGet()
        }
    }

    private fun parseExtendMap(raw: String): HashMap<String, String> {
        val map = HashMap<String, String>()
        if (raw.isBlank()) return map
        try {
            val obj = JSONObject(raw)
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                map[k] = obj.optString(k)
            }
        } catch (_: Throwable) {
        }
        return map
    }

    private fun parseStringList(raw: String): List<String> {
        if (raw.isBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.optString(it) }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun isJsonLiteral(s: String): Boolean {
        if (s.isEmpty()) return false
        val c = s[0]
        if (c != '{' && c != '[' && c != '"') return false
        return try {
            JSONTokener(s).nextValue()
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun jsonResponse(status: Response.Status, obj: JSONObject): Response {
        val res = newFixedLengthResponse(status, "application/json; charset=utf-8", obj.toString())
        res.addHeader("Access-Control-Allow-Origin", "*")
        return res
    }

    private data class CloudFileSpec(val fileName: String, val useToken: Boolean = false)

    companion object {
        private const val TAG = "AndroidSpiderServer"
        private const val MAX_CALLS = 32

        private val CLOUD_DOMAINS: Map<String, List<String>> = mapOf(
            "quark" to listOf("pan.quark.cn", "drive.quark.cn", "drive-pc.quark.cn", "quark.cn"),
            "uc" to listOf("drive.uc.cn", "fast.uc.cn", "pc-api.uc.cn", "uc.cn"),
            "baidu" to listOf("pan.baidu.com", "pcs.baidu.com", "yun.baidu.com", "baidu.com"),
            "p115" to listOf("115.com", "115cdn.com", "anxia.com"),
            "bilibili" to listOf("bilibili.com", "api.bilibili.com", "www.bilibili.com"),
            "xunlei" to listOf("pan.xunlei.com", "api-pan.xunlei.com", "xunlei.com"),
            "guangya" to listOf("guangya.com", "pan.guangya.com", "guangyapan.com"),
            "tianyi" to listOf("cloud.189.cn", "api.cloud.189.cn", "m.cloud.189.cn", "189.cn"),
            "p123" to listOf("123pan.com", "123pan.cn", "123684.com", "123865.com", "123912.com", "123592.com"),
            "yun139" to listOf("yun.139.com", "caiyun.139.com", "139.com"),
        )

        private val CLOUD_COOKIE_FILES: Map<String, CloudFileSpec> = mapOf(
            "quark" to CloudFileSpec("quark_cookie.txt"),
            "uc" to CloudFileSpec("uc_cookie.txt"),
            "baidu" to CloudFileSpec("baidu_cookie.txt"),
            "p115" to CloudFileSpec("115_cookie.txt"),
            "bilibili" to CloudFileSpec("bili_cookie.txt"),
            "xunlei" to CloudFileSpec("xunlei_cookie.txt"),
            "tianyi" to CloudFileSpec("189_cookie.txt"),
            "p123" to CloudFileSpec("123_cookie.txt"),
            "yun139" to CloudFileSpec("139_cookie.txt"),
            "mount" to CloudFileSpec("alist_token.txt", useToken = true),
        )
    }
}
