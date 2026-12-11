import Foundation

public struct ProgressSnapshot: Sendable, Equatable {
    public let frame: Int?
    public let fps: Double?
    public let outTimeSeconds: Double?
    public let speed: Double?
    public let totalSizeBytes: Int64?
    public let fraction: Double
    public let estimatedRemainingSeconds: Double?
    public let isEnd: Bool

    public init(
        frame: Int? = nil,
        fps: Double? = nil,
        outTimeSeconds: Double? = nil,
        speed: Double? = nil,
        totalSizeBytes: Int64? = nil,
        fraction: Double = 0,
        estimatedRemainingSeconds: Double? = nil,
        isEnd: Bool = false
    ) {
        self.frame = frame
        self.fps = fps
        self.outTimeSeconds = outTimeSeconds
        self.speed = speed
        self.totalSizeBytes = totalSizeBytes
        self.fraction = fraction
        self.estimatedRemainingSeconds = estimatedRemainingSeconds
        self.isEnd = isEnd
    }
}

/// Incremental parser for FFmpeg `-progress pipe:1` key=value blocks.
public struct ProgressParser: Sendable {
    public let expectedDuration: Double?
    public let expectedFrames: Int?

    private var lineBuffer = ""
    private var currentFields: [String: String] = [:]

    public init(expectedDuration: Double? = nil, expectedFrames: Int? = nil) {
        self.expectedDuration = expectedDuration
        self.expectedFrames = expectedFrames
    }

    public mutating func feed(_ chunk: String) -> [ProgressSnapshot] {
        lineBuffer.append(chunk)
        var snapshots: [ProgressSnapshot] = []

        while let newlineIndex = lineBuffer.firstIndex(of: "\n") {
            let line = String(lineBuffer[..<newlineIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            lineBuffer.removeSubrange(...newlineIndex)

            guard !line.isEmpty, let eqIndex = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eqIndex]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: eqIndex)...]).trimmingCharacters(in: .whitespaces)
            currentFields[key] = value

            if key == "progress" {
                snapshots.append(buildSnapshot(isEnd: value == "end"))
                currentFields.removeAll(keepingCapacity: true)
            }
        }

        return snapshots
    }

    private func buildSnapshot(isEnd: Bool) -> ProgressSnapshot {
        let frame = currentFields["frame"].flatMap(Int.init)
        let fps = currentFields["fps"].flatMap(Double.init)
        let totalSize = currentFields["total_size"].flatMap(Int64.init)

        let outTimeSeconds: Double?
        if let usRaw = currentFields["out_time_us"], let us = Double(usRaw), us >= 0 {
            outTimeSeconds = us / 1_000_000.0
        } else if let msRaw = currentFields["out_time_ms"], let ms = Double(msRaw), ms >= 0 {
            // Note: FFmpeg historically outputs microseconds under out_time_ms in -progress.
            outTimeSeconds = ms / 1_000_000.0
        } else if let timeStr = currentFields["out_time"] {
            outTimeSeconds = ArgumentTokenizer.parseTimecode(timeStr)
        } else {
            outTimeSeconds = nil
        }

        let speed: Double?
        if let speedRaw = currentFields["speed"] {
            let cleaned = speedRaw.replacingOccurrences(of: "x", with: "").trimmingCharacters(in: .whitespaces)
            speed = Double(cleaned)
        } else {
            speed = nil
        }

        var fraction: Double = 0
        if isEnd {
            fraction = 1.0
        } else if let expectedFrames, expectedFrames > 0, let frame {
            fraction = min(max(Double(frame) / Double(expectedFrames), 0), 0.995)
        } else if let expectedDuration, expectedDuration > 0, let outTimeSeconds {
            fraction = min(max(outTimeSeconds / expectedDuration, 0), 0.995)
        }

        var eta: Double? = nil
        if !isEnd, let expectedDuration, expectedDuration > 0, let outTimeSeconds, let speed, speed > 0.01 {
            let remainingMedia = max(0, expectedDuration - outTimeSeconds)
            eta = remainingMedia / speed
        } else if !isEnd, let expectedFrames, expectedFrames > 0, let frame, let fps, fps > 0.1 {
            let remainingFrames = max(0, expectedFrames - frame)
            eta = Double(remainingFrames) / fps
        }

        return ProgressSnapshot(
            frame: frame,
            fps: fps,
            outTimeSeconds: outTimeSeconds,
            speed: speed,
            totalSizeBytes: totalSize,
            fraction: fraction,
            estimatedRemainingSeconds: eta,
            isEnd: isEnd
        )
    }
}
