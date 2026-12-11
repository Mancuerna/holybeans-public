package com.caffeinateddev.holybeans

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Answers the "holybeans/import-folder" channel: picking another app's
 * export folder (such as BeanConqueror's "Full export to directory"),
 * listing its files and reading them one at a time. Read only: nothing in
 * the folder is ever written, and access lasts only while the app runs.
 */
class ExportFolderBridge(private val activity: Activity) {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null
    private enum class Picker { FOLDER, JSON, EXPORT, ATTACHMENTS }
    private var picker = Picker.FOLDER
    private val resolver get() = activity.contentResolver

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result, Picker.FOLDER)
            "pickDocument" -> pick(result,
                if (call.argument<Boolean>("allowZip") == true) Picker.EXPORT else Picker.JSON)
            "pickAttachments" -> pick(result, Picker.ATTACHMENTS)
            "copyDocument" -> background(result) {
                val uri = Uri.parse(call.argument<String>("uri")!!)
                val target = java.io.File(call.argument<String>("path")!!)
                val stream = resolver.openInputStream(uri) ?: error("Could not read document")
                stream.use { input -> target.outputStream().use { input.copyTo(it) } }
                null
            }
            "list" -> background(result) {
                val tree = Uri.parse(call.argument<String>("uri")!!)
                files(tree, DocumentsContract.getTreeDocumentId(tree), "", 0)
            }
            "read" -> background(result) {
                val uri = Uri.parse(call.argument<String>("uri")!!)
                resolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: error("Could not read $uri")
            }
            else -> result.notImplemented()
        }
    }

    /** True when the result belonged to this folder picker. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_EXPORT) return false
        val result = pendingPick ?: return true
        pendingPick = null
        if (picker == Picker.ATTACHMENTS && resultCode == Activity.RESULT_OK && data != null) {
            val clips = data.clipData
            val uris = if (clips == null) listOfNotNull(data.data)
                else (0 until clips.itemCount).mapNotNull { clips.getItemAt(it).uri }
            background(result) {
                uris.map { uri ->
                    val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null }
                    mapOf("uri" to uri.toString(), "name" to (name ?: uri.lastPathSegment.orEmpty()))
                }
            }
            return true
        }
        val uri = data?.data
        result.success(if (resultCode == Activity.RESULT_OK && uri != null) uri.toString() else null)
        return true
    }

    fun dispose() {
        io.shutdown()
    }

    private fun pick(result: MethodChannel.Result, mode: Picker) {
        if (pendingPick != null) {
            result.error("busy", "A folder is already being picked", null)
            return
        }
        val intent = if (mode != Picker.FOLDER) {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (mode == Picker.JSON) "application/json" else "*/*"
                if (mode == Picker.ATTACHMENTS) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                if (mode != Picker.JSON) {
                    val types = mutableListOf("application/json", "application/zip", "application/x-zip-compressed")
                    if (mode == Picker.ATTACHMENTS) types.add("image/*")
                    putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                }
            }
        } else Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            picker = mode
            pendingPick = result
            activity.startActivityForResult(intent, PICK_EXPORT)
        } catch (error: ActivityNotFoundException) {
            pendingPick = null
            result.error("unavailable", error.message, null)
        }
    }

    /**
     * Every file under the folder [parentId], with its path from the picked
     * folder, its document URI and size. Subfolders are walked a few levels
     * down, enough for an export's "brews" folder.
     */
    private fun files(tree: Uri, parentId: String, prefix: String, depth: Int): List<Map<String, Any>> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )
        val found = mutableListOf<Map<String, Any>>()
        resolver.query(uri, columns, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                val path = "$prefix${cursor.getString(1) ?: id}"
                if (cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (depth < MAX_DEPTH) found += files(tree, id, "$path/", depth + 1)
                } else {
                    found += mapOf(
                        "path" to path,
                        "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                        "size" to (if (cursor.isNull(3)) 0L else cursor.getLong(3)),
                    )
                }
            }
        }
        return found
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post { result.error("failed", error.message, null) }
            }
        }
    }

    companion object {
        private const val PICK_EXPORT = 4108
        private const val MAX_DEPTH = 2
    }
}
