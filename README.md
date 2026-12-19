# FrameFit

**FrameFit** is a native macOS app and CLI built for photographers who want crisp, color-accurate batch resizing, gallery/EXIF framing, seamless carousel splits, and one-click AirDrop to iPhone—without sacrificing image quality.

![FrameFit macOS app preview showing a 3-slide seamless carousel split with Blurred EXIF Frame](docs/screenshot.jpg)

---

## Download & Install (macOS 14+ · Universal Apple Silicon & Intel)

1. Download the latest **`FrameFit-vX.Y.Z-macOS.dmg`** from [**GitHub Releases**](https://github.com/rigualj/FrameFit/releases/latest).
2. Double-click the `.dmg` and drag **FrameFit.app** into your **Applications** folder.
3. **First-time macOS Gatekeeper notice:** Because FrameFit is distributed directly without a paid Apple Developer ID certificate, macOS may show a warning on first launch. To open it:
   - Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *FrameFit*, **or**
   - Run this once in Terminal:
     ```bash
     xattr -cr /Applications/FrameFit.app
     ```
4. *(Optional CLI)* To use `framefit` from Terminal, copy the `framefit` binary from the DMG into `/opt/homebrew/bin/framefit` (Apple Silicon) or `/usr/local/bin/framefit` (Intel).

---

## Key Features

- **Photographer-Grade Resizing Engine** — Zero external dependencies; built natively on Apple `Accelerate / vImage`, `CoreGraphics`, `CoreText`, and `ImageIO`:
  1. **Color-Managed Linear-Light Decoding** — Decodes sRGB, Display P3, Adobe RGB, and ProPhoto RGB JPEGs via Apple ColorSync into 32-bit float linear light (`linearSRGB`).
  2. **Lossless EXIF Orientation** — Rotates/flips pixels upright before resizing.
  3. **Linear-Light Lanczos5 Resampling** — Avoids dark gamma-halos and aliasing on fine detail (foliage, hair, skies, architecture).
  4. **sRGB ICC Conversion** — Accurate colors across Instagram, TikTok, and Reddit.
  5. **Dual-Frequency Screen Sharpening** — Luminance-only micro-acutance + subtle local clarity with sky noise masking and bright-halo suppression (`Standard` calibrated to Lightroom's *Sharpen for Screen: Standard*).
  6. **Full `4:4:4` Chroma & Lossless PNG** — Defaults to `4:4:4` full-chroma JPEG, with custom-quality `4:2:0` JPEG and lossless `PNG` options.
  7. **TPDF Dithering & Privacy-Aware Metadata** — Eliminates 8-bit sky banding and strips GPS/camera EXIF by default while keeping Copyright & Artist tags.
- **EXIF & Caption Frames** — Toggle a **Blurred Photo** ambient backdrop or **Solid Gallery Mat** (`White`, `Gallery Cream`, `Charcoal`, `Black`, or custom color) overlaying normalized camera brand/model, optional lens, shot exposure (`mm`, `f/`, shutter, `ISO`), and an optional custom handle/caption (`@yourhandle`), with automatic light/dark contrast.
- **Composition Grid Overlay** — Bake crisp, pixel-snapped **3×3 Rule of Thirds**, **Golden Ratio (Phi)**, **2×2 Center Cross**, or **4×4** social composition grid lines (with customizable weight, opacity, white/black ink, bright-sky contrast shadow, and optional camera viewfinder brackets & focus ring) cleanly clipped to the photo bounds—either **per slide** or across a **full panorama** when carousel slicing.
- **Seamless Carousel Split + Interactive Drag Reframing** — Slice wide 3:2 or panoramic photos across **2 or 3** seamless slides (`_01`, `_02`, `_03`) with live cut guides and direct drag-to-reframe (automatically vertical or horizontal) remembered per photo.
- **Apple Photos Round-Trip** — Pick one or many photos straight from your native Apple Photos library (including Albums, Favorites, HEIC/JPEG, and iCloud Photos) with full EXIF intact, then save single exports, 2/3-slide carousel slices (in exact swipe order), or batches straight back into a dedicated **`FrameFit`** album (or custom album) in Apple Photos—syncing automatically to your iPhone via iCloud Photos.
- **Single, Selective & Multi-Target Export + Built-In AirDrop** — Export an entire folder across multiple platforms in one click, or `⌘-Click` / check / right-click individual photos to **Export & AirDrop** straight to your iPhone or **Save to Apple Photos**.
- **Lightroom-Style Filmstrip Navigation** — Use `←` / `→` arrow keys (`⇧+←/→` to extend selection, `Esc`/`Return` to leave text fields) to browse your shoot smoothly.

---

## Built-in Platform Presets

| Preset ID | Platform | Dimensions & Framing | Default Subfolder |
| :--- | :--- | :--- | :--- |
| `instagram-smart` | Instagram High-Res | `1440px` wide · Pads only if outside `4:5` – `1.91:1` (up to `1440 × 1800`) | `instagram/` |
| `instagram-4x5` | Instagram High-Res | Uniform `1440 × 1800px` · High-res `4:5` portrait & carousels | `instagram-4x5/` |
| `instagram-3x4` | Instagram High-Res | Uniform `1440 × 1920px` · Matches `3:4` profile grid | `instagram-3x4/` |
| `instagram-1x1` | Instagram High-Res | Uniform `1440 × 1440px` · High-res square framing | `instagram-1x1/` |
| `instagram-1080-smart` | Instagram Classic | `1080px` wide · Pads only if outside `4:5` – `1.91:1` | `instagram-1080/` |
| `instagram-1080-4x5` | Instagram Classic | Uniform `1080 × 1350px` · Classic `4:5` baseline | `instagram-1080-4x5/` |
| `instagram-1080-3x4` | Instagram Classic | Uniform `1080 × 1440px` · Classic `3:4` baseline | `instagram-1080-3x4/` |
| `instagram-1080-1x1` | Instagram Classic | Uniform `1080 × 1080px` · Classic square baseline | `instagram-1080-1x1/` |
| `stories-tiktok` | Stories & TikTok | Uniform `1080 × 1920px` (`9:16`) | `stories-tiktok/` |
| `stories-tiktok-hd` | Stories & TikTok HD | Uniform `1440 × 2560px` (`9:16`) | `stories-tiktok-hd/` |
| `reddit-2048` | Reddit Standard | Max `2048px` long edge · Original aspect ratio | `reddit-2048/` |
| `reddit-4096` | Reddit High-Res | Max `4096px` long edge · Photography subreddits | `reddit-4096/` |

---

## CLI Usage

```bash
# Default: Instagram High-Res Smart Fit (1440px, 4:4:4 chroma, Standard screen sharpening)
framefit ~/Photos/Kyoto

# Uniform 1440x1800 carousel with 4% gallery white mat
framefit ~/Photos/Kyoto -p instagram-4x5 -b white -m 4

# Blurred EXIF Frame with custom handle
framefit ~/Photos/Kyoto -p instagram-4x5 --exif-frame --caption "@yourhandle"

# Solid Gallery Mat EXIF Frame (archival print look on gallery cream mat)
framefit ~/Photos/Kyoto -p instagram-4x5 --exif-solid -b cream --caption "@yourhandle"

# Seamless 2-slide carousel split with custom vertical/horizontal crop offset (-1.0 to 1.0)
framefit ~/Photos/Pano/hero.jpg -p instagram-4x5 --split 2 --split-offset -0.35

# Multi-target export: export one folder to Instagram, Reddit 4K, and Stories in one command
framefit ~/Photos/Kyoto -p instagram-4x5,reddit-4096,stories-tiktok

# List all built-in presets
framefit presets
```

---

## Building from Source

```bash
# Build Universal macOS App (dist/FrameFit.app), CLI (dist/framefit), DMG, and ZIP
./scripts/build-app.sh
```

Automated GitHub Releases: pushing any version tag (e.g. `git tag v1.3.0 && git push origin v1.3.0`) triggers [release.yml](.github/workflows/release.yml) to test, build a Universal macOS DMG + ZIP, and publish the release automatically.
