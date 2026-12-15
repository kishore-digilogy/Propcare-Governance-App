package com.casagrandepropcare.governance

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bridge: TrackingBridge? = null
    private var speechBridge: SpeechBridge? = null
    private var pdfBridge: PdfDownloadBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Isolate native bridge setup so one OEM/device issue cannot abort engine start.
        try {
            bridge = TrackingBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        } catch (error: Exception) {
            android.util.Log.e("MainActivity", "TrackingBridge init failed: ${error.message}", error)
        }
        try {
            speechBridge = SpeechBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        } catch (error: Exception) {
            android.util.Log.e("MainActivity", "SpeechBridge init failed: ${error.message}", error)
        }
        try {
            pdfBridge = PdfDownloadBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        } catch (error: Exception) {
            android.util.Log.e("MainActivity", "PdfDownloadBridge init failed: ${error.message}", error)
        }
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

