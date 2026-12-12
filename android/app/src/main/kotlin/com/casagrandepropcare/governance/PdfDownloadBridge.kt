package com.casagrandepropcare.governance

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class PdfDownloadBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        private const val CHANNEL = "propcare/pdf"
        private const val DOWNLOAD_CHANNEL_ID = "propcare_downloads"
    }

    private val channel = MethodChannel(messenger, CHANNEL)

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveAndNotifyPdf" -> {
                val fileName = call.argument<String>("fileName") ?: "training_report.pdf"
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "PDF bytes are required", null)
                    return
                }
                handleSaveAndNotify(fileName, bytes, result)
            }
            "openPdf" -> {
                val filePath = call.argument<String>("filePath").orEmpty()
                val contentUriStr = call.argument<String>("contentUri")
                try {
                    openPdfIntent(filePath, contentUriStr)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("OPEN_ERROR", e.localizedMessage ?: "Unable to open PDF", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun handleSaveAndNotify(
        rawFileName: String,
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        try {
            val safeName = rawFileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                .let { if (it.lowercase().endsWith(".pdf")) it else "$it.pdf" }

            // Always store a readable copy inside cache/pdfs for FileProvider URI opening.
            val pdfCacheDir = File(context.cacheDir, "pdfs").apply { mkdirs() }
            val cacheFile = File(pdfCacheDir, safeName)
            cacheFile.writeBytes(bytes)
            val providerUri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                cacheFile,
            )

            var savedUri: Uri? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = context.contentResolver
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                    put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val itemUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (itemUri != null) {
                    resolver.openOutputStream(itemUri)?.use { out ->
                        out.write(bytes)
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(itemUri, values, null, null)
                    savedUri = itemUri
                }
            } else {
                @Suppress("DEPRECATION")
                val downloadsDir = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                )
                downloadsDir.mkdirs()
                val outFile = File(downloadsDir, safeName)
                outFile.writeBytes(bytes)
            }

            postDownloadNotification(
                fileName = safeName,
                targetUri = providerUri,
            )

            result.success(
                mapOf(
                    "fileName" to safeName,
                    "filePath" to cacheFile.absolutePath,
                    "contentUri" to (savedUri ?: providerUri).toString(),
                ),
            )
        } catch (e: Exception) {
            result.error("SAVE_ERROR", e.localizedMessage ?: "Failed to save PDF", null)
        }
    }

    private fun postDownloadNotification(fileName: String, targetUri: Uri) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return
        }

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                DOWNLOAD_CHANNEL_ID,
                "Downloaded Reports",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Notifications for downloaded training PDF reports"
            }
            manager.createNotificationChannel(channel)
        }

        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(targetUri, "application/pdf")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(viewIntent, "Open PDF").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            fileName.hashCode(),
            chooser,
            flags,
        )

        val notification = NotificationCompat.Builder(context, DOWNLOAD_CHANNEL_ID)
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle("Training Report Downloaded")
            .setContentText("Tap to open $fileName")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        manager.notify(fileName.hashCode(), notification)
    }

    private fun openPdfIntent(filePath: String, contentUriStr: String?) {
        val uri: Uri = if (filePath.isNotEmpty() && File(filePath).exists()) {
            FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                File(filePath),
            )
        } else if (!contentUriStr.isNullOrEmpty()) {
            Uri.parse(contentUriStr)
        } else {
            throw IllegalStateException("PDF file not found")
        }

        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/pdf")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(viewIntent, "Open PDF").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(chooser)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
