<?php

namespace Noehassiel\FilePicker\Events;

use Illuminate\Foundation\Events\Dispatchable;

class FilesPicked
{
    use Dispatchable;

    /**
     * @param  list<array{path: string, name: string, mimeType: string, size: int}>  $files
     *         Files already copied into app-local storage by the native side.
     */
    public function __construct(public array $files = []) {}
}
