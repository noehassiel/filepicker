<?php

namespace Noehassiel\FilePicker;

/**
 * Native document picker. open() presents the system picker and returns
 * immediately; the selection arrives asynchronously as a FilesPicked event
 * (`files: [{path, name, mimeType, size}]`, paths already copied into
 * app-local storage) or FilePickerCancelled.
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
}
