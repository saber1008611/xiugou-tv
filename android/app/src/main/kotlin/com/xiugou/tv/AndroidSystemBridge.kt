package com.xiugou.tv

import android.app.Activity
import android.app.Dialog
import android.app.PictureInPictureParams
import android.content.Context
import android.graphics.Color
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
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

    fun dispose() {
        clearMediaSession()
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val CHANNEL_NAME = "xiugou/android_system"
    }
}
