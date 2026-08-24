package com.noehassiel.plugins.filepicker

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import androidx.appcompat.app.AppCompatActivity
import com.nativephp.mobile.utils.NativeActionCoordinator
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Transparent host for the SAF round-trip. content:// URIs are only valid
 * while the grant lasts, so every pick is copied into app-local storage
 * (filesDir/FilePicker) before the paths are handed to PHP.
 */
class FilePickerActivity : AppCompatActivity() {

    companion object {
        const val EXTRA_MULTIPLE = "multiple"
        const val EXTRA_TYPES = "types"
        private const val REQUEST_PICK = 7841
        private const val EVENT_PICKED = "Noehassiel\\FilePicker\\Events\\FilesPicked"
        private const val EVENT_CANCELLED = "Noehassiel\\FilePicker\\Events\\FilePickerCancelled"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val multiple = intent.getBooleanExtra(EXTRA_MULTIPLE, true)
        val types = intent.getStringArrayExtra(EXTRA_TYPES) ?: emptyArray()

        val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
            if (types.isNotEmpty()) {
                putExtra(Intent.EXTRA_MIME_TYPES, types)
            }
        }

        @Suppress("DEPRECATION")
        startActivityForResult(pick, REQUEST_PICK)
    }

    @Deprecated("SAF round-trip")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode != REQUEST_PICK) {
            return
        }

        if (resultCode != Activity.RESULT_OK || data == null) {
            dispatch(EVENT_CANCELLED, JSONObject())
            finish()
            return
        }

        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                uris.add(clip.getItemAt(i).uri)
            }
        } ?: data.data?.let { uris.add(it) }

        val files = JSONArray()

        for (uri in uris) {
            copyToAppStorage(uri)?.let { files.put(it) }
        }

        dispatch(EVENT_PICKED, JSONObject().put("files", files))
        finish()
    }

    /** Copy a content:// grant into filesDir/FilePicker and describe it. */
    private fun copyToAppStorage(uri: Uri): JSONObject? {
        val (name, size) = queryNameAndSize(uri)
        val dir = File(filesDir, "FilePicker").apply { mkdirs() }
        val target = File(dir, "${UUID.randomUUID()}-$name")

        return try {
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            } ?: return null

            JSONObject().apply {
                put("path", target.absolutePath)
                put("name", name)
                put("mimeType", contentResolver.getType(uri) ?: "application/octet-stream")
                put("size", if (size > 0) size else target.length())
            }
        } catch (e: Exception) {
            target.delete()
            null
        }
    }

    private fun queryNameAndSize(uri: Uri): Pair<String, Long> {
        var name = uri.lastPathSegment ?: "file"
        var size = 0L

        val cursor: Cursor? = contentResolver.query(uri, null, null, null, null)
        cursor?.use {
            if (it.moveToFirst()) {
                val nameIdx = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeIdx = it.getColumnIndex(OpenableColumns.SIZE)
                if (nameIdx >= 0) name = it.getString(nameIdx) ?: name
                if (sizeIdx >= 0) size = it.getLong(sizeIdx)
            }
        }

        return name to size
    }

    private fun dispatch(event: String, payload: JSONObject) {
        Handler(Looper.getMainLooper()).post {
            NativeActionCoordinator.dispatchEvent(this, event, payload.toString())
        }
    }
}
