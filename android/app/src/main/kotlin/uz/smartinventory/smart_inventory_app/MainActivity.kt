package uz.smartinventory.smart_inventory_app

import android.app.DownloadManager
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "uz.smartinventory.app/updater"
        private const val EVENT_CHANNEL = "uz.smartinventory.app/updater_events"
        private const val PREFS = "app_updater_prefs"
        private const val KEY_DOWNLOAD_ID = "download_id"
        private const val KEY_VERSION_CODE = "download_version_code"
        private const val KEY_SHA256 = "download_sha256"
        private const val KEY_FILE_PATH = "download_file_path"
        private const val KEY_FILE_NAME = "download_file_name"
        private const val KEY_FALLBACK_URL = "download_fallback_url"
        private const val KEY_FALLBACK_TRIED = "download_fallback_tried"
    }

    private lateinit var downloadManager: DownloadManager
    private lateinit var prefs: android.content.SharedPreferences
    private val handler = Handler(Looper.getMainLooper())
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var activeHashTask: Future<*>? = null
    private var eventSink: EventChannel.EventSink? = null
    private var polling = false

    private val pollRunnable = object : Runnable {
        override fun run() {
            if (!polling || isDestroyed || isFinishing) return
            ioExecutor.execute {
                val state = currentStateWithFallback()
                handler.post {
                    if (!polling || isDestroyed || isFinishing) return@post
                    eventSink?.success(state)
                    if (state["stage"] == "completed" || state["stage"] == "failed" || state["stage"] == "idle") {
                        polling = false
                        return@post
                    }
                    handler.postDelayed(this, 600L)
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloadManager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        eventSink = events
                        ioExecutor.execute {
                            val state = currentStateWithFallback()
                            handler.post {
                                if (!isDestroyed && !isFinishing) {
                                    eventSink?.success(state)
                                    startPolling()
                                }
                            }
                        }
                    }

                    override fun onCancel(arguments: Any?) {
                        eventSink = null
                        stopPolling()
                    }
                },
            )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppInfo" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0),
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toLong()
                            }
                            result.success(
                                mapOf(
                                    "versionCode" to versionCode,
                                    "versionName" to (pkgInfo.versionName ?: "1.0.0"),
                                    "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
                                ),
                            )
                        } catch (e: Exception) {
                            result.error("APP_INFO_ERROR", e.message, null)
                        }
                    }

                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "openUnknownSourcesSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "computeFileSha256" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        activeHashTask?.cancel(true)
                        activeHashTask = ioExecutor.submit {
                            try {
                                val digest = MessageDigest.getInstance("SHA-256")
                                val buffer = ByteArray(65536)
                                FileInputStream(File(path)).use { input ->
                                    var read = input.read(buffer)
                                    while (read > 0 && !Thread.currentThread().isInterrupted) {
                                        digest.update(buffer, 0, read)
                                        read = input.read(buffer)
                                    }
                                }
                                if (Thread.currentThread().isInterrupted) return@submit
                                val hex = digest.digest().joinToString("") { "%02x".format(it) }
                                handler.post {
                                    if (!isDestroyed && !isFinishing) {
                                        result.success(hex)
                                    }
                                }
                            } catch (e: Exception) {
                                handler.post {
                                    if (!isDestroyed && !isFinishing) {
                                        result.error("HASH_ERROR", e.message, null)
                                    }
                                }
                            }
                        }
                    }

                    "getUpdateDownloadState" -> {
                        ioExecutor.execute {
                            val state = currentStateWithFallback()
                            handler.post {
                                if (!isDestroyed && !isFinishing) {
                                    result.success(state)
                                }
                            }
                        }
                    }

                    "startUpdateDownload" -> {
                        val url = call.argument<String>("url")
                        val fallbackUrl = call.argument<String>("fallbackUrl")
                        val fileName = call.argument<String>("fileName")
                        val versionCode = call.argument<Int>("versionCode") ?: 0
                        val sha256 = call.argument<String>("sha256")
                        if (url.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing url or fileName", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(
                                enqueueDownload(
                                    url = url,
                                    fallbackUrl = fallbackUrl,
                                    fileName = fileName,
                                    versionCode = versionCode,
                                    sha256 = sha256,
                                    fallbackTried = false,
                                ),
                            )
                        } catch (e: Exception) {
                            result.error("DOWNLOAD_START_ERROR", e.message, null)
                        }
                    }

                    "cancelUpdateDownload" -> {
                        cancelCurrentDownload(deleteFile = true)
                        eventSink?.success(idleState())
                        result.success(true)
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            installApk(File(path))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        stopPolling()
        activeHashTask?.cancel(true)
        activeHashTask = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun startPolling() {
        if (polling) return
        if (prefs.getLong(KEY_DOWNLOAD_ID, -1L) <= 0L) return
        polling = true
        handler.postDelayed(pollRunnable, 300L)
    }

    private fun stopPolling() {
        polling = false
        handler.removeCallbacks(pollRunnable)
    }

    private fun idleState(): Map<String, Any?> = mapOf(
        "stage" to "idle",
        "downloadedBytes" to 0L,
        "totalBytes" to 0L,
        "versionCode" to 0,
        "path" to null,
        "sha256" to null,
        "error" to null,
    )

    private fun state(
        stage: String,
        downloadedBytes: Long,
        totalBytes: Long,
        versionCode: Int,
        path: String?,
        sha256: String?,
        error: String?,
    ): Map<String, Any?> = mapOf(
        "stage" to stage,
        "downloadedBytes" to downloadedBytes,
        "totalBytes" to totalBytes,
        "versionCode" to versionCode,
        "path" to path,
        "sha256" to sha256,
        "error" to error,
    )

    private fun currentStateWithFallback(): Map<String, Any?> {
        val state = readState()
        if (state["stage"] == "failed" && tryStartFallback()) {
            return readState()
        }
        return state
    }

    private fun readState(): Map<String, Any?> {
        val downloadId = prefs.getLong(KEY_DOWNLOAD_ID, -1L)
        val versionCode = prefs.getInt(KEY_VERSION_CODE, 0)
        val sha256 = prefs.getString(KEY_SHA256, null)
        if (downloadId <= 0L) return idleState()

        val cursor: Cursor = try {
            downloadManager.query(DownloadManager.Query().setFilterById(downloadId)) ?: return idleState()
        } catch (e: Exception) {
            return idleState()
        }

        cursor.use {
            if (!it.moveToFirst()) return idleState()
            val statusColumn = it.getColumnIndex(DownloadManager.COLUMN_STATUS)
            if (statusColumn < 0) return idleState()
            val status = it.getInt(statusColumn)
            val downloaded = longColumn(it, DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
            val total = longColumn(it, DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
            val savedPath = prefs.getString(KEY_FILE_PATH, null)

            return when (status) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    val localUri = stringColumn(it, DownloadManager.COLUMN_LOCAL_URI)
                    val path = localUri?.let { parseFilePath(it) } ?: savedPath
                    // The update was already installed and the app restarted:
                    // drop the stale APK instead of asking to install the
                    // version that is currently running.
                    if (versionCode > 0 && versionCode.toLong() <= installedVersionCode()) {
                        if (path != null) {
                            try {
                                File(path).delete()
                            } catch (_: Exception) {
                            }
                        }
                        prefs.edit().clear().apply()
                        idleState()
                    } else {
                        state("completed", downloaded, total, versionCode, path, sha256, null)
                    }
                }
                DownloadManager.STATUS_FAILED -> {
                    val reason = intColumn(it, DownloadManager.COLUMN_REASON)
                    state(
                        "failed",
                        downloaded,
                        total,
                        versionCode,
                        null,
                        sha256,
                        failureMessage(reason),
                    )
                }
                DownloadManager.STATUS_PAUSED -> {
                    val reason = intColumn(it, DownloadManager.COLUMN_REASON)
                    state(
                        "downloading",
                        downloaded,
                        total,
                        versionCode,
                        null,
                        sha256,
                        pausedMessage(reason),
                    )
                }
                DownloadManager.STATUS_PENDING -> state(
                    "downloading", downloaded, total, versionCode, null, sha256, null,
                )
                DownloadManager.STATUS_RUNNING -> state(
                    "downloading", downloaded, total, versionCode, null, sha256, null,
                )
                else -> state("downloading", downloaded, total, versionCode, null, sha256, null)
            }
        }
    }

    private fun longColumn(cursor: Cursor, name: String): Long {
        val index = cursor.getColumnIndex(name)
        return if (index >= 0) cursor.getLong(index) else 0L
    }

    private fun intColumn(cursor: Cursor, name: String): Int {
        val index = cursor.getColumnIndex(name)
        return if (index >= 0) cursor.getInt(index) else 0
    }

    private fun stringColumn(cursor: Cursor, name: String): String? {
        val index = cursor.getColumnIndex(name)
        return if (index >= 0) cursor.getString(index) else null
    }

    private fun parseFilePath(raw: String): String? {
        return try {
            val uri = Uri.parse(raw)
            if (uri.scheme == "file") uri.path else null
        } catch (_: Exception) {
            null
        }
    }

    private fun installedVersionCode(): Long {
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (_: Exception) {
            0L
        }
    }

    private fun enqueueDownload(
        url: String,
        fallbackUrl: String?,
        fileName: String,
        versionCode: Int,
        sha256: String?,
        fallbackTried: Boolean,
    ): Map<String, Any?> {
        cancelCurrentDownload(deleteFile = true)

        val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        if (!dir.exists()) dir.mkdirs()
        val destination = File(dir, safeName)
        if (destination.exists()) destination.delete()

        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle("Smart Ombor yangilanmoqda")
            .setDescription("Yangi versiya yuklanmoqda...")
            .setNotificationVisibility(
                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
            )
            .setMimeType("application/vnd.android.package-archive")
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(true)
            .setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, safeName)

        val downloadId = downloadManager.enqueue(request)
        prefs.edit()
            .putLong(KEY_DOWNLOAD_ID, downloadId)
            .putInt(KEY_VERSION_CODE, versionCode)
            .putString(KEY_SHA256, sha256)
            .putString(KEY_FILE_PATH, destination.absolutePath)
            .putString(KEY_FILE_NAME, safeName)
            .putString(KEY_FALLBACK_URL, fallbackUrl)
            .putBoolean(KEY_FALLBACK_TRIED, fallbackTried)
            .apply()

        startPolling()
        return readState()
    }

    /** If the direct/CDN URL failed, transparently retry through the API proxy. */
    private fun tryStartFallback(): Boolean {
        if (prefs.getBoolean(KEY_FALLBACK_TRIED, true)) return false
        val fallbackUrl = prefs.getString(KEY_FALLBACK_URL, null) ?: return false
        val fileName = prefs.getString(KEY_FILE_NAME, null) ?: return false
        val versionCode = prefs.getInt(KEY_VERSION_CODE, 0)
        val sha256 = prefs.getString(KEY_SHA256, null)
        prefs.edit().putBoolean(KEY_FALLBACK_TRIED, true).apply()
        return try {
            enqueueDownload(
                url = fallbackUrl,
                fallbackUrl = null,
                fileName = fileName,
                versionCode = versionCode,
                sha256 = sha256,
                fallbackTried = true,
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun cancelCurrentDownload(deleteFile: Boolean) {
        stopPolling()
        val downloadId = prefs.getLong(KEY_DOWNLOAD_ID, -1L)
        if (downloadId > 0L) {
            try {
                downloadManager.remove(downloadId)
            } catch (_: Exception) {
            }
        }
        if (deleteFile) {
            prefs.getString(KEY_FILE_PATH, null)?.let { path ->
                try {
                    val file = File(path)
                    if (file.exists()) file.delete()
                } catch (_: Exception) {
                }
            }
        }
        prefs.edit()
            .remove(KEY_DOWNLOAD_ID)
            .remove(KEY_VERSION_CODE)
            .remove(KEY_SHA256)
            .remove(KEY_FILE_PATH)
            .remove(KEY_FILE_NAME)
            .remove(KEY_FALLBACK_URL)
            .remove(KEY_FALLBACK_TRIED)
            .apply()
    }

    private fun pausedMessage(reason: Int): String {
        return when (reason) {
            DownloadManager.PAUSED_WAITING_FOR_NETWORK -> "Internet kutilmoqda..."
            DownloadManager.PAUSED_WAITING_TO_RETRY -> "Qayta ulanilmoqda..."
            DownloadManager.PAUSED_QUEUED_FOR_WIFI -> "Wi-Fi tarmog'i kutilmoqda..."
            else -> "Yuklab olish vaqtincha to'xtatilgan"
        }
    }

    private fun failureMessage(reason: Int): String {
        return when (reason) {
            DownloadManager.ERROR_INSUFFICIENT_SPACE -> "Telefonda bo'sh joy yetarli emas"
            DownloadManager.ERROR_FILE_ERROR -> "Faylni saqlashda xatolik yuz berdi"
            DownloadManager.ERROR_HTTP_DATA_ERROR -> "Internet aloqasi uzildi"
            DownloadManager.ERROR_TOO_MANY_REDIRECTS -> "Server manzili o'zgardi"
            DownloadManager.ERROR_UNHANDLED_HTTP_CODE -> "Server xatolik qaytardi"
            DownloadManager.ERROR_CANNOT_RESUME -> "Yuklashni davom ettirib bo'lmadi"
            else -> "Yuklab olishda xatolik yuz berdi (kod $reason)"
        }
    }

    private fun installApk(file: File) {
        if (!file.exists() || file.length() <= 0L) {
            throw IllegalStateException("Yuklangan APK fayl topilmadi")
        }
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file,
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }
}
