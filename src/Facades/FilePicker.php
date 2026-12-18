<?php

namespace Noehassiel\FilePicker\Facades;

use Illuminate\Support\Facades\Facade;

/**
 * @method static bool open(bool $multiple = true, array $types = [])
 * @method static bool capturePhoto()
 * @method static bool pickMedia(bool $multiple = true, int $maxItems = 10, string $mediaType = 'images')
 * @method static bool acceptPaste(bool $enabled = true)
 *
 * @see \Noehassiel\FilePicker\FilePicker
 */
class FilePicker extends Facade
{
    protected static function getFacadeAccessor(): string
    {
        return \Noehassiel\FilePicker\FilePicker::class;
    }
}
