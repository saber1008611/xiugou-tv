package com.xiugou.tv.fongmi

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.net.Uri
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import com.forcetech.Util as ForceUtil
import com.github.catvod.Init
import com.github.catvod.net.OkHttp
import com.github.catvod.utils.Crypto
import com.github.catvod.utils.Path
import com.github.catvod.utils.Util
import com.google.common.net.HttpHeaders
import com.p2p.P2PClass
import com.xunlei.downloadlib.XLTaskHelper
import com.xunlei.downloadlib.parameter.GetTaskId
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request as NpRequest
import org.schabi.newpipe.extractor.downloader.Response as NpResponse
import java.io.File
import java.net.URLDecoder
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.regex.Pattern

/**
 * FongMi Source.java extractors ported to Kotlin for direct integration with
 * AndroidSpiderServer and FongMiExoPlaybackBridge.
 */
object FongMiSourceExtractors {
    private const val TAG = "FongMiExtractors"
    private val FORCE_PATTERN = Pattern.compile("(?i)(p[2-9]p|mitv)")
    private val YOUTUBE_PATTERN = Pattern.compile("(youtube\\.com|youtu\\.be)", Pattern.CASE_INSENSITIVE)

    private val forceReady = ConcurrentHashMap.newKeySet<String>()
    private var forceConnection: ServiceConnection? = null
    private var jianPian: P2PClass? = null
    private var jianPianPath: String? = null
    private var thunderTask: GetTaskId? = null
    private var newPipeInitialized = false

    fun needsExtraction(rawUrl: String): Boolean {
        val uri = Uri.parse(rawUrl)
        val scheme = uri.scheme?.lowercase().orEmpty()
        val path = uri.path?.lowercase().orEmpty()
        return path.endsWith(".strm") ||
            scheme == "video" ||
            scheme == "push" ||
            scheme == "tvbus" ||
            scheme in setOf("tvbox-xg", "jianpian", "ftp", "magnet", "ed2k", "thunder") ||
            FORCE_PATTERN.matcher(scheme).find() ||
            YOUTUBE_PATTERN.matcher(rawUrl).find()
    }

    fun fetch(rawUrl: String): String {
        val context = Init.context()
        val uri = Uri.parse(rawUrl)
        val scheme = uri.scheme?.lowercase().orEmpty()
        val path = uri.path?.lowercase().orEmpty()

        return when {
            scheme == "push" -> rawUrl.removePrefix("push://")
            scheme == "tvbus" -> FongMiTVBusExtractor.fetch(rawUrl)
            scheme == "video" -> {
                val target = rawUrl.removePrefix("video://")
                FongMiWebSniffer.sniff(context, target)?.url ?: target
            }
            path.endsWith(".strm") -> fetchStrm(rawUrl)
            FORCE_PATTERN.matcher(scheme).find() -> fetchForce(context, rawUrl)
            scheme in setOf("tvbox-xg", "jianpian", "ftp") -> fetchJianPian(rawUrl)
            scheme in setOf("magnet", "ed2k", "thunder") -> fetchThunder(rawUrl)
            YOUTUBE_PATTERN.matcher(rawUrl).find() -> fetchYoutube(rawUrl)
            else -> rawUrl
        }
    }

    private fun fetchStrm(url: String): String {
        if (url.startsWith("http")) {
            OkHttp.newCall(OkHttp.noRedirect(), url).execute().use { res ->
                val cd = res.header(HttpHeaders.CONTENT_DISPOSITION, "") ?: ""
                val isText = cd.contains(".strm") || cd.contains(".txt")
                return if (isText) (res.body?.string()?.split(Regex("\\R"), 2)?.firstOrNull() ?: url) else url
            }
        }
        val clean = if (url.startsWith("file")) url.substring(7) else url
        return Path.read(File(clean)).split(Regex("\\R"), 2).firstOrNull() ?: url
    }

    private fun fetchForce(context: Context, url: String): String {
        val scheme = ForceUtil.scheme(url)
        if (forceConnection == null) {
            forceConnection = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName, service: IBinder) {
                    forceReady.add(ForceUtil.trans(name))
                }

                override fun onServiceDisconnected(name: ComponentName) {
                    forceReady.remove(ForceUtil.trans(name))
                }
            }
        }
        if (!forceReady.contains(scheme)) {
            context.bindService(ForceUtil.intent(context, scheme), forceConnection!!, Context.BIND_AUTO_CREATE)
        }
        var waited = 0
        while (!forceReady.contains(scheme) && waited < 10_000) {
            SystemClock.sleep(10)
            waited += 10
        }
        val uri = Uri.parse(url)
        val port = ForceUtil.port(scheme)
        val id = uri.lastPathSegment.orEmpty()
        val cmd = "http://127.0.0.1:$port/cmd.xml?cmd=switch_chan&server=${uri.host}:${uri.port}&id=$id"
        OkHttp.string(cmd, mapOf(HttpHeaders.USER_AGENT to "MTV"))
        return "http://127.0.0.1:$port/$id"
    }

    private fun fetchJianPian(url: String): String {
        val p2p = jianPian ?: P2PClass().also { jianPian = it }
        stopJianPian()
        var decoded = URLDecoder.decode(url, "UTF-8").split("|")[0]
        decoded = decoded.replace("jianpian://pathtype=url&path=", "")
            .replace("tvbox-xg://", "")
            .replace("tvbox-xg:", "")
            .replace("xg://", "ftp://")
            .replace("xgplay://", "ftp://")
        jianPianPath = decoded
        p2p.P2Pdoxstart(decoded.toByteArray(charset("GBK")))
        val uriPath = Uri.parse(decoded).path.orEmpty()
        return "http://127.0.0.1:${p2p.port}/${URLEncoder.encode(uriPath, "GBK")}"
    }

    private fun fetchThunder(url: String): String {
        stopThunder()
        val folder = Path.thunder(Crypto.md5(url))
        if (url.startsWith("magnet")) {
            val uri = Uri.parse(url)
            val torrentPath = uri.path
            val indexStr = uri.getQueryParameter("index")
            val name = uri.getQueryParameter("name")
            if (!torrentPath.isNullOrBlank() && !indexStr.isNullOrBlank() && !name.isNullOrBlank()) {
                val torrent = File(torrentPath)
                val parent = torrent.parentFile ?: folder
                val index = indexStr.toIntOrNull() ?: 0
                val task = XLTaskHelper.get().addTorrentTask(torrent, parent, index)
                thunderTask = task
                for (i in 0 until 100) {
                    val info = XLTaskHelper.get().getBtSubTaskInfo(task, index).mTaskInfo
                    if (info.mTaskStatus == 3) error(info.errorMsg ?: "Thunder task failed")
                    if (info.mTaskStatus != 0) return XLTaskHelper.get().getLocalUrl(File(parent, name))
                    SystemClock.sleep(100)
                }
            }
        }
        val task = XLTaskHelper.get().addThunderTask(url, folder)
        thunderTask = task
        return XLTaskHelper.get().getLocalUrl(task.saveFile)
    }

    private fun fetchYoutube(url: String): String {
        ensureNewPipe()
        val extractor = ServiceList.YouTube.getStreamExtractor(url)
        extractor.fetchPage()
        val best = extractor.videoStreams
            .sortedByDescending { it.height }
            .firstOrNull { !it.content.isNullOrBlank() }
        if (best != null) return best.content
        val hls = extractor.hlsUrl
        if (!hls.isNullOrBlank()) return hls
        return url
    }

    private fun ensureNewPipe() {
        if (newPipeInitialized) return
        synchronized(this) {
            if (newPipeInitialized) return
            NewPipe.init(object : Downloader() {
                override fun execute(request: NpRequest): NpResponse {
                    val builder = okhttp3.Request.Builder().url(request.url())
                    request.headers().forEach { (k, vals) ->
                        vals.forEach { v -> builder.addHeader(k, v) }
                    }
                    val body = request.dataToSend()?.let {
                        okhttp3.RequestBody.create(null, it)
                    }
                    when (request.httpMethod().uppercase()) {
                        "POST" -> builder.post(body ?: okhttp3.RequestBody.create(null, ByteArray(0)))
                        "HEAD" -> builder.head()
                        else -> builder.get()
                    }
                    OkHttp.client().newCall(builder.build()).execute().use { res ->
                        return NpResponse(
                            res.code,
                            res.message,
                            res.headers.toMultimap(),
                            res.body?.string(),
                            res.request.url.toString(),
                        )
                    }
                }
            })
            newPipeInitialized = true
        }
    }

    private fun stopJianPian() {
        val p2p = jianPian
        val path = jianPianPath
        if (p2p != null && path != null) {
            runCatching { p2p.P2Pdoxpause(path.toByteArray(charset("GBK"))) }
        }
        jianPianPath = null
    }

    private fun stopThunder() {
        thunderTask?.let {
            runCatching {
                XLTaskHelper.get().deleteTask(it)
                XLTaskHelper.get().release()
            }
        }
        thunderTask = null
    }

    fun stop() {
        stopJianPian()
        stopThunder()
        FongMiTVBusExtractor.stop()
    }

    fun exit() {
        stop()
        FongMiTVBusExtractor.exit()
        forceConnection?.let { conn ->
            if (forceReady.isNotEmpty()) {
                runCatching { Init.context().unbindService(conn) }
            }
        }
        forceReady.clear()
        Log.i(TAG, "Extractors released")
    }
}
