<?php

namespace Noehassiel\FilePicker;

/**
 * Native document picker, camera capture and photo-library selection.
 *
 * Every method presents and returns immediately; what the user chose
 * arrives asynchronously as ONE event shape — FilesPicked, carrying
 * `files: [{path, name, mimeType, size}]` with paths already copied into
 * app-local storage — or FilePickerCancelled. A photograph is a file, so a
 * consumer needs a single listener regardless of where the file came from.
 *
 * capturePhoto() and pickMedia() are **iOS only**. They exist because
 * nativephp/mobile-camera presents on the bare `rootViewController`, which
 * UIKit ignores when something is already presented — so its pickers do
 * nothing when opened from a bottom sheet (NativePHP/mobile-camera#11).
 * These present on the topmost controller instead. Android's camera goes
 * through Activity result launchers and never had the problem, so use
 * nativephp/mobile-camera there rather than duplicating working code.
 */
class FilePicker
{
    /**
     * @param  bool  $multiple  Allow selecting more than one file.
     * @param  list<string>  $types  UTIs (iOS) / MIME types (Android).
     *                               Empty = any file type.
     */
    public function open(bool $multiple = true, array $types = []): bool
    {
        if (! function_exists('nativephp_call')) {
            return false;
        }

        $result = nativephp_call('FilePicker.Open', json_encode([
            'multiple' => $multiple,
            'types' => $types,
        ]));

        if (! $result) {
            return false;
        }

        $decoded = json_decode($result, true);

        return (bool) ($decoded['data']['presented'] ?? false);
    }

    /**
     * Open the camera for a single photo. iOS only — see the class docblock.
     *
     * @return bool whether the camera was presented; false also covers "this
     *              device has no camera" (a simulator), which the caller
     *              should surface rather than leaving the screen inert
     */
    public function capturePhoto(): bool
    {
        return $this->call('FilePicker.CapturePhoto', []);
    }

    /**
     * Open the photo library. iOS only — see the class docblock.
     *
     * @param  bool  $multiple  Allow selecting more than one item.
     * @param  int  $maxItems  Cap when $multiple; 0 = unlimited.
     * @param  string  $mediaType  'images', 'videos' or 'all'.
     */
    public function pickMedia(bool $multiple = true, int $maxItems = 10, string $mediaType = 'images'): bool
    {
        return $this->call('FilePicker.PickMedia', [
            'multiple' => $multiple,
            'maxItems' => $maxItems,
            'mediaType' => $mediaType,
        ]);
    }

    /**
     * Let the user paste images and files into text fields. iOS only.
     *
     * While on, the text field's Paste (or ⌘V) sends the clipboard's images
     * and files as a FilesPasted event instead of pasting text; a clipboard
     * holding only text pastes as usual. Turn it on when a screen with a
     * composer mounts and off when it unmounts, so other screens' fields keep
     * plain paste.
     */
    public function acceptPaste(bool $enabled = true): bool
    {
        if (! function_exists('nativephp_call')) {
            return false;
        }

        $result = nativephp_call('FilePicker.AcceptPaste', json_encode(['enabled' => $enabled]));

        return (bool) (json_decode((string) $result, true)['data']['enabled'] ?? false);
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    private function call(string $method, array $payload): bool
    {
        if (! function_exists('nativephp_call')) {
            return false;
        }

        $result = nativephp_call($method, json_encode($payload));

        if (! $result) {
            return false;
        }

        $decoded = json_decode($result, true);

        return (bool) ($decoded['data']['presented'] ?? false);
    }
}
