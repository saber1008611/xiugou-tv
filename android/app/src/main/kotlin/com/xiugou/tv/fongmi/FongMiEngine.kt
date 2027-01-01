package com.xiugou.tv.fongmi

import android.content.Context
import android.util.Log
import com.fongmi.chaquo.Loader as PyNativeLoader
import com.fongmi.quickjs.crawler.Loader as JsNativeLoader
import com.github.catvod.Init
import com.github.catvod.Runtime as CatVodRuntime
import com.github.catvod.crawler.Spider
import com.github.catvod.crawler.SpiderNull
import com.github.catvod.net.OkHttp
import com.github.catvod.utils.Crypto
import com.github.catvod.utils.Path
import com.github.catvod.utils.Util
import dalvik.system.DexClassLoader
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.lang.reflect.Method
import java.util.concurrent.ConcurrentHashMap

/**
 * In-process FongMi spider loader unifying native DEX JARs (:catvod),
 * QuickJS (.js / :quickjs), and Chaquopy Python 3.10 (.py / :chaquo).
 */
class FongMiEngine(private val context: Context) {
    private val jarLoaders = ConcurrentHashMap<String, DexClassLoader>()
    private val jarProxyMethods = ConcurrentHashMap<String, Method>()
    private val jarSpiders = ConcurrentHashMap<String, Spider>()
    private val jarLocks = ConcurrentHashMap<String, Any>()

    private val jsSpiders = ConcurrentHashMap<String, Spider>()
    private val pySpiders = ConcurrentHashMap<String, Spider>()

    @Volatile
    private var jsLoader: JsNativeLoader? = null

    @Volatile
    private var pyLoader: PyNativeLoader? = null

    @Volatile
    private var recentJarKey: String? = null

    @Volatile
    private var recentJsKey: String? = null

    @Volatile
    private var recentPyKey: String? = null

    init {
        CatVodRuntime.set(context.applicationContext)
        Init.set(context.applicationContext)
        CatVodRuntime.setToast { msg -> Log.i(TAG, "toast: $msg") }
    }

    private fun ensureJsLoader(): JsNativeLoader {
        jsLoader?.let { return it }
        return synchronized(this) {
            jsLoader ?: JsNativeLoader().also { jsLoader = it }
        }
    }

    private fun ensurePyLoader(): PyNativeLoader {
        pyLoader?.let { return it }
        return synchronized(this) {
            pyLoader ?: PyNativeLoader().also {
                Log.i(TAG, "Starting Chaquopy Python 3.10 runtime lazily...")
                pyLoader = it
            }
        }
    }

    fun getSpider(key: String, api: String, ext: String, jar: String): Spider {
        val trimmedApi = api.trim()
        val path = trimmedApi.substringBefore('?').substringBefore('#').lowercase()
        return when {
            path.endsWith(".py") -> getPySpider(key, trimmedApi, ext)
            path.endsWith(".js") || path.endsWith(".mjs") -> getJsSpider(key, trimmedApi, ext, jar)
            trimmedApi.startsWith("csp_") -> getJarSpider(key, trimmedApi, ext, jar)
            else -> SpiderNull()
        }
    }

    private fun getJarSpider(key: String, api: String, ext: String, jar: String): Spider {
        if (jar.isBlank()) return SpiderNull()
        val jarKey = Crypto.md5(jar)
        val spKey = "$jarKey:$key"
        recentJarKey = jarKey
        return jarSpiders.computeIfAbsent(spKey) {
            try {
                parseJar(jarKey, jar)
                val loader = jarLoaders[jarKey] ?: return@computeIfAbsent SpiderNull()
                val clsName = "com.github.catvod.spider.${api.substringAfter("csp_")}"
                val spider = loader.loadClass(clsName).getDeclaredConstructor().newInstance() as Spider
                spider.siteKey = key
                spider.init(context.applicationContext, ext)
                spider
            } catch (t: Throwable) {
                Log.e(TAG, "Failed to load JAR spider key=$key api=$api", t)
                SpiderNull()
            }
        }
    }

    private fun getJsSpider(key: String, api: String, ext: String, jar: String): Spider {
        recentJsKey = key
        return jsSpiders.computeIfAbsent(key) {
            try {
                val dex = if (jar.isNotBlank()) getDex(jar) else null
                val spider = ensureJsLoader().spider(api, dex)
                spider.siteKey = key
                spider.init(context.applicationContext, ext)
                spider
            } catch (t: Throwable) {
                Log.e(TAG, "Failed to load JS spider key=$key api=$api", t)
                SpiderNull()
            }
        }
    }

    private fun getPySpider(key: String, api: String, ext: String): Spider {
        recentPyKey = key
        return pySpiders.computeIfAbsent(key) {
            try {
                val spider = ensurePyLoader().spider(api, key, null, null)
                spider.siteKey = key
                spider.init(context.applicationContext, ext)
                spider
            } catch (t: Throwable) {
                Log.e(TAG, "Failed to load Python spider key=$key api=$api", t)
                SpiderNull()
            }
        }
    }

    private fun getDex(jar: String): DexClassLoader? {
        return try {
            val jarKey = Crypto.md5(jar)
            parseJar(jarKey, jar)
            jarLoaders[jarKey]
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to load dex jar=$jar", t)
            null
        }
    }

    private fun parseJar(jarKey: String, rawJar: String) {
        if (jarLoaders.containsKey(jarKey)) return
        val lock = jarLocks.computeIfAbsent(jarKey) { Any() }
        synchronized(lock) {
            if (jarLoaders.containsKey(jarKey)) return
            val parts = rawJar.split(";md5;")
            val jarUrl = parts[0].trim()
            var md5 = if (parts.size > 1) parts[1].trim() else ""
            if (md5.startsWith("http")) {
                md5 = OkHttp.string(md5).trim()
            }
            val file: File? = when {
                md5.isNotEmpty() && Path.exists(Path.jar(jarUrl)) && Crypto.equals(Path.jar(jarUrl), md5) -> Path.jar(jarUrl)
                jarUrl.startsWith("http") -> downloadFile(jarUrl, Path.jar(jarUrl))
                jarUrl.startsWith("file") -> Path.local(jarUrl)
                else -> File(jarUrl).takeIf { it.exists() }
            }
            if (file == null || !Path.exists(file)) {
                Log.w(TAG, "JAR file unavailable: $jarUrl")
                return
            }
            file.setReadOnly()
            val cachePath = Path.jar().absolutePath
            val loader = DexClassLoader(file.absolutePath, cachePath, cachePath, context.classLoader)
            invokeJarInit(loader)
            cacheJarProxy(jarKey, loader)
            jarLoaders[jarKey] = loader
        }
    }

    private fun downloadFile(url: String, target: File): File? {
        return try {
            OkHttp.newCall(url).execute().use { res ->
                if (!res.isSuccessful) return null
                val body = res.body ?: return null
                target.parentFile?.mkdirs()
                val tmp = File(target.parentFile, "${target.name}.tmp")
                FileOutputStream(tmp).use { out ->
                    body.byteStream().copyTo(out)
                }
                if (tmp.renameTo(target)) target else tmp
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Failed downloading jar: $url", t)
            null
        }
    }

    private fun invokeJarInit(loader: DexClassLoader) {
        try {
            val clz = loader.loadClass("com.github.catvod.spider.Init")
            val method = clz.getMethod("init", Context::class.java)
            method.invoke(null, context.applicationContext)
        } catch (_: Throwable) {
        }
    }

    private fun cacheJarProxy(jarKey: String, loader: DexClassLoader) {
        try {
            val clz = loader.loadClass("com.github.catvod.spider.Proxy")
            val method = clz.getMethod("proxy", Map::class.java)
            jarProxyMethods[jarKey] = method
        } catch (_: Throwable) {
        }
    }

    fun proxy(params: Map<String, String>): Array<Any?>? {
        val siteKey = params["siteKey"]
        if (!siteKey.isNullOrBlank()) {
            val spider = jsSpiders[siteKey] ?: pySpiders[siteKey] ?: jarSpiders.entries
                .firstOrNull { it.key.endsWith(":$siteKey") }?.value
            if (spider != null) return spider.proxy(params)
        }
        when (params["do"]) {
            "js" -> {
                val key = recentJsKey ?: return null
                return jsSpiders[key]?.proxy(params)
            }
            "py" -> {
                val key = recentPyKey ?: return null
                return pySpiders[key]?.proxy(params)
            }
        }
        val primary = recentJarKey?.let { jarProxyMethods[it] }
        val primaryRes = invokeProxy(primary, params)
        if (primaryRes != null) return primaryRes
        for ((k, method) in jarProxyMethods) {
            if (k == recentJarKey) continue
            val res = invokeProxy(method, params)
            if (res != null) return res
        }
        return null
    }

    private fun invokeProxy(method: Method?, params: Map<String, String>): Array<Any?>? {
        return try {
            @Suppress("UNCHECKED_CAST")
            method?.invoke(null, params) as? Array<Any?>
        } catch (t: Throwable) {
            Log.e(TAG, "JAR proxy invocation error", t)
            null
        }
    }

    fun jsonExt(key: String, jxs: LinkedHashMap<String, String>, url: String): JSONObject? {
        val loader = recentJarKey?.let { jarLoaders[it] } ?: return null
        val clz = loader.loadClass("com.github.catvod.parser.Json$key")
        val method = clz.getMethod("parse", LinkedHashMap::class.java, String::class.java)
        return method.invoke(null, jxs, url) as? JSONObject
    }

    fun clear() {
        jarSpiders.values.forEach { runCatching { it.destroy() } }
        jsSpiders.values.forEach { runCatching { it.destroy() } }
        pySpiders.values.forEach { runCatching { it.destroy() } }
        jarSpiders.clear()
        jsSpiders.clear()
        pySpiders.clear()
        jarLoaders.clear()
        jarProxyMethods.clear()
        jarLocks.clear()
        recentJarKey = null
        recentJsKey = null
        recentPyKey = null
    }

    companion object {
        private const val TAG = "FongMiEngine"
    }
}
