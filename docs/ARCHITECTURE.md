# FFmpegGUI v2.1 Architecture

FFmpegGUI v2.1 separates all FFmpeg domain logic, probing, command planning, and process execution from the macOS SwiftUI interface.

## Module Boundaries

### 1. `Packages/FFmpegCore` (Pure Swift 6 Local Package)
Zero UI (`SwiftUI` / `AppKit`) imports.

- **`Environment/`**: Locates `ffmpeg` and `ffprobe` across Homebrew (`/opt/homebrew/bin`, `/usr/local/bin`), MacPorts, system paths, `$PATH`, and user-configured overrides, then queries `ffmpeg -encoders` for hardware acceleration (VideoToolbox) and codec availability.
- **`Models/`**: `Codable, Sendable, Equatable` operation specs (`ConvertSpec`, `CutTrimSpec`, `MergeSpec`, `AudioOperationSpec`, `ImageToVideoSpec`, `VideoToFramesSpec`, `AnimatedLoopSpec`), probed metadata (`MediaInfo`, `ImageSequenceAnalysis`), actionable `MediaWarning` / `FixAction` types, and `SavedPreset`.
- **`Probing/`**:
  - `MediaProber`: Asynchronous `ffprobe` JSON stream/container parser.
  - `ImageSequenceProber`: Header-only `ImageIO` (`CGImageSource`) probing with natural numeric sorting (`localizedStandardCompare`) and actionable dimension mismatch/odd-dimension warnings.
  - `MergeAnalyzer`: Concurrent `TaskGroup` probing across clips to detect resolution, codec, FPS, and audio mismatches.
- **`Planning/`**:
  - `ExecutionPlanner`: Pure compiler (`Spec -> ExecutionPlan`). Guarantees 1:1 parity between the live command preview and executed steps.
  - `FilenameTemplateEngine`: Safe token substitution (`{name}`, `{codec}`, `{width}`, `{height}`, `{fps}`, `{date}`, `{index}`) with separator collapsing and path sanitization.
  - `TargetSizeCalculator`: Computes safe video/audio bitrates to fit under a target file size (MB) with ~5% container overhead and actionable downscale warnings.
  - `FilterGraphBuilder`: Pure filter-chain and `ffconcat` manifest builders.
  - `ArgumentTokenizer`: Quote-aware shell-free tokenizer for user custom flags.
- **`Execution/`**:
  - `ProgressParser`: Incremental parser for FFmpeg's `-progress pipe:1 -nostats` stream.
  - `FFmpegProcessRunner`: Async `Process` runner with `OSAllocatedUnfairLock`-guarded cancellation and `ActiveProcessRegistry` cleanup.
  - `JobHistoryStore`: Persists the last 50 completed/failed/cancelled jobs (`history.json`) including before/after file sizes and `JobOriginSpec` for reloading settings.
  - `JobQueue`: `@MainActor @Observable` concurrency-limited queue (`1...4` workers) handling multi-step plans, temporary artifact cleanup, retries, and history persistence.
- **`Presets/`**: Built-in curated presets and JSON persistence in `~/Library/Application Support/FFmpegGUI/presets.json`.

### 2. `FFmpegGUI` (Native macOS 15 SwiftUI App)
- Uses `NavigationSplitView` + trailing `.inspector()` for the background Job Queue + native `Settings` (`⌘,`).
- Every tool follows the same flow: **Drop Zone + Metadata Badges → Actionable Fix Banners → Presets → Grouped Controls → Live Command Preview + Queue & Run**.
