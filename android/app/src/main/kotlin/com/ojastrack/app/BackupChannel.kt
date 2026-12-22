package com.ojastrack.app

import android.app.Activity
import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.BaseColumns
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Copies a backup or an export into Downloads/OjasTrack, where it stays when
 * the app is uninstalled (the app's own folder goes with it). Uses
 * MediaStore, which needs no storage permission on Android 10 and later;
 * older phones answer "unsupported" and the app opens the share sheet
 * instead. The copy runs off the main thread, so a large backup never
 * freezes the screen.
 */
class BackupChannel(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.ojastrack.app/backups").setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> save(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val name = call.argument<String>("name")
        val mime = call.argument<String>("mime") ?: "application/zip"
        if (path == null || name == null) {
            result.error("bad_args", "A path and a name are needed", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported", "Saving to Downloads needs Android 10 or later", null)
            return
        }
        worker.execute {
            try {
                val shown = saveToDownloads(File(path), name, mime)
                activity.runOnUiThread { result.success(shown) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("failed", e.message, null) }
            }
        }
    }

    /**
     * Copies [source] into Downloads/OjasTrack as [name], or as "name (2)"
     * when that is taken, and returns where it went as people see it:
     * "Downloads/OjasTrack/<name>". The entry stays pending (hidden) until
     * the copy is complete, and is removed again if the copy fails.
     */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToDownloads(source: File, name: String, mime: String): String {
        val resolver = activity.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, freeName(name))
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, FOLDER)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Downloads is not available")
        try {
            val out = resolver.openOutputStream(uri) ?: throw IOException("Could not write to Downloads")
            out.use { sink -> source.inputStream().use { it.copyTo(sink) } }
            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            resolver.update(uri, done, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // Android may have picked another name if one was taken.
        return "Downloads/OjasTrack/${displayName(uri) ?: name}"
    }

    /** [name], or "name (2).zip" and so on when this app already saved one by that name. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun freeName(name: String): String {
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val ending = if (dot > 0) name.substring(dot) else ""
        var candidate = name
        var n = 2
        while (taken(candidate) && n < 100) {
            candidate = "$base ($n)$ending"
            n++
        }
        return candidate
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun taken(name: String): Boolean =
        activity.contentResolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            arrayOf(BaseColumns._ID),
            "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
            arrayOf("$FOLDER/", name),
            null,
        )?.use { it.count > 0 } ?: false

    private fun displayName(uri: Uri): String? =
        activity.contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }

    private companion object {
        /** "Download/OjasTrack": the public Downloads folder, in a folder of the app's own. */
        val FOLDER = "${Environment.DIRECTORY_DOWNLOADS}/OjasTrack"

        /** One copy at a time, shared by every screen the app opens. */
        val worker = Executors.newSingleThreadExecutor()
    }
}
