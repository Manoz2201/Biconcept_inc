package com.example.biconcept

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class MainActivity : FlutterActivity() {
    private val exportChannel = "com.example.biconcept/export"
    private val callerIdChannel = "com.example.biconcept/caller_id"
    private val shareChannel = "com.example.biconcept/incoming_share"
    private val shareEventsChannel = "com.example.biconcept/incoming_share_events"
    private val saveBackup = 4101
    private val pickBackup = 4102
    private val callerIdPermissions = 4103
    private var pendingResult: MethodChannel.Result? = null
    private var pendingBackupFile: File? = null
    private var pendingCallerIdResult: MethodChannel.Result? = null
    private var shareSink: EventChannel.EventSink? = null
    private var pendingShare: List<Map<String, String>>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "takePending" -> {
                        val pending = pendingShare
                        pendingShare = null
                        result.success(pending)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, shareEventsChannel)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                        shareSink = events
                    }

                    override fun onCancel(arguments: Any?) {
                        shareSink = null
                    }
                },
            )
        captureShare(intent)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, callerIdChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(callerIdStatus())
                    "setEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") == true
                        if (!enabled) {
                            CallerIdStore.setEnabled(this, false)
                            CallerIdOverlay.hide(this)
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        enableCallerId(result)
                    }
                    "updateDirectory" -> {
                        val entries = call.argument<List<Any>>("entries") ?: emptyList()
                        CallerIdStore.setDirectoryJson(this, directoryJson(entries))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, exportChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mime") ?: "*/*"
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            shareFile(path, mime)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("share_failed", error.message, null)
                        }
                    }
                    "dialPhone" -> {
                        val number = call.argument<String>("number")
                        if (number.isNullOrBlank()) {
                            result.error("bad_args", "Missing number", null)
                            return@setMethodCallHandler
                        }
                        try {
                            dialPhone(number)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("dial_failed", error.message, null)
                        }
                    }
                    "saveBackupCsv" -> {
                        val path = call.argument<String>("path")
                        val fileName = call.argument<String>("fileName") ?: "biconcept-backup.csv"
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        saveBackupCsv(path, fileName, result)
                    }
                    "pickBackupCsv" -> pickBackupCsv(result)
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("bad_args", "Missing url", null)
                            return@setMethodCallHandler
                        }
                        try {
                            openUrl(url)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("open_failed", error.message, null)
                        }
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            installApk(path, result)
                        } catch (error: Exception) {
                            result.error("install_failed", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureShare(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val result = pendingResult ?: return
        pendingResult = null
        if (resultCode != RESULT_OK) {
            pendingBackupFile = null
            result.success(null)
            return
        }
        try {
            when (requestCode) {
                saveBackup -> {
                    val uri = data?.data
                    val source = pendingBackupFile
                    pendingBackupFile = null
                    if (uri != null && source != null) {
                        contentResolver.openOutputStream(uri)?.use { output ->
                            source.inputStream().use { input -> input.copyTo(output) }
                        }
                    }
                    result.success(source?.absolutePath)
                }
                pickBackup -> {
                    val uri = data?.data ?: throw IllegalArgumentException("No file selected")
                    val dest = File(cacheDir, "biconcept-restore.csv")
                    contentResolver.openInputStream(uri)?.use { input ->
                        dest.outputStream().use { output -> input.copyTo(output) }
                    } ?: throw IllegalArgumentException("Could not read backup file")
                    result.success(dest.absolutePath)
                }
                else -> result.success(null)
            }
        } catch (error: Exception) {
            pendingBackupFile = null
            result.error("backup_failed", error.message, null)
        }
    }

    private fun saveBackupCsv(path: String, fileName: String, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("busy", "Another file picker is open", null)
            return
        }
        pendingBackupFile = File(path)
        pendingResult = result
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "text/csv"
                putExtra(Intent.EXTRA_TITLE, fileName)
            }
            startActivityForResult(intent, saveBackup)
        } catch (error: Exception) {
            pendingResult = null
            pendingBackupFile = null
            result.success(File(path).absolutePath)
        }
    }

    private fun pickBackupCsv(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("busy", "Another file picker is open", null)
            return
        }
        pendingResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/csv")
                )
            }
            startActivityForResult(intent, pickBackup)
        } catch (error: Exception) {
            pendingResult = null
            result.error("picker_failed", error.message, null)
        }
    }

    private fun openUrl(url: String) {
        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

    private fun installApk(path: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ),
            )
            result.error(
                "need_install_permission",
                "Allow BiConcept to install updates, then tap Download and install again.",
                null,
            )
            return
        }
        val source = File(path)
        if (!source.exists()) {
            result.error("missing_file", "Update file was not found", null)
            return
        }
        val shared = File(cacheDir, source.name)
        source.copyTo(shared, overwrite = true)
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shared)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        result.success(true)
    }

    private fun dialPhone(number: String) {
        val intent = Intent(Intent.ACTION_DIAL).apply {
            data = Uri.parse("tel:$number")
        }
        startActivity(intent)
    }

    private fun shareFile(path: String, mime: String) {
        val source = File(path)
        if (!source.exists()) {
            throw IllegalArgumentException("File not found")
        }
        val shared = File(cacheDir, source.name)
        source.copyTo(shared, overwrite = true)
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shared)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, "Share estimate"))
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != callerIdPermissions) return
        val result = pendingCallerIdResult ?: return
        pendingCallerIdResult = null
        val granted = hasPhonePermissions()
        if (granted) {
            CallerIdStore.setEnabled(this, true)
            requestOverlayPermission()
        } else {
            CallerIdStore.setEnabled(this, false)
        }
        result.success(granted)
    }

    private fun enableCallerId(result: MethodChannel.Result) {
        if (hasPhonePermissions()) {
            CallerIdStore.setEnabled(this, true)
            requestOverlayPermission()
            result.success(true)
            return
        }
        if (pendingCallerIdResult != null) {
            result.error("busy", "Permission request already open", null)
            return
        }
        pendingCallerIdResult = result
        ActivityCompat.requestPermissions(this, callerIdPermissionList(), callerIdPermissions)
    }

    private fun callerIdStatus(): Map<String, Any> = mapOf(
        "enabled" to CallerIdStore.isEnabled(this),
        "hasPhonePermission" to hasPhonePermissions(),
        "hasOverlayPermission" to CallerIdOverlay.canDraw(this),
        "clientCount" to CallerIdStore.clientCount(this),
    )

    private fun hasPhonePermissions(): Boolean {
        return callerIdPermissionList().all { permission ->
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun callerIdPermissionList(): Array<String> {
        val permissions = mutableListOf(
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.READ_CALL_LOG,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            permissions.add(Manifest.permission.READ_PHONE_NUMBERS)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            permissions.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        return permissions.toTypedArray()
    }

    private fun requestOverlayPermission() {
        if (CallerIdOverlay.canDraw(this)) return
        startActivity(
            Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName"),
            ),
        )
    }

    private fun captureShare(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND &&
            action != Intent.ACTION_SEND_MULTIPLE &&
            action != Intent.ACTION_VIEW
        ) {
            return
        }
        if (action == Intent.ACTION_VIEW) {
            val scheme = intent.data?.scheme?.lowercase()
            if (scheme == "biconcept" || scheme == "https" || scheme == "http") return
        }
        val files = shareUris(intent).mapNotNull { copyShareUri(it, intent.type) }
        if (files.isEmpty()) return
        val sink = shareSink
        if (sink != null) {
            sink.success(files)
        } else {
            pendingShare = files
        }
    }

    private fun shareUris(intent: Intent): List<Uri> {
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                extraUri(intent, Intent.EXTRA_STREAM)?.let(uris::add)
                intent.data?.let { if (!uris.contains(it)) uris.add(it) }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                extraUriList(intent, Intent.EXTRA_STREAM)?.let(uris::addAll)
            }
            Intent.ACTION_VIEW -> intent.data?.let(uris::add)
        }
        return uris
    }

    private fun extraUri(intent: Intent, key: String): Uri? {
        return if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(key)
        }
    }

    private fun extraUriList(intent: Intent, key: String): ArrayList<Uri>? {
        return if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra(key)
        }
    }

    private fun copyShareUri(uri: Uri, intentMime: String?): Map<String, String>? {
        return try {
            val name = displayName(uri)
            val mime = contentResolver.getType(uri) ?: intentMime ?: mimeFromName(name)
            val folder = File(cacheDir, "incoming")
            if (!folder.exists()) folder.mkdirs()
            val dest = File(folder, safeFileName(name))
            contentResolver.openInputStream(uri)?.use { input ->
                dest.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            if (!dest.exists() || dest.length() == 0L) return null
            mapOf(
                "path" to dest.absolutePath,
                "name" to name,
                "mime" to mime,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) {
                    val value = cursor.getString(index)
                    if (!value.isNullOrBlank()) return value
                }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "shared-file"
    }

    private fun safeFileName(name: String): String {
        val cleaned = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
        return if (cleaned.isEmpty()) "shared-file" else cleaned
    }

    private fun mimeFromName(name: String): String {
        val lower = name.lowercase()
        return when {
            lower.endsWith(".pdf") -> "application/pdf"
            lower.endsWith(".docx") -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            lower.endsWith(".doc") -> "application/msword"
            lower.endsWith(".xlsx") -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            lower.endsWith(".xls") -> "application/vnd.ms-excel"
            lower.endsWith(".csv") -> "text/csv"
            else -> "*/*"
        }
    }

    private fun directoryJson(entries: List<Any>): String {
        val array = JSONArray()
        for (entry in entries) {
            val map = entry as? Map<*, *> ?: continue
            val keys = JSONArray()
            val rawKeys = map["keys"]
            if (rawKeys is List<*>) {
                for (key in rawKeys) {
                    if (key != null) keys.put(key.toString())
                }
            }
            val row = JSONObject()
            row.put("keys", keys)
            row.put("name", map["name"]?.toString() ?: "")
            row.put("project", map["project"]?.toString() ?: "")
            array.put(row)
        }
        return array.toString()
    }
}
