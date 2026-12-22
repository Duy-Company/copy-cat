# Copy Cat

Copy Cat is a macOS app for capturing a region of your screen, annotating screenshots, and translating text directly from an image. It runs on Apple Silicon and Intel Macs with macOS 15.2 or later.

[Download Copy Cat from GitHub Releases](https://github.com/Duy-Company/copy-cat/releases/latest)

## Features

- **Capture a region with a shortcut.** Use **⌘⇧D** by default, record a custom shortcut, or use **Replace macOS Screenshot** to capture with **⌘⇧4**.
- **Select, copy, and translate text.** Drag to select text in a screenshot, press **⌘C** to copy it, or click the translation icon. Copy Cat also detects QR codes and barcodes.
- **Annotate screenshots.** Draw freehand or add straight lines, arrows, rectangles, text, numbered steps, and blur. Keep drawing with the same tool, or click a mark to move or resize it. The pointer also lets you drag marks directly.
- **Frame your screenshots.** Hover to preview Minimal, Gradient, Night, Window, Browser, or Paper. Apply a frame instantly or select **No Frame**. Copy Cat remembers the last choice. Change padding and drop shadows in **Settings → Frames**.
- **Copy, save, or pin.** Copy a PNG to the clipboard, save it to a chosen folder, or pin it in a floating window. All three include your annotations and frame.
- **Launch at login.** Copy Cat opens automatically when you sign in by default. Change this behavior or hide the menu bar icon in **Settings → General**.

## Install and use

1. Open the `.dmg` and drag **Copy Cat** into **Applications**. Open the app from that folder.
2. Allow screen capture in **System Settings → Privacy & Security → Screen & System Audio Recording**. Relaunch the app if macOS asks.
3. Press **⌘⇧D**, then drag to select a region. Hold **Shift** for a square, hold **Space** to move the selection, or press **Esc** to cancel.
4. Save, copy, or pin your screenshot before switching apps, displays, or Spaces. Minimizing or closing the editor or starting another capture also discards the current screenshot without prompting.
5. Download Apple's language packs in **Settings → Translation** to translate selected text. Copy Cat defaults to Vietnamese and English.

Choose **Check for Updates…** in the Copy Cat menu or **Settings → About** to check for and install updates.

## Build and release

Open `Copy Cat.xcodeproj` in Xcode 26 or later. Debug has a separate bundle ID for its settings and screen capture permissions.

Install `dmgbuild==1.6.7` in a Python environment to build a local DMG.

```sh
scripts/build-dmg.sh 1.0.0
```

Push an increasing version tag such as `1.0.1` to run the **Release macOS DMG** workflow. To build an existing tag, run the workflow from `main` and enter the tag. Each release contains a universal DMG and its Sparkle update feed, `appcast.xml`.

Set the `SPARKLE_PRIVATE_KEY` repository secret to the EdDSA private key that matches `SUPublicEDKey` in `CopyCat/Info.plist`. The workflow uses that key to sign and verify both the DMG and the update feed. Keep the same bundle ID and Sparkle key across releases.

Without Apple credentials, the workflow publishes an ad-hoc signed build. macOS Gatekeeper may block the downloaded app because it has no Apple notarization.

To enable Developer ID signing and Apple notarization, set all five of these GitHub Actions secrets. Use the same Apple Developer Team for subsequent Developer ID releases.

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE_P12_BASE64` | Base64-encoded `.p12` containing the Developer ID Application certificate and its private key |
| `MACOS_CERTIFICATE_PASSWORD` | Password for the `.p12` file |
| `APPLE_NOTARY_KEY_BASE64` | Base64-encoded App Store Connect API key (`.p8`) |
| `APPLE_NOTARY_KEY_ID` | App Store Connect API key ID |
| `APPLE_NOTARY_ISSUER_ID` | App Store Connect API issuer ID |
