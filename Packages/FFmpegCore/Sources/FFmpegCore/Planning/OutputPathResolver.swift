import Foundation

/// Resolves output file URLs while respecting collision policies.
public enum OutputPathResolver {
    public static func resolve(
        proposedURL: URL,
        policy: FileCollisionPolicy,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        guard policy == .autoIncrement else {
            return proposedURL
        }
        if !fileExists(proposedURL) {
            return proposedURL
        }

        let directory = proposedURL.deletingLastPathComponent()
        let ext = proposedURL.pathExtension
        let stem = proposedURL.deletingPathExtension().lastPathComponent

        var counter = 1
        while counter < 10_000 {
            let candidateName = ext.isEmpty ? "\(stem)_\(counter)" : "\(stem)_\(counter).\(ext)"
            let candidateURL = directory.appendingPathComponent(candidateName)
            if !fileExists(candidateURL) {
                return candidateURL
            }
            counter += 1
        }
        return proposedURL
    }

    public static func suggestedOutputURL(
        for inputURL: URL,
        suffix: String,
        extension newExtension: String,
        preferredFolder: URL? = nil
    ) -> URL {
        let dir = preferredFolder ?? inputURL.deletingLastPathComponent()
        let stem = inputURL.deletingPathExtension().lastPathComponent
        let fileName = suffix.isEmpty ? "\(stem).\(newExtension)" : "\(stem)_\(suffix).\(newExtension)"
        return dir.appendingPathComponent(fileName)
    }
}
