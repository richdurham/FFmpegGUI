import Foundation
import os

/// Parsed subset of `brew info --json=v2 ffmpeg`.
public struct HomebrewFormulaInfo: Sendable, Equatable {
    public let installedVersion: String?
    public let latestVersion: String
    public let isOutdated: Bool

    public init(installedVersion: String?, latestVersion: String, isOutdated: Bool) {
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.isOutdated = isOutdated
    }
}

/// High-level Homebrew FFmpeg installation and update status.
public enum HomebrewStatus: Sendable, Equatable {
    case notInstalled
    case formulaNotInstalled(brewURL: URL, latestVersion: String)
    case upToDate(brewURL: URL, installedVersion: String, latestVersion: String)
    case updateAvailable(brewURL: URL, installedVersion: String, latestVersion: String)
}

/// Errors produced while checking, installing, or upgrading FFmpeg via Homebrew.
public enum HomebrewUpdateError: Error, LocalizedError, Sendable, Equatable {
    case brewNotFound
    case invalidResponse(String)
    case commandFailed(command: String, code: Int32, detail: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .brewNotFound:
            return "Homebrew was not found on this Mac."
        case .invalidResponse(let message):
            return "Could not read Homebrew response: \(message)"
        case .commandFailed(let command, let code, let detail):
            if detail.isEmpty {
                return "`\(command)` exited with status code \(code)."
            }
            return "`\(command)` failed (\(code)): \(detail)"
        case .cancelled:
            return "Homebrew operation cancelled."
        }
    }
}

/// Shell-free wrapper around Homebrew for checking and upgrading the `ffmpeg` formula.
public enum HomebrewUpdater {
    public static let defaultBrewPaths: [String] = [
        "/opt/homebrew/bin/brew",
        "/usr/local/bin/brew"
    ]

    public static func locateBrew(
        environmentPATH: String? = ProcessInfo.processInfo.environment["PATH"],
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        var candidates: [String] = defaultBrewPaths

        if let pathEnv = environmentPATH {
            for dir in pathEnv.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("brew").path
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }

        return candidates.first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    public static func brewEnvironment(
        for brewURL: URL,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        disableAutoUpdate: Bool
    ) -> [String: String] {
        var env = baseEnvironment

        var pathParts: [String] = []
        let requiredDirs = [
            brewURL.deletingLastPathComponent().path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]
        for dir in requiredDirs where !dir.isEmpty && !pathParts.contains(dir) {
            pathParts.append(dir)
        }
        if let existingPath = baseEnvironment["PATH"] {
            for dir in existingPath.split(separator: ":").map(String.init) where !dir.isEmpty && !pathParts.contains(dir) {
                pathParts.append(dir)
            }
        }

        env["PATH"] = pathParts.joined(separator: ":")
        env["HOMEBREW_NO_COLOR"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        if disableAutoUpdate {
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        }
        return env
    }

    public static func parseBrewInfoJSON(_ data: Data) throws -> HomebrewFormulaInfo {
        let decoded: BrewInfoPayload
        do {
            decoded = try JSONDecoder().decode(BrewInfoPayload.self, from: data)
        } catch {
            throw HomebrewUpdateError.invalidResponse(error.localizedDescription)
        }

        guard let formula = decoded.formulae.first else {
            throw HomebrewUpdateError.invalidResponse("No formula entry found for ffmpeg.")
        }

        guard let stableRaw = formula.versions.stable?.trimmingCharacters(in: .whitespacesAndNewlines),
              !stableRaw.isEmpty else {
            throw HomebrewUpdateError.invalidResponse("Missing stable version for ffmpeg.")
        }

        let revision = formula.revision ?? 0
        let latestVersion = revision > 0 ? "\(stableRaw)_\(revision)" : stableRaw

        let installedVersion: String?
        if formula.installed.isEmpty {
            installedVersion = nil
        } else if let linked = formula.linkedKeg?.trimmingCharacters(in: .whitespacesAndNewlines), !linked.isEmpty {
            installedVersion = linked
        } else {
            installedVersion = formula.installed.last?.version
        }

        let isOutdated: Bool
        if let installedVersion {
            isOutdated = formula.outdated ?? (installedVersion != latestVersion)
        } else {
            isOutdated = false
        }

        return HomebrewFormulaInfo(
            installedVersion: installedVersion,
            latestVersion: latestVersion,
            isOutdated: isOutdated
        )
    }

    public static func checkForUpdate(
        brewURL: URL? = nil,
        refreshIndex: Bool = true
    ) async throws -> HomebrewStatus {
        guard let resolvedBrew = brewURL ?? locateBrew() else {
            return .notInstalled
        }

        return try await Task.detached(priority: .userInitiated) {
            let env = brewEnvironment(for: resolvedBrew, disableAutoUpdate: true)

            if refreshIndex {
                let updateResult = try await runBufferedCommand(
                    executable: resolvedBrew,
                    arguments: ["update"],
                    environment: env
                )
                if updateResult.status != 0 {
                    throw HomebrewUpdateError.commandFailed(
                        command: "brew update",
                        code: updateResult.status,
                        detail: lastMeaningfulLine(from: updateResult.stderr, fallback: updateResult.stdout)
                    )
                }
            }

            let infoResult = try await runBufferedCommand(
                executable: resolvedBrew,
                arguments: ["info", "--json=v2", "ffmpeg"],
                environment: env
            )
            if infoResult.status != 0 {
                throw HomebrewUpdateError.commandFailed(
                    command: "brew info",
                    code: infoResult.status,
                    detail: lastMeaningfulLine(from: infoResult.stderr, fallback: infoResult.stdout)
                )
            }

            let info = try parseBrewInfoJSON(infoResult.stdout)
            guard let installedVersion = info.installedVersion else {
                return .formulaNotInstalled(brewURL: resolvedBrew, latestVersion: info.latestVersion)
            }
            if info.isOutdated {
                return .updateAvailable(
                    brewURL: resolvedBrew,
                    installedVersion: installedVersion,
                    latestVersion: info.latestVersion
                )
            }
            return .upToDate(
                brewURL: resolvedBrew,
                installedVersion: installedVersion,
                latestVersion: info.latestVersion
            )
        }.value
    }

    public static func upgradeOrInstall(
        brewURL: URL,
        installIfMissing: Bool,
        registry: ActiveProcessRegistry,
        cancellation: ProcessCancellationToken,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws {
        if cancellation.isCancelled {
            throw HomebrewUpdateError.cancelled
        }

        let subcommand = installIfMissing ? "install" : "upgrade"
        let commandName = "brew \(subcommand)"
        let processID = UUID()
        let env = brewEnvironment(for: brewURL, disableAutoUpdate: false)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = brewURL
            process.arguments = [subcommand, "ffmpeg"]
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutBuffer = OSAllocatedUnfairLock(initialState: "")
            let stderrBuffer = OSAllocatedUnfairLock(initialState: "")
            let lastNonEmptyLine = OSAllocatedUnfairLock(initialState: "")

            let emitChunk: @Sendable (String, OSAllocatedUnfairLock<String>) -> Void = { chunk, buffer in
                let lines = buffer.withLock { buf -> [String] in
                    buf.append(chunk)
                    var completed: [String] = []
                    while let sepIdx = buf.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
                        let line = String(buf[..<sepIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                        buf.removeSubrange(...sepIdx)
                        if !line.isEmpty {
                            completed.append(line)
                        }
                    }
                    return completed
                }
                for line in lines {
                    lastNonEmptyLine.withLock { $0 = line }
                    onLogLine(line)
                }
            }

            let flushBuffer: @Sendable (Data, OSAllocatedUnfairLock<String>) -> Void = { data, buffer in
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                let tail = buffer.withLock { buf -> [String] in
                    buf.append(chunk)
                    let lines = buf
                        .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    buf.removeAll()
                    return lines
                }
                for line in tail {
                    lastNonEmptyLine.withLock { $0 = line }
                    onLogLine(line)
                }
            }

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = String(data: data, encoding: .utf8) else { return }
                emitChunk(chunk, stdoutBuffer)
            }

            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = String(data: data, encoding: .utf8) else { return }
                emitChunk(chunk, stderrBuffer)
            }

            process.terminationHandler = { finishedProcess in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                registry.unregister(id: processID)

                let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                flushBuffer(remainingOut, stdoutBuffer)

                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                flushBuffer(remainingErr, stderrBuffer)

                if cancellation.isCancelled {
                    continuation.resume(throwing: HomebrewUpdateError.cancelled)
                } else if finishedProcess.terminationStatus == 0 {
                    continuation.resume(returning: ())
                } else {
                    let detail = lastNonEmptyLine.withLock { $0 }
                    continuation.resume(
                        throwing: HomebrewUpdateError.commandFailed(
                            command: commandName,
                            code: finishedProcess.terminationStatus,
                            detail: detail
                        )
                    )
                }
            }

            do {
                registry.register(process, id: processID)
                cancellation.attach(processID: processID, registry: registry)
                try process.run()
            } catch {
                registry.unregister(id: processID)
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(
                    throwing: HomebrewUpdateError.commandFailed(
                        command: commandName,
                        code: -1,
                        detail: error.localizedDescription
                    )
                )
            }
        }
    }

    // MARK: - Private Helpers

    private struct BufferedCommandResult: Sendable {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private static func runBufferedCommand(
        executable: URL,
        arguments: [String],
        environment: [String: String]
    ) async throws -> BufferedCommandResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        let stderrTask = Task.detached(priority: .userInitiated) {
            stderrPipe.fileHandleForReading.readDataToEndOfFile()
        }
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = await stderrTask.value
        process.waitUntilExit()

        return BufferedCommandResult(
            status: process.terminationStatus,
            stdout: stdoutData,
            stderr: stderrData
        )
    }

    private static func lastMeaningfulLine(from primary: Data, fallback: Data) -> String {
        for data in [primary, fallback] {
            if let text = String(data: data, encoding: .utf8) {
                let lines = text
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if let last = lines.last {
                    return last
                }
            }
        }
        return ""
    }

    private struct BrewInfoPayload: Decodable {
        let formulae: [BrewFormulaPayload]
    }

    private struct BrewFormulaPayload: Decodable {
        let versions: BrewVersionsPayload
        let revision: Int?
        let linkedKeg: String?
        let installed: [BrewInstalledPayload]
        let outdated: Bool?

        enum CodingKeys: String, CodingKey {
            case versions
            case revision
            case linkedKeg = "linked_keg"
            case installed
            case outdated
        }
    }

    private struct BrewVersionsPayload: Decodable {
        let stable: String?
    }

    private struct BrewInstalledPayload: Decodable {
        let version: String
    }
}
