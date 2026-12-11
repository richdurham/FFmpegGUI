import AppKit
import UniformTypeIdentifiers

@MainActor
enum FilePanelHelper {
    static func pickFiles(
        allowsMultipleSelection: Bool = false,
        canChooseDirectories: Bool = false,
        canChooseFiles: Bool = true,
        allowedContentTypes: [UTType] = [],
        title: String = "Select Files"
    ) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowsMultipleSelection = allowsMultipleSelection
        panel.canChooseDirectories = canChooseDirectories
        panel.canChooseFiles = canChooseFiles
        if !allowedContentTypes.isEmpty {
            panel.allowedContentTypes = allowedContentTypes
        }
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func pickFolder(title: String = "Choose Folder") -> URL? {
        pickFiles(
            allowsMultipleSelection: false,
            canChooseDirectories: true,
            canChooseFiles: false,
            title: title
        ).first
    }

    static func saveFile(
        defaultName: String,
        directoryURL: URL? = nil,
        allowedContentTypes: [UTType] = [.movie],
        title: String = "Save Output"
    ) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = defaultName
        panel.directoryURL = directoryURL
        panel.allowedContentTypes = allowedContentTypes
        return panel.runModal() == .OK ? panel.url : nil
    }
}
