import Foundation
import OSLog
import os

public enum PilotMapLog {
    public static let subsystem = "com.ErikSebellinRoss.PilotMap"
    public static let sync = Logger(subsystem: subsystem, category: "sync")
    public static let persistence = Logger(subsystem: subsystem, category: "persistence")
    public static let mailBridge = Logger(subsystem: subsystem, category: "mailBridge")
    public static let canvas = Logger(subsystem: subsystem, category: "canvas")
    public static let shareExtension = Logger(subsystem: subsystem, category: "shareExtension")
    public static let security = Logger(subsystem: subsystem, category: "security")
    public static let export = Logger(subsystem: subsystem, category: "export")

    private static let maxEntries = 150
    private static let buffer = OSAllocatedUnfairLock<[String]>(initialState: [])

    public static func record(_ category: String, _ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] [\(category)] \(message)"
        buffer.withLock { entries in
            entries.append(line)
            if entries.count > maxEntries {
                entries.removeFirst(entries.count - maxEntries)
            }
        }
    }

    public static func recentEntries() -> [String] {
        buffer.withLock { $0 }
    }

    public static func exportDiagnostics() -> String {
        let entries = recentEntries()
        if entries.isEmpty {
            return "No diagnostic events recorded yet."
        }
        return entries.joined(separator: "\n")
    }
}
