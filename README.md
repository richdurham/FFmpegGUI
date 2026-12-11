# FFmpegGUI for macOS (v2.0)

A native **macOS 15+ (Sequoia)** Media Studio built with Swift 6, SwiftUI, and a decoupled `FFmpegCore` engine. Designed around drag-and-drop workflows, Apple Silicon VideoToolbox hardware acceleration, actionable fix banners, live FFmpeg command previews, and a non-blocking background job queue.

## Features

- **Convert & Compress**
  - Single-file or batch queue with built-in and custom saved presets.
  - Apple Silicon VideoToolbox (`h264_videotoolbox`, `hevc_videotoolbox`, `prores_videotoolbox`) or software encoders (`libx264`, `libx265`, `libsvtav1`, `libvpx-vp9`, ProRes).
  - Intuitive CRF quality slider (or target bitrate), resize/fit+pad/crop-to-fill, rotation/flip, and 1-click odd-dimension fixes.
- **Interactive Cut & Trim**
  - Plays MP4/MOV directly in `AVPlayer`; automatically builds a scrubbable proxy for MKV/WebM with progress & cancel.
  - Visual timeline with draggable trim handles, frame stepping (`-1f`/`+1f`, `-1s`/`+1s`), and keyboard shortcuts (`Space`, `I`, `O`).
  - Single Trim, Keep Segments, or Remove Segments (merged or exported as separate files), with Fast Lossless Copy or Frame-Accurate Re-encode.
- **Merge Clips**
  - Drag-to-reorder clip list with concurrent `ffprobe` mismatch detection.
  - Instant lossless concat when clips match, or 1-click normalized Fit+Pad / Crop-to-Fill / Stretch with automatic FPS and silent-audio alignment.
- **Extract / Strip Audio**
  - Batch extract audio tracks (M4A/AAC, MP3, FLAC, WAV, Opus, or lossless stream copy) or mute videos losslessly (`-c:v copy -an`).
- **Image Sequence ↔ Video**
  - **Images → Video**: Drop folders or selected images; fast `ImageIO` header probing, natural numeric sorting, `ffconcat` pipeline, 1-click Fit+Pad/Crop/Even fixes, ProRes 4444 alpha, ping-pong, and background audio.
  - **Video → Images**: Extract every frame, fixed FPS, every Nth frame, or an exact still count with upfront frame estimates.
- **GIF & Animated Loops**
  - 2-pass palette (`palettegen` → `paletteuse`) GIFs with dither and color controls, lossless APNG, and Animated WebP (when supported by your FFmpeg build).
- **Live Job Queue & Settings (`⌘,`)**
  - Parallel background queue (`1–4` jobs) with real `-progress` percentage, speed, FPS, ETA, Finder reveal, and copyable logs.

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
