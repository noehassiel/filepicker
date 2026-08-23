<?php

namespace Noehassiel\FilePicker\Facades;

use Illuminate\Support\Facades\Facade;

/**
 * @method static bool open(bool $multiple = true, array $types = [])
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
