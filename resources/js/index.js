/**
 * noehassiel/filepicker — JavaScript bridge for Inertia (Vue/React) apps.
 *
 * Livewire and NativeComponent screens should use the PHP facade instead
 * (`Noehassiel\FilePicker\Facades\FilePicker`); this exists so SPA
 * frontends can reach the same bridge function without a round trip
 * through a Livewire component.
 */

const BRIDGE_URL = '/_native/api/call';

async function bridgeCall(method, params = {}) {
    const response = await fetch(BRIDGE_URL, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            'X-CSRF-TOKEN': document.querySelector('meta[name="csrf-token"]')?.content || '',
        },
        body: JSON.stringify({ method, params }),
    });

    const result = await response.json();

    if (result.status === 'error') {
        throw new Error(result.message || 'Native call failed');
    }

    return result.data?.data !== undefined ? result.data.data : result.data;
}

/**
 * Present the system document picker.
 *
 * Asynchronous: this resolves once the picker has been PRESENTED, not once
 * the user has chosen. The chosen files arrive as a FilesPicked event, and
 * a dismissal as FilePickerCancelled — listen for both.
 *
 * @param {{multiple?: boolean, types?: string[]}} options
 *        multiple — allow more than one file (default true)
 *        types    — UTIs (iOS) / MIME types (Android); omit for any file
 */
export async function open(options = {}) {
    return bridgeCall('FilePicker.Open', options);
}

/** Event names, so callers never hardcode the namespaced string. */
export const Events = {
    FilesPicked: 'Noehassiel\\FilePicker\\Events\\FilesPicked',
    FilePickerCancelled: 'Noehassiel\\FilePicker\\Events\\FilePickerCancelled',
};

/**
 * Open the camera for a single photo. iOS only — on Android use
 * nativephp/mobile-camera, which is unaffected by the presentation bug
 * these work around (NativePHP/mobile-camera#11).
 *
 * The photo arrives on the same FilesPicked event as a picked document.
 */
export async function capturePhoto() {
    return bridgeCall('FilePicker.CapturePhoto');
}

/**
 * Open the photo library. iOS only, same reason as capturePhoto().
 *
 * @param {{multiple?: boolean, maxItems?: number, mediaType?: 'images'|'videos'|'all'}} options
 */
export async function pickMedia(options = {}) {
    return bridgeCall('FilePicker.PickMedia', {
        multiple: options.multiple ?? true,
        maxItems: options.maxItems ?? 10,
        mediaType: options.mediaType ?? 'images',
    });
}

export const FilePicker = { open, capturePhoto, pickMedia };

export default FilePicker;
