package com.xiugou.tv.fongmi

import android.net.Uri
import android.util.Log
import com.github.catvod.net.OkHttp
import com.github.catvod.utils.Path
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.tvbus.engine.Listener
import com.tvbus.engine.TVCore
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * TVBus live stream extractor backed by the bundled `tvbus-release.aar`
 * (`com.tvbus.engine.TVCore`). Aligned with FongMi/TV's `TVBus.java`.
 */
object FongMiTVBusExtractor {
    private const val TAG = "FongMiTVBus"
    private const val PREPARE_TIMEOUT_SECONDS = 15L
    private val gson = Gson()

    data class TvBusCoreConfig(
        val auth: String = "",
        val name: String = "",
        val pass: String = "",
        val domain: String = "",
        val broker: String = "",
        val so: String = "",
        val options: Map<String, List<String>> = emptyMap(),
    )

    @Volatile
    private var config: TvBusCoreConfig? = null

    @Volatile
    private var session: Session? = null

    fun configure(map: Map<String, Any?>?) {
        if (map == null) {
            config = null
            return
        }
        val opts = LinkedHashMap<String, List<String>>()
        val rawOptions = map["option"]
        if (rawOptions is List<*>) {
            for (item in rawOptions) {
                if (item is Map<*, *>) {
                    val key = item["key"]?.toString()?.trim().orEmpty()
                    val values = (item["values"] as? List<*>)
                        ?.mapNotNull { it?.toString() }
                        .orEmpty()
                    if (key.isNotEmpty()) opts[key] = values
                }
            }
        } else if (rawOptions is Map<*, *>) {
            for ((k, v) in rawOptions) {
                val key = k?.toString()?.trim().orEmpty()
                val values = when (v) {
                    is List<*> -> v.mapNotNull { it?.toString() }
                    is String -> listOf(v)
                    else -> emptyList()
                }
                if (key.isNotEmpty()) opts[key] = values
            }
        }
        config = TvBusCoreConfig(
            auth = map["auth"]?.toString().orEmpty(),
            name = map["name"]?.toString().orEmpty(),
            pass = map["pass"]?.toString().orEmpty(),
            domain = map["domain"]?.toString().orEmpty(),
            broker = map["broker"]?.toString().orEmpty(),
            so = map["so"]?.toString().orEmpty(),
            options = opts,
        )
    }

    @Synchronized
    fun fetch(url: String): String {
        val cfg = config ?: TvBusCoreConfig()
        stop()
        val soPath = resolveLibraryPath(cfg.so)
        val current = Session(cfg, soPath)
        session = current
        return try {
            current.start(url)
            current.awaitUrl()
        } catch (t: Throwable) {
            closeSession(current)
            throw if (t is IllegalStateException) t else IllegalStateException("TVBus 播放失败: ${t.message ?: t.javaClass.simpleName}", t)
        }
    }

    private fun resolveLibraryPath(rawSo: String): String {
        val soUrl = rawSo.trim()
        if (soUrl.isEmpty()) return ""
        if (!soUrl.startsWith("http://") && !soUrl.startsWith("https://")) {
            return soUrl
        }
        val fileName = Uri.parse(soUrl).lastPathSegment?.takeIf { it.isNotBlank() } ?: "libtvcore.so"
        val dir = Path.so()
        dir.mkdirs()
        val target = File(dir, fileName)
        if (!Path.exists(target)) {
            OkHttp.newCall(soUrl).execute().use { res ->
                if (!res.isSuccessful) error("下载 TVBus 核心失败: HTTP ${res.code}")
                val body = res.body ?: error("TVBus 核心响应为空")
                val tmp = File(dir, "$fileName.tmp")
                FileOutputStream(tmp).use { out -> body.byteStream().copyTo(out) }
                if (!tmp.renameTo(target)) {
                    tmp.copyTo(target, overwrite = true)
                    tmp.delete()
                }
            }
        }
        return target.absolutePath
    }

    @Synchronized
    fun stop() {
        session?.stop()
    }

    @Synchronized
    fun exit() {
        session?.let { closeSession(it) }
    }

    private fun closeSession(target: Session) {
        if (session === target) {
            session = null
        }
        target.close()
    }

    private class Session(cfg: TvBusCoreConfig, libraryPath: String) : Listener {
        private val tvcore: TVCore = TVCore(libraryPath)
        private val urlResult = CompletableFuture<String>()

        @Volatile
        private var stopped = false

        init {
            try {
                tvcore
                    .listener(this)
                    .auth(cfg.auth)
                    .name(cfg.name)
                    .pass(cfg.pass)
                    .domain(cfg.domain)
                    .broker(cfg.broker)
                cfg.options.forEach { (k, vals) -> tvcore.option(k, vals) }
                tvcore.serv(0).play(8902).mode(1).init()
            } catch (t: Throwable) {
                runCatching { tvcore.quit() }
                throw t
            }
        }

        fun start(url: String) {
            tvcore.start(url)
        }

        fun awaitUrl(): String {
            val hls = try {
                urlResult.get(PREPARE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            } catch (_: TimeoutException) {
                throw IllegalStateException("TVBus 准备超时")
            }
            if (hls.startsWith("-")) {
                throw IllegalStateException("TVBus 错误码: $hls")
            }
            if (hls.isBlank()) {
                throw IllegalStateException("TVBus 未返回播放地址")
            }
            return hls
        }

        fun stop() {
            if (stopped) return
            stopped = true
            urlResult.cancel(false)
            runCatching { tvcore.stop() }
        }

        fun close() {
            stopped = true
            urlResult.cancel(false)
            runCatching { tvcore.quit() }
        }

        override fun onPrepared(result: String) {
            Log.d(TAG, "onPrepared: $result")
            if (urlResult.isDone) return
            runCatching {
                val json = gson.fromJson(result, JsonObject::class.java)
                val hls = json?.get("hls")?.asString
                if (!hls.isNullOrBlank()) urlResult.complete(hls)
            }
        }

        override fun onStop(result: String) {
            Log.d(TAG, "onStop: $result")
            if (urlResult.isDone) return
            runCatching {
                val json = gson.fromJson(result, JsonObject::class.java)
                val errno = json?.get("errno")?.asString
                if (!errno.isNullOrBlank() && errno.startsWith("-")) {
                    urlResult.complete(errno)
                }
            }
        }

        override fun onInited(result: String) {
            Log.d(TAG, "onInited: $result")
        }

        override fun onStart(result: String) {
            Log.d(TAG, "onStart: $result")
        }

        override fun onInfo(result: String) {
        }

        override fun onQuit(result: String) {
        }
    }
}
