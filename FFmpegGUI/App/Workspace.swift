import Foundation

/// Sidebar workspaces for FFmpegGUI v2.0.
enum Workspace: String, CaseIterable, Identifiable, Hashable {
    case convert
    case cutTrim
    case merge
    case audio
    case imageSequence
    case gifMaker

    var id: String { rawValue }

    var title: String {
        switch self {
        case .convert: return "Convert & Compress"
        case .cutTrim: return "Cut & Trim"
        case .merge: return "Merge Clips"
        case .audio: return "Extract / Strip Audio"
        case .imageSequence: return "Image Sequence ↔ Video"
        case .gifMaker: return "GIF & Animated Loops"
        }
    }

    var systemImage: String {
        switch self {
        case .convert: return "arrow.triangle.2.circlepath"
        case .cutTrim: return "scissors"
        case .merge: return "film.stack"
        case .audio: return "waveform"
        case .imageSequence: return "photo.stack"
        case .gifMaker: return "sparkles.rectangle.stack"
        }
    }

    static let mediaWorkspaces: [Workspace] = [.convert, .cutTrim, .merge, .audio]
    static let frameWorkspaces: [Workspace] = [.imageSequence, .gifMaker]
}
