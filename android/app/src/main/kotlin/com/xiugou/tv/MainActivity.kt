package com.xiugou.tv

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var secretStore: AndroidSecretStore? = null
    private var exoBridge: FongMiExoPlaybackBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        secretStore = AndroidSecretStore(flutterEngine.dartExecutor.binaryMessenger)
        exoBridge = FongMiExoPlaybackBridge(this, flutterEngine)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        exoBridge?.dispose()
        exoBridge = null
        secretStore?.dispose()
        secretStore = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
