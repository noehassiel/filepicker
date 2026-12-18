## noehassiel/filepicker

Native document picker for NativePHP Mobile — select one or many files of any type (iOS
`UIDocumentPickerViewController`, Android Storage Access Framework) and receive app-local copies.
Also covers iOS camera capture and photo-library selection (see below), working around a
presentation bug in `nativephp/mobile-camera`.

Requires a **rebuild** after install (`native:run`) — the Android `FilePickerActivity` and iOS
bridge functions are compiled in at build time, so a `composer update` alone leaves the plugin
registered but non-functional.

### Usage

@verbatim
<code-snippet name="Picking files" lang="php">
use Noehassiel\FilePicker\Facades\FilePicker;

// Any file type, multi-select
FilePicker::open();

// Single file
FilePicker::open(multiple: false);

// Restricted types — UTIs on iOS, MIME types on Android
FilePicker::open(types: ['com.adobe.pdf']);      // iOS
FilePicker::open(types: ['application/pdf']);    // Android
</code-snippet>
@endverbatim

The call returns immediately; the selection arrives as an event.

@verbatim
<code-snippet name="Listening for the result" lang="php">
use Noehassiel\FilePicker\Events\FilePickerCancelled;
use Noehassiel\FilePicker\Events\FilesPicked;
use Native\Mobile\Attributes\On;

#[On(FilesPicked::class)]
public function handleFiles(array $files): void
{
    // $files: [{path, name, mimeType, size}] — app-local copies, already
    // written to disk, no permission bookkeeping needed to read them.
}

#[On(FilePickerCancelled::class)]
public function handleCancel(): void {}
</code-snippet>
@endverbatim

### Camera and photo library (iOS only)

`capturePhoto()` and `pickMedia()` open the camera and the photo library, presented on the
**topmost** view controller — so they work from inside a `<native:bottom-sheet>`, including a
sheet over another sheet.

@verbatim
<code-snippet name="Camera and photo library" lang="php">
use Noehassiel\FilePicker\Facades\FilePicker;

FilePicker::capturePhoto();
FilePicker::pickMedia(multiple: true, maxItems: 10, mediaType: 'images');
</code-snippet>
@endverbatim

Both land on the **same `FilesPicked` event** as `open()` — a photograph is a file, so one
listener covers every source.

**These two are iOS only.** Android's camera goes through Activity result launchers and never had
the presentation problem, so keep using `nativephp/mobile-camera` there. On iOS,
`nativephp/mobile-camera` presents on the window's bare `rootViewController` without walking the
presentation chain, and UIKit silently ignores `present()` on a controller that is already
presenting — its camera and gallery do nothing when launched from a bottom sheet
([NativePHP/mobile-camera#11](https://github.com/NativePHP/mobile-camera/issues/11)). Drop back to
it on both platforms once that's fixed upstream.

`NSCameraUsageDescription` is declared by this plugin. The photo library needs no usage string —
`PHPickerViewController` runs out of process and returns only what the user chose, so no
photo-library authorization is involved.

### Pasting images and files (iOS only)

`acceptPaste()` lets a chat composer take images and files from the clipboard. While it is on,
a text field's Paste (and ⌘V) sends the clipboard's images and files as **`FilesPasted`** and
leaves the field's text alone; a text-only clipboard pastes as usual. The edit menu shows Paste
for an image-only clipboard, which a text field otherwise hides. Because the user starts the
paste, iOS shows no "Allow Paste" prompt. HEIC photos arrive as JPEG.

@verbatim
<code-snippet name="Accepting pasted files" lang="php">
use Noehassiel\FilePicker\Events\FilesPasted;
use Noehassiel\FilePicker\Facades\FilePicker;
use Native\Mobile\Attributes\On;

public function mount(): void
{
    FilePicker::acceptPaste();
}

public function unmount(): void
{
    FilePicker::acceptPaste(false);   // other screens' fields keep plain paste
    parent::unmount();
}

#[On(FilesPasted::class)]
public function filesPasted(array $files): void {}
</code-snippet>
@endverbatim

It is a separate event from `FilesPicked` so a paste only reaches the screen that asked for it,
not every screen that uploads picked files.

### Events

- `FilesPicked` — `files: [{path, name, mimeType, size}]`, app-local copies
- `FilesPasted` — the same shape, from a paste while `acceptPaste()` is on (iOS)
- `FilePickerCancelled` — user dismissed the picker, no payload

### JavaScript (Inertia Vue/React)

@verbatim
<code-snippet name="Picking files from Inertia" lang="js">
import { on } from '#nativephp';
import { open, capturePhoto, pickMedia, Events } from 'noehassiel-filepicker';

// Resolves once the picker is PRESENTED, not once the user has chosen.
await open({ multiple: true });

on(Events.FilesPicked, ({ files }) => {
    files.forEach(upload); // already copied into app storage
});

on(Events.FilePickerCancelled, () => {
    // user dismissed
});
</code-snippet>
@endverbatim

### Rules that matter

- **Copies land in app storage, not the source location** — `Application Support/FilePicker/`
  (iOS) / `filesDir/FilePicker/` (Android), under UUID-prefixed names. The caller owns cleanup
  after consuming a file (e.g. an outbox that stages and then deletes it).
- **`open()`/`capturePhoto()`/`pickMedia()` are async and return before the user has chosen** —
  the actual selection always arrives via `FilesPicked` or `FilePickerCancelled`, never as a
  direct return value.
- **`capturePhoto()` and `pickMedia()` are iOS-only.** Use `nativephp/mobile-camera` for the
  equivalent Android flow.
