import Foundation

/// Preserves the typed operation spec that produced a queued job so settings can be reloaded later.
public enum JobOriginSpec: Codable, Sendable, Equatable {
    case convert(ConvertSpec)
    case cutTrim(CutTrimSpec)
    case merge(MergeSpec)
    case audio(AudioOperationSpec)
    case imageToVideo(ImageToVideoSpec)
    case videoToFrames(VideoToFramesSpec)
    case animatedLoop(AnimatedLoopSpec)

    public var inputURLs: [URL] {
        switch self {
        case .convert(let s): return [s.inputURL]
        case .cutTrim(let s): return [s.inputURL]
        case .merge(let s): return s.clipInfos.map(\.url)
        case .audio(let s): return [s.inputURL]
        case .imageToVideo(let s): return s.entries.map(\.url)
        case .videoToFrames(let s): return [s.inputURL]
        case .animatedLoop(let s): return [s.inputURL]
        }
    }
}
