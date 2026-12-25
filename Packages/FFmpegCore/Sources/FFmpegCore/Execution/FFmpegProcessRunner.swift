import Foundation
import os

public enum FFmpegExecutionError: Error, LocalizedError, Sendable {
    case launchFailed(String)
    case nonZeroExit(code: Int32, lastErrorLine: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let msg):
            return "Could not launch FFmpeg: \(msg)"
        case .nonZeroExit(let code, let lastLine):
            if lastLine.isEmpty {
                return "FFmpeg exited with status code \(code)."
            }
            return "FFmpeg failed (\(code)): \(lastLine)"
        case .cancelled:
            return "Job cancelled."
        }
    }
}

/// Thread-safe registry of running child processes so app termination never leaves orphan ffmpeg processes.
public final class ActiveProcessRegistry: Sendable {
    private let processes = OSAllocatedUnfairLock(initialState: [UUID: Process]())

    public init() {}

    public func register(_ process: Process, id: UUID) {
        processes.withLock { $0[id] = process }
    }

    public func unregister(id: UUID) {
        _ = processes.withLock { $0.removeValue(forKey: id) }
    }

    public func terminate(id: UUID) {
        let proc = processes.withLock { $0[id] }
        proc?.terminate()
    }

    public func terminateAll() {
        let all = processes.withLock { Array($0.values) }
        for proc in all where proc.isRunning {
            proc.terminate()
        }
    }
}

/// Thread-safe handle allowing cancellation of a running `FFmpegProcessRunner` invocation.
public final class ProcessCancellationToken: Sendable {
    private struct State {
        var cancelled = false
        var processID: UUID?
        var registry: ActiveProcessRegistry?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public var isCancelled: Bool {
        state.withLock { $0.cancelled }
    }

    func attach(processID: UUID, registry: ActiveProcessRegistry) {
        let alreadyCancelled = state.withLock { s -> Bool in
            s.processID = processID
            s.registry = registry
            return s.cancelled
        }
        if alreadyCancelled {
            registry.terminate(id: processID)
        }
    }

    public func cancel() {
        let target = state.withLock { s -> (UUID?, ActiveProcessRegistry?) in
            s.cancelled = true
            return (s.processID, s.registry)
        }
        if let id = target.0, let registry = target.1 {
            registry.terminate(id: id)
        }
    }
}

/// Executes individual `FFmpegStep`s asynchronously with `-progress pipe:1` streaming.
public enum FFmpegProcessRunner {
    public static func injectProgressFlags(into arguments: [String]) -> [String] {
        // Place `-progress pipe:1 -nostats` before the final output argument (or before `-y <output>`).
        var result = arguments
        let insertionIndex: Int
        if result.count >= 2 && result[result.count - 2] == "-y" {
            insertionIndex = result.count - 2
        } else if !result.isEmpty {
            insertionIndex = result.count - 1
        } else {
            insertionIndex = 0
        }
        result.insert(contentsOf: ["-progress", "pipe:1", "-nostats"], at: insertionIndex)
        return result
    }

    public static func run(
        step: FFmpegStep,
        ffmpegURL: URL,
        registry: ActiveProcessRegistry,
        cancellation: ProcessCancellationToken,
        onProgress: @escaping @Sendable (ProgressSnapshot) -> Void,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws {
        if cancellation.isCancelled {
            throw FFmpegExecutionError.cancelled
        }

        let execArgs = injectProgressFlags(into: step.arguments)
        let processID = UUID()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = ffmpegURL
            process.arguments = execArgs

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let parserBox = OSAllocatedUnfairLock(
                initialState: ProgressParser(
                    expectedDuration: step.expectedDuration,
                    expectedFrames: step.expectedFrames
                )
            )
            let stderrBuffer = OSAllocatedUnfairLock(initialState: "")
            let lastNonEmptyLine = OSAllocatedUnfairLock(initialState: "")

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = String(data: data, encoding: .utf8) else { return }
                let snapshots = parserBox.withLock { $0.feed(chunk) }
                for snap in snapshots {
                    onProgress(snap)
                }
            }

            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = String(data: data, encoding: .utf8) else { return }
                let completedLines = stderrBuffer.withLock { buf -> [String] in
                    buf.append(chunk)
                    var lines: [String] = []
                    while let nl = buf.firstIndex(of: "\n") {
                        let line = String(buf[..<nl]).trimmingCharacters(in: .newlines)
                        buf.removeSubrange(...nl)
                        if !line.isEmpty {
                            lines.append(line)
                        }
                    }
                    return lines
                }
                for line in completedLines {
                    lastNonEmptyLine.withLock { $0 = line }
                    onLogLine(line)
                }
            }

            process.terminationHandler = { finishedProcess in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                registry.unregister(id: processID)

                // Flush remaining bytes after termination.
                let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                if !remainingOut.isEmpty, let chunk = String(data: remainingOut, encoding: .utf8) {
                    let snapshots = parserBox.withLock { $0.feed(chunk + "\n") }
                    for snap in snapshots {
                        onProgress(snap)
                    }
                }

                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                if !remainingErr.isEmpty, let chunk = String(data: remainingErr, encoding: .utf8) {
                    let tail = stderrBuffer.withLock { buf -> [String] in
                        buf.append(chunk)
                        return buf.components(separatedBy: .newlines).filter { !$0.isEmpty }
                    }
                    for line in tail {
                        lastNonEmptyLine.withLock { $0 = line }
                        onLogLine(line)
                    }
                }

                if cancellation.isCancelled {
                    continuation.resume(throwing: FFmpegExecutionError.cancelled)
                } else if finishedProcess.terminationStatus == 0 {
                    continuation.resume(returning: ())
                } else {
                    let errLine = lastNonEmptyLine.withLock { $0 }
                    continuation.resume(
                        throwing: FFmpegExecutionError.nonZeroExit(
                            code: finishedProcess.terminationStatus,
                            lastErrorLine: errLine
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
                continuation.resume(throwing: FFmpegExecutionError.launchFailed(error.localizedDescription))
            }
        }
    }
}
