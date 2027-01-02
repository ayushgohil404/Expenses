package com.ayush.expenses

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import android.provider.OpenableColumns
import java.nio.ByteBuffer
import java.util.Locale
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val SHARE_CHANNEL = "com.ayush.expenses/share_intent"
        private const val MAX_SHARED_IMAGE_BYTES = 3 * 1024 * 1024
    }

    private val reader = Executors.newSingleThreadExecutor()
    private var accessChannel: MethodChannel? = null
    private var shareChannel: MethodChannel? = null
    private var listening = false
    private val waiting = ArrayDeque<Map<String, Any?>>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        accessChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.ayush.expenses/device_access"
        ).also { bridge ->
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> {
                        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                        val channelEnabled = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            manager.getNotificationChannel("daily_expense_reminder")?.importance !=
                            NotificationManager.IMPORTANCE_NONE
                        result.success(mapOf(
                            "microphone" to (checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                                PackageManager.PERMISSION_GRANTED),
                            "notifications" to (manager.areNotificationsEnabled() && channelEnabled)
                        ))
                    }
                    "openApp" -> result.success(openSettings(false))
                    "openNotifications" -> result.success(openSettings(true))
                    else -> result.notImplemented()
                }
            }
        }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
        shareChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedPayload" -> {
                    listening = true
                    result.success(waiting.removeFirstOrNull())
                    while (waiting.isNotEmpty()) channel.invokeMethod("onSharedPayload", waiting.removeFirst())
                }
                else -> result.notImplemented()
            }
        }
        acceptShare(intent)
    }

    private fun openSettings(notifications: Boolean): Boolean {
        if (notifications && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationSettings = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            if (runCatching { startActivity(notificationSettings) }.isSuccess) return true
        }
        val appSettings = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.fromParts("package", packageName, null))
        return runCatching { startActivity(appSettings) }.isSuccess
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        acceptShare(intent)
    }

    override fun onDestroy() {
        accessChannel?.setMethodCallHandler(null)
        accessChannel = null
        shareChannel?.setMethodCallHandler(null)
        shareChannel = null
        reader.shutdownNow()
        super.onDestroy()
    }

    private val exportTypes = setOf(
        "text/csv", "text/comma-separated-values", "text/tab-separated-values", "application/json"
    )
    private val maxExportBytes = 1024 * 1024

    private fun acceptShare(source: Intent?) {
        if (source?.action != Intent.ACTION_SEND) return
        val type = source.type ?: return
        if (!type.startsWith("image/") && type != "text/plain" && type !in exportTypes) return
        // Do not reopen the last receipt on activity recreation.
        setIntent(Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN))
        reader.execute {
            val payload = runCatching { extractSharedPayload(source, type) }.getOrNull()
                ?: if (type in exportTypes) {
                    mapOf("mimeType" to "text/csv", "error" to "Could not open this export. Save the file, then choose it in Import expenses.")
                } else {
                    mapOf("error" to "Could not open this receipt. Share a JPG, PNG or WebP up to 3 MB, or enter the details manually.")
                }
            runOnUiThread {
                val channel = shareChannel ?: return@runOnUiThread
                if (listening) channel.invokeMethod("onSharedPayload", payload)
                else waiting.addLast(payload)
            }
        }
    }

    private fun extractSharedPayload(source: Intent, type: String): Map<String, Any?>? {
        val shared = source.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        val stream: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            source.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            source.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        val clip = source.clipData
        val uri = stream ?: clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
        val exportType = when {
            type in exportTypes -> type
            uri?.scheme == "content" && type == "text/plain" -> exportTypeForUri(uri)
            else -> null
        }
        if (exportType != null) {
            val data = runCatching {
                if (uri?.scheme == "content") {
                    contentResolver.openInputStream(uri)?.use { input ->
                        val output = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (output.size() <= maxExportBytes) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            output.write(buffer, 0, count)
                        }
                        val bytes = output.toByteArray()
                        if (bytes.size > maxExportBytes) null
                        else decodeExport(bytes)
                    }
                } else {
                    shared?.takeIf { it.toByteArray(Charsets.UTF_8).size <= maxExportBytes }
                }
            }.getOrNull()
            return if (data.isNullOrBlank()) {
                mapOf("mimeType" to "text/csv", "error" to "Could not read the shared export. Save the CSV or JSON file (up to 1 MB), then choose it here.")
            } else {
                val normalizedType = if (exportType == "text/comma-separated-values") "text/csv" else exportType
                mapOf("text" to data, "mimeType" to normalizedType)
            }
        }
        val text = shared?.trim()?.take(8000)
        if (type.startsWith("image/")) {
            if (uri != null && uri.scheme == "content") {
                val path = copyUriToCache(uri)
                if (path != null) return mapOf("path" to path, "text" to text, "temporary" to true)
            }
        }
        return if (text.isNullOrBlank()) null else mapOf("text" to text, "mimeType" to "text/plain")
    }

    private fun exportTypeForUri(uri: Uri): String? {
        val mime = runCatching { contentResolver.getType(uri) }.getOrNull()
        if (mime in exportTypes) return mime

        return runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                val name = if (cursor.moveToFirst()) cursor.getString(0)?.lowercase(Locale.ROOT) else null
                when {
                    name?.endsWith(".csv") == true -> "text/csv"
                    name?.endsWith(".tsv") == true -> "text/tab-separated-values"
                    name?.endsWith(".json") == true -> "application/json"
                    else -> null
                }
            }
        }.getOrNull()
    }

    private fun decodeExport(bytes: ByteArray): String {
        val charset = if (bytes.size >= 2 &&
            ((bytes[0] == 0xff.toByte() && bytes[1] == 0xfe.toByte()) ||
                (bytes[0] == 0xfe.toByte() && bytes[1] == 0xff.toByte()))
        ) Charsets.UTF_16 else Charsets.UTF_8
        return charset.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
    }

    private fun copyUriToCache(uri: Uri): String? {
        val dir = File(cacheDir, "shared_receipts")
        dir.mkdirs()
        val cutoff = System.currentTimeMillis() - 86400000L
        dir.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        val file = File.createTempFile("shared_", ".img", dir)
        var complete = false
        try {
            contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val count = input.read(buffer)
                        if (count <= 0) break
                        total += count
                        if (total > MAX_SHARED_IMAGE_BYTES) return null
                        output.write(buffer, 0, count)
                    }
                }
            }
            complete = file.length() > 0
            return if (complete) file.absolutePath else null
        } finally {
            if (!complete) file.delete()
        }
    }
}
