<?php

namespace Noehassiel\FilePicker\Events;

use Illuminate\Foundation\Events\Dispatchable;

/**
 * Images or files pasted into a text field while acceptPaste() is on. iOS only.
 *
 * Separate from FilesPicked on purpose: every screen with an attach menu
 * listens for FilesPicked and uploads what arrives, and a paste must only
 * reach the screen that asked for pastes.
 */
class FilesPasted
{
    use Dispatchable;

    /**
     * @param  list<array{path: string, name: string, mimeType: string, size: int}>  $files
     *         Files already copied into app-local storage by the native side.
     */
    public function __construct(public array $files = []) {}
}
