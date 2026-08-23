package com.noehassiel.plugins.filepicker

import android.content.Intent
import androidx.fragment.app.FragmentActivity
import com.nativephp.mobile.bridge.BridgeFunction
import com.nativephp.mobile.bridge.BridgeResponse

object FilePickerFunctions {

    /**
     * Present the Storage Access Framework document picker.
     *
     * Parameters:
     * - multiple: Boolean (default true) — allow multi-selection
     * - types: List<String> (default any) — MIME types, e.g. "application/pdf"
     *
     * Returns: { presented: Boolean }. Selection arrives via the
     * Noehassiel\FilePicker\Events\FilesPicked / FilePickerCancelled events,
     * dispatched by the transparent FilePickerActivity that hosts the SAF
     * round-trip (bridge functions cannot receive onActivityResult).
     */
    class Open(private val activity: FragmentActivity) : BridgeFunction {
        override fun execute(parameters: Map<String, Any>): Map<String, Any> {
            val multiple = parameters["multiple"] as? Boolean ?: true

            @Suppress("UNCHECKED_CAST")
            val types = (parameters["types"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()

            val intent = Intent(activity, FilePickerActivity::class.java).apply {
                putExtra(FilePickerActivity.EXTRA_MULTIPLE, multiple)
                putExtra(FilePickerActivity.EXTRA_TYPES, types.toTypedArray())
            }

            activity.startActivity(intent)

            return BridgeResponse.success(mapOf("presented" to true))
        }
    }
}
