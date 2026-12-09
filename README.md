# FrameFit

**FrameFit** is a native macOS app and CLI built for photographers who want crisp, color-accurate batch resizing and border framing for Instagram, TikTok, and Reddit—without sacrificing image quality.

## Why Photographers Care About This Pipeline

Every image passes through a color-managed, high-precision native macOS pipeline (`Accelerate / vImage`, `CoreGraphics`, and `ImageIO` — zero external dependencies):

1. **Color-Managed Linear-Light Decoding** — Decodes full-size JPEGs (sRGB, Display P3, Adobe RGB, ProPhoto RGB) via Apple ColorSync into 32-bit floating-point linear light (`linearSRGB`).
2. **Lossless EXIF Orientation** — Rotates/flips pixels upright before resizing so vertical shots never export sideways.
3. **Linear-Light Lanczos5 Resampling** — Uses `vImage`'s 5-lobed Lanczos filter (`kvImageHighQualityResampling`) in linear light to avoid dark gamma-halos and aliasing on fine detail (foliage, hair, skies, architecture).
4. **sRGB ICC Conversion** — Converts cleanly to standard `sRGB IEC61966-2.1` so colors match accurately on Instagram, TikTok, and Reddit.
5. **Dual-Frequency Screen Sharpening** — Rec.709 luminance-only micro-acutance (`~0.5px`) + subtle local clarity with smoothstep sky/bokeh noise masking and asymmetric bright-halo suppression. `Standard` is calibrated to match Lightroom's *Sharpen for Screen: Standard*.
6. **Full `4:4:4` Chroma & Lossless PNG** — Defaults to `4:4:4` full-chroma JPEG (eliminating `4:2:0` color edge softening), with options for custom-quality `4:2:0` JPEG or lossless `PNG`.
7. **TPDF Dithering & Crisp Borders** — Subtle triangular-PDF dithering prevents 8-bit sky banding before compositing centered onto exact pixel borders.
8. **Privacy-Aware Metadata** — Defaults to stripping GPS coordinates and camera EXIF while preserving Copyright & Artist tags (with options to strip all or preserve all).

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

## Building & Packaging

```bash
# Build release macOS app (dist/FrameFit.app) + CLI (dist/framefit)
./scripts/build-app.sh
```

Optional installation:
```bash
cp -R dist/FrameFit.app /Applications/
cp dist/framefit /usr/local/bin/framefit
```

## CLI Usage

```bash
# Default: Instagram High-Res Smart Fit (1440px, 4:4:4 chroma, Standard screen sharpening)
framefit ~/Photos/Kyoto

# Uniform 1440x1800 carousel with 4% gallery white mat
framefit ~/Photos/Kyoto -p instagram-4x5 -b white -m 4

# Lossless PNG export with High sharpening
framefit ~/Photos/Kyoto -p instagram-4x5 -f png -s high

# Blurred EXIF Frame with custom handle
framefit ~/Photos/Kyoto -p instagram-4x5 --exif-frame --caption "@yourhandle"

# Solid Gallery Mat EXIF Frame (Leica/Polaroid print look on gallery cream mat)
framefit ~/Photos/Kyoto -p instagram-4x5 --exif-solid -b cream --caption "@yourhandle"

# Seamless 2-slide carousel split for wide 3:2 or panoramic photos (_01.jpg, _02.jpg)
framefit ~/Photos/Pano -p instagram-4x5 --split 2

# Multi-target export: export one folder to Instagram, Reddit 4K, and Stories in one command
framefit ~/Photos/Kyoto -p instagram-4x5,reddit-4096,stories-tiktok

# Export just a single photo (or multiple specific photos) directly
framefit ~/Photos/Kyoto/hero.jpg -p instagram-4x5 --split 2

# Classic 1080x1350 carousel
framefit ~/Photos/Kyoto -p 1080-4x5 -b white

# Preview computed dimensions without writing files
framefit ~/Photos/Kyoto --dry-run

# List all presets
framefit presets
```
