package com.casagrandepropcare.governance

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bridge: TrackingBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = TrackingBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        TrackingService.setAppInForeground(this, true)
    }

    override fun onPause() {
        super.onPause()
        TrackingService.setAppInForeground(this, false)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TrackingService.setAppInForeground(this, false)
        bridge?.dispose()
        bridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

