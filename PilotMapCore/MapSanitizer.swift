import Foundation

public struct SanitizeOptions: Codable, Equatable, Sendable {
    public var stripEmails: Bool
    public var stripAttachments: Bool
    public var stripCalendarEvents: Bool
    public var stripNotes: Bool
    public var stripCostsAndBudget: Bool
    public var stripProperties: Bool
    public var excludePrivateTaggedBranches: Bool
    public var privateTags: [String]
    public var redactEmailsAndPhones: Bool

    public init(
        stripEmails: Bool = true,
        stripAttachments: Bool = true,
        stripCalendarEvents: Bool = true,
        stripNotes: Bool = false,
        stripCostsAndBudget: Bool = false,
        stripProperties: Bool = false,
        excludePrivateTaggedBranches: Bool = true,
        privateTags: [String] = ["#private", "#confidential"],
        redactEmailsAndPhones: Bool = true
    ) {
        self.stripEmails = stripEmails
        self.stripAttachments = stripAttachments
        self.stripCalendarEvents = stripCalendarEvents
        self.stripNotes = stripNotes
        self.stripCostsAndBudget = stripCostsAndBudget
        self.stripProperties = stripProperties
        self.excludePrivateTaggedBranches = excludePrivateTaggedBranches
        self.privateTags = privateTags
        self.redactEmailsAndPhones = redactEmailsAndPhones
    }
}

public struct SanitizeSummary: Equatable, Sendable {
    public var removedBranches: Int = 0
    public var removedEmails: Int = 0
    public var removedMailFolders: Int = 0
    public var removedAttachments: Int = 0
    public var removedCalendarEvents: Int = 0
    public var strippedNotes: Int = 0
    public var strippedProperties: Int = 0
    public var redactedStrings: Int = 0

    public var totalChanges: Int {
        removedBranches + removedEmails + removedMailFolders + removedAttachments +
        removedCalendarEvents + strippedNotes + strippedProperties + redactedStrings
    }
}

public enum MapSanitizer {
    public static func sanitize(_ original: MindMapData, options: SanitizeOptions) -> (map: MindMapData, summary: SanitizeSummary) {
        var map = original
        var summary = SanitizeSummary()

        // 1. Exclude branches carrying any private tag (never delete root)
        if options.excludePrivateTaggedBranches && !options.privateTags.isEmpty {
            let privLower = Set(options.privateTags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
            let marked = Set(map.nodes.values.compactMap { node -> UUID? in
                guard node.id != map.rootID else { return nil }
                let hasPriv = node.tags.contains { privLower.contains($0.lowercased()) }
                return hasPriv ? node.id : nil
            })
            if !marked.isEmpty {
                let top = map.topLevelIDs(from: marked)
                summary.removedBranches = top.count
                _ = map.deleteNodes(Set(top))
            }
        }

        // 2. Strip sensitive metadata & redact emails/phone numbers on remaining nodes
        if options.stripCostsAndBudget {
            map.projectSettings.totalBudget = nil
            for i in map.projectResources.indices {
                map.projectResources[i].hourlyRate = 0
            }
        }

        for id in Array(map.nodes.keys) {
            guard var node = map.nodes[id] else { continue }
            if options.stripEmails {
                summary.removedEmails += node.emails.count
                summary.removedMailFolders += node.mailFolders.count
                node.emails.removeAll()
                node.mailFolders.removeAll()
            }
            if options.stripAttachments {
                summary.removedAttachments += node.attachments.count
                node.attachments.removeAll()
            }
            if options.stripCalendarEvents {
                summary.removedCalendarEvents += node.calendarEvents.count
                node.calendarEvents.removeAll()
            }
            if options.stripNotes, node.notesMarkdown != nil {
                summary.strippedNotes += 1
                node.notesMarkdown = nil
            }
            if options.stripProperties {
                summary.strippedProperties += node.properties.count
                node.properties.removeAll()
            }
            if options.stripCostsAndBudget, var task = node.task {
                task.fixedCost = nil
                task.actualCost = nil
                task.budget = nil
                node.task = task
            }
            if options.redactEmailsAndPhones {
                let t = redactPII(in: node.title)
                node.title = t.text
                summary.redactedStrings += t.count
                if let notes = node.notesMarkdown {
                    let n = redactPII(in: notes)
                    node.notesMarkdown = n.text
                    summary.redactedStrings += n.count
                }
            }
            map.nodes[id] = node
        }

        return (map, summary)
    }

    private static let emailRegex = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#)
    private static let phoneRegex = try? NSRegularExpression(pattern: #"(?<!\d)(\+?\d[\d\s().\-]{7,}\d)(?!\d)"#)

    private static func redactPII(in input: String) -> (text: String, count: Int) {
        var result = input
        var count = 0
        if let rx = emailRegex {
            let ns = result as NSString
            let matches = rx.matches(in: result, range: NSRange(location: 0, length: ns.length))
            count += matches.count
            result = rx.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: ns.length), withTemplate: "[email redacted]")
        }
        if let rx = phoneRegex {
            let ns = result as NSString
            let matches = rx.matches(in: result, range: NSRange(location: 0, length: ns.length))
            count += matches.count
            result = rx.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: ns.length), withTemplate: "[phone redacted]")
        }
        return (result, count)
    }
}
