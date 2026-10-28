# Media Fast View

Media Fast View is a Flutter application for macOS and iOS designed to make large local media libraries fast to browse. It scans directories on disk, persists lightweight metadata, and provides tagging, collections, favorites, saved filters, profiles, and full-screen playback so you can jump from discovery to viewing without leaving the app.

## Overview

- **Desktop-first**: A macOS-first experience with iOS support. Security-scoped bookmarks keep directory access stable across launches, and file operations (move/copy/trash) are surfaced on macOS.
- **Feature-based clean architecture**: Presentation, domain, and data layers are split by feature (media library, tagging, favorites, full screen, profiles, settings) and coordinated with Riverpod view models.
- **Rich browsing experience**: Directory and media grids offer drag-and-drop intake, search, tag filtering, marquee (rubber-band) multi-select, column density controls, and quick entry into a full-screen viewer with keyboard shortcuts and playback controls.
- **Native thumbnail pipeline**: ImageIO and AVFoundation generate bounded image and video previews lazily, backed by an optional disk cache and a cancellable active-library batch workflow.
- **Stateful persistence**: Isar persists user selections (directories, tags, favorites, saved filters) per profile, while filesystem scans keep metadata fresh and permission recovery keeps access stable across relaunches.

## Feature Highlights

### Library & directories

- Add folders via picker or drag-and-drop, validate access permissions, recover lost bookmarks, and generate security-scoped bookmarks for macOS (`lib/features/media_library`).
- Scan directories for images, videos, audio, and text documents with lazy metadata caching (`lib/features/media_library/data/data_sources`).
- Adjustable column density and multiple sort options for both directory and media grids.
- Marquee (rubber-band) and keyboard multi-select, with bulk tag assignment and bulk favorite toggling.
- Choose one to four direct-child images as a profile-specific directory-cover collage, explicitly show no cover, or reset the choice to resume automatic previews.
- Custom and automatic directory covers use live one-to-four-tile layouts without composite bitmaps; automatic covers draw from direct-child images and existing cached video frames.
- Hover or focus a root or nested directory to browse up to five ordered previews. The carousel supports bounded arrow-button and keyboard navigation with filenames and position counters, while iOS adds tap-to-focus and horizontal swipes.
- Perceptual duplicate-image detection with a dedicated review UI (see **Duplicate management**).

### Media grid & file operations

- Filter media by type (images, videos, audio, directories), favorites, untagged status, and tags.
- Browse real image and video thumbnails in media grids, duplicate review, directory cards, and directory-filter hover previews; hovering a video card transitions from its poster frame to muted looping playback.
- Move, copy, and trash items or whole folders on macOS — individually, from the right-click menu, or in bulk from selection mode.
- Navigate between sibling directories with arrow keys, swipe, or on-screen chevrons; optionally open the next folder automatically after deleting the one you're viewing.
- "Go to directory" reveals and briefly highlights an item back in its grid after you leave the viewer.

### Thumbnail generation & caching

- Generate 256, 512, or 1024-pixel previews on demand without decoding full-resolution media in Flutter's UI isolate. Images use ImageIO; video poster frames use `AVAssetImageGenerator` at approximately 10% of the duration.
- Coalesce duplicate work, cancel requests when their consumers disappear, and reserve decoder capacity for visible items so scrolling remains responsive while a background batch is running.
- Persist source-fingerprinted JPEG previews in an atomic, size-bounded disk cache (1 GiB maximum with oldest-entry eviction). Changes to a file's size or modification time automatically select a new cache entry.
- Turn disk caching off for temporary memory-only previews, inspect current cache usage, or clear generated previews without touching original media.
- Use **Settings → Pre-generate Thumbnails** to populate image and video previews for the active profile with cancellable modal progress and a generated/cached/failed summary.
- On macOS, thumbnail and hover-playback access participates in a shared reference-counted security-scope registry, ensuring every bookmark stop balances the exact URL instance that started access.

### Full-screen viewer

- Immersive viewer for images, videos, and audio with keyboard navigation (arrows, Home/End, Page Up/Down).
- Zoom and pan for images; play/pause, mute, loop, seek, and speed controls for time-based media.
- Assign or remove your most-used "shortcut tags" with `Cmd/Ctrl + Alt + 1–0`, toggle favorites, and inspect item details inline.
- Right-click for **Go to directory**, **Reveal in Finder**, and **Copy path**.

### Tagging & filtering

- A dual tagging system that applies to both directories and individual media, with colored tags and tag-driven library views (`lib/features/tagging`).
- Manage tags: create, rename, recolor, merge, and delete.
- The Tags tab filters media with **Any / All / Hybrid** match modes, required/optional/excluded tags, a media-type filter, tag search, and a hierarchical **directory filter tree** with interactive directory-preview carousels.
- **Saved filters**: name and persist a query, apply it from a chip strip, update/rename/delete it, and get notified when a saved filter references tags or directories that no longer exist. Start a slideshow directly from any filtered result set.

### Favorites & slideshow

- Toggle favorites for both media and directories, individually or in bulk.
- Run a full-screen slideshow with overlay controls whose auto-hide delay is configurable in Settings.

### Collections & local suggestions

- The **Collections** tab contains saved collections, People, and suggestions. Collections reference indexed files in their existing locations; they do not create folders or tags.
- Save selected files or a snapshot of displayed library/search results to a manual collection. The dialog shows the unique indexed-file count; partial results retain their provenance, and saving does not stop a running search.
- Choose **Enable suggestions** to opt into People in photos, subjects/scenes, and profile-visible directory scope. Analysis runs locally on macOS using bundled models, continues across navigation, and supports pause/resume and issue review. Other platforms report unsupported analysis capabilities.
- Review proposed subjects, people, and additions explicitly before confirming them. People names are user supplied or left unnamed; unconfirmed faces are not recognition exemplars.
- Browse suggested categories, possible People groups, and named people as 4:5 cards using the shared grid-column setting. Category collages open a paged media preview before naming or creating a collection; People collages show face crops and open explicit face review.
- Filter Suggestions and People by one or more library folders, including subfolders. Cards, counts, previews, and face review show matching files; clearing the shared filter restores other entries without deleting them. Categories created while filtered retain that folder restriction for later review. People identities remain global, while filtered face actions apply only to the selected folders.
- Browse members with a paged viewer, remove membership independently of file deletion, and correct People associations with rejection, merge, and split actions. Collections and corrections survive clearing analysis or search history.
- Implementation and measured performance notes are in [the verification ledger](docs/collections_implementation.md), [100k catalog benchmark](docs/collections_catalog_benchmark.md), and [200k face-index benchmark](docs/collections_people_benchmark.md).
- Read-only investigations cover [apparent scan pauses](docs/collections_scan_pause_diagnosis.md) and [bookmark validation performance recommendations](docs/collections_bookmark_performance.md).

### Duplicate management

- Find visually-similar images across the whole profile library with perceptual (difference-hash) matching (`lib/features/duplicates`), launched from a macOS-gated Library app-bar action.
- Tune a Strict / Balanced / Loose sensitivity that re-clusters instantly from cached hashes — no rescanning.
- Review each group side-by-side with resolution, size, format, and path; the suggested keeper (highest resolution by default, or largest/newest) is starred and protected while the rest are pre-selected for the Trash.
- Dismiss false-positive groups, then move the marked copies to the Trash with a single confirmation; results self-heal via the media mutation bus. Similarity matching covers images (video/audio are excluded).

### Profiles

- Named, switchable scopes over the whole library (`lib/features/profiles`). Each profile owns its own directories, tags, collections, favorites, saved filters, and custom directory covers; switching re-scopes the entire app.
- App-wide preferences (theme, playback, grid columns) deliberately live outside profiles.
- A profile switcher lives in the Library and Tags app bars; create, rename, reorder, and delete profiles from the management dialog.

### Settings

- **Appearance**: theme mode (system / light / dark).
- **Playback**: autoplay, loop, start muted, and slideshow controls auto-hide delay.
- **Navigation**: auto-navigate sibling directories, show tagged-vs-total media counts on directory cards.
- **Data management**: real image/video thumbnail disk caching, cache usage and clearing, cancellable active-library pre-generation, delete-from-source toggle, open-next-folder-after-delete, and maintenance actions to clean cached media, clear the directory cache, clear favorites, clear tag assignments, or clear all tags.

## Keyboard Shortcuts

The in-app guide (press `?`) is the source of truth; a summary:

| Keys                   | Action                                                           | Context            |
| ---------------------- | ---------------------------------------------------------------- | ------------------ |
| `?` / `Shift + /`      | Open the keyboard shortcut guide                                 | Viewer, grids      |
| `Escape`               | Exit the viewer or clear the current selection                   | Viewer, grids      |
| `← / →`                | Navigate between media items                                     | Full-screen viewer |
| `← / →`                | Move between sibling directories                                 | Media grids        |
| `← / →`                | Browse previous/next directory previews                          | Directory preview  |
| `Home / End`           | Jump to the first or last item                                   | Full-screen viewer |
| `Page Up / Page Down`  | Move ten items at a time                                         | Full-screen viewer |
| `Cmd/Ctrl + Alt + 1–0` | Assign/remove the matching shortcut tag                          | Full-screen viewer |
| `F` / `I`              | Toggle favorite / show item details                              | Full-screen viewer |
| `Space` / `M` / `L`    | Play-pause / mute / loop                                         | Full-screen viewer |
| `Cmd + A`              | Select all visible media (macOS)                                 | Media grids        |
| `Cmd + R` / `Ctrl + R` | Re-read the folder from disk                                     | Media grids        |
| `Cmd + M` / `Cmd + D`  | Move / copy the current item (macOS)                             | Full-screen viewer |
| `Delete` / `Backspace` | Move item(s) to the Trash (macOS; requires "Delete From Source") | Viewer, grids      |

## Supported Formats

- **Images**: JPEG, PNG, GIF, BMP, WebP, TIFF, HEIC/HEIF, and common RAW formats (DNG, NEF, CR2/CR3, ARW, RAF, ORF, RW2, SR2, PEF).
- **Video**: MP4, AVI, MOV, MKV, WMV, FLV, WebM, M4V, TS/MTS/M2TS, MPG/MPEG.
- **Audio**: MP3, M4A, AAC, WAV, AIFF/AIF, FLAC, CAF, ALAC, OGG/OGA, Opus.
- **Text**: TXT, MD, LOG (and other plain-text/code files are detected).

## Architecture

The project follows a clean, feature-first layout:

```
lib/
├── core/            # Platform services, logging, error handling, theming, config
├── features/
│   ├── media_library/
│   ├── tagging/
│   ├── favorites/
│   ├── full_screen/
│   ├── profiles/
│   ├── collections/   # Durable organization, review, paged catalog, local People
│   ├── media_analysis/ # Shared Vision preparation and classification projections
│   ├── duplicates/
│   ├── thumbnails/    # Native generation adapter, queue, cache, batch flow, UI
│   └── settings/
├── shared/
│   ├── providers/   # Dependency injection wiring shared across features
│   └── ...          # Cross-cutting widgets, utils, theme extensions
└── main.dart        # App bootstrap, database/profile resolution, top-level wiring
```

Each feature contains `data`, `domain`, and `presentation` layers. Riverpod `StateNotifier`/`Notifier` view models orchestrate use cases and repositories, while shared provider modules (`lib/shared/providers`) centralize dependency injection for navigation and data access, keeping the UI reactive and testable. Isar is the persistence layer; data sources are bound to the active profile, and the database (and its migrations) are resolved before the first frame in `main.dart` so every profile-scoped provider can read it synchronously.

Thumbnail requests flow from auto-disposing Riverpod families into a shared coordinator that checks the content-addressed disk cache, deduplicates work, applies visible/background priorities, and invokes the Apple-native method channel. Platform implementations live in `macos/Runner/ThumbnailHandler.swift` and `ios/Runner/ThumbnailHandler.swift`; macOS bookmark lifetimes are coordinated by `SecurityScopedAccessRegistry.swift`.

## Getting Started

1. Install Flutter (3.32 or newer, Dart SDK 3.8+) and set up macOS/iOS tooling.
2. Fetch dependencies:
   ```bash
   flutter pub get
   ```
3. Generate code (Isar collections, Freezed, JSON serialization):
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```
4. Run the app:
   ```bash
   flutter run -d macos   # or -d ios
   ```
5. After changing generated sources, re-run the build runner (or `flutter clean && flutter pub get` for a full reset).

## Testing

```bash
flutter test
```

Widget and integration test scaffolds live under `test/`. Add coverage for new view models or use cases as features evolve.

## Roadmap

- **Perceptual matching for video** and near-duplicate audio, extending duplicate detection beyond images.
- **Portable, sidecar tag metadata** (e.g. XMP export/import) so tags travel with files between machines.
- **Timeline scrub previews and selectable poster frames** for videos.
- **Video chapter tagging** so viewers can jump between tagged segments inside long clips.
- **Metadata display & filtering** (EXIF: date taken, dimensions, camera, GPS) with date/timeline-based browsing.
- **Batch rename** and other bulk file utilities.
- **Windows/Linux desktop support**, extending the current macOS/iOS focus.

## Additional Documentation

- `architecture_design.md` – high-level architectural plan and testing strategy.
- `replicate_app_prompt.md` – original product brief for reference.
- `AGENTS.md` – contributor/style conventions for the codebase.
