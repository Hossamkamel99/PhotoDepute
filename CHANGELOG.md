# Photo Dedupe – Version History

## 1.2 (build 3): 13 December 2026
**Smarter matching: names, crops, edits, and no more unrelated photos**

**New**
- **File names count as much as the pictures.** `IMG_E9518` is recognised as the edited version of `IMG_9518` (iPhone). Copies and exports from Android, WhatsApp and cameras are recognised too: `name (1)`, `name copy`, `name~2`, `name-Edit`, `name-Enhanced-NR`, same name in another format. Either the names or the pixels alone can link two photos.
- **Crop- and edit-tolerant picture matching.** Every candidate pair is checked on the pixels by sliding the smaller picture over the bigger one, ignoring brightness, contrast and colour edits. Cropped versions (4:3 → 16:9), re-exposed and colour-graded copies are found without lowering the slider.
- **Capture time** from the photo metadata is extra evidence and a guard: a matching name on photos taken on different days (`IMG_0001` on two devices) is not treated as the same photo.
- Every photo says **why it is in its group** ("IMG_E9518 is the edited version of IMG_9518"), with evidence chips (Name, Visual, Capture time, Same bytes), an Original / Edited tag, and a warning when only the name matched.
- New match type **Edited / Cropped Version**, a new **Edited** filter, and **Keep Originals / Keep Edited** buttons for groups where the names reveal which is which. No automatic suggestion for edited versions: that choice is yours.

**Fixed**
- The same photo no longer ends up in **two groups**. Grouping is now transitive: a photo, its re-saves, edits and crops form one group, shown as one section per shot.
- **Unrelated photos no longer appear** when the slider is low (75 %). Every match must pass the pixel check, whatever the hash similarity says.

**Improved**
- The slider now only decides how alike *different neighbouring shots* must be. Copies, edits and crops are always found.
- New scan step "Checking matches on the pixels". The fingerprint cache is rebuilt once (it now stores capture time and camera).

**Unchanged**
- Review-before-delete, Trash-only deletion and every safety rule.

## 1.1 (build 2): 6 December 2026
**New look, zoom, themes and the app icon**

**New**
- **App icon**: the Photo Dedupe logo is now part of the app. It shows in the Dock, in the sidebar and on the dashboard (in every launch mode), and in Finder when installed with `build_app.sh` / `install.sh`.
- **Rows that wrap**: duplicate photos now wrap onto new rows (3 per row by default) instead of scrolling sideways, so groups with many copies are fully visible.
- **Zoom**: a zoom slider in Results sets how many photos fit per row (1–6). Also works with trackpad pinch and View ▸ Zoom In / Zoom Out / Actual Size (⌘+ ⌘− ⌘0). Inside a photo preview the same shortcuts zoom the picture itself.
- **Appearance**: System, Light or Dark in the sidebar or View ▸ Appearance. The choice is remembered.
- **Version History** screen inside the app and this `CHANGELOG.md`.

**Improved**
- Complete visual redesign using *layered depth*: tone-on-tone surfaces that are lighter at the top, a soft light edge, three shadows of different sizes, recessed photo frames, raised buttons and a hover lift on cards.
- Colourful palettes with no black or white: layered indigo (Dark) and layered periwinkle (Light), mint for KEEP, rose for DELETE.
- `install.sh` builds, signs and installs the update into `/Applications` in one step.

**Unchanged**
- Scanning, exact and visual detection, similarity thresholds, the review-before-delete flow, Trash-only deletion and all safety rules are exactly as in 1.0. Scan history and the fingerprint cache are kept.

## 1.0: December 2026
**First release**
- Scan a single folder (recursive, optional) or compare Folder A with Folder B.
- Exact duplicates via SHA-256; visually identical and similar photos via perceptual hashing with an adjustable threshold. JPEG, PNG, HEIC, HEIF, TIFF, BMP, WebP.
- Results with thumbnail, file name, format, dimensions, size, location, modified date, similarity and classification; preview, zoom and side-by-side comparison.
- Manual KEEP / DELETE with a suggested keeper, live storage savings, review screen, confirmation dialog and Trash-only deletion. A group can never lose its last copy by accident.
- Fingerprint cache, progress and cancel, scan history, drag and drop folders.
