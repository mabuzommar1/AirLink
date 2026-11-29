package app.airlink.airlink

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private data class Entry(
        val id: String, val name: String, val size: Long, val category: String?,
        val uri: Uri? = null, val file: File? = null, val packageName: String? = null
    )
    private val entries = LinkedHashMap<String, Entry>()
    private val io = Executors.newSingleThreadExecutor()
    private var permissionReply: MethodChannel.Result? = null
    private var firebaseBridge: FirebaseBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        firebaseBridge = FirebaseBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.airlink.airlink/picker")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestAccess" -> requestAccess(result)
                    "list" -> background(result) { listEntries() }
                    "icon" -> background(result) { appIcon(call.arguments as? String) }
                    "prepare" -> {
                        val ids = call.arguments as? List<*>
                        if (ids == null || ids.any { it !is String } || ids.size > 10000) {
                            result.error("PICKER", "Invalid selection", null)
                        } else {
                            background(result) { prepare(ids.filterIsInstance<String>()) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestAccess(result: MethodChannel.Result) {
        if (permissionReply != null) {
            result.error("PICKER", "Permission request already open", null)
            return
        }
        val permissions = when {
            Build.VERSION.SDK_INT >= 34 -> arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.READ_MEDIA_AUDIO, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
            )
            Build.VERSION.SDK_INT >= 33 -> arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.READ_MEDIA_AUDIO
            )
            else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (permissions.isEmpty()) { result.success(null); return }
        permissionReply = result
        requestPermissions(permissions.toTypedArray(), 991)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        firebaseBridge?.onPermissionResult(requestCode, grantResults)
        if (requestCode == 991) {
            permissionReply?.success(null)
            permissionReply = null
        }
    }

    private fun background(result: MethodChannel.Result, task: () -> Any) {
        io.execute {
            try {
                val value = task()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("PICKER", e.message ?: "Files unavailable", null) }
            }
        }
    }

    private fun listEntries(): List<Map<String, Any?>> {
        entries.clear()
        val all = MediaStore.Files.getContentUri("external")
        val cols = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.MIME_TYPE, MediaStore.MediaColumns.SIZE)
        try {
            contentResolver.query(all, cols, null, null, "${MediaStore.MediaColumns.DATE_MODIFIED} DESC")?.use { cursor ->
                while (cursor.moveToNext() && entries.size < 10000) {
                    val name = cursor.getString(1) ?: continue
                    val mime = cursor.getString(2) ?: ""
                    val size = cursor.getLong(3)
                    if (name.isEmpty() || size <= 0L) continue
                    val collection = when {
                        mime.startsWith("image/") -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                        mime.startsWith("video/") -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                        mime.startsWith("audio/") -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                        else -> all
                    }
                    val kind = when {
                        mime.startsWith("image/") -> "photos"
                        mime.startsWith("video/") -> "videos"
                        mime.startsWith("audio/") -> "music"
                        else -> null
                    }
                    val uri = ContentUris.withAppendedId(collection, cursor.getLong(0))
                    val id = uri.toString()
                    entries[id] = Entry(id, name, size, kind, uri = uri)
                }
            }
        } catch (_: SecurityException) {
            // User declined media access; app APKs and explicit file import remain available.
        }
        val launch = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        for (info in packageManager.queryIntentActivities(launch, 0)) {
            val app = info.activityInfo.applicationInfo
            if (!app.splitSourceDirs.isNullOrEmpty()) continue
            val file = File(app.sourceDir)
            if (!file.canRead() || file.length() <= 0) continue
            val id = "app:${app.packageName}"
            entries[id] = Entry(id, app.loadLabel(packageManager).toString() + ".apk",
                file.length(), "apps", file = file, packageName = app.packageName)
        }
        return entries.values.map { mapOf("id" to it.id, "name" to it.name, "size" to it.size, "category" to it.category) }
    }

    private fun appIcon(id: String?): ByteArray {
        val appPackage = id?.let { entries[it]?.packageName } ?: return byteArrayOf()
        val drawable = packageManager.getApplicationIcon(appPackage)
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        return try {
            drawable.setBounds(0, 0, 96, 96)
            drawable.draw(Canvas(bitmap))
            ByteArrayOutputStream().use { output ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
                output.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun prepare(ids: List<String>): List<Map<String, String>> {
        val selected = ids.distinct().map { entries[it] ?: throw IOException("Selection changed; refresh files") }
        if (selected.isEmpty()) return emptyList()
        val dir = File(cacheDir, "airlink_picker/${UUID.randomUUID()}")
        if (!dir.mkdirs()) throw IOException("Storage unavailable")
        try {
            var available = dir.usableSpace
            val result = mutableListOf<Map<String, String>>()
            for ((i, entry) in selected.withIndex()) {
                val directlyReadable = entry.file
                if (directlyReadable != null && directlyReadable.canRead()) {
                    result.add(mapOf("id" to entry.id, "path" to directlyReadable.absolutePath))
                    continue
                }
                if (entry.size > available) throw IOException("Insufficient storage")
                val extension = entry.name.substringAfterLast('.', "").take(12).filter { it.isLetterOrDigit() }
                val output = File(dir, if (extension.isEmpty()) "$i" else "$i.$extension")
                val input = entry.uri?.let { contentResolver.openInputStream(it) }
                    ?: throw IOException("Cannot read selected file")
                input.use { source ->
                    output.outputStream().buffered().use { destination -> source.copyTo(destination, 256 * 1024) }
                }
                if (output.length() != entry.size) throw IOException("File size changed during preparation")
                available -= output.length()
                result.add(mapOf("id" to entry.id, "path" to output.absolutePath))
            }
            return result
        } catch (e: Exception) {
            dir.deleteRecursively()
            throw e
        }
    }

    override fun onDestroy() {
        firebaseBridge?.dispose()
        permissionReply?.error("PICKER", "Activity closed", null)
        permissionReply = null
        io.shutdown()
        super.onDestroy()
    }
}
