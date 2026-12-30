import Foundation

public enum MapFilterMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case show
    case fade
    case hide

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .show: return "Show Only"
        case .fade: return "Fade Others"
        case .hide: return "Hide Matches"
        }
    }

    public var shortName: String {
        switch self {
        case .show: return "Show"
        case .fade: return "Fade"
        case .hide: return "Hide"
        }
    }
}

public enum TaskFilterOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case any
    case hasTask
    case open
    case done
    case overdue
    case noTask

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .any: return "Any"
        case .hasTask: return "Has Task"
        case .open: return "Open Tasks"
        case .done: return "Completed"
        case .overdue: return "Overdue"
        case .noTask: return "No Task"
        }
    }
}

public struct MapFilterCriteria: Equatable, Sendable {
    public var searchText: String
    public var selectedIcons: Set<String>
    public var selectedTags: Set<String>
    public var taskFilter: TaskFilterOption
    public var propertyKey: String
    public var propertyOp: SmartRuleOperator
    public var propertyValue: String
    public var hasNotesOnly: Bool
    public var hasFilesOrEmailsOnly: Bool
    public var matchMode: SmartRuleMatchMode

    public init(
        searchText: String = "",
        selectedIcons: Set<String> = [],
        selectedTags: Set<String> = [],
        taskFilter: TaskFilterOption = .any,
        propertyKey: String = "",
        propertyOp: SmartRuleOperator = .greaterThan,
        propertyValue: String = "",
        hasNotesOnly: Bool = false,
        hasFilesOrEmailsOnly: Bool = false,
        matchMode: SmartRuleMatchMode = .all
    ) {
        self.searchText = searchText
        self.selectedIcons = selectedIcons
        self.selectedTags = selectedTags
        self.taskFilter = taskFilter
        self.propertyKey = propertyKey
        self.propertyOp = propertyOp
        self.propertyValue = propertyValue
        self.hasNotesOnly = hasNotesOnly
        self.hasFilesOrEmailsOnly = hasFilesOrEmailsOnly
        self.matchMode = matchMode
    }

    public var isEmpty: Bool {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        selectedIcons.isEmpty &&
        selectedTags.isEmpty &&
        taskFilter == .any &&
        propertyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !hasNotesOnly &&
        !hasFilesOrEmailsOnly
    }
}

public struct MapFilterResult: Equatable, Sendable {
    public var isActive: Bool
    public var mode: MapFilterMode
    public var matchingIDs: Set<UUID>
    public var hiddenIDs: Set<UUID>
    public var dimmedIDs: Set<UUID>
    public var totalCount: Int

    public static let inactive = MapFilterResult(
        isActive: false,
        mode: .fade,
        matchingIDs: [],
        hiddenIDs: [],
        dimmedIDs: [],
        totalCount: 0
    )

    public init(
        isActive: Bool,
        mode: MapFilterMode,
        matchingIDs: Set<UUID>,
        hiddenIDs: Set<UUID>,
        dimmedIDs: Set<UUID>,
        totalCount: Int
    ) {
        self.isActive = isActive
        self.mode = mode
        self.matchingIDs = matchingIDs
        self.hiddenIDs = hiddenIDs
        self.dimmedIDs = dimmedIDs
        self.totalCount = totalCount
    }
}

public enum MapFilterEngine {
    public static func evaluate(
        map: MindMapData,
        criteria: MapFilterCriteria,
        mode: MapFilterMode,
        enabled: Bool,
        evaluation: MapEvaluationResult,
        smartRules: SmartRulesResult = .empty,
        now: Date = Date()
    ) -> MapFilterResult {
        guard enabled && !criteria.isEmpty else { return .inactive }
        let allIDs = Set(map.nodes.keys)
        var matching = Set<UUID>()

        let query = criteria.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let propKey = criteria.propertyKey.trimmingCharacters(in: .whitespacesAndNewlines)

        for (nodeID, rawNode) in map.nodes {
            let node = smartRules.effectiveNode(rawNode)
            var checks: [Bool] = []

            if !query.isEmpty {
                let titleHit = node.title.lowercased().contains(query)
                let notesHit = node.notesMarkdown?.lowercased().contains(query) ?? false
                let tagHit = node.tags.contains { $0.lowercased().contains(query) }
                let propHit = node.properties.contains { p in
                    let disp = evaluation.result(nodeID: nodeID, propertyID: p.id)?.displayText ?? p.value
                    return p.name.lowercased().contains(query) || disp.lowercased().contains(query)
                }
                checks.append(titleHit || notesHit || tagHit || propHit)
            }

            if !criteria.selectedIcons.isEmpty {
                checks.append(!criteria.selectedIcons.isDisjoint(with: node.icons))
            }

            if !criteria.selectedTags.isEmpty {
                let nodeTagsLower = Set(node.tags.map { $0.lowercased() })
                let hit = criteria.selectedTags.contains { nodeTagsLower.contains($0.lowercased()) }
                checks.append(hit)
            }

            if criteria.taskFilter != .any {
                switch criteria.taskFilter {
                case .any:
                    break
                case .hasTask:
                    checks.append(node.task != nil)
                case .open:
                    checks.append(node.task != nil && node.task?.isDone == false)
                case .done:
                    checks.append(node.task?.isDone == true)
                case .overdue:
                    if let t = node.task, !t.isDone, let due = t.dueDate {
                        checks.append(due < now)
                    } else {
                        checks.append(false)
                    }
                case .noTask:
                    checks.append(node.task == nil)
                }
            }

            if !propKey.isEmpty {
                let cond = SmartRuleCondition(
                    field: .propertyValue,
                    propertyName: propKey,
                    op: criteria.propertyOp,
                    value: criteria.propertyValue
                )
                checks.append(SmartRulesEngine.evaluateCondition(cond, on: node, in: map, evaluation: evaluation, now: now))
            }

            if criteria.hasNotesOnly {
                checks.append(!(node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true))
            }

            if criteria.hasFilesOrEmailsOnly {
                checks.append(!node.attachments.isEmpty || !node.emails.isEmpty || !node.mailFolders.isEmpty)
            }

            let isMatch: Bool
            switch criteria.matchMode {
            case .all: isMatch = checks.allSatisfy { $0 }
            case .any: isMatch = checks.contains(true)
            }
            if isMatch {
                matching.insert(nodeID)
            }
        }

        switch mode {
        case .show:
            var kept = matching
            kept.insert(map.rootID)
            for id in matching {
                var current = map.nodes[id]?.parentID
                var visited = Set<UUID>()
                while let pid = current, !visited.contains(pid) {
                    visited.insert(pid)
                    kept.insert(pid)
                    current = map.nodes[pid]?.parentID
                }
            }
            return MapFilterResult(
                isActive: true,
                mode: mode,
                matchingIDs: matching,
                hiddenIDs: allIDs.subtracting(kept),
                dimmedIDs: [],
                totalCount: allIDs.count
            )
        case .fade:
            return MapFilterResult(
                isActive: true,
                mode: mode,
                matchingIDs: matching,
                hiddenIDs: [],
                dimmedIDs: allIDs.subtracting(matching),
                totalCount: allIDs.count
            )
        case .hide:
            var hidden = matching
            hidden.remove(map.rootID)
            return MapFilterResult(
                isActive: true,
                mode: mode,
                matchingIDs: matching,
                hiddenIDs: hidden,
                dimmedIDs: [],
                totalCount: allIDs.count
            )
        }
    }
}
