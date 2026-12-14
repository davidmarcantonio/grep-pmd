# grep-pmd

A free, open-source viewer for [Portable Markdown](https://github.com/portable-markdown/spec) (`.pmd`) files on macOS, iPadOS and iOS, in the spirit of Preview.

Open a `.pmd` file to read its pages, search them, check that the file is valid, and export or share it as PDF.


## What it does

- **Page, Split and Source views.** Switch with the toolbar or Command-1, 2 and 3. Each page carries a tab with the lines of the file it was laid out from, and Split view marks the same lines in the source.
- **Search** the pages and the source together. A rail down the side marks every hit.
- **Check** every file against the spec. Problems link to their line.
- **Live reload** when the file changes on disk, including editors that save by replacing the file.
- **Quick Look** previews and Finder thumbnails on the Mac.
- **Export** or share the pages as PDF.

## How it works

- **Reading and layout** come from [`pmd-rs`](https://github.com/portable-markdown/pmd-rs), the reference implementation in Rust, pinned to a reviewed commit. `rust/pmd-ffi` wraps its viewer API in a small C interface (`include/pmd_ffi.h`); panics in the library come back as errors rather than crashing the app.
- **Pages** are laid out by `pmd-rs` and shown with PDFKit, which brings text selection, search, thumbnails and zoom.
- **The app** is SwiftUI with a viewing-only `DocumentGroup`, one target for macOS, iPadOS and iOS.
- **Opening files**: `.pmd` is also Adobe PageMaker's extension, so the app declares the type as imported and checks for the `%PMD-` header before opening a file.
- **Settings** go through a `SettingsStore` protocol, backed by `UserDefaults` today, so iCloud sync can be added later without touching the views.

## Building

You need Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and Rust.

```bash
brew install xcodegen rustup
rustup-init -y
rustup target add aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
```

```bash
scripts/build-rust.sh
```

```bash
xcodegen generate && open GrepPMD.xcodeproj
```

`scripts/build-rust.sh` builds every Apple slice whose Rust target is installed into `Frameworks/PmdFFI.xcframework`. Xcode runs it before each build when the Rust code has changed. Homebrew's own `rust` formula only targets the Mac, so it builds a macOS-only framework.

Tests:

```bash
(cd rust/pmd-ffi && cargo test --release)
```

```bash
xcodebuild -project GrepPMD.xcodeproj -scheme GrepPMD -destination 'platform=macOS' test
```

## Samples

`Samples/` holds the sample documents from the PMD specification, used by the tests. See [`Samples/README.md`](Samples/README.md) for their licences.

## Licence

MIT. See [`LICENSE`](LICENSE).

## Keeping up with the spec

grep-pmd uses [pmd-rs](https://github.com/portable-markdown/pmd-rs), the reference implementation, pinned to one commit in `rust/pmd-ffi/Cargo.toml`. To move to a newer one:

```bash
scripts/update-pmd.sh            # latest pmd-rs
scripts/update-pmd.sh <commit>   # or a specific commit
```

The script updates the pin, copies the spec samples that come with that pmd-rs into `Samples/`, runs the conformance tests (every file in `Samples/invalid` must report the error it is named after) and rebuilds the bridge. A weekly GitHub Action runs the same script and opens a pull request when there is something new. The app shows the format version each file declares, and the document check names the pmd-rs commit in use.
