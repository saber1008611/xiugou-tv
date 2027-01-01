package com.xiugou.tv

import android.app.Activity
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import android.view.WindowManager
import com.github.catvod.net.OkHttp
import com.xiugou.tv.fongmi.FongMiSourceExtractors
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.CueGroup
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ConcatenatingMediaSource2
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.extractor.ts.TsExtractor
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger

/**
 * FongMi-aligned Media3 ExoPlayer bridge exposed via `xiugou/native_playback`.
 * Reuses FongMiTV's Media3 AAR suite, OkHttp connection pool, CacheDataSource,
 * DTS TS extractor flags, `***|||` concatenating streams, and FFmpeg fallback.
 */
class FongMiExoPlaybackBridge(
    private val activity: Activity,
    private val flutterEngine: FlutterEngine,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
    private val sessions = LinkedHashMap<Int, ExoSession>()
    private val nextId = AtomicInteger(1)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "availability" -> result.success(mapOf("exo" to true))
            "open" -> handleOpen(call, result)
            "state" -> withSession(call, result) { it.toStateMap(call.argument<Int>("tracksRevision")) }
            "setPaused", "pause" -> withSession(call, result) {
                val paused = call.argument<Boolean>("paused") ?: true
                it.setPaused(paused)
                updateKeepScreenOn()
                null
            }
            "seek" -> withSession(call, result) {
                val ms = call.argument<Number>("positionMs")?.toLong()?.coerceAtLeast(0L) ?: 0L
                it.player.seekTo(ms)
                null
            }
            "setVolume", "volume" -> withSession(call, result) {
                val volume = call.argument<Number>("volume")?.toFloat()?.coerceIn(0f, 1f) ?: 1f
                it.player.volume = volume
                null
            }
            "setRate" -> withSession(call, result) {
                val rate = call.argument<Number>("rate")?.toFloat()?.coerceIn(0.25f, 4f) ?: 1f
                it.player.playbackParameters = PlaybackParameters(rate)
                null
            }
            "selectAudioTrack" -> withSession(call, result) {
                val id = call.argument<String>("trackId")
                it.selectTrack(C.TRACK_TYPE_AUDIO, id)
                null
            }
            "selectSubtitleTrack" -> withSession(call, result) {
                val id = call.argument<String>("trackId")
                it.selectTrack(C.TRACK_TYPE_TEXT, id)
                null
            }
            "disableSubtitle" -> withSession(call, result) {
                it.disableTextTracks()
                null
            }
            "close" -> {
                val id = call.argument<Int>("id")
                val removed = if (id != null) sessions.remove(id) else null
                val lastPos = removed?.currentPositionMs() ?: 0L
                removed?.release()
                updateKeepScreenOn()
                result.success(mapOf("positionMs" to lastPos))
            }
            else -> result.notImplemented()
        }
    }

    private fun handleOpen(call: MethodCall, result: MethodChannel.Result) {
        val backend = call.argument<String>("backend") ?: "exo"
        if (backend != "exo") {
            return result.error("UNSUPPORTED_BACKEND", "Backend $backend is not available on Android", null)
        }
        val rawSource = call.argument<String>("source")?.trim().orEmpty()
        if (rawSource.isEmpty()) {
            return result.error("INVALID_SOURCE", "Empty media source", null)
        }
        val source = if (FongMiSourceExtractors.needsExtraction(rawSource)) {
            runCatching { FongMiSourceExtractors.fetch(rawSource) }.getOrDefault(rawSource)
        } else {
            rawSource
        }
        val headers = readStringMap(call.argument("headers"))
        val subtitles = readSubtitles(call.argument("subtitles"))
        val isLive = call.argument<Boolean>("isLive") ?: false
        val positionMs = call.argument<Number>("positionMs")?.toLong()?.coerceAtLeast(0L) ?: 0L
        val volume = call.argument<Number>("volume")?.toFloat()?.coerceIn(0f, 1f) ?: 1f
        val rate = call.argument<Number>("rate")?.toFloat()?.coerceIn(0.25f, 4f) ?: 1f
        val paused = call.argument<Boolean>("paused") ?: false

        val id = nextId.getAndIncrement()
        val session = ExoSession(
            id = id,
            activity = activity,
            surfaceProducer = flutterEngine.renderer.createSurfaceProducer(),
            source = source,
            headers = headers,
            subtitles = subtitles,
            isLive = isLive,
            startPositionMs = positionMs,
            initialVolume = volume,
            initialRate = rate,
            initialPaused = paused,
            onStateChanged = ::updateKeepScreenOn,
        )
        sessions[id] = session
        updateKeepScreenOn()
        result.success(mapOf("id" to id, "textureId" to session.textureId))
    }

    private fun withSession(
        call: MethodCall,
        result: MethodChannel.Result,
        block: (ExoSession) -> Any?,
    ) {
        val id = call.argument<Int>("id")
        val session = if (id != null) sessions[id] else null
        if (session == null) {
            return result.error("UNKNOWN_SESSION", "No playback session for id=$id", null)
        }
        try {
            result.success(block(session))
        } catch (e: Exception) {
            result.error("EXO_ERROR", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun updateKeepScreenOn() {
        val active = sessions.values.any { it.shouldKeepScreenOn() }
        if (active) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        val all = sessions.values.toList()
        sessions.clear()
        all.forEach { it.release() }
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun readStringMap(raw: Any?): Map<String, String> {
        val map = raw as? Map<*, *> ?: return emptyMap()
        val out = LinkedHashMap<String, String>()
        for ((k, v) in map) {
            if (k is String && v is String && k.isNotBlank()) out[k] = v
        }
        return out
    }

    private fun readSubtitles(raw: Any?): List<SubtitleSpec> {
        val list = raw as? List<*> ?: return emptyList()
        val out = ArrayList<SubtitleSpec>()
        for (item in list) {
            val map = item as? Map<*, *> ?: continue
            val url = map["url"] as? String ?: continue
            if (url.isBlank()) continue
            out.add(
                SubtitleSpec(
                    url = url.trim(),
                    name = (map["name"] as? String)?.takeIf { it.isNotBlank() },
                    lang = (map["lang"] as? String)?.takeIf { it.isNotBlank() },
                    mime = (map["mime"] as? String)?.takeIf { it.isNotBlank() },
                )
            )
        }
        return out
    }

    private data class SubtitleSpec(
        val url: String,
        val name: String?,
        val lang: String?,
        val mime: String?,
    )

    private class ExoSession(
        val id: Int,
        activity: Activity,
        private val surfaceProducer: TextureRegistry.SurfaceProducer,
        private val source: String,
        headers: Map<String, String>,
        private val subtitles: List<SubtitleSpec>,
        private val isLive: Boolean,
        startPositionMs: Long,
        initialVolume: Float,
        initialRate: Float,
        initialPaused: Boolean,
        private val onStateChanged: () -> Unit,
    ) : Player.Listener, TextureRegistry.SurfaceProducer.Callback {
        val textureId: Long = surfaceProducer.id()
        private val trackSelector = DefaultTrackSelector(activity).apply {
            setParameters(
                buildUponParameters()
                    .setPreferredTextLanguage(Locale.getDefault().isO3Language)
                    .setForceHighestSupportedBitrate(true)
                    .build()
            )
        }
        private val httpFactory = OkHttpDataSource.Factory(OkHttp.player()).apply {
            if (headers.isNotEmpty()) setDefaultRequestProperties(headers)
        }
        private val extractorsFactory = DefaultExtractorsFactory()
            .setTsExtractorFlags(DefaultTsPayloadReaderFactory.FLAG_ENABLE_HDMV_DTS_AUDIO_STREAMS)
            .setTsExtractorTimestampSearchBytes(TsExtractor.DEFAULT_TIMESTAMP_SEARCH_BYTES * 10)
        private val upstreamFactory = DefaultDataSource.Factory(activity, httpFactory)
        private val cacheFactory = CacheDataSource.Factory()
            .setCache(sharedCache(activity))
            .setUpstreamDataSourceFactory(upstreamFactory)
            .setCacheWriteDataSinkFactory(null)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
        private val defaultMediaSourceFactory = DefaultMediaSourceFactory(
            if (isLive) upstreamFactory else cacheFactory,
            extractorsFactory,
        )

        val player: ExoPlayer = ExoPlayer.Builder(activity)
            .setLoadControl(
                DefaultLoadControl.Builder()
                    .setBufferDurationsMs(
                        if (isLive) 15_000 else DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                        if (isLive) 30_000 else DefaultLoadControl.DEFAULT_MAX_BUFFER_MS,
                        if (isLive) 1_500 else DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_MS,
                        if (isLive) 2_500 else DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS,
                    )
                    .build()
            )
            .setTrackSelector(trackSelector)
            .setRenderersFactory(
                DefaultRenderersFactory(activity)
                    .setEnableDecoderFallback(true)
                    .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
            )
            .setMediaSourceFactory(defaultMediaSourceFactory)
            .build()

        private var width = 0
        private var height = 0
        private var errorMessage: String? = null
        private var subtitleText = ""
        private var retriedMime: String? = null
        private var released = false
        private var firstFrameLogged = false
        private val openStartedAtMs = SystemClock.elapsedRealtime()
        private val trackMap = LinkedHashMap<String, Pair<androidx.media3.common.TrackGroup, Int>>()

        init {
            surfaceProducer.setCallback(this)
            player.setAudioAttributes(AudioAttributes.DEFAULT, true)
            player.setHandleAudioBecomingNoisy(true)
            player.volume = initialVolume
            player.playbackParameters = PlaybackParameters(initialRate)
            player.addListener(this)
            player.setVideoSurface(surfaceProducer.surface)
            val mediaSource = buildMediaSource(source, null)
            if (startPositionMs > 0L) {
                player.setMediaSource(mediaSource, startPositionMs)
            } else {
                player.setMediaSource(mediaSource)
            }
            player.playWhenReady = !initialPaused
            player.prepare()
            Log.i(TAG, "session=$id open source=${source.take(120)} startMs=$startPositionMs paused=$initialPaused")
        }

        private fun buildMediaSource(rawSource: String, mimeOverride: String?): MediaSource {
            if (rawSource.contains("***") && rawSource.contains("|||")) {
                val builder = ConcatenatingMediaSource2.Builder()
                for (segment in rawSource.split("***")) {
                    val info = segment.split("|||")
                    if (info.size >= 2) {
                        val segDuration = info[1].toLongOrNull() ?: continue
                        val item = buildMediaItem(info[0], mimeOverride, includeSubs = false)
                        builder.add(defaultMediaSourceFactory.createMediaSource(item), segDuration)
                    }
                }
                return builder.build()
            }
            return defaultMediaSourceFactory.createMediaSource(buildMediaItem(rawSource, mimeOverride, includeSubs = true))
        }

        private fun buildMediaItem(url: String, mimeOverride: String?, includeSubs: Boolean): MediaItem {
            val builder = MediaItem.Builder()
                .setUri(Uri.parse(url))
                .setImageDurationMs(15000)
            if (mimeOverride != null) builder.setMimeType(mimeOverride)
            if (includeSubs && subtitles.isNotEmpty()) {
                val configs = subtitles.map { sub ->
                    val subBuilder = MediaItem.SubtitleConfiguration.Builder(Uri.parse(sub.url))
                        .setMimeType(sub.mime ?: inferSubtitleMime(sub.url))
                    if (sub.name != null) subBuilder.setLabel(sub.name)
                    if (sub.lang != null) subBuilder.setLanguage(sub.lang)
                    subBuilder.build()
                }
                builder.setSubtitleConfigurations(configs)
            }
            return builder.build()
        }

        private fun inferSubtitleMime(url: String): String {
            val clean = url.substringBefore('?').substringBefore('#').lowercase(Locale.ROOT)
            return when {
                clean.endsWith(".vtt") -> MimeTypes.TEXT_VTT
                clean.endsWith(".ass") || clean.endsWith(".ssa") -> MimeTypes.TEXT_SSA
                clean.endsWith(".ttml") || clean.endsWith(".xml") -> MimeTypes.APPLICATION_TTML
                else -> MimeTypes.APPLICATION_SUBRIP
            }
        }

        override fun onSurfaceAvailable() {
            if (!released) {
                player.setVideoSurface(surfaceProducer.surface)
            }
        }

        override fun onSurfaceCleanup() {
            if (!released) {
                player.clearVideoSurface()
            }
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) {
            if (videoSize.width > 0 && videoSize.height > 0) {
                width = videoSize.width
                height = videoSize.height
                if (!released) {
                    surfaceProducer.setSize(videoSize.width, videoSize.height)
                }
            }
        }

        override fun onPlaybackStateChanged(playbackState: Int) {
            onStateChanged()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            onStateChanged()
        }

        override fun onRenderedFirstFrame() {
            if (!firstFrameLogged) {
                firstFrameLogged = true
                val elapsed = SystemClock.elapsedRealtime() - openStartedAtMs
                Log.i(TAG, "session=$id first-frame elapsed=${elapsed}ms size=${width}x${height}")
            }
        }

        override fun onCues(cueGroup: CueGroup) {
            val text = cueGroup.cues
                .mapNotNull { it.text?.toString()?.trim()?.takeIf(String::isNotEmpty) }
                .joinToString("\n")
            subtitleText = text
        }

        override fun onPlayerError(error: PlaybackException) {
            // Align with FongMi ExoUtil.getMimeType: retry container/manifest errors as HLS once.
            val fallbackMime = when (error.errorCode) {
                PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
                PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
                PlaybackException.ERROR_CODE_IO_UNSPECIFIED -> MimeTypes.APPLICATION_M3U8
                PlaybackException.ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED,
                PlaybackException.ERROR_CODE_PARSING_MANIFEST_MALFORMED -> "application/octet-stream"
                else -> null
            }
            if (fallbackMime != null && retriedMime != fallbackMime && !released) {
                retriedMime = fallbackMime
                val resumeAt = currentPositionMs()
                Log.w(TAG, "session=$id error=${error.errorCodeName}, retrying as $fallbackMime at ${resumeAt}ms")
                val ms = buildMediaSource(source, fallbackMime)
                if (resumeAt > 0L) player.setMediaSource(ms, resumeAt) else player.setMediaSource(ms)
                player.prepare()
                return
            }
            errorMessage = "${error.errorCodeName}: ${error.message ?: "playback failed"}"
            Log.e(TAG, "session=$id fatal $errorMessage")
            onStateChanged()
        }

        fun setPaused(paused: Boolean) {
            player.playWhenReady = !paused
            if (paused) player.pause() else player.play()
        }

        fun shouldKeepScreenOn(): Boolean =
            !released && (player.isPlaying || (player.playWhenReady && player.playbackState == Player.STATE_BUFFERING))

        fun currentPositionMs(): Long = player.currentPosition.coerceAtLeast(0L)

        fun selectTrack(type: Int, trackId: String?) {
            if (trackId == null) return
            val target = trackMap[trackId] ?: return
            val builder = trackSelector.buildUponParameters()
                .setTrackTypeDisabled(type, false)
                .clearOverridesOfType(type)
                .addOverride(TrackSelectionOverride(target.first, target.second))
            trackSelector.setParameters(builder.build())
        }

        fun disableTextTracks() {
            trackSelector.setParameters(
                trackSelector.buildUponParameters()
                    .clearOverridesOfType(C.TRACK_TYPE_TEXT)
                    .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                    .build()
            )
            subtitleText = ""
        }

        private var tracksRevision = 0
        private var trackFields: Map<String, Any?>? = null

        override fun onTracksChanged(tracks: Tracks) {
            tracksRevision++
            trackFields = null
        }

        private fun buildTrackFields(): Map<String, Any?> {
            val audioTracks = ArrayList<Map<String, Any?>>()
            val subtitleTracks = ArrayList<Map<String, Any?>>()
            var activeAudioId: String? = null
            var activeSubtitleId: String? = null
            trackMap.clear()

            val groups: List<Tracks.Group> = player.currentTracks.groups
            for ((groupIndex, group) in groups.withIndex()) {
                val type = group.type
                if (type != C.TRACK_TYPE_AUDIO && type != C.TRACK_TYPE_TEXT) continue
                for (trackIndex in 0 until group.length) {
                    if (!group.isTrackSupported(trackIndex)) continue
                    val fmt = group.getTrackFormat(trackIndex)
                    val trackId = "$type:$groupIndex:$trackIndex"
                    trackMap[trackId] = group.mediaTrackGroup to trackIndex
                    val selected = group.isTrackSelected(trackIndex)
                    val item = mapOf(
                        "id" to trackId,
                        "label" to formatLabel(fmt, trackIndex),
                        "language" to fmt.language,
                        "selected" to selected,
                    )
                    if (type == C.TRACK_TYPE_AUDIO) {
                        audioTracks.add(item)
                        if (selected) activeAudioId = trackId
                    } else {
                        subtitleTracks.add(item)
                        if (selected) activeSubtitleId = trackId
                    }
                }
            }

            return mapOf(
                "audioTracks" to audioTracks,
                "subtitleTracks" to subtitleTracks,
                "activeAudioTrackId" to activeAudioId,
                "activeSubtitleTrackId" to activeSubtitleId,
            )
        }

        fun toStateMap(knownRevision: Int?): Map<String, Any?> {
            val phase = when {
                errorMessage != null -> "failed"
                player.playbackState == Player.STATE_ENDED -> "ended"
                player.playbackState == Player.STATE_IDLE || player.playbackState == Player.STATE_BUFFERING -> "loading"
                player.playWhenReady -> "playing"
                else -> "paused"
            }
            val duration = player.duration.let { if (it == C.TIME_UNSET || it < 0L) 0L else it }
            val buffer = player.bufferedPosition.coerceAtLeast(0L)
            val state = mutableMapOf<String, Any?>(
                "phase" to phase,
                "positionMs" to currentPositionMs(),
                "durationMs" to duration,
                "bufferMs" to buffer,
                "width" to width,
                "height" to height,
                "rate" to player.playbackParameters.speed.toDouble(),
                "error" to errorMessage,
                "tracksRevision" to tracksRevision,
                "subtitleText" to subtitleText,
            )
            if (knownRevision != tracksRevision) {
                state.putAll(trackFields ?: buildTrackFields().also { trackFields = it })
            }
            return state
        }

        private fun formatLabel(fmt: Format, index: Int): String {
            val parts = ArrayList<String>()
            if (!fmt.label.isNullOrBlank()) parts.add(fmt.label!!)
            if (!fmt.language.isNullOrBlank() && fmt.language != fmt.label) parts.add(fmt.language!!)
            if (!fmt.sampleMimeType.isNullOrBlank()) parts.add(fmt.sampleMimeType!!.substringAfter('/'))
            return if (parts.isEmpty()) "轨道 ${index + 1}" else parts.joinToString(" · ")
        }

        fun release() {
            if (released) return
            released = true
            try {
                player.removeListener(this)
                player.clearVideoSurface()
                player.release()
            } catch (_: Exception) {
            }
            try {
                surfaceProducer.setCallback(null)
                surfaceProducer.release()
            } catch (_: Exception) {
            }
        }
    }

    companion object {
        private const val TAG = "FongMiExoBridge"
        private const val CHANNEL_NAME = "xiugou/native_playback"
        private const val EXO_CACHE_BYTES = 256L * 1024L * 1024L

        @Volatile
        private var simpleCache: SimpleCache? = null

        private fun sharedCache(activity: Activity): SimpleCache {
            simpleCache?.let { return it }
            return synchronized(this) {
                simpleCache ?: run {
                    val dir = File(activity.applicationContext.cacheDir, "exo").apply { mkdirs() }
                    SimpleCache(
                        dir,
                        LeastRecentlyUsedCacheEvictor(EXO_CACHE_BYTES),
                        StandaloneDatabaseProvider(activity.applicationContext),
                    ).also { simpleCache = it }
                }
            }
        }
    }
}
