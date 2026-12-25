package com.raychiu.tripline

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var proofKeyChannel: MethodChannel? = null
    private var proofKeyHandler: ProofKeyChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        proofKeyHandler = ProofKeyChannel().also { handler ->
            proofKeyChannel = MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "tripline/proof-key",
            ).also { it.setMethodCallHandler(handler) }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        proofKeyChannel?.setMethodCallHandler(null)
        proofKeyChannel = null
        proofKeyHandler?.dispose()
        proofKeyHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
