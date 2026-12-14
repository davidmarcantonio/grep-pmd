# App Store listing (draft)

Nothing here is submitted. It is the text and answers the listing will need.

**Name:** grep-pmd
**Subtitle (30 characters):** Pages you can grep
**Category:** Productivity (secondary: Developer Tools)
**Price:** Free
**Platforms:** macOS 14+, iPadOS 17+, iOS 17+ (iOS and iPadOS need the Rust iOS targets before a build)

## Description

grep-pmd opens Portable Markdown (.pmd) files and shows them as fixed pages that look the same on every device.

A PMD file is plain text that carries its own fonts, images and page layout. grep-pmd lays it out with the open-source reference engine and shows the pages with their source side by side:

- Page, Split and Source views. Each page is tagged with the lines of the file it came from.
- Search the pages and the source at once, with every hit marked down the side.
- A check of every file against the PMD specification, with each problem linked to its line.
- Live reload: the pages update as soon as the file is saved by an editor, a script or an AI tool.
- Quick Look previews and Finder thumbnails on the Mac.
- Export or share the pages as PDF.

grep-pmd only reads files. It collects no data and makes no network requests.

**Keywords (100 characters):** pmd,portable markdown,markdown,pdf,viewer,fixed layout,document,source,validate,quick look

## App Privacy answers

- Data collected: none.
- Tracking: no.
- Required-reason APIs: UserDefaults (CA92.1, the app's own settings). Declared in `App/Resources/PrivacyInfo.xcprivacy`.

## Review notes

- The app opens `.pmd` files from Files or Finder. Sample files are in the repository's `Samples/` folder.
- `.pmd` is also Adobe PageMaker's extension. grep-pmd checks for the `%PMD-` header and explains when a file is not Portable Markdown.
- The app is native SwiftUI and PDFKit. It contains no web view.

## Still to do before submitting

- An Apple Developer team, signing and a bundle ID registered for the app and both Quick Look extensions.
- Screenshots for Mac, iPad and iPhone.
- iOS and iPadOS builds (blocked on installing the Rust iOS targets).
- A support URL and a privacy policy URL (the GitHub repository can serve both).
