import Foundation

public enum TokenizationError: Error, LocalizedError, Sendable, Equatable {
    case unterminatedQuote

    public var errorDescription: String? {
        switch self {
        case .unterminatedQuote:
            return "Custom FFmpeg flags contain an unclosed quote."
        }
    }
}

/// Safe shell-free tokenizer, command formatter, and input validators.
public enum ArgumentTokenizer {
    /// Splits a string of CLI flags into discrete argument tokens respecting single quotes,
    /// double quotes, and backslash escapes without invoking `/bin/sh`.
    public static func tokenize(_ raw: String) throws -> [String] {
        var tokens: [String] = []
        var current = ""
        var inToken = false
        var activeQuote: Character? = nil
        var isEscaping = false

        for char in raw {
            if isEscaping {
                current.append(char)
                isEscaping = false
                inToken = true
                continue
            }

            if char == "\\" && activeQuote != "'" {
                isEscaping = true
                inToken = true
                continue
            }

            if let quote = activeQuote {
                if char == quote {
                    activeQuote = nil
                } else {
                    current.append(char)
                }
                inToken = true
                continue
            }

            if char == "\"" || char == "'" {
                activeQuote = char
                inToken = true
            } else if char.isWhitespace {
                if inToken {
                    tokens.append(current)
                    current = ""
                    inToken = false
                }
            } else {
                current.append(char)
                inToken = true
            }
        }

        if isEscaping {
            current.append("\\")
        }

        if activeQuote != nil {
            throw TokenizationError.unterminatedQuote
        }

        if inToken {
            tokens.append(current)
        }

        return tokens
    }

    public static func shellQuote(_ arg: String) -> String {
        if arg.isEmpty { return "''" }
        let safeChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./:=+,@"))
        if arg.unicodeScalars.allSatisfy({ safeChars.contains($0) }) {
            return arg
        }
        return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func formatCommand(executable: String = "ffmpeg", arguments: [String]) -> String {
        ([shellQuote(executable)] + arguments.map(shellQuote)).joined(separator: " ")
    }

    public static func isValidBitrate(_ bitrate: String) -> Bool {
        let trimmed = bitrate.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        let pattern = #"^[0-9]+(\.[0-9]+)?[kKmMgG]?$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    public static func parseTimecode(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let seconds = Double(trimmed), seconds >= 0 {
            return seconds
        }

        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }

        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }

        if parts.count == 2 {
            return numbers[0] * 60.0 + numbers[1]
        } else {
            return numbers[0] * 3600.0 + numbers[1] * 60.0 + numbers[2]
        }
    }

    public static func formatTimecode(_ seconds: Double, includeMilliseconds: Bool = true) -> String {
        let clamped = max(0, seconds.isFinite ? seconds : 0)
        let whole = Int(clamped)
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = whole % 60
        if includeMilliseconds {
            let ms = Int(((clamped - Double(whole)) * 1000).rounded(.down))
            return String(format: "%02d:%02d:%02d.%03d", hours, minutes, secs, ms)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }
}
