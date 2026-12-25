# FFmpegGUI for macOS (v2.2)

A native **macOS 15+ (Sequoia)** Media Studio built with Swift 6, SwiftUI, and a decoupled `FFmpegCore` engine. Designed around drag-and-drop workflows, Apple Silicon VideoToolbox hardware acceleration, actionable fix banners, live FFmpeg command previews, and a non-blocking background job queue.

## Features

- **Convert & Compress**
  - Single-file or batch queue with built-in and custom saved presets.
  - Apple Silicon VideoToolbox (`h264_videotoolbox`, `hevc_videotoolbox`, `prores_videotoolbox`) or software encoders (`libx264`, `libx265`, `libsvtav1`, `libvpx-vp9`, ProRes).
  - Rate control modes: CRF quality slider, target bitrate, or **Fit Under Size (MB)** (`8 MB Discord`, `25 MB Email`, `50 MB Slack`, or custom) with automatic bitrate calculation and 1-click downscale recommendations.
  - Batch filename templates (`{name}`, `{codec}`, `{width}`, `{height}`, `{fps}`, `{date}`, `{index}`) with live preview, resize/fit+pad/crop-to-fill, rotation/flip, custom flags, and 1-click odd-dimension fixes.
- **Interactive Cut & Trim**
  - Plays MP4/MOV directly in `AVPlayer`; automatically builds a scrubbable proxy for MKV/WebM with progress & cancel.
  - Visual timeline with **filmstrip thumbnails**, draggable trim handles, smart `MM:SS` / `HH:MM:SS.mmm` timecode fields, **Loop Trim Preview**, frame stepping (`←`/`→`, `Shift+←`/`Shift+→`), and shortcuts (`Space`, `I`, `O`).
  - Single Trim, Keep Segments, or Remove Segments (merged or exported as separate files), and Fast Lossless Copy or Frame-Accurate Re-encode.
- **Merge Clips**
  - Drag-to-reorder clip list with concurrent `ffprobe` mismatch detection.
  - Instant lossless concat when clips match, or 1-click normalized Fit+Pad / Crop-to-Fill / Stretch with automatic FPS and silent-audio alignment.
- **Extract / Strip Audio**
  - Batch extract audio tracks (M4A/AAC, MP3, FLAC, WAV, Opus, or lossless stream copy) with track selection and filename templates, or mute videos losslessly (`-c:v copy -an`).
- **Image Sequence ↔ Video**
  - **Images → Video**: Drop folders or selected images; fast `ImageIO` header probing, natural numeric sorting, scrollable **thumbnail preview strip** with 1-click frame exclusion, live output duration readout, `ffconcat` pipeline, 1-click Fit+Pad/Crop/Even fixes, ProRes 4444 alpha, ping-pong, and background audio.
  - **Video → Images**: Extract every frame, fixed FPS, every Nth frame, or an exact still count with upfront frame estimates.
- **GIF & Animated Loops**
  - 2-pass palette (`palettegen` → `paletteuse`) GIFs with dither and color controls, lossless APNG, and Animated WebP (when supported by your FFmpeg build).
- **Live Job Queue & macOS Integration (`⌘,`)**
  - Parallel background queue (`1–4` jobs) with real `-progress` percentage, speed, FPS, ETA, **before/after size savings**, **Quick Look preview**, **drag-out** to Finder/Slack, **1-click Send to Tool…** chaining, **Load Settings Back into Tool**, and persistent history across restarts.
  - Live progress bar on the Dock icon, automatic sleep prevention during encodes, and Finder **Open With** / Dock-drop routing.
  - Built-in **Homebrew Updates** checker and 1-click FFmpeg install/upgrade in **Settings → FFmpeg** with live output log, cancel support, and automatic capability refresh.

## Requirements

- **macOS 15.0 (Sequoia)** or later
- **FFmpeg & FFprobe** installed (e.g. via Homebrew: `brew install ffmpeg`)

## Building & Testing

### Core Package Tests (`FFmpegCore`)
```bash
cd Packages/FFmpegCore
swift test
```

### macOS App Build & Tests
Open `FFmpegGUI.xcodeproj` in Xcode, or run from Terminal:
```bash
xcodebuild -project FFmpegGUI.xcodeproj -scheme FFmpegGUI -destination 'platform=macOS' build
xcodebuild -project FFmpegGUI.xcodeproj -scheme FFmpegGUI -destination 'platform=macOS' test
```

## License

MIT License
