package io.github.finngrndl.aquarecover

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Creates, opens, reads and writes one document the user chose, on the
 * `aqua_recover/sync_file` channel.
 *
 * The document is reached through the Storage Access Framework, so it can live
 * in Google Drive, OneDrive or any other app that offers documents. Access is
 * granted for this one document and kept across restarts.
 */
class SyncFileBridge private constructor(private val activity: Activity) {
    /** Drive apps may download first, so nothing here runs on the main thread. */
    private val executor = Executors.newSingleThreadExecutor()
    private var pendingResult: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val token = call.argument<String>("token")
        when (call.method) {
            "create" -> {
                val name = call.argument<String>("name")
                if (name == null || bytes == null) return badArguments(result)
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).putExtra(Intent.EXTRA_TITLE, name)
                choose(intent, REQUEST_CREATE, bytes, result)
            }
            "open" -> choose(Intent(Intent.ACTION_OPEN_DOCUMENT), REQUEST_OPEN, null, result)
            "read" -> {
                if (token == null) return badArguments(result)
                run(result) { read(Uri.parse(token)) }
            }
            "write" -> {
                if (token == null || bytes == null) return badArguments(result)
                run(result) {
                    write(Uri.parse(token), bytes)
                    null
                }
            }
            "forget" -> {
                if (token == null) return badArguments(result)
                try {
                    activity.contentResolver.releasePersistableUriPermission(Uri.parse(token), ACCESS)
                } catch (_: SecurityException) {
                    // Not granted any more.
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun badArguments(result: MethodChannel.Result) =
        result.error("BAD_ARGS", "Required arguments are missing.", null)

    private fun run(result: MethodChannel.Result, work: () -> Any?) {
        executor.execute {
            try {
                val reply = work()
                activity.runOnUiThread { result.success(reply) }
            } catch (error: Exception) {
                activity.runOnUiThread { result.error("SYNC_FILE", error.message, null) }
            }
        }
    }

    private fun choose(intent: Intent, request: Int, bytes: ByteArray?, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "A file dialog is already open.", null)
            return
        }
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        // Other apps do not know the app's file type; the content is checked.
        intent.type = if (request == REQUEST_CREATE) "application/octet-stream" else "*/*"
        intent.addFlags(ACCESS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        pendingResult = result
        pendingBytes = bytes
        try {
            activity.startActivityForResult(intent, request)
        } catch (error: ActivityNotFoundException) {
            pendingResult = null
            pendingBytes = null
            result.error("SYNC_FILE", error.message, null)
        }
    }

    /** Returns whether the result belonged to this bridge. */
    fun onActivityResult(request: Int, resultCode: Int, data: Intent?): Boolean {
        if (request != REQUEST_CREATE && request != REQUEST_OPEN) return false
        val result = pendingResult ?: return true
        val bytes = pendingBytes
        pendingResult = null
        pendingBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        run(result) {
            activity.contentResolver.takePersistableUriPermission(uri, ACCESS)
            if (bytes != null) write(uri, bytes)
            mapOf("token" to uri.toString(), "name" to displayName(uri))
        }
        return true
    }

    private fun read(uri: Uri): ByteArray =
        activity.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw IOException("The document cannot be opened.")

    private fun write(uri: Uri, bytes: ByteArray) {
        // "t" cuts off what a longer, older version had after the end.
        val stream = activity.contentResolver.openOutputStream(uri, "wt")
            ?: throw IOException("The document cannot be opened.")
        stream.use { it.write(bytes) }
    }

    private fun displayName(uri: Uri): String? =
        activity.contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }

    fun dispose() = executor.shutdown()

    companion object {
        private const val CHANNEL = "aqua_recover/sync_file"
        private const val REQUEST_CREATE = 0x5A01
        private const val REQUEST_OPEN = 0x5A02
        private const val ACCESS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION

        fun register(activity: Activity, messenger: BinaryMessenger): SyncFileBridge {
            val bridge = SyncFileBridge(activity)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(bridge::handle)
            return bridge
        }
    }
}
