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

    public init() {}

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
                for i in node.tags.indices {
                    let r = redactPII(in: node.tags[i])
                    node.tags[i] = r.text
                    summary.redactedStrings += r.count
                }
                for i in node.properties.indices {
                    let rn = redactPII(in: node.properties[i].name)
                    let rv = redactPII(in: node.properties[i].value)
                    node.properties[i].name = rn.text
                    node.properties[i].value = rv.text
                    summary.redactedStrings += rn.count + rv.count
                }
                for i in node.links.indices {
                    let rt = redactPII(in: node.links[i].title)
                    let ru = redactPII(in: node.links[i].urlString)
                    node.links[i].title = rt.text
                    node.links[i].urlString = ru.text
                    summary.redactedStrings += rt.count + ru.count
                }
                if var task = node.task {
                    if let tNotes = task.notes {
                        let rn = redactPII(in: tNotes)
                        task.notes = rn.text
                        summary.redactedStrings += rn.count
                    }
                    if let tTitle = task.pilotMailTodoTitle {
                        let rt = redactPII(in: tTitle)
                        task.pilotMailTodoTitle = rt.text
                        summary.redactedStrings += rt.count
                    }
                    for i in task.assignees.indices {
                        let ra = redactPII(in: task.assignees[i])
                        task.assignees[i] = ra.text
                        summary.redactedStrings += ra.count
                    }
                    node.task = task
                }
            }
            map.nodes[id] = node
        }

        if options.redactEmailsAndPhones {
            let mt = redactPII(in: map.title)
            map.title = mt.text
            summary.redactedStrings += mt.count
            for i in map.boundaries.indices {
                if let lbl = map.boundaries[i].label {
                    let r = redactPII(in: lbl)
                    map.boundaries[i].label = r.text
                    summary.redactedStrings += r.count
                }
            }
            for i in map.relationships.indices {
                if let lbl = map.relationships[i].label {
                    let r = redactPII(in: lbl)
                    map.relationships[i].label = r.text
                    summary.redactedStrings += r.count
                }
            }
            for i in map.projectResources.indices {
                let rn = redactPII(in: map.projectResources[i].name)
                let rr = redactPII(in: map.projectResources[i].role)
                map.projectResources[i].name = rn.text
                map.projectResources[i].role = rr.text
                summary.redactedStrings += rn.count + rr.count
            }
            map.lastEditedByDeviceID = nil
            map.lastEditedByDeviceName = nil
        }

        return (map, summary)
    }

    private static let emailRegex = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#)
    private static let phoneRegex = try? NSRegularExpression(pattern: #"(?<!\d)(\+?\d[\d\s().\-]{7,}\d)(?!\d)"#)
    private static let datePatternRegex = try? NSRegularExpression(pattern: #"^(?:\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]\d{2,4})$"#)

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
            for match in matches.reversed() {
                let candidate = ns.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
                // Avoid falsely redacting ISO dates like 2026-12-30 or plain unformatted 8-digit numbers
                if let drx = datePatternRegex,
                   drx.firstMatch(in: candidate, range: NSRange(location: 0, length: (candidate as NSString).length)) != nil {
                    continue
                }
                let digitCount = candidate.unicodeScalars.filter { $0.value >= 48 && $0.value <= 57 }.count
                let hasPhoneSep = candidate.contains("+") || candidate.contains("(") || candidate.contains(")") || candidate.contains("-") || candidate.contains(".") || candidate.contains(" ")
                guard digitCount >= 7 && digitCount <= 15 && (hasPhoneSep || digitCount >= 10) else { continue }
                if let swiftRange = Range(match.range, in: result) {
                    result.replaceSubrange(swiftRange, with: "[phone redacted]")
                    count += 1
                }
            }
        }
        return (result, count)
    }
}
