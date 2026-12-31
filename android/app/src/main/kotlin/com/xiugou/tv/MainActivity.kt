package com.xiugou.tv

import android.content.Intent
import android.content.res.Configuration
import com.github.catvod.Init
import com.github.catvod.Runtime as CatVodRuntime
import com.xiugou.tv.fongmi.AndroidSpiderServer
import com.xiugou.tv.fongmi.FongMiEngine
import com.xiugou.tv.fongmi.FongMiSourceExtractors
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var secretStore: AndroidSecretStore? = null
    private var exoBridge: FongMiExoPlaybackBridge? = null
    private var systemBridge: AndroidSystemBridge? = null
    private var companionChannel: MethodChannel? = null
    private var fongMiEngine: FongMiEngine? = null
    private var spiderServer: AndroidSpiderServer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CatVodRuntime.set(applicationContext)
        CatVodRuntime.setActivity { this }
        CatVodRuntime.setToast { }
        Init.set(applicationContext)
        secretStore = AndroidSecretStore(flutterEngine.dartExecutor.binaryMessenger)
        exoBridge = FongMiExoPlaybackBridge(this, flutterEngine)
        systemBridge = AndroidSystemBridge(this, flutterEngine.dartExecutor.binaryMessenger)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COMPANION_CHANNEL)
        companionChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    try {
                        val existing = spiderServer
                        if (existing != null && existing.isAlive) {
                            result.success(mapOf("port" to existing.listeningPort))
                        } else {
                            val engine = fongMiEngine ?: FongMiEngine(applicationContext).also { fongMiEngine = it }
                            val server = AndroidSpiderServer(applicationContext, engine)
                            val port = server.startAndGetPort()
                            spiderServer = server
                            result.success(mapOf("port" to port))
                        }
                    } catch (t: Throwable) {
                        result.error("COMPANION_START_FAILED", t.message ?: t.javaClass.simpleName, null)
                    }
                }
                "stop" -> {
                    runCatching { spiderServer?.shutdownServer() }
                    spiderServer = null
                    result.success(null)
                }
                "status" -> {
                    val server = spiderServer
                    result.success(
                        mapOf(
                            "running" to (server?.isAlive == true),
                            "port" to (server?.listeningPort ?: 0),
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        systemBridge?.notifyPipChanged(isInPictureInPictureMode)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        systemBridge?.onUserLeaveHint()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (systemBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        companionChannel?.setMethodCallHandler(null)
        companionChannel = null
        runCatching { spiderServer?.shutdownServer() }
        spiderServer = null
        fongMiEngine = null
        runCatching { FongMiSourceExtractors.exit() }
        systemBridge?.dispose()
        systemBridge = null
        exoBridge?.dispose()
        exoBridge = null
        secretStore?.dispose()
        secretStore = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val COMPANION_CHANNEL = "xiugou/android_companion"
    }
}
