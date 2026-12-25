import Foundation

/// Token values available when rendering a batch output filename template.
public struct FilenameTemplateContext: Sendable, Equatable {
    public var originalName: String
    public var codec: String?
    public var width: Int?
    public var height: Int?
    public var fps: Double?
    public var index: Int?
    public var date: Date

    public init(
        originalName: String,
        codec: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        fps: Double? = nil,
        index: Int? = nil,
        date: Date = Date()
    ) {
        self.originalName = originalName
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.index = index
        self.date = date
    }
}

/// Safe batch output filename template renderer.
public enum FilenameTemplateEngine {
    public static let defaultConvertTemplate = "{name}_converted"
    public static let defaultAudioTemplate = "{name}_audio"
    public static let availableTokens: [String] = [
        "{name}", "{codec}", "{width}", "{height}", "{fps}", "{date}", "{index}"
    ]

    public static func render(template: String, context: FilenameTemplateContext) -> String {
        let baseTemplate = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseTemplate.isEmpty else {
            return sanitize(context.originalName)
        }

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: context.date)

        let codecStr = context.codec?
            .replacingOccurrences(of: "lib", with: "")
            .replacingOccurrences(of: "_videotoolbox", with: "")
            .lowercased() ?? ""
        let widthStr = context.width.map { "\($0)" } ?? ""
        let heightStr = context.height.map { "\($0)" } ?? ""
        let fpsStr: String
        if let fps = context.fps, fps > 0 {
            fpsStr = fps.rounded() == fps ? "\(Int(fps))fps" : String(format: "%.2gfps", fps)
        } else {
            fpsStr = ""
        }
        let indexStr = context.index.map { String(format: "%02d", $0) } ?? ""

        var rendered = baseTemplate
            .replacingOccurrences(of: "{name}", with: context.originalName)
            .replacingOccurrences(of: "{codec}", with: codecStr)
            .replacingOccurrences(of: "{width}", with: widthStr)
            .replacingOccurrences(of: "{height}", with: heightStr)
            .replacingOccurrences(of: "{fps}", with: fpsStr)
            .replacingOccurrences(of: "{date}", with: dateStr)
            .replacingOccurrences(of: "{index}", with: indexStr)

        rendered = sanitize(rendered)
        rendered = collapseSeparators(rendered)

        if rendered.isEmpty {
            return sanitize(context.originalName)
        }
        return rendered
    }

    public static func resolveOutputURL(
        template: String,
        context: FilenameTemplateContext,
        extension newExtension: String,
        directory: URL
    ) -> URL {
        let stem = render(template: template, context: context)
        let ext = newExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let filename = ext.isEmpty ? stem : "\(stem).\(ext)"
        return directory.appendingPathComponent(filename)
    }

    private static func sanitize(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\\0\r\n")
        return raw.components(separatedBy: invalid).joined(separator: "_")
    }

    private static func collapseSeparators(_ raw: String) -> String {
        var result = raw
        // Collapse repeated underscores/hyphens and dangling separator pairs like "_-" or "p" left empty
        while result.contains("__") { result = result.replacingOccurrences(of: "__", with: "_") }
        while result.contains("--") { result = result.replacingOccurrences(of: "--", with: "-") }
        while result.contains("  ") { result = result.replacingOccurrences(of: "  ", with: " ") }
        result = result.replacingOccurrences(of: "_-", with: "_")
        result = result.replacingOccurrences(of: "-_", with: "-")
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "_- "))
        return result
    }
}
