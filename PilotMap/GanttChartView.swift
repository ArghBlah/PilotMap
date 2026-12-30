import SwiftUI
import PilotMapCore

enum GanttZoomScale: String, CaseIterable, Identifiable {
    case day = "Day"
    case week = "Week"
    case month = "Month"

    var id: String { rawValue }

    var dayWidth: CGFloat {
        switch self {
        case .day: return 34
        case .week: return 18
        case .month: return 8
        }
    }
}

struct GanttChartView: View {
    @Bindable var controller: MapDocumentController
    @State private var zoomScale: GanttZoomScale = .week
    @State private var draggingNodeID: UUID?
    @State private var dragDeltaDays: Int = 0
    @State private var resizingNodeID: UUID?
    @State private var resizeDeltaDays: Int = 0

    private let rowHeight: CGFloat = 34
    private let headerHeight: CGFloat = 46

    private var plan: ProjectPlanResult { controller.projectPlan }
    private var settings: ProjectSettings { controller.map.projectSettings }

    private var visibleRows: [(UUID, ComputedTaskMetrics, Int)] {
        plan.orderedTaskNodeIDs.compactMap { id in
            if id != controller.map.rootID && controller.filterResult.hiddenIDs.contains(id) { return nil }
            guard let m = plan.metrics(for: id) else { return nil }
            let depth = controller.map.depth(of: id)
            return (id, m, depth)
        }
    }

    private var dateRange: (start: Date, totalDays: Int) {
        let cal = Calendar.current
        let today = ProjectPlanningEngine.startOfDay(Date(), calendar: cal)
        let minD = plan.projectStart.map { ProjectPlanningEngine.addDays(-4, to: min($0, today), calendar: cal) }
            ?? ProjectPlanningEngine.addDays(-3, to: today, calendar: cal)
        let maxD = plan.projectEnd.map { ProjectPlanningEngine.addDays(10, to: max($0, today), calendar: cal) }
            ?? ProjectPlanningEngine.addDays(28, to: today, calendar: cal)
        let total = max(21, Int(ProjectPlanningEngine.dayDifference(from: minD, to: maxD, calendar: cal)) + 1)
        return (minD, total)
    }

    private var overAllocatedCount: Int {
        plan.resources.filter(\.isOverallocated).count
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbarBar
            Divider()

            if visibleRows.isEmpty {
                emptyState
            } else {
                synchronizedGanttBody
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private static let monthFormatter: DateFormatter = {
        let df = DateFormatter(); df.dateFormat = "MMM yyyy"; return df
    }()

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter(); df.dateFormat = "d"; return df
    }()

    private var synchronizedGanttBody: some View {
        let range = dateRange
        let dayW = zoomScale.dayWidth
        let totalW = max(600, CGFloat(range.totalDays) * dayW)
        let rowsHeight = CGFloat(visibleRows.count) * rowHeight + 40
        let totalH = headerHeight + rowsHeight
        let rowIndexByID = Dictionary(uniqueKeysWithValues: visibleRows.enumerated().map { ($0.element.0, $0.offset) })

        return ScrollView(.vertical, showsIndicators: true) {
            HStack(alignment: .top, spacing: 0) {
                leftTaskOutline
                    .frame(width: 310)
                    .frame(minHeight: totalH, alignment: .top)
                Divider()
                ScrollView(.horizontal, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        timelineGrid(range: range, dayW: dayW, totalW: totalW, totalH: totalH)
                        dependencyLayer(range: range, dayW: dayW, rowIndexByID: rowIndexByID)
                        timelineHeader(range: range, dayW: dayW, totalW: totalW)
                        ForEach(Array(visibleRows.enumerated()), id: \.element.0) { rowIdx, tuple in
                            let (nodeID, metrics, _) = tuple
                            taskBarRow(nodeID: nodeID, metrics: metrics, rowIdx: rowIdx, range: range, dayW: dayW)
                        }
                    }
                    .frame(width: totalW, height: totalH, alignment: .topLeading)
                }
                .background(Color(nsColor: .underPageBackgroundColor))
            }
        }
    }

    // MARK: - Top Toolbar & KPI Strip

    private var toolbarBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Label("Gantt", systemImage: "chart.bar.xaxis")
                    .font(.headline)

                Picker("Scale", selection: $zoomScale) {
                    ForEach(GanttZoomScale.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)

                Divider().frame(height: 16)

                Button {
                    controller.toggleCriticalPathHighlight()
                } label: {
                    Label("Critical Path", systemImage: settings.highlightCriticalPath ? "flame.fill" : "flame")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(settings.highlightCriticalPath ? .red : nil)
                .controlSize(.small)

                Button {
                    controller.autoScheduleTasks()
                } label: {
                    Label("Auto-Schedule", systemImage: "calendar.badge.clock")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Shift dependent tasks forward to satisfy all predecessor links")

                Button {
                    controller.showProjectResourcesSheet = true
                } label: {
                    Label("Resources & Budget…", systemImage: "person.2.badge.gearshape")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    controller.addScheduledTask()
                } label: {
                    Label("Add Task", systemImage: "plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Divider().frame(height: 16)

                // Compact live KPI pills
                kpiPill(
                    label: "\(Int(plan.overallProgress.rounded()))%",
                    icon: "chart.pie.fill",
                    tint: plan.overallProgress >= 99.9 ? .green : .accentColor
                )

                if plan.totalPlannedCost > 0 || plan.totalActualCost > 0 || plan.totalBudget != nil {
                    let over = plan.totalBudget.map { max(plan.totalPlannedCost, plan.totalActualCost) > $0 + 0.01 } ?? false
                    let costStr = FormulaEngine.formatCurrency(plan.totalPlannedCost, symbol: settings.currencySymbol)
                    let budgetSuffix = plan.totalBudget.map { " / \(FormulaEngine.formatCurrency($0, symbol: settings.currencySymbol))" } ?? ""
                    kpiPill(label: "\(costStr)\(budgetSuffix)", icon: "dollarsign.circle.fill", tint: over ? .red : .teal)
                }

                if plan.milestoneCount > 0 {
                    kpiPill(
                        label: "\(plan.completedMilestoneCount)/\(plan.milestoneCount)",
                        icon: "diamond.fill",
                        tint: .orange
                    )
                }

                if !plan.criticalPathNodeIDs.isEmpty {
                    kpiPill(
                        label: "\(plan.criticalPathNodeIDs.count) critical",
                        icon: "flame.fill",
                        tint: .red
                    )
                }

                if overAllocatedCount > 0 {
                    Button {
                        controller.showProjectResourcesSheet = true
                    } label: {
                        kpiPill(
                            label: "\(overAllocatedCount) overloaded",
                            icon: "exclamationmark.triangle.fill",
                            tint: .red
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func kpiPill(label: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(label).font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.13), in: Capsule())
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No Scheduled Tasks Yet")
                .font(.title3.weight(.semibold))
            Text("Turn any topic into a task in the right Inspector (Tasks tab) with start and due dates, or add a starter project plan below.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 10) {
                Button {
                    controller.addScheduledTask(title: "First Task")
                } label: {
                    Label("Add First Task", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    controller.addSampleProjectSchedule()
                } label: {
                    Label("Add Sample Project Schedule", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Left Task Outline

    private var leftTaskOutline: some View {
        VStack(spacing: 0) {
            HStack {
                Text("TASK")
                Spacer()
                Text("DUR").frame(width: 38, alignment: .trailing)
                Text("DONE").frame(width: 40, alignment: .trailing)
                if plan.totalPlannedCost > 0 {
                    Text("COST").frame(width: 62, alignment: .trailing)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: headerHeight)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            LazyVStack(spacing: 0) {
                ForEach(visibleRows, id: \.0) { nodeID, metrics, depth in
                    taskOutlineRow(nodeID: nodeID, metrics: metrics, depth: depth)
                    Divider().opacity(0.4)
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func taskOutlineRow(nodeID: UUID, metrics: ComputedTaskMetrics, depth: Int) -> some View {
        let node = controller.map.nodes[nodeID]
        let isSelected = controller.selectedIDs.contains(nodeID)
        let isDimmed = controller.filterResult.dimmedIDs.contains(nodeID)
        let isCrit = settings.highlightCriticalPath && metrics.isCritical

        return HStack(spacing: 5) {
            if depth > 0 {
                Color.clear.frame(width: CGFloat(min(depth, 5)) * 12)
            }

            if metrics.isMilestone {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(metrics.effectiveIsDone ? .green : .orange)
            } else if metrics.isRollupParent {
                Image(systemName: "folder.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(isCrit ? .red : .accentColor)
            } else {
                Button {
                    controller.toggleTaskDone(for: nodeID)
                } label: {
                    Image(systemName: metrics.effectiveIsDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(metrics.effectiveIsDone ? .green : (isCrit ? .red : .secondary))
                }
                .buttonStyle(.plain)
            }

            Text(node?.title ?? "Task")
                .font(.system(size: 12, weight: metrics.isRollupParent ? .semibold : .regular))
                .strikethrough(metrics.effectiveIsDone && !metrics.isRollupParent)
                .foregroundStyle(isCrit && !metrics.effectiveIsDone ? Color.red : (metrics.effectiveIsDone ? .secondary : .primary))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(metrics.isMilestone ? "◆" : "\(Int(metrics.effectiveDurationDays.rounded()))d")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)

            Text("\(Int(metrics.effectiveProgress.rounded()))%")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(metrics.effectiveProgress >= 99.9 ? .green : .secondary)
                .frame(width: 40, alignment: .trailing)

            if plan.totalPlannedCost > 0 {
                Text(metrics.totalPlannedCost > 0 ? FormulaEngine.formatCurrency(metrics.totalPlannedCost, symbol: settings.currencySymbol) : "—")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(metrics.isOverBudget ? .red : .secondary)
                    .lineLimit(1)
                    .frame(width: 62, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: rowHeight - 0.5)
        .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        .opacity(isDimmed ? 0.30 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            controller.viewMode = .map
            controller.focusTopic(nodeID)
        }
        .onTapGesture(count: 1) {
            controller.select(nodeID)
        }
    }

    // MARK: - Right Interactive Timeline Header

    private func timelineHeader(range: (start: Date, totalDays: Int), dayW: CGFloat, totalW: CGFloat) -> some View {
        let cal = Calendar.current
        let monthFmt = Self.monthFormatter
        let dayFmt = Self.dayFormatter

        // Group contiguous days by month
        var months: [(title: String, startIdx: Int, count: Int)] = []
        for i in 0..<range.totalDays {
            let d = ProjectPlanningEngine.addDays(i, to: range.start, calendar: cal)
            let label = monthFmt.string(from: d)
            if let last = months.last, last.title == label {
                months[months.count - 1].count += 1
            } else {
                months.append((label, i, 1))
            }
        }

        return VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                ForEach(Array(months.enumerated()), id: \.offset) { _, m in
                    Text(m.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 6)
                        .frame(width: CGFloat(m.count) * dayW, height: 22, alignment: .leading)
                        .offset(x: CGFloat(m.startIdx) * dayW)
                        .overlay(alignment: .trailing) { Divider() }
                }
            }
            .frame(width: totalW, height: 22, alignment: .leading)

            Divider()

            ZStack(alignment: .leading) {
                ForEach(0..<range.totalDays, id: \.self) { i in
                    let d = ProjectPlanningEngine.addDays(i, to: range.start, calendar: cal)
                    let showLabel: Bool = {
                        switch zoomScale {
                        case .day: return true
                        case .week: return cal.component(.weekday, from: d) == cal.firstWeekday || i == 0
                        case .month: return cal.component(.day, from: d) == 1
                        }
                    }()
                    if showLabel {
                        Text(dayFmt.string(from: d))
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: max(dayW, 22), alignment: .leading)
                            .padding(.leading, 3)
                            .offset(x: CGFloat(i) * dayW)
                    }
                }
            }
            .frame(width: totalW, height: 23, alignment: .leading)

            Divider()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func timelineGrid(range: (start: Date, totalDays: Int), dayW: CGFloat, totalW: CGFloat, totalH: CGFloat) -> some View {
        let cal = Calendar.current
        let today = ProjectPlanningEngine.startOfDay(Date(), calendar: cal)
        let todayOffset = ProjectPlanningEngine.dayDifference(from: range.start, to: today, calendar: cal)

        return Canvas { ctx, size in
            // Weekend columns
            for i in 0..<range.totalDays {
                let d = ProjectPlanningEngine.addDays(i, to: range.start, calendar: cal)
                let x = CGFloat(i) * dayW
                if settings.skipWeekends && ProjectPlanningEngine.isWeekend(d, calendar: cal) {
                    ctx.fill(Path(CGRect(x: x, y: headerHeight, width: dayW, height: size.height - headerHeight)),
                             with: .color(Color.primary.opacity(0.045)))
                }
                if zoomScale == .day || cal.component(.weekday, from: d) == 2 {
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: headerHeight))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(line, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)
                }
            }

            // Horizontal row dividers
            for r in 0...visibleRows.count {
                let y = headerHeight + CGFloat(r) * rowHeight
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.5)
            }

            // Today vertical marker line
            if todayOffset >= 0 && Int(todayOffset) < range.totalDays {
                let tx = CGFloat(todayOffset) * dayW + dayW / 2
                var todayPath = Path()
                todayPath.move(to: CGPoint(x: tx, y: headerHeight))
                todayPath.addLine(to: CGPoint(x: tx, y: size.height))
                ctx.stroke(todayPath, with: .color(Color.red.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .frame(width: totalW, height: totalH)
    }

    private func dependencyLayer(range: (start: Date, totalDays: Int), dayW: CGFloat, rowIndexByID: [UUID: Int]) -> some View {
        let cal = Calendar.current
        return Canvas { ctx, _ in
            for dep in plan.dependencies {
                guard let predRow = rowIndexByID[dep.predecessorID],
                      let succRow = rowIndexByID[dep.successorID],
                      let pm = plan.metrics(for: dep.predecessorID),
                      let sm = plan.metrics(for: dep.successorID),
                      let pe = pm.effectiveEnd,
                      let ps = pm.effectiveStart,
                      let ss = sm.effectiveStart,
                      let se = sm.effectiveEnd else { continue }

                let pStartX = CGFloat(ProjectPlanningEngine.dayDifference(from: range.start, to: ps, calendar: cal)) * dayW
                let pEndX = CGFloat(ProjectPlanningEngine.dayDifference(from: range.start, to: pe, calendar: cal) + (pm.isMilestone ? 0.5 : 1.0)) * dayW
                let sStartX = CGFloat(ProjectPlanningEngine.dayDifference(from: range.start, to: ss, calendar: cal)) * dayW
                let sEndX = CGFloat(ProjectPlanningEngine.dayDifference(from: range.start, to: se, calendar: cal) + (sm.isMilestone ? 0.5 : 1.0)) * dayW

                let py = headerHeight + CGFloat(predRow) * rowHeight + rowHeight / 2
                let sy = headerHeight + CGFloat(succRow) * rowHeight + rowHeight / 2

                let startX = (dep.type == .startToStart || dep.type == .startToFinish) ? pStartX : pEndX
                let endX = (dep.type == .finishToFinish || dep.type == .startToFinish) ? sEndX : sStartX

                let color: Color = dep.isViolated ? .orange : (settings.highlightCriticalPath && dep.isCritical ? .red : .secondary.opacity(0.65))
                var p = Path()
                p.move(to: CGPoint(x: startX, y: py))
                let elbowX = startX + 10
                if endX > elbowX + 6 {
                    p.addLine(to: CGPoint(x: elbowX, y: py))
                    p.addLine(to: CGPoint(x: elbowX, y: sy))
                    p.addLine(to: CGPoint(x: endX, y: sy))
                } else {
                    let midY = (py + sy) / 2
                    p.addLine(to: CGPoint(x: elbowX, y: py))
                    p.addLine(to: CGPoint(x: elbowX, y: midY))
                    p.addLine(to: CGPoint(x: endX - 10, y: midY))
                    p.addLine(to: CGPoint(x: endX - 10, y: sy))
                    p.addLine(to: CGPoint(x: endX, y: sy))
                }
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: (dep.isCritical || dep.isViolated) ? 1.8 : 1.2, dash: dep.isViolated ? [4, 2] : []))

                // Arrowhead
                var arrow = Path()
                arrow.move(to: CGPoint(x: endX, y: sy))
                arrow.addLine(to: CGPoint(x: endX - 5, y: sy - 3.5))
                arrow.addLine(to: CGPoint(x: endX - 5, y: sy + 3.5))
                arrow.closeSubpath()
                ctx.fill(arrow, with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func taskBarRow(nodeID: UUID, metrics: ComputedTaskMetrics, rowIdx: Int, range: (start: Date, totalDays: Int), dayW: CGFloat) -> some View {
        if let start = metrics.effectiveStart, let end = metrics.effectiveEnd {
            let cal = Calendar.current
            let baseStartDays = ProjectPlanningEngine.dayDifference(from: range.start, to: start, calendar: cal)
            let baseSpanDays = metrics.isMilestone ? 0.0 : max(1.0, ProjectPlanningEngine.dayDifference(from: start, to: end, calendar: cal) + 1.0)
            let liveMoveDays = draggingNodeID == nodeID ? dragDeltaDays : 0
            let liveResizeDays = resizingNodeID == nodeID ? resizeDeltaDays : 0

            let x = CGFloat(baseStartDays + Double(liveMoveDays)) * dayW
            let y = headerHeight + CGFloat(rowIdx) * rowHeight
            let isCrit = settings.highlightCriticalPath && metrics.isCritical
            let isSelected = controller.selectedIDs.contains(nodeID)
            let isDimmed = controller.filterResult.dimmedIDs.contains(nodeID)
            let nodeTitle = controller.map.nodes[nodeID]?.title ?? "Task"

            if metrics.isMilestone {
                // Milestone diamond
                let size: CGFloat = 16
                let cx = x + dayW / 2
                let cy = y + rowHeight / 2
                Rectangle()
                    .fill(metrics.effectiveIsDone ? Color.green : Color.orange)
                    .overlay(Rectangle().strokeBorder(isCrit ? Color.red : (isSelected ? Color.accentColor : Color.white.opacity(0.6)), lineWidth: (isCrit || isSelected) ? 2 : 1))
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(45))
                    .position(x: cx, y: cy)
                    .opacity(isDimmed ? 0.30 : 1.0)
                    .onTapGesture { controller.select(nodeID) }
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                draggingNodeID = nodeID
                                dragDeltaDays = Int((value.translation.width / dayW).rounded())
                            }
                            .onEnded { value in
                                let delta = Int((value.translation.width / dayW).rounded())
                                draggingNodeID = nil
                                dragDeltaDays = 0
                                if delta != 0 {
                                    let ns = ProjectPlanningEngine.addDays(delta, to: start, calendar: cal)
                                    controller.rescheduleTask(nodeID, startDate: ns, dueDate: ns)
                                }
                            }
                    )
                    .help("Milestone: \(nodeTitle) — drag to move")
            } else if metrics.isRollupParent {
                // Summary Roll-Up bracket bar
                let barW = max(14, CGFloat(baseSpanDays) * dayW)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill((isCrit ? Color.red : Color.accentColor).opacity(0.32))
                        .frame(width: barW, height: 10)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isCrit ? Color.red : Color.accentColor)
                        .frame(width: max(4, barW * CGFloat(max(0, min(100, metrics.effectiveProgress)) / 100.0)), height: 10)
                }
                .position(x: x + barW / 2, y: y + rowHeight / 2)
                .opacity(isDimmed ? 0.30 : 1.0)
                .onTapGesture { controller.select(nodeID) }
                .help("Summary: \(nodeTitle) (\(Int(metrics.effectiveProgress.rounded()))%)")
            } else {
                // Interactive leaf task bar (drag body to shift, drag right handle to resize)
                let finalSpan = max(1.0, baseSpanDays + Double(liveResizeDays))
                let barW = max(18, CGFloat(finalSpan) * dayW)
                let barH: CGFloat = 22
                let barColor: Color = metrics.effectiveIsDone ? .green : (isCrit ? .red : .accentColor)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(barColor.opacity(0.24))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(barColor.opacity(0.82))
                        .frame(width: max(4, barW * CGFloat(max(0, min(100, metrics.effectiveProgress)) / 100.0)))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isSelected ? Color.primary : (metrics.dependencyViolation ? Color.orange : barColor), lineWidth: isSelected ? 2 : 1.2)

                    Text(nodeTitle)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(metrics.effectiveProgress >= 55 ? Color.white : Color.primary)
                        .shadow(color: metrics.effectiveProgress >= 55 ? .black.opacity(0.28) : .clear, radius: 1, y: 0.5)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: barW - 10, alignment: .leading)

                    // Right-edge resize handle
                    HStack {
                        Spacer()
                        Rectangle()
                            .fill(Color.white.opacity(0.001))
                            .frame(width: 9)
                            .cursorOnHover(.resizeLeftRight)
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        resizingNodeID = nodeID
                                        resizeDeltaDays = Int((value.translation.width / dayW).rounded())
                                    }
                                    .onEnded { value in
                                        let delta = Int((value.translation.width / dayW).rounded())
                                        resizingNodeID = nil
                                        resizeDeltaDays = 0
                                        if delta != 0 {
                                            let newSpan = max(1, Int(baseSpanDays.rounded()) + delta)
                                            let newEnd = ProjectPlanningEngine.addDays(newSpan - 1, to: start, calendar: cal)
                                            controller.rescheduleTask(nodeID, startDate: start, dueDate: newEnd)
                                        }
                                    }
                            )
                    }
                }
                .frame(width: barW, height: barH)
                .position(x: x + barW / 2, y: y + rowHeight / 2)
                .opacity(isDimmed ? 0.30 : 1.0)
                .onTapGesture { controller.select(nodeID) }
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            draggingNodeID = nodeID
                            dragDeltaDays = Int((value.translation.width / dayW).rounded())
                        }
                        .onEnded { value in
                            let delta = Int((value.translation.width / dayW).rounded())
                            draggingNodeID = nil
                            dragDeltaDays = 0
                            if delta != 0 {
                                let ns = ProjectPlanningEngine.addDays(delta, to: start, calendar: cal)
                                let ne = ProjectPlanningEngine.addDays(delta, to: end, calendar: cal)
                                controller.rescheduleTask(nodeID, startDate: ns, dueDate: ne)
                            }
                        }
                )
                .help("\(nodeTitle) · \(Int(finalSpan))d · \(Int(metrics.effectiveProgress.rounded()))%")
            }
        }
    }
}

private extension View {
    func cursorOnHover(_ cursor: NSCursor) -> some View {
        self.onHover { inside in
            if inside { cursor.set() } else { NSCursor.arrow.set() }
        }
    }
}
