package com.xiugou.tv

import android.app.Activity
import android.app.Dialog
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.TrafficStats
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import android.util.Rational
import android.view.Gravity
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import com.xiugou.tv.fongmi.FongMiTVBusExtractor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.math.roundToInt

class AndroidSystemBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioManager =
        activity.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private var mediaSession: MediaSession? = null
    private var autoPipEnabled: Boolean = false
    private var pipWidth: Int = 16
    private var pipHeight: Int = 9
    private var pendingCreateBackup: Pair<String, MethodChannel.Result>? = null
    private var pendingPython: MethodChannel.Result? = null
    private var pendingOpenBackup: MethodChannel.Result? = null
    private var pendingInstallApk: Pair<String, MethodChannel.Result>? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "enterPip" -> {
                val width = call.argument<Int>("width") ?: 16
                val height = call.argument<Int>("height") ?: 9
                pipWidth = width
                pipHeight = height
                result.success(enterPip(width, height))
            }
            "setAutoPip" -> {
                autoPipEnabled = call.argument<Boolean>("enabled") ?: false
                pipWidth = call.argument<Int>("width") ?: pipWidth
                pipHeight = call.argument<Int>("height") ?: pipHeight
                applyAutoPipParams()
                result.success(null)
            }
            "getBrightness" -> {
                result.success(getBrightness().toDouble())
            }
            "setBrightness" -> {
                val value = (call.argument<Number>("value")?.toDouble() ?: 0.5)
                    .coerceIn(0.01, 1.0)
                    .toFloat()
                activity.runOnUiThread {
                    val lp = activity.window.attributes
                    lp.screenBrightness = value
                    activity.window.attributes = lp
                }
                result.success(null)
            }
            "getVolume" -> {
                val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val cur = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                result.success(cur.toDouble() / max.toDouble())
            }
            "setVolume" -> {
                val value = (call.argument<Number>("value")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val target = (value * max).roundToInt().coerceIn(0, max)
                audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                result.success(null)
            }
            "updateMediaSession" -> {
                val title = call.argument<String>("title") ?: "修狗TV"
                val subtitle = call.argument<String>("subtitle")
                val playing = call.argument<Boolean>("playing") ?: false
                val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0L
                updateMediaSession(title, subtitle, playing, positionMs, durationMs)
                result.success(null)
            }
            "clearMediaSession" -> {
                clearMediaSession()
                result.success(null)
            }
            "openVerificationWebView" -> {
                val url = call.argument<String>("url")
                val userAgent = call.argument<String>("userAgent")
                if (url.isNullOrBlank()) {
                    result.success(mapOf("completed" to false))
                } else {
                    openVerificationWebView(url, userAgent, result)
                }
            }
            "setTvBusCore" -> {
                val core = call.argument<Map<String, Any?>>("core")
                FongMiTVBusExtractor.configure(core)
                result.success(null)
            }
            "createBackupDocument" -> createBackupDocument(call, result)
            "pickPythonFolder" -> {
                pendingPython?.success(null)
                pendingPython = result
                try {
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), REQ_PYTHON)
                } catch (e: Exception) {
                    pendingPython = null
                    result.error("picker", e.message, null)
                }
            }
            "openBackupDocument" -> openBackupDocument(result)
            "installApk" -> installApk(call, result)
            "openExternalUrl" -> {
                val url = call.argument<String>("url")?.trim().orEmpty()
                result.success(openExternalUrl(url))
            }
            "getAppRxBytes" -> {
                val rx = TrafficStats.getUidRxBytes(Process.myUid())
                result.success(if (rx == TrafficStats.UNSUPPORTED.toLong()) -1L else rx)
            }
            else -> result.notImplemented()
        }
    }

    private fun buildPipParams(width: Int, height: Int, autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val safeW = width.coerceAtLeast(1)
        val safeH = height.coerceAtLeast(1)
        val ratio = (safeW.toDouble() / safeH.toDouble()).coerceIn(0.42, 2.38)
        val rational = Rational((ratio * 1000).roundToInt(), 1000)
        val builder = PictureInPictureParams.Builder().setAspectRatio(rational)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun applyAutoPipParams() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val params = buildPipParams(pipWidth, pipHeight, autoPipEnabled) ?: return
        runCatching { activity.setPictureInPictureParams(params) }
    }

    private fun enterPip(width: Int, height: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val params = buildPipParams(width, height, autoPipEnabled) ?: return false
        return runCatching { activity.enterPictureInPictureMode(params) }.getOrDefault(false)
    }

    fun onUserLeaveHint() {
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S && autoPipEnabled) {
            enterPip(pipWidth, pipHeight)
        }
    }

    fun notifyPipChanged(inPip: Boolean) {
        mainHandler.post {
            runCatching { channel.invokeMethod("pipChanged", inPip) }
        }
    }

    private fun getBrightness(): Float {
        val current = activity.window.attributes.screenBrightness
        if (current in 0.0f..1.0f) return current
        return runCatching {
            Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
        }.getOrDefault(0.5f).coerceIn(0.01f, 1.0f)
    }

    private fun ensureMediaSession(): MediaSession {
        mediaSession?.let { return it }
        return MediaSession(activity.applicationContext, "XiuGouTV").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    emitMediaAction("play")
                }

                override fun onPause() {
                    emitMediaAction("pause")
                }

                override fun onSkipToNext() {
                    emitMediaAction("next")
                }

                override fun onSkipToPrevious() {
                    emitMediaAction("prev")
                }

                override fun onSeekTo(pos: Long) {
                    emitMediaAction("seekTo", pos)
                }
            }, mainHandler)
            mediaSession = this
        }
    }

    private fun emitMediaAction(action: String, positionMs: Long? = null) {
        mainHandler.post {
            val payload = mutableMapOf<String, Any>("action" to action)
            if (positionMs != null) payload["positionMs"] = positionMs
            runCatching { channel.invokeMethod("mediaAction", payload) }
        }
    }

    private fun updateMediaSession(
        title: String,
        subtitle: String?,
        playing: Boolean,
        positionMs: Long,
        durationMs: Long,
    ) {
        val session = ensureMediaSession()
        val metadataBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, title)
        if (!subtitle.isNullOrBlank()) {
            metadataBuilder.putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
            metadataBuilder.putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, subtitle)
        }
        if (durationMs > 0L) {
            metadataBuilder.putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
        }
        session.setMetadata(metadataBuilder.build())

        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SEEK_TO
        val state = PlaybackState.Builder()
            .setActions(actions)
            .setState(
                if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                positionMs.coerceAtLeast(0L),
                if (playing) 1.0f else 0.0f,
            )
            .build()
        session.setPlaybackState(state)
        session.isActive = true
    }

    private fun clearMediaSession() {
        mediaSession?.let {
            it.isActive = false
            it.release()
        }
        mediaSession = null
    }

    private fun openVerificationWebView(
        url: String,
        userAgent: String?,
        result: MethodChannel.Result,
    ) {
        activity.runOnUiThread {
            var replied = false
            fun finish(payload: Map<String, Any?>) {
                if (!replied) {
                    replied = true
                    result.success(payload)
                }
            }

            val dialog = Dialog(activity, android.R.style.Theme_DeviceDefault_NoActionBar)
            dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)

            val root = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                setBackgroundColor(Color.parseColor("#F2F2F7"))
            }

            val toolbar = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setBackgroundColor(Color.WHITE)
                setPadding(24, 16, 24, 16)
            }

            val titleView = TextView(activity).apply {
                text = "站点验证完成后点击「完成」"
                setTextColor(Color.parseColor("#1C1C1E"))
                textSize = 15f
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }

            val cancelBtn = TextView(activity).apply {
                text = "取消"
                setTextColor(Color.parseColor("#8E8E93"))
                textSize = 15f
                setPadding(24, 8, 24, 8)
            }

            val doneBtn = TextView(activity).apply {
                text = "完成"
                setTextColor(Color.parseColor("#007AFF"))
                textSize = 15f
                setPadding(24, 8, 8, 8)
            }

            val webView = WebView(activity).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.databaseEnabled = true
                settings.loadWithOverviewMode = true
                settings.useWideViewPort = true
                if (!userAgent.isNullOrBlank()) {
                    settings.userAgentString = userAgent
                }
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                webViewClient = WebViewClient()
                webChromeClient = WebChromeClient()
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    0,
                    1f,
                )
            }

            cancelBtn.setOnClickListener {
                dialog.dismiss()
                finish(mapOf("completed" to false))
            }

            doneBtn.setOnClickListener {
                val finalUrl = webView.url ?: url
                val cookie = runCatching { CookieManager.getInstance().getCookie(finalUrl) }.getOrNull()
                dialog.dismiss()
                finish(mapOf("completed" to true, "url" to finalUrl, "cookie" to cookie))
            }

            dialog.setOnDismissListener {
                runCatching {
                    webView.stopLoading()
                    webView.destroy()
                }
                finish(mapOf("completed" to false))
            }

            toolbar.addView(titleView)
            toolbar.addView(cancelBtn)
            toolbar.addView(doneBtn)
            root.addView(toolbar)
            root.addView(webView)
            dialog.setContentView(root)
            dialog.window?.setLayout(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
            )
            webView.loadUrl(url)
            dialog.show()
        }
    }

    private fun createBackupDocument(call: MethodCall, result: MethodChannel.Result) {
        val suggestedName = call.argument<String>("suggestedName")?.trim().orEmpty()
            .ifEmpty { "xiugou-tv-backup.json" }
        val content = call.argument<String>("content") ?: ""
        pendingCreateBackup?.second?.success(mapOf("saved" to false))
        pendingCreateBackup = content to result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/json"
            putExtra(Intent.EXTRA_TITLE, suggestedName)
        }
        try {
            activity.startActivityForResult(intent, REQ_CREATE_BACKUP)
        } catch (t: Throwable) {
            pendingCreateBackup = null
            result.error("SAF_FAILED", t.message ?: "无法打开系统保存对话框", null)
        }
    }

    private fun openBackupDocument(result: MethodChannel.Result) {
        pendingOpenBackup?.success(null)
        pendingOpenBackup = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/plain", "application/octet-stream"),
            )
        }
        try {
            activity.startActivityForResult(intent, REQ_OPEN_BACKUP)
        } catch (t: Throwable) {
            pendingOpenBackup = null
            result.error("SAF_FAILED", t.message ?: "无法打开系统文件选择器", null)
        }
    }

    // Scoped storage grants access to document URIs, not raw filesystem paths.
    private fun stagePythonFolder(tree: Uri): File {
        val resolver = activity.contentResolver
        val id = DocumentsContract.getTreeDocumentId(tree)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
        val doc = DocumentsContract.buildDocumentUriUsingTree(tree, id)
        val label = queryDisplayName(doc)?.takeIf {
            it.isNotBlank() && it != "." && it != ".." && '/' !in it && '\\' !in it
        } ?: "Python"
        val root = File(activity.cacheDir, "py-${java.util.UUID.randomUUID()}")
        try {
            val key = java.util.UUID.nameUUIDFromBytes(tree.toString().toByteArray())
            val dir = File(root, "$key/$label")
            check(dir.mkdirs())
            val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
            var total = 0L
            val buf = ByteArray(16384)
            resolver.query(children, columns, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) {
                    val name = cursor.getString(1) ?: continue
                    if (!name.endsWith(".py", true) || '/' in name || '\\' in name ||
                        cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) continue
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0))
                    val file = File(dir, name)
                    check(file.createNewFile()) { "文件名重复" }
                    requireNotNull(resolver.openInputStream(uri)).use { input ->
                        file.outputStream().use { output ->
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                total += n
                                check(total <= MAX_SAF_IMPORT_BYTES) { "脚本总大小超过上限" }
                                output.write(buf, 0, n)
                            }
                        }
                    }
                }
            } ?: error("无法读取文件夹")
            return dir
        } catch (e: Exception) {
            root.deleteRecursively()
            throw e
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQ_PYTHON -> {
                val result = pendingPython ?: return false
                pendingPython = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                } else Thread {
                    try {
                        val folder = stagePythonFolder(uri)
                        mainHandler.post { result.success(folder.absolutePath) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("python_folder", e.message, null) }
                    }
                }.start()
                return true
            }
            REQ_CREATE_BACKUP -> {
                val pending = pendingCreateBackup ?: return false
                pendingCreateBackup = null
                val (content, result) = pending
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(mapOf("saved" to false))
                    return true
                }
                Thread {
                    try {
                        val bytes = content.toByteArray(Charsets.UTF_8)
                        val out = activity.contentResolver.openOutputStream(uri, "wt")
                            ?: error("无法写入目标文件")
                        out.use {
                            it.write(bytes)
                            it.flush()
                        }
                        val displayName = queryDisplayName(uri)
                        mainHandler.post {
                            result.success(mapOf("saved" to true, "displayName" to displayName))
                        }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error("SAF_WRITE_FAILED", t.message ?: "保存备份失败", null)
                        }
                    }
                }.start()
                return true
            }
            REQ_OPEN_BACKUP -> {
                val result = pendingOpenBackup ?: return false
                pendingOpenBackup = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return true
                }
                Thread {
                    var tempFile: File? = null
                    try {
                        val input = activity.contentResolver.openInputStream(uri)
                            ?: error("无法读取所选备份文件")
                        val file = File(activity.cacheDir, "saf-import-${System.currentTimeMillis()}.json")
                        tempFile = file
                        var total = 0L
                        val buf = ByteArray(16 * 1024)
                        input.use { stream ->
                            FileOutputStream(file).use { out ->
                                while (true) {
                                    val n = stream.read(buf)
                                    if (n <= 0) break
                                    total += n
                                    if (total > MAX_SAF_IMPORT_BYTES) {
                                        error("备份文件超过大小上限")
                                    }
                                    out.write(buf, 0, n)
                                }
                            }
                        }
                        val displayName = queryDisplayName(uri)
                        mainHandler.post {
                            result.success(mapOf("path" to file.absolutePath, "displayName" to displayName))
                        }
                    } catch (t: Throwable) {
                        tempFile?.delete()
                        mainHandler.post {
                            result.error("SAF_READ_FAILED", t.message ?: "读取备份失败", null)
                        }
                    }
                }.start()
                return true
            }
            REQ_INSTALL_PERMISSION -> {
                val pending = pendingInstallApk ?: return false
                pendingInstallApk = null
                val (apkPath, result) = pending
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !activity.packageManager.canRequestPackageInstalls()) {
                    result.success(false)
                } else {
                    result.success(launchApkInstallerIntent(File(apkPath)))
                }
                return true
            }
            else -> return false
        }
    }

    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")?.trim().orEmpty()
        val file = File(path)
        if (path.isEmpty() || !file.isFile) {
            result.success(false)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()) {
            pendingInstallApk?.second?.success(false)
            pendingInstallApk = path to result
            try {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}"),
                )
                activity.startActivityForResult(settingsIntent, REQ_INSTALL_PERMISSION)
            } catch (_: Throwable) {
                pendingInstallApk = null
                result.success(launchApkInstallerIntent(file))
            }
            return
        }
        result.success(launchApkInstallerIntent(file))
    }

    private fun launchApkInstallerIntent(file: File): Boolean {
        return try {
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openExternalUrl(url: String): Boolean {
        if (url.isEmpty()) return false
        return try {
            val uri = Uri.parse(url)
            val scheme = uri.scheme?.lowercase()
            if (scheme != "http" && scheme != "https") return false
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return runCatching {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
        }.getOrNull()
    }

    fun dispose() {
        pendingCreateBackup?.second?.success(mapOf("saved" to false))
        pendingCreateBackup = null
        pendingPython?.success(null)
        pendingPython = null
        pendingOpenBackup?.success(null)
        pendingOpenBackup = null
        pendingInstallApk?.second?.success(false)
        pendingInstallApk = null
        clearMediaSession()
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val CHANNEL_NAME = "xiugou/android_system"
        private const val REQ_CREATE_BACKUP = 9401
        private const val REQ_OPEN_BACKUP = 9402
        private const val REQ_PYTHON = 9403
        private const val REQ_INSTALL_PERMISSION = 9404
        private const val MAX_SAF_IMPORT_BYTES = 320L * 1024L * 1024L
    }
}
