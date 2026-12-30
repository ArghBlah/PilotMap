import Foundation

// MARK: - Output Models

public struct ComputedTaskMetrics: Equatable, Sendable {
    public var nodeID: UUID
    public var isRollupParent: Bool
    public var isMilestone: Bool
    public var effectiveStart: Date?
    public var effectiveEnd: Date?
    public var effectiveDurationDays: Double
    public var effectiveProgress: Double // 0...100
    public var effectiveIsDone: Bool
    public var effectiveEffortHours: Double
    public var laborCost: Double
    public var fixedCost: Double
    public var totalPlannedCost: Double
    public var totalActualCost: Double
    public var totalBudget: Double?
    public var isOverBudget: Bool
    public var isCritical: Bool
    public var totalFloatDays: Double?
    public var dependencyViolation: Bool
    public var childTaskCount: Int
    public var completedChildTaskCount: Int

    public init(
        nodeID: UUID,
        isRollupParent: Bool = false,
        isMilestone: Bool = false,
        effectiveStart: Date? = nil,
        effectiveEnd: Date? = nil,
        effectiveDurationDays: Double = 0,
        effectiveProgress: Double = 0,
        effectiveIsDone: Bool = false,
        effectiveEffortHours: Double = 0,
        laborCost: Double = 0,
        fixedCost: Double = 0,
        totalPlannedCost: Double = 0,
        totalActualCost: Double = 0,
        totalBudget: Double? = nil,
        isOverBudget: Bool = false,
        isCritical: Bool = false,
        totalFloatDays: Double? = nil,
        dependencyViolation: Bool = false,
        childTaskCount: Int = 0,
        completedChildTaskCount: Int = 0
    ) {
        self.nodeID = nodeID
        self.isRollupParent = isRollupParent
        self.isMilestone = isMilestone
        self.effectiveStart = effectiveStart
        self.effectiveEnd = effectiveEnd
        self.effectiveDurationDays = effectiveDurationDays
        self.effectiveProgress = effectiveProgress
        self.effectiveIsDone = effectiveIsDone
        self.effectiveEffortHours = effectiveEffortHours
        self.laborCost = laborCost
        self.fixedCost = fixedCost
        self.totalPlannedCost = totalPlannedCost
        self.totalActualCost = totalActualCost
        self.totalBudget = totalBudget
        self.isOverBudget = isOverBudget
        self.isCritical = isCritical
        self.totalFloatDays = totalFloatDays
        self.dependencyViolation = dependencyViolation
        self.childTaskCount = childTaskCount
        self.completedChildTaskCount = completedChildTaskCount
    }
}

public struct ResolvedDependencyLink: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var predecessorID: UUID
    public var successorID: UUID
    public var type: TaskDependencyType
    public var lagDays: Int
    public var isCritical: Bool
    public var isViolated: Bool

    public init(
        id: UUID,
        predecessorID: UUID,
        successorID: UUID,
        type: TaskDependencyType,
        lagDays: Int,
        isCritical: Bool,
        isViolated: Bool
    ) {
        self.id = id
        self.predecessorID = predecessorID
        self.successorID = successorID
        self.type = type
        self.lagDays = lagDays
        self.isCritical = isCritical
        self.isViolated = isViolated
    }
}

public struct ResourceWorkloadSummary: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var role: String
    public var hourlyRate: Double
    public var dailyCapacityHours: Double
    public var colorHex: String?
    public var assignedTaskIDs: [UUID]
    public var openTaskCount: Int
    public var totalEffortHours: Double
    public var totalLaborCost: Double
    public var peakDailyHours: Double
    public var isOverallocated: Bool
    public var overallocatedDays: Int

    public init(
        id: UUID,
        name: String,
        role: String,
        hourlyRate: Double,
        dailyCapacityHours: Double,
        colorHex: String?,
        assignedTaskIDs: [UUID],
        openTaskCount: Int,
        totalEffortHours: Double,
        totalLaborCost: Double,
        peakDailyHours: Double,
        isOverallocated: Bool,
        overallocatedDays: Int
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.hourlyRate = hourlyRate
        self.dailyCapacityHours = dailyCapacityHours
        self.colorHex = colorHex
        self.assignedTaskIDs = assignedTaskIDs
        self.openTaskCount = openTaskCount
        self.totalEffortHours = totalEffortHours
        self.totalLaborCost = totalLaborCost
        self.peakDailyHours = peakDailyHours
        self.isOverallocated = isOverallocated
        self.overallocatedDays = overallocatedDays
    }
}

public struct ProjectPlanResult: Equatable, Sendable {
    public var tasksByNode: [UUID: ComputedTaskMetrics]
    public var orderedTaskNodeIDs: [UUID]
    public var criticalPathNodeIDs: Set<UUID>
    public var dependencies: [ResolvedDependencyLink]
    public var resources: [ResourceWorkloadSummary]
    public var projectStart: Date?
    public var projectEnd: Date?
    public var totalPlannedCost: Double
    public var totalActualCost: Double
    public var totalBudget: Double?
    public var totalEffortHours: Double
    public var overallProgress: Double // 0...100
    public var milestoneCount: Int
    public var completedMilestoneCount: Int

    public static let empty = ProjectPlanResult(
        tasksByNode: [:],
        orderedTaskNodeIDs: [],
        criticalPathNodeIDs: [],
        dependencies: [],
        resources: [],
        projectStart: nil,
        projectEnd: nil,
        totalPlannedCost: 0,
        totalActualCost: 0,
        totalBudget: nil,
        totalEffortHours: 0,
        overallProgress: 0,
        milestoneCount: 0,
        completedMilestoneCount: 0
    )

    public init(
        tasksByNode: [UUID: ComputedTaskMetrics],
        orderedTaskNodeIDs: [UUID],
        criticalPathNodeIDs: Set<UUID>,
        dependencies: [ResolvedDependencyLink],
        resources: [ResourceWorkloadSummary],
        projectStart: Date?,
        projectEnd: Date?,
        totalPlannedCost: Double,
        totalActualCost: Double,
        totalBudget: Double?,
        totalEffortHours: Double,
        overallProgress: Double,
        milestoneCount: Int,
        completedMilestoneCount: Int
    ) {
        self.tasksByNode = tasksByNode
        self.orderedTaskNodeIDs = orderedTaskNodeIDs
        self.criticalPathNodeIDs = criticalPathNodeIDs
        self.dependencies = dependencies
        self.resources = resources
        self.projectStart = projectStart
        self.projectEnd = projectEnd
        self.totalPlannedCost = totalPlannedCost
        self.totalActualCost = totalActualCost
        self.totalBudget = totalBudget
        self.totalEffortHours = totalEffortHours
        self.overallProgress = overallProgress
        self.milestoneCount = milestoneCount
        self.completedMilestoneCount = completedMilestoneCount
    }

    public func metrics(for nodeID: UUID) -> ComputedTaskMetrics? {
        tasksByNode[nodeID]
    }
}

// MARK: - Engine

public enum ProjectPlanningEngine {
    public static func startOfDay(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    public static func addDays(_ days: Int, to date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: startOfDay(date, calendar: calendar)) ?? date
    }

    public static func dayDifference(from start: Date, to end: Date, calendar: Calendar = .current) -> Double {
        let s = startOfDay(start, calendar: calendar)
        let e = startOfDay(end, calendar: calendar)
        let comps = calendar.dateComponents([.day], from: s, to: e)
        return Double(comps.day ?? 0)
    }

    public static func isWeekend(_ date: Date, calendar: Calendar = .current) -> Bool {
        let wd = calendar.component(.weekday, from: date)
        return wd == 1 || wd == 7
    }

    public static func activeDates(from start: Date, to end: Date, skipWeekends: Bool, calendar: Calendar = .current) -> [Date] {
        let s = startOfDay(start, calendar: calendar)
        let e = startOfDay(end, calendar: calendar)
        guard e >= s else { return [s] }
        var days: [Date] = []
        var cur = s
        var safety = 0
        while cur <= e && safety < 2000 {
            if !skipWeekends || !isWeekend(cur, calendar: calendar) {
                days.append(cur)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cur) else { break }
            cur = next
            safety += 1
        }
        return days.isEmpty ? [s] : days
    }

    /// Checks whether adding `predecessorID -> successorID` would create a dependency cycle.
    public static func wouldCreateCycle(predecessorID: UUID, successorID: UUID, in map: MindMapData) -> Bool {
        if predecessorID == successorID { return true }
        // If successor is already an ancestor predecessor of `predecessorID`, adding edge creates a cycle
        var stack: [UUID] = [predecessorID]
        var visited = Set<UUID>()
        while let cur = stack.popLast() {
            if cur == successorID { return true }
            if visited.contains(cur) { continue }
            visited.insert(cur)
            if let deps = map.nodes[cur]?.task?.dependencies {
                for dep in deps {
                    stack.append(dep.predecessorID)
                }
            }
        }
        return false
    }

    /// Returns a topological order of leaf task nodes that have schedules or dependencies.
    public static func topologicalTaskOrder(leafIDs: Set<UUID>, map: MindMapData) -> [UUID] {
        var inDegree: [UUID: Int] = [:]
        var outgoing: [UUID: [UUID]] = [:]
        for id in leafIDs {
            inDegree[id] = 0
        }
        for succ in leafIDs {
            guard let deps = map.nodes[succ]?.task?.dependencies else { continue }
            for dep in deps where leafIDs.contains(dep.predecessorID) && dep.predecessorID != succ {
                outgoing[dep.predecessorID, default: []].append(succ)
                inDegree[succ, default: 0] += 1
            }
        }
        var queue: [UUID] = leafIDs.filter { (inDegree[$0] ?? 0) == 0 }
        var head = 0
        var ordered: [UUID] = []
        while head < queue.count {
            let cur = queue[head]
            head += 1
            ordered.append(cur)
            for next in outgoing[cur] ?? [] {
                inDegree[next, default: 0] -= 1
                if inDegree[next] == 0 {
                    queue.append(next)
                }
            }
        }
        // Append any cyclic stragglers deterministically so nothing vanishes
        if ordered.count < leafIDs.count {
            let seen = Set(ordered)
            for id in leafIDs where !seen.contains(id) {
                ordered.append(id)
            }
        }
        return ordered
    }

    // MARK: - Main Analysis Pipeline

    public static func analyze(map: MindMapData, calendar: Calendar = .current) -> ProjectPlanResult {
        let settings = map.projectSettings
        var resourceRates: [String: Double] = [:]
        var knownResourcesByLower: [String: ProjectResource] = [:]
        for res in map.projectResources {
            let lower = res.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !lower.isEmpty else { continue }
            resourceRates[lower] = res.hourlyRate
            knownResourcesByLower[lower] = res
        }

        var metricsByNode: [UUID: ComputedTaskMetrics] = [:]
        var orderedTaskIDs: [UUID] = []
        var visited = Set<UUID>()
        var childTaskOrder: [UUID] = [] // pre-order walk

        func regularChildren(of id: UUID) -> [UUID] {
            guard let node = map.nodes[id] else { return [] }
            return node.childIDs.filter { cid in
                guard let c = map.nodes[cid] else { return false }
                return !c.isCallout && !c.isSummary
            }
        }

        func computeLeafMetrics(nodeID: UUID, task: TaskInfo) -> ComputedTaskMetrics {
            let isMilestone = task.isMilestone
            let start: Date?
            let end: Date?
            let durationDays: Double

            if isMilestone {
                let d = (task.dueDate ?? task.startDate).map { startOfDay($0, calendar: calendar) }
                start = d
                end = d
                durationDays = 0
            } else if let s = task.startDate, let e = task.dueDate {
                let sd = startOfDay(s, calendar: calendar)
                let ed = max(sd, startOfDay(e, calendar: calendar))
                start = sd
                end = ed
                durationDays = max(1.0, dayDifference(from: sd, to: ed, calendar: calendar) + 1.0)
            } else if let s = task.startDate {
                let sd = startOfDay(s, calendar: calendar)
                let dur = max(1.0, (task.durationDays ?? 1.0).rounded())
                start = sd
                end = addDays(Int(dur) - 1, to: sd, calendar: calendar)
                durationDays = dur
            } else if let e = task.dueDate {
                let ed = startOfDay(e, calendar: calendar)
                let dur = max(1.0, (task.durationDays ?? 1.0).rounded())
                start = addDays(-(Int(dur) - 1), to: ed, calendar: calendar)
                end = ed
                durationDays = dur
            } else {
                start = nil
                end = nil
                durationDays = max(1.0, task.durationDays ?? 1.0)
            }

            let progress = task.isDone ? 100.0 : Double(max(0, min(100, task.progress ?? 0)))
            let effort: Double
            if isMilestone {
                effort = max(0, task.effortHours ?? 0)
            } else if let explicit = task.effortHours {
                effort = max(0, explicit)
            } else if !task.assignees.isEmpty && start != nil {
                effort = durationDays * settings.workHoursPerDay
            } else {
                effort = 0
            }

            // Compute labor cost by splitting effort evenly across assignees
            let laborCost: Double
            let cleanAssignees = task.assignees.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if effort > 0 && !cleanAssignees.isEmpty {
                let share = effort / Double(cleanAssignees.count)
                laborCost = cleanAssignees.reduce(0.0) { acc, name in
                    acc + share * (resourceRates[name.lowercased()] ?? 0.0)
                }
            } else {
                laborCost = 0.0
            }

            let fixed = max(0, task.fixedCost ?? 0)
            let planned = laborCost + fixed
            let actual = max(0, task.actualCost ?? 0)
            let budget = task.budget
            let overBudget: Bool
            if let b = budget, b > 0 {
                overBudget = max(planned, actual) > b + 0.01
            } else {
                overBudget = false
            }

            return ComputedTaskMetrics(
                nodeID: nodeID,
                isRollupParent: false,
                isMilestone: isMilestone,
                effectiveStart: start,
                effectiveEnd: end,
                effectiveDurationDays: durationDays,
                effectiveProgress: progress,
                effectiveIsDone: task.isDone,
                effectiveEffortHours: effort,
                laborCost: laborCost,
                fixedCost: fixed,
                totalPlannedCost: planned,
                totalActualCost: actual,
                totalBudget: budget,
                isOverBudget: overBudget,
                isCritical: false,
                totalFloatDays: nil,
                dependencyViolation: false,
                childTaskCount: 0,
                completedChildTaskCount: 0
            )
        }

        // Bottom-up post-order pass
        func walk(_ id: UUID) -> ComputedTaskMetrics? {
            guard !visited.contains(id), let node = map.nodes[id] else { return nil }
            visited.insert(id)
            childTaskOrder.append(id)

            let children = regularChildren(of: id)
            var directChildMetrics: [ComputedTaskMetrics] = []
            for cid in children {
                if let cm = walk(cid) {
                    directChildMetrics.append(cm)
                }
            }

            if directChildMetrics.isEmpty {
                guard let task = node.task else { return nil }
                let m = computeLeafMetrics(nodeID: id, task: task)
                metricsByNode[id] = m
                return m
            }

            // If auto-rollup is off and node has its own task, use leaf metrics only
            if !settings.autoRollupTasks, let task = node.task {
                let m = computeLeafMetrics(nodeID: id, task: task)
                metricsByNode[id] = m
                return m
            }

            // Roll up from direct child metrics (which already contain deeper roll-ups, preventing double-counting!)
            let ownTask = node.task
            let ownStart = ownTask?.startDate.map { startOfDay($0, calendar: calendar) }
            let ownEnd = ownTask?.dueDate.map { startOfDay($0, calendar: calendar) }
            let allStarts = directChildMetrics.compactMap(\.effectiveStart)
            let allEnds = directChildMetrics.compactMap(\.effectiveEnd)
            let earliest = allStarts.min() ?? ownStart
            let latest = allEnds.max() ?? ownEnd
            let rolledDuration: Double
            if let s = earliest, let e = latest {
                rolledDuration = max(1.0, dayDifference(from: s, to: e, calendar: calendar) + 1.0)
            } else {
                rolledDuration = 0
            }

            // Duration-weighted progress (falls back to equal weight if durations are 0)
            let totalWeight = directChildMetrics.reduce(0.0) { $0 + max(1.0, $1.effectiveDurationDays) }
            let weightedProg = totalWeight > 0
                ? directChildMetrics.reduce(0.0) { $0 + $1.effectiveProgress * max(1.0, $1.effectiveDurationDays) } / totalWeight
                : 0.0

            let totalChildCount = directChildMetrics.reduce(0) { $0 + ($1.isRollupParent ? $1.childTaskCount : 1) }
            let completedChildCount = directChildMetrics.reduce(0) {
                $0 + ($1.isRollupParent ? $1.completedChildTaskCount : ($1.effectiveIsDone ? 1 : 0))
            }
            let allDone = completedChildCount == totalChildCount && totalChildCount > 0

            let sumEffort = directChildMetrics.reduce(0.0) { $0 + $1.effectiveEffortHours } + max(0, ownTask?.effortHours ?? 0)
            let sumLabor = directChildMetrics.reduce(0.0) { $0 + $1.laborCost }
            let sumFixed = directChildMetrics.reduce(0.0) { $0 + $1.fixedCost } + max(0, ownTask?.fixedCost ?? 0)
            let sumPlanned = sumLabor + sumFixed
            let sumActual = directChildMetrics.reduce(0.0) { $0 + $1.totalActualCost } + max(0, ownTask?.actualCost ?? 0)

            let childBudgets = directChildMetrics.compactMap(\.totalBudget)
            let rolledBudget: Double? = ownTask?.budget ?? (childBudgets.isEmpty ? nil : childBudgets.reduce(0.0, +))
            let overBudget: Bool
            if let b = rolledBudget, b > 0 {
                overBudget = max(sumPlanned, sumActual) > b + 0.01
            } else {
                overBudget = directChildMetrics.contains(where: \.isOverBudget)
            }

            let m = ComputedTaskMetrics(
                nodeID: id,
                isRollupParent: true,
                isMilestone: ownTask?.isMilestone ?? false,
                effectiveStart: earliest,
                effectiveEnd: latest,
                effectiveDurationDays: rolledDuration,
                effectiveProgress: weightedProg,
                effectiveIsDone: allDone,
                effectiveEffortHours: sumEffort,
                laborCost: sumLabor,
                fixedCost: sumFixed,
                totalPlannedCost: sumPlanned,
                totalActualCost: sumActual,
                totalBudget: rolledBudget,
                isOverBudget: overBudget,
                isCritical: false,
                totalFloatDays: nil,
                dependencyViolation: false,
                childTaskCount: totalChildCount,
                completedChildTaskCount: completedChildCount
            )
            metricsByNode[id] = m
            return m
        }

        _ = walk(map.rootID)
        for fid in map.floatingRootIDs {
            _ = walk(fid)
        }

        for id in childTaskOrder where metricsByNode[id] != nil {
            orderedTaskIDs.append(id)
        }

        // Leaf scheduled task IDs for CPM & dependency validation
        let scheduledLeafIDs = Set(metricsByNode.values.filter { !$0.isRollupParent && $0.effectiveStart != nil }.map(\.nodeID))

        // Critical Path Method (CPM): forward & backward pass over scheduled leaf tasks
        var criticalIDs = Set<UUID>()
        if !scheduledLeafIDs.isEmpty {
            let topo = topologicalTaskOrder(leafIDs: scheduledLeafIDs, map: map)
            let baseDate = scheduledLeafIDs.compactMap { metricsByNode[$0]?.effectiveStart }.min() ?? Date()

            var es: [UUID: Double] = [:]
            var ef: [UUID: Double] = [:]
            var dur: [UUID: Double] = [:]
            var outgoing: [UUID: [TaskDependency]] = [:]
            var outgoingSucc: [UUID: [UUID]] = [:]

            for id in topo {
                guard let m = metricsByNode[id], let s = m.effectiveStart else { continue }
                let d = m.isMilestone ? 0.0 : max(1.0, m.effectiveDurationDays)
                dur[id] = d
                let ownStart = dayDifference(from: baseDate, to: s, calendar: calendar)
                es[id] = ownStart
                ef[id] = ownStart + d
            }

            // Forward pass honoring dependency constraints
            for succ in topo {
                guard let deps = map.nodes[succ]?.task?.dependencies, var curES = es[succ], let d = dur[succ] else { continue }
                for dep in deps where scheduledLeafIDs.contains(dep.predecessorID) && dep.predecessorID != succ {
                    guard let pES = es[dep.predecessorID], let pEF = ef[dep.predecessorID] else { continue }
                    outgoing[dep.predecessorID, default: []].append(dep)
                    outgoingSucc[dep.predecessorID, default: []].append(succ)
                    let lag = Double(dep.lagDays)
                    let requiredES: Double
                    switch dep.type {
                    case .finishToStart: requiredES = pEF + lag
                    case .startToStart: requiredES = pES + lag
                    case .finishToFinish: requiredES = pEF + lag - d
                    case .startToFinish: requiredES = pES + lag - d
                    }
                    if requiredES > curES { curES = requiredES }
                }
                es[succ] = curES
                ef[succ] = curES + d
            }

            let projectEF = ef.values.max() ?? 0.0

            // Backward pass
            var ls: [UUID: Double] = [:]
            var lf: [UUID: Double] = [:]
            for id in topo.reversed() {
                guard let d = dur[id] else { continue }
                var curLF = projectEF
                if let deps = outgoing[id], let succs = outgoingSucc[id] {
                    for (dep, succ) in zip(deps, succs) {
                        guard let sLS = ls[succ], let sLF = lf[succ] else { continue }
                        let lag = Double(dep.lagDays)
                        let requiredLF: Double
                        switch dep.type {
                        case .finishToStart: requiredLF = sLS - lag
                        case .startToStart: requiredLF = sLS - lag + d
                        case .finishToFinish: requiredLF = sLF - lag
                        case .startToFinish: requiredLF = sLF - lag + d
                        }
                        if requiredLF < curLF { curLF = requiredLF }
                    }
                }
                lf[id] = curLF
                ls[id] = curLF - d
            }

            for id in topo {
                guard let eStart = es[id], let lStart = ls[id], var m = metricsByNode[id] else { continue }
                let totalFloat = max(0.0, lStart - eStart)
                m.totalFloatDays = totalFloat
                if totalFloat <= 0.5 {
                    m.isCritical = true
                    criticalIDs.insert(id)
                }
                metricsByNode[id] = m
            }
        }

        // Propagate critical path status upward to roll-up parents whose children contain critical tasks
        for id in orderedTaskIDs.reversed() {
            guard var m = metricsByNode[id], m.isRollupParent else { continue }
            let children = regularChildren(of: id)
            if children.contains(where: { criticalIDs.contains($0) }) {
                m.isCritical = true
                criticalIDs.insert(id)
                metricsByNode[id] = m
            }
        }

        // Resolve dependency links & detect schedule violations
        var resolvedDeps: [ResolvedDependencyLink] = []
        for (succID, node) in map.nodes {
            guard let deps = node.task?.dependencies, !deps.isEmpty else { continue }
            for dep in deps {
                guard let predM = metricsByNode[dep.predecessorID],
                      let succM = metricsByNode[succID] else { continue }
                var violated = false
                if let ps = predM.effectiveStart, let pe = predM.effectiveEnd,
                   let ss = succM.effectiveStart, let se = succM.effectiveEnd {
                    let predFinishExclusive = predM.isMilestone ? pe : addDays(1, to: pe, calendar: calendar)
                    let succFinishExclusive = succM.isMilestone ? se : addDays(1, to: se, calendar: calendar)
                    let lag = Double(dep.lagDays)
                    switch dep.type {
                    case .finishToStart:
                        violated = dayDifference(from: predFinishExclusive, to: ss, calendar: calendar) < lag - 0.1
                    case .startToStart:
                        violated = dayDifference(from: ps, to: ss, calendar: calendar) < lag - 0.1
                    case .finishToFinish:
                        violated = dayDifference(from: predFinishExclusive, to: succFinishExclusive, calendar: calendar) < lag - 0.1
                    case .startToFinish:
                        violated = dayDifference(from: ps, to: succFinishExclusive, calendar: calendar) < lag - 0.1
                    }
                }
                if violated {
                    metricsByNode[succID]?.dependencyViolation = true
                }
                let isCrit = criticalIDs.contains(dep.predecessorID) && criticalIDs.contains(succID)
                resolvedDeps.append(ResolvedDependencyLink(
                    id: dep.id,
                    predecessorID: dep.predecessorID,
                    successorID: succID,
                    type: dep.type,
                    lagDays: dep.lagDays,
                    isCritical: isCrit,
                    isViolated: violated
                ))
            }
        }

        // Resource workload & over-allocation
        var allResourceNames: [String] = []
        var seenNames = Set<String>()
        for res in map.projectResources {
            let trimmed = res.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            if !seenNames.contains(lower) {
                seenNames.insert(lower)
                allResourceNames.append(trimmed)
            }
        }
        for node in map.nodes.values {
            guard let assignees = node.task?.assignees else { continue }
            for name in assignees {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let lower = trimmed.lowercased()
                if !seenNames.contains(lower) {
                    seenNames.insert(lower)
                    allResourceNames.append(trimmed)
                }
            }
        }

        var workloadSummaries: [ResourceWorkloadSummary] = []
        let fallbackColors = ["#4F46E5", "#149EA3", "#DB8F14", "#E05752", "#9457D1", "#24A36B"]
        for (idx, name) in allResourceNames.enumerated() {
            let lower = name.lowercased()
            let defined = knownResourcesByLower[lower]
            let capacity = defined?.dailyCapacityHours ?? settings.workHoursPerDay
            let rate = defined?.hourlyRate ?? 0
            let role = defined?.role ?? ""
            let color = defined?.colorHex ?? fallbackColors[idx % fallbackColors.count]

            var assignedIDs: [UUID] = []
            var openCount = 0
            var totalHours = 0.0
            var dailyLoad: [Date: Double] = [:]

            for id in orderedTaskIDs {
                guard let node = map.nodes[id],
                      let task = node.task,
                      let m = metricsByNode[id],
                      !m.isRollupParent else { continue }
                let cleanAssignees = task.assignees.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard cleanAssignees.contains(where: { $0.lowercased() == lower }) else { continue }
                assignedIDs.append(id)
                if !task.isDone { openCount += 1 }
                let share = m.effectiveEffortHours / Double(max(1, cleanAssignees.count))
                totalHours += share
                if !task.isDone, share > 0, let s = m.effectiveStart, let e = m.effectiveEnd {
                    let days = activeDates(from: s, to: e, skipWeekends: settings.skipWeekends, calendar: calendar)
                    let perDay = share / Double(max(1, days.count))
                    for d in days {
                        dailyLoad[d, default: 0] += perDay
                    }
                }
            }

            let peak = dailyLoad.values.max() ?? 0
            let overDays = dailyLoad.values.filter { $0 > capacity + 0.01 }.count
            workloadSummaries.append(ResourceWorkloadSummary(
                id: defined?.id ?? UUID(uuidString: stableUUIDString(for: lower)) ?? UUID(),
                name: name,
                role: role,
                hourlyRate: rate,
                dailyCapacityHours: capacity,
                colorHex: color,
                assignedTaskIDs: assignedIDs,
                openTaskCount: openCount,
                totalEffortHours: totalHours,
                totalLaborCost: totalHours * rate,
                peakDailyHours: peak,
                isOverallocated: overDays > 0,
                overallocatedDays: overDays
            ))
        }

        // Overall project totals (computed from leaf tasks to guarantee zero double-counting)
        let leafMetrics = metricsByNode.values.filter { !$0.isRollupParent }
        let projectStart = leafMetrics.compactMap(\.effectiveStart).min()
        let projectEnd = leafMetrics.compactMap(\.effectiveEnd).max()
        let totalPlanned = leafMetrics.reduce(0.0) { $0 + $1.totalPlannedCost }
        let totalActual = leafMetrics.reduce(0.0) { $0 + $1.totalActualCost }
        let totalEffort = leafMetrics.reduce(0.0) { $0 + $1.effectiveEffortHours }

        let rootMetrics = metricsByNode[map.rootID]
        let totalBudget = settings.totalBudget ?? rootMetrics?.totalBudget
        let totalW = leafMetrics.reduce(0.0) { $0 + max(1.0, $1.effectiveDurationDays) }
        let overallProgress = totalW > 0
            ? leafMetrics.reduce(0.0) { $0 + $1.effectiveProgress * max(1.0, $1.effectiveDurationDays) } / totalW
            : 0.0
        let milestones = leafMetrics.filter(\.isMilestone)

        return ProjectPlanResult(
            tasksByNode: metricsByNode,
            orderedTaskNodeIDs: orderedTaskIDs,
            criticalPathNodeIDs: criticalIDs,
            dependencies: resolvedDeps,
            resources: workloadSummaries,
            projectStart: projectStart,
            projectEnd: projectEnd,
            totalPlannedCost: totalPlanned,
            totalActualCost: totalActual,
            totalBudget: totalBudget,
            totalEffortHours: totalEffort,
            overallProgress: overallProgress,
            milestoneCount: milestones.count,
            completedMilestoneCount: milestones.filter(\.effectiveIsDone).count
        )
    }

    private static func stableUUIDString(for text: String) -> String {
        let bytes = Array(text.utf8)
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        for (i, b) in bytes.enumerated() {
            if i % 2 == 0 {
                h1 = (h1 ^ UInt64(b)) &* 0x100000001b3
            } else {
                h2 = (h2 ^ UInt64(b)) &* 0x100000001b3
            }
        }
        let hex = String(format: "%016llx%016llx", h1, h2)
        let chars = Array(hex)
        return "\(String(chars[0..<8]))-\(String(chars[8..<12]))-4\(String(chars[13..<16]))-a\(String(chars[17..<20]))-\(String(chars[20..<32]))"
    }
}
