# Photo Dedupe

A native macOS app (Swift 5.9, SwiftUI + AppKit, ImageIO, CryptoKit) that finds duplicate and
visually identical photos, lets you compare them, and moves the unwanted copies to the Trash.
No third-party dependencies.

* **Scan Single Folder**: duplicates inside one folder (recursive, can be switched off).
* **Compare Two Folders**: photos that exist in both Folder A and Folder B, whatever their
  names, formats, resolutions or sizes. Every image is labelled with its folder.
* Formats: JPEG, PNG, HEIC, HEIF, TIFF, BMP, WebP (whatever ImageIO on your macOS can decode).

## What's new in 1.2 (full list: `CHANGELOG.md`, also inside the app under *Version History*)

* **File names count as much as the pictures**: `IMG_E9518` is the edited version of `IMG_9518`; copies/exports from Android, WhatsApp and cameras (`(1)`, `copy`, `~2`, `-Edit`, `-Enhanced-NR`, same name in another format) are recognised.
* **Crop- and edit-tolerant picture matching**: every candidate pair is checked on the pixels (smaller picture slid over the bigger one, brightness/contrast/colour ignored), so 4:3 → 16:9 crops and tone edits are found without lowering the slider.
* **One group per photo family** (copies, re-saves, edits, crops, neighbouring shots), shown as one section per shot. No more "4 identical photos in 2 groups".
* **No more unrelated photos at 75 %**: every link must pass the pixel check.
* Each photo says why it is in the group, with evidence chips (Name / Visual / Capture time / Same bytes), Original/Edited tags, and a warning for "name match only". Keep Originals / Keep Edited buttons; no automatic suggestion for edited versions.

### Updating from 1.1 (or 1.0)

```bash
cd ~/Downloads                      # wherever you keep the project
mv PhotoDedupe PhotoDedupe-old      # keep the old folder as a backup (optional)
unzip PhotoDedupe-v1.2.zip
cd PhotoDedupe
chmod +x install.sh build_app.sh
./install.sh                        # builds, replaces /Applications/Photo Dedupe.app, opens it
```

Your scan history and appearance setting are kept. The fingerprint cache is rebuilt once on the first scan
(version 1.2 also stores capture time and camera). To only test it without installing: `open Package.swift` in
Xcode and press ⌘R.

### What 1.1 added

App icon in the app, wrapping rows, zoom (slider, pinch, ⌘+ ⌘− ⌘0), Light/Dark/System appearance, the layered-depth design, Version History screen.

> **Verification status, please read.** Versions 1.0 and 1.1 were built and run by you. Version 1.2 was written in a Linux
> sandbox without Swift or Xcode, so **the 1.2 changes have not been compiled or run yet**. What *was* verified: the
> matching logic and thresholds on the 18 photos from your own test PDF (Python ports in `Tools/`), source structure,
> and text contrast. Expect to fix a few small compile errors on the first build.

## Requirements

* macOS 13 Ventura or later (Apple Silicon or Intel)
* Xcode 15 or later (or the matching Command Line Tools)

## Build and run

**Option 1: Xcode (recommended for the first run)**

1. `open Package.swift` (Xcode opens the package).
2. Choose the **PhotoDedupe** scheme and **My Mac** as destination, press **⌘R**.

**Option 2: command line**

```bash
swift run PhotoDedupe        # quick dev run
./build_app.sh               # builds "build/Photo Dedupe.app" (ad-hoc signed)
UNIVERSAL=1 ./build_app.sh   # Apple Silicon + Intel binary
SANDBOX=1   ./build_app.sh   # with App Sandbox entitlements
open "build/Photo Dedupe.app"
cp -R "build/Photo Dedupe.app" /Applications/     # install
```

The first launch of an ad-hoc signed app may need right-click → **Open** (Gatekeeper). For
distribution to other Macs, sign with your Developer ID and notarize.

## Run the tests

```bash
swift test
```

The XCTests generate their own images (PNG/TIFF/JPEG, several resolutions) and cover: SHA-256
known vector, BK-tree vs brute force, exact copies with different names, same picture in
three formats/resolutions, different photos never grouped, edited copy never "identical",
non-recursive scanning, corrupt files, 4 copies in one group, two-folder semantics, cache hits
and invalidation, cancellation, the "never delete every copy" rule, Trash execution, "file
changed after scan is skipped", storage maths, group rebuilding after deletion.

## Try it with sample photos

```bash
python3 Tools/make_samples.py     # needs: pip install pillow numpy  (already generated in SampleImages/)
```

| Folder | Expected result in the app |
|---|---|
| `SampleImages/single` | 4 groups: `beach.jpg` + `beach copy.jpg` (exact) + `IMG_0001.png` + `beach_small.jpg` (visually identical); `city.tiff` + `city_small.bmp`; `forest.webp` + `forest_export.jpg`; `mountain.jpg` + `mountain_edit.jpg` (**Similar**). `lake.jpg`, `desert.png` are not grouped; `corrupt.jpg` is listed under skipped files. |
| `SampleImages/folderA` vs `folderB` | 3 groups: `sunrise.jpg` ↔ `morning_view.jpg` (resized), `harbor.png` ↔ `harbor_backup.png` (exact), `market.jpg` ↔ `market.tiff` (format). `only_in_a.jpg` and `only_in_b.jpg` are not listed. |

---

## Using the app

1. Pick a mode in the sidebar, choose folder(s) (button or drag & drop), adjust options, **Start Scan**.
   Progress, processed count and **Cancel** are shown; cancelling keeps the work already done in the cache.
2. In **Results**, every group is a row of cards. Each card shows thumbnail, full file name,
   format, pixel dimensions, file size (with the difference to the suggested keeper), folder
   (A/B) and full location, modified date, similarity % and classification
   (Exact Duplicate / Visually Identical / Similar Image).
3. Click a thumbnail (or **Compare…**) to preview, zoom (slider or pinch) and compare two images
   side by side, with a bar listing the differences in resolution, size and format.
   The `…` menu offers Reveal in Finder, Open, Copy Path, Keep This & Delete Others.
4. Press **Keep** or **Delete** per image. A ★ marks the **suggested keeper** (resolution →
   format → metadata → file size → age); **Use Suggestion** applies it for one group and
   *Suggestions ▸ Apply to Exact & Identical Groups* for all of them (similar groups are skipped).
5. **Zoom** the result cards with the slider in the header, trackpad pinch, or ⌘+ / ⌘− / ⌘0; switch **Light / Dark / System** in the sidebar.
6. The header and footer update the numbers live: size of all images in groups, recoverable
   space, and the space freed by your current DELETE selection.
7. **Review & Delete…** shows every file that will be trashed and every file that stays.
   The red button then asks for a final confirmation. Files go to the **Trash**.

### Safety model

* Nothing is ever selected for deletion automatically; suggestions only pre-fill KEEP/DELETE when you click.
* Two-step confirmation (review sheet → confirmation dialog), deletion only via `FileManager.trashItem`
  (recoverable from Finder; there is no permanent-delete path).
* A group can never lose its last copy: trying to mark the last remaining image DELETE raises a
  dialog; deleting everything requires explicitly confirming it for that group, and the review
  screen flags it. Otherwise such groups are skipped.
* Just before trashing, each file is re-checked: it must still exist, be unchanged since the scan
  (size + modification date) and a kept copy must still exist. Otherwise it is skipped and reported.
* "Similar" photos are shown separately and never bulk-processed.

---

## App icon

The icon (two stacked photos + a green "keep" check) lives in `Resources/`:

* `AppIcon.icns`: used by `build_app.sh`, which copies it into the app bundle and `Info.plist` points to it (`CFBundleIconFile`).
* `AppIcon.png`: 1024×1024 master. `AppIcon.iconset/`: every size macOS expects.
* To restyle it, edit the colours/shapes in `Tools/make_icon.py` and run `python3 Tools/make_icon.py`.
* On a Mac you can also rebuild the `.icns` from the iconset with
  `iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns`.

If the Dock or Finder shows an old or generic icon after installing, refresh the icon cache:
`touch "/Applications/Photo Dedupe.app" && killall Dock Finder`.
From 1.1 the Dock icon is also set at launch from an embedded copy (`Sources/PhotoDedupe/AppIconData.swift`), so it shows even when running from Xcode or `swift run`. Finder shows the icon only for a real app bundle (`./build_app.sh` / `./install.sh`). After changing the icon run `python3 Tools/make_icon.py && python3 Tools/embed_icon.py`.

## How detection works

Per image (once, then cached in `~/Library/Caches/PhotoDedupe/fingerprints-v3.plist`, keyed by path + size + modification date):
a ≤128 px ImageIO decode (EXIF orientation applied, never the full bitmap), a 64×64 sRGB render, then **pHash**, **dHash**, a 16×16
luminance signature and a 4×4 colour-cast grid; **SHA-256** only for files whose byte size occurs more than once; **capture time and
camera** from the metadata.

Then, per pair, four independent sources *nominate* candidates and the pixels *verify* them:

| Source | Finds | Notes |
|---|---|---|
| Identical SHA-256 | exact copies | certain |
| Close hashes (BK-tree) | re-saves, near-identical frames, many edits | hashes alone are **not** trusted for crops/edits: in the field test a crop scored 66 % and an unrelated photo 73 % |
| File names | `IMG_E1234` ↔ `IMG_1234`, `(1)`, `copy`, `~2`, `-Edit`, other extension | pattern-based, not a fixed list. Strong in one folder or when capture times agree; consecutive numbers (`IMG_9517`/`IMG_9518`) are different shots, not a link; same name on different days is ignored |
| Capture time | edits/crops that kept the metadata, renamed files | same second (and same camera) |

**Pixel verifier** (`PairVerifier`, calibrated on your photos): a window with the smaller picture's aspect ratio slides over the bigger one at six
zoom levels; each window and the picture are z-scored (so exposure/contrast/colour edits don't matter) and the smallest RMS difference is kept
(0 = same picture, ≈1.4 = unrelated). On your 18 test photos: same photo 0.09–0.30 (strong colour edits up to 0.54), different photos ≥ 0.53,
your two page‑4 false positives 0.74 and 0.76.

| Link | Rule |
|---|---|
| **Exact Duplicate** | same SHA-256 |
| **Visually Identical** | strict hash + signature + colour + aspect-ratio agreement (re-saved / resized / converted) |
| **Edited / Cropped Version** | pixels agree (residual ≤ 0.35), **or** a strong file-name link (flagged *name match only* if the pictures couldn't be matched), **or** medium name link + pixels agree |
| **Similar Shot** | neighbouring look-alike: hashes within the slider **and** residual ≤ 0.45 (slider 98 %) … 0.64 (slider 75 %) |

Anything that fails every test is never linked, which is why a low slider can no longer produce unrelated groups.
The slider only controls *Similar Shot*; copies, edits and crops are always found.

**Grouping**: links are transitive (connected components), so a photo, its re-saves, edits and crops are one group. Inside a group,
"shots" (every link except *Similar Shot*) are shown as separate sections. The reference is the highest-quality image; each photo shows the
strongest chain of links back to it ("IMG_E9518 is the edited version of IMG_9518"). For groups with edited versions there is **no automatic
suggestion** (you often keep the original, sometimes the edit): use *Keep Originals* / *Keep Edited* (needs names that reveal the roles) or
*Keep Highest Quality*, or decide card by card.

**Field test** (`Tools/simulate_fieldtest.py`, your 18 photos): slider 98 %: the 4 man photos are one group; slider 90 %: all four sunset photos
are one group; slider 75 %: no hallucinated group.

## Limitations (honest list)

* **Thresholds come from 18 real photos plus synthetic tests**, not from your whole library. Tune `Sources/DedupeCore/Configuration.swift`
  (`sameShotMaxResidual`, the `neighborMaxResidual` range) if you see false links or misses.
* **Heavy edits with no name or time clue** (colour grade + vignette + crop, renamed, metadata stripped) can still be missed: the hashes don't
  nominate them and the pixels never get checked. Apple's Vision "feature print" (a learned similarity) is the planned next step for those.
* **Strong colour grades** score higher on the verifier (0.50–0.54 in your test); they are still found through a chain or a name link.
* Name links can be wrong in rare cases (same name, same folder, different photos). They are flagged and never auto-suggested.
* **Neighbouring shots with moved objects** (e.g. banknote `IMG_9516`) only group when the slider allows them (≈ 80 % and below).
* **RAW files** (NEF, CR2, ARW, DNG…) are not scanned yet; RAW + JPEG pairs are not handled.
* Rotated or mirrored copies (other than EXIF orientation) are not recognised. Very flat images (blank scans) give weak hashes.
* The keeper suggestion is a heuristic (an upscaled copy has more pixels). HEIC/WebP decoding depends on your macOS version.
  Photos libraries (`.photoslibrary`) are not entered; symbolic links are skipped; hard links are not detected.
* Cache and history are local; cache entries unused for 120 days are dropped.

## What is and isn't verified

| Item | Status |
|---|---|
| Matching logic and thresholds on the 18 photos from your test PDF (Python ports: `Tools/verify_prototype.py`, `name_prototype.py`) | ✅ run, see `Tools/field_test_output.txt` |
| Same photo vs different photo separation (126 negative pairs) | ✅ residual 0.09–0.30 vs ≥ 0.53 |
| Filename rules (iPhone, Pixel, Samsung, WhatsApp, Nikon/Sony/Fuji, Lightroom, copies) | ✅ 19 cases in `Tools/name_prototype.py` |
| Text contrast of both themes (WCAG) | ✅ `Tools/tune_palette.py` |
| Swift source structure: delimiters, public API across modules, view↔model names, palette key paths | ✅ checked by script |
| **Swift compilation of 1.2** | ❌ not possible here, expect minor fixes |
| **`swift test`** | ❌ written (names, verifier, IMG_E linking, low slider), not executed |
| **EXIF capture-time parsing, EXIF-based guards** | ❌ untested (the screenshots in your PDF carry no metadata) |
| **Real-file behaviour** (the verifier ran on screenshot thumbnails, the app uses ~96 px decodes of the real files) | ❌ expect slightly different residuals |

## Project layout

```
Package.swift
Sources/DedupeCore/          non-UI engine (importable, testable)
  FolderScanner  SHA256Hasher  ImageAnalyzer  PerceptualHash  FingerprintCache
  BKTree  ImageMatcher  QualityRanker  DuplicateGrouper  ScanEngine
  StorageCalculator  TrashService  ThumbnailService  Models  Configuration
Sources/PhotoDedupe/         SwiftUI app: AppModel, BookmarkStore, Views/…
Tests/DedupeCoreTests/       XCTests + synthetic image factory
Tools/                       make_icon.py, embed_icon.py, tune_palette.py, verify_prototype.py, name_prototype.py, simulate_fieldtest.py, make_samples.py, validate_algorithm.py, stress_test.py, validation_output.txt
Resources/                   Info.plist, entitlements, AppIcon.icns / .png / .iconset
SampleImages/                generated fixtures
build_app.sh                 assembles and signs the .app
install.sh                   build_app.sh + install into /Applications
CHANGELOG.md                 version history
```
