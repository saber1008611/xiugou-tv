package com.xiugou.tv.fongmi

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import com.github.catvod.crawler.Spider
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import java.util.regex.Pattern

/**
 * Offscreen Android WebView sniffer aligned with FongMi's Sniffer regex rules.
 * Used when playerContent returns `parse=1` / `jx=1` or `video://`.
 */
object FongMiWebSniffer {
    private val MEDIA_PATTERN = Pattern.compile(
        "https?://[^\\s]{12,}\\.(?:m3u8|mp4|mkv|flv|mp3|m4a|aac|mpd)(?:\\?.*)?|https?://.*?video/tos[^\\s]*|rtmp:[^\\s]+",
        Pattern.CASE_INSENSITIVE,
    )
    private val mainHandler = Handler(Looper.getMainLooper())

    data class SniffResult(val url: String, val headers: Map<String, String>)

    fun isVideoFormat(url: String, spider: Spider? = null): Boolean {
        if (url.contains("url=http") || url.contains("v=http") || url.contains(".html")) return false
        if (spider != null) {
            try {
                if (spider.isVideoFormat(url)) return true
            } catch (_: Throwable) {
            }
        }
        return MEDIA_PATTERN.matcher(url).find()
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun sniff(
        context: Context,
        targetUrl: String,
        initialHeaders: Map<String, String> = emptyMap(),
        spider: Spider? = null,
        timeoutMs: Long = 15_000L,
    ): SniffResult? {
        val resultRef = AtomicReference<SniffResult?>(null)
        val latch = CountDownLatch(1)
        val webViewRef = AtomicReference<WebView?>(null)

        mainHandler.post {
            try {
                val webView = WebView(context.applicationContext)
                webViewRef.set(webView)
                webView.settings.apply {
                    javaScriptEnabled = true
                    domStorageEnabled = true
                    mediaPlaybackRequiresUserGesture = false
                    mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
                    useWideViewPort = true
                    loadWithOverviewMode = true
                    initialHeaders["User-Agent"]?.takeIf { it.isNotBlank() }?.let { userAgentString = it }
                }
                val defaultUa = webView.settings.userAgentString
                webView.webViewClient = object : WebViewClient() {
                    override fun shouldInterceptRequest(
                        view: WebView?,
                        request: WebResourceRequest?,
                    ): WebResourceResponse? {
                        val reqUrl = request?.url?.toString() ?: return null
                        if (resultRef.get() == null && isVideoFormat(reqUrl, spider)) {
                            val headers = LinkedHashMap<String, String>()
                            request.requestHeaders?.forEach { (k, v) ->
                                if (k.isNotBlank() && v.isNotBlank()) headers[k] = v
                            }
                            if (!headers.containsKey("User-Agent") && !defaultUa.isNullOrBlank()) {
                                headers["User-Agent"] = defaultUa
                            }
                            runCatching { CookieManager.getInstance().getCookie(reqUrl) }
                                .getOrNull()?.takeIf { it.isNotBlank() }?.let {
                                    headers.putIfAbsent("Cookie", it)
                                }
                            if (resultRef.compareAndSet(null, SniffResult(reqUrl, headers))) {
                                latch.countDown()
                            }
                        }
                        return super.shouldInterceptRequest(view, request)
                    }
                }
                webView.loadUrl(targetUrl, initialHeaders)
            } catch (_: Throwable) {
                latch.countDown()
            }
        }

        try {
            latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        } finally {
            mainHandler.post {
                val wv = webViewRef.getAndSet(null)
                if (wv != null) {
                    runCatching {
                        wv.stopLoading()
                        wv.loadUrl("about:blank")
                        wv.destroy()
                    }
                }
            }
        }
        return resultRef.get()
    }
}
