<?php

namespace Noehassiel\FilePicker;

use Illuminate\Support\ServiceProvider;

class FilePickerServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(FilePicker::class, fn () => new FilePicker);
    }
}
