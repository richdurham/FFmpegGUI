import SwiftUI

/// Single-window workspaces rendered as a unified horizontal tab bar in FFmpegGUI.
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

    var tabTitle: String {
        switch self {
        case .convert: return "Convert"
        case .cutTrim: return "Cut & Trim"
        case .merge: return "Merge"
        case .audio: return "Audio"
        case .imageSequence: return "Images ↔ Video"
        case .gifMaker: return "GIF & Loops"
        }
    }

    var shortHint: String {
        switch self {
        case .convert: return "Shrink, change format, or fit under a file size"
        case .cutTrim: return "Trim start/end or cut out sections visually"
        case .merge: return "Join multiple clips into one video"
        case .audio: return "Pull out audio or mute a video losslessly"
        case .imageSequence: return "Turn image stacks into video or extract frames"
        case .gifMaker: return "Create crisp looping GIFs and APNGs"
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

    var accentColor: Color {
        switch self {
        case .convert: return .accentColor
        case .cutTrim: return .orange
        case .merge: return .indigo
        case .audio: return .teal
        case .imageSequence: return .mint
        case .gifMaker: return .purple
        }
    }

    var shortcutDigit: KeyEquivalent {
        switch self {
        case .convert: return "1"
        case .cutTrim: return "2"
        case .merge: return "3"
        case .audio: return "4"
        case .imageSequence: return "5"
        case .gifMaker: return "6"
        }
    }

    var shortcutDisplay: String {
        switch self {
        case .convert: return "⌘1"
        case .cutTrim: return "⌘2"
        case .merge: return "⌘3"
        case .audio: return "⌘4"
        case .imageSequence: return "⌘5"
        case .gifMaker: return "⌘6"
        }
    }

    var next: Workspace {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .convert }
        return all[(idx + 1) % all.count]
    }

    var previous: Workspace {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .convert }
        return all[(idx - 1 + all.count) % all.count]
    }

    static let mediaWorkspaces: [Workspace] = [.convert, .cutTrim, .merge, .audio]
    static let frameWorkspaces: [Workspace] = [.imageSequence, .gifMaker]
}
