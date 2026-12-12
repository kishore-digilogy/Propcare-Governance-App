package com.casagrandepropcare.governance

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bridge: TrackingBridge? = null
    private var speechBridge: SpeechBridge? = null
    private var pdfBridge: PdfDownloadBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = TrackingBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        speechBridge = SpeechBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        pdfBridge = PdfDownloadBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onStart() {
        super.onStart()
        TrackingService.setAppInForeground(this, true)
    }

    override fun onResume() {
        super.onResume()
        TrackingService.setAppInForeground(this, true)
    }

    override fun onStop() {
        TrackingService.setAppInForeground(this, false)
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TrackingService.setAppInForeground(this, false)
        bridge?.dispose()
        bridge = null
        speechBridge?.dispose()
        speechBridge = null
        pdfBridge?.dispose()
        pdfBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

