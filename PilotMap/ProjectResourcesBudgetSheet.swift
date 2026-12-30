import SwiftUI
import PilotMapCore

struct ProjectResourcesBudgetSheet: View {
    @Bindable var controller: MapDocumentController
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: Int = 0
    @State private var newName: String = ""
    @State private var newRole: String = ""
    @State private var newRate: String = "100"
    @State private var newCap: String = "8"

    private var plan: ProjectPlanResult { controller.projectPlan }
    private var settings: ProjectSettings { controller.map.projectSettings }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "person.2.badge.gearshape")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Resources, Workload & Budget")
                        .font(.headline)
                    Text("Manage team hourly rates, daily capacity, over-allocation alerts, and project budget.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            Picker("Tab", selection: $activeTab) {
                Text("Resources & Workload").tag(0)
                Text("Budget & Settings").tag(1)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider()

            if activeTab == 0 {
                resourcesTab
            } else {
                budgetTab
            }
        }
        .frame(minWidth: 740, minHeight: 520)
    }

    // MARK: - Tab 1: Resources & Workload

    private var resourcesTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Add Resource bar
                VStack(alignment: .leading, spacing: 8) {
                    Text("ADD TEAM MEMBER / RESOURCE")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("Name", text: $newName)
                            .textFieldStyle(.roundedBorder)
                        TextField("Role (optional)", text: $newRole)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                        HStack(spacing: 3) {
                            Text(settings.currencySymbol).font(.caption).foregroundStyle(.secondary)
                            TextField("Rate/hr", text: $newRate)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 68)
                        }
                        HStack(spacing: 3) {
                            TextField("Hrs/day", text: $newCap)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 52)
                            Text("h/d").font(.caption).foregroundStyle(.secondary)
                        }
                        Button {
                            let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            let res = ProjectResource(
                                name: trimmed,
                                role: newRole.trimmingCharacters(in: .whitespacesAndNewlines),
                                hourlyRate: Double(newRate) ?? 0,
                                dailyCapacityHours: Double(newCap) ?? 8,
                                colorHex: MapPalette.quickSwatchHexes[controller.map.projectResources.count % 6]
                            )
                            controller.addProjectResource(res)
                            newName = ""
                            newRole = ""
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                // Directory Table (editable)
                if !controller.map.projectResources.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("RESOURCE DIRECTORY")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(controller.map.projectResources) { res in
                            HStack(spacing: 10) {
                                ColorPicker("", selection: Binding(
                                    get: { Color(hex: res.colorHex ?? "#4F46E5") },
                                    set: { c in var copy = res; copy.colorHex = c.toHexString(); controller.updateProjectResource(copy) }
                                ))
                                .labelsHidden()
                                .frame(width: 24)

                                TextField("Name", text: Binding(
                                    get: { res.name },
                                    set: { v in var copy = res; copy.name = v; controller.updateProjectResource(copy) }
                                ))
                                .textFieldStyle(.roundedBorder)

                                TextField("Role", text: Binding(
                                    get: { res.role },
                                    set: { v in var copy = res; copy.role = v; controller.updateProjectResource(copy) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 130)

                                HStack(spacing: 3) {
                                    Text(settings.currencySymbol).font(.caption).foregroundStyle(.secondary)
                                    TextField("0", value: Binding(
                                        get: { res.hourlyRate },
                                        set: { v in var copy = res; copy.hourlyRate = max(0, v); controller.updateProjectResource(copy) }
                                    ), format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 68)
                                    Text("/hr").font(.caption2).foregroundStyle(.secondary)
                                }

                                HStack(spacing: 3) {
                                    TextField("8", value: Binding(
                                        get: { res.dailyCapacityHours },
                                        set: { v in var copy = res; copy.dailyCapacityHours = max(0.5, v); controller.updateProjectResource(copy) }
                                    ), format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 48)
                                    Text("h/d").font(.caption2).foregroundStyle(.secondary)
                                }

                                Button {
                                    controller.removeProjectResource(id: res.id)
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Live Workload & Over-Allocation Cards
                VStack(alignment: .leading, spacing: 10) {
                    Text("LIVE WORKLOAD & OVER-ALLOCATION")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if plan.resources.isEmpty {
                        Text("No resources or task assignees yet. Add team members above or assign them in the Tasks Inspector.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(plan.resources) { summary in
                            workloadCard(summary)
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func workloadCard(_ s: ResourceWorkloadSummary) -> some View {
        let tint = Color(hex: s.colorHex ?? "#4F46E5")
        let loadRatio = s.dailyCapacityHours > 0 ? s.peakDailyHours / s.dailyCapacityHours : 0

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(tint).frame(width: 10, height: 10)
                Text(s.name).font(.system(size: 13, weight: .semibold))
                if !s.role.isEmpty {
                    Text(s.role).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if s.isOverallocated {
                    Label("Over-Allocated (\(s.overallocatedDays)d)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red, in: Capsule())
                } else {
                    Text("OK")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 18) {
                statMini("Open Tasks", "\(s.openTaskCount)")
                statMini("Total Effort", String(format: "%.1f h", s.totalEffortHours))
                statMini("Labor Cost", FormulaEngine.formatCurrency(s.totalLaborCost, symbol: settings.currencySymbol))
                statMini("Peak Load", String(format: "%.1f / %.1f h/day", s.peakDailyHours, s.dailyCapacityHours), tint: s.isOverallocated ? .red : .primary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(s.isOverallocated ? Color.red : tint)
                        .frame(width: min(geo.size.width, max(4, geo.size.width * CGFloat(loadRatio))))
                }
            }
            .frame(height: 7)

            if !s.assignedTaskIDs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(s.assignedTaskIDs, id: \.self) { tid in
                            Button {
                                controller.select(tid)
                                controller.viewMode = .map
                                controller.focusTopic(tid)
                                dismiss()
                            } label: {
                                Text(controller.map.nodes[tid]?.title ?? "Task")
                                    .font(.caption2)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(s.isOverallocated ? Color.red.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: s.isOverallocated ? 1.5 : 1)
        )
    }

    private func statMini(_ label: String, _ value: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(tint)
        }
    }

    // MARK: - Tab 2: Budget & Settings

    private var budgetTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // KPI Summary Cards
                HStack(spacing: 12) {
                    budgetKPI("Planned Cost", FormulaEngine.formatCurrency(plan.totalPlannedCost, symbol: settings.currencySymbol), tint: .accentColor)
                    budgetKPI("Actual Spent", FormulaEngine.formatCurrency(plan.totalActualCost, symbol: settings.currencySymbol), tint: .teal)
                    budgetKPI("Project Budget", plan.totalBudget.map { FormulaEngine.formatCurrency($0, symbol: settings.currencySymbol) } ?? "Not Set", tint: .indigo)
                    if let b = plan.totalBudget {
                        let rem = b - max(plan.totalPlannedCost, plan.totalActualCost)
                        budgetKPI(rem >= 0 ? "Remaining" : "Over Budget", FormulaEngine.formatCurrency(abs(rem), symbol: settings.currencySymbol), tint: rem >= 0 ? .green : .red)
                    }
                }

                // Project Settings Form
                VStack(alignment: .leading, spacing: 12) {
                    Text("PROJECT SETTINGS")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 16) {
                        HStack(spacing: 6) {
                            Text("Currency").font(.caption).foregroundStyle(.secondary)
                            TextField("$", text: Binding(
                                get: { settings.currencySymbol },
                                set: { s in var copy = settings; copy.currencySymbol = s; controller.updateProjectSettings(copy) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 48)
                        }
                        HStack(spacing: 6) {
                            Text("Total Budget").font(.caption).foregroundStyle(.secondary)
                            TextField("Optional cap", value: Binding(
                                get: { settings.totalBudget ?? 0 },
                                set: { v in var copy = settings; copy.totalBudget = v > 0 ? v : nil; controller.updateProjectSettings(copy) }
                            ), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                        }
                        HStack(spacing: 6) {
                            Text("Work hrs/day").font(.caption).foregroundStyle(.secondary)
                            TextField("8", value: Binding(
                                get: { settings.workHoursPerDay },
                                set: { v in var copy = settings; copy.workHoursPerDay = max(1, v); controller.updateProjectSettings(copy) }
                            ), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 54)
                        }
                    }

                    HStack(spacing: 18) {
                        Toggle("Skip Weekends in Workload", isOn: Binding(
                            get: { settings.skipWeekends },
                            set: { v in var copy = settings; copy.skipWeekends = v; controller.updateProjectSettings(copy) }
                        ))
                        Toggle("Auto-Roll-Up Subtasks", isOn: Binding(
                            get: { settings.autoRollupTasks },
                            set: { v in var copy = settings; copy.autoRollupTasks = v; controller.updateProjectSettings(copy) }
                        ))
                        Toggle("Highlight Critical Path", isOn: Binding(
                            get: { settings.highlightCriticalPath },
                            set: { v in var copy = settings; copy.highlightCriticalPath = v; controller.updateProjectSettings(copy) }
                        ))
                    }
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                // Cost Breakdown Table
                VStack(alignment: .leading, spacing: 8) {
                    Text("COST BREAKDOWN BY TASK & BRANCH")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    let rows = plan.orderedTaskNodeIDs.compactMap { id -> (UUID, String, ComputedTaskMetrics)? in
                        guard let m = plan.metrics(for: id),
                              m.totalPlannedCost > 0 || m.totalActualCost > 0 || m.totalBudget != nil else { return nil }
                        return (id, controller.map.nodes[id]?.title ?? "Task", m)
                    }

                    if rows.isEmpty {
                        Text("Assign resources with hourly rates, or enter Fixed Cost / Budget on tasks to see the live breakdown here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rows, id: \.0) { id, title, m in
                            HStack(spacing: 10) {
                                Text(title)
                                    .font(.system(size: 12, weight: m.isRollupParent ? .semibold : .regular))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(FormulaEngine.formatCurrency(m.laborCost, symbol: settings.currencySymbol))
                                    .frame(width: 72, alignment: .trailing)
                                Text(FormulaEngine.formatCurrency(m.fixedCost, symbol: settings.currencySymbol))
                                    .frame(width: 72, alignment: .trailing)
                                Text(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: settings.currencySymbol))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(m.isOverBudget ? .red : .primary)
                                    .frame(width: 80, alignment: .trailing)
                                Text(m.totalBudget.map { FormulaEngine.formatCurrency($0, symbol: settings.currencySymbol) } ?? "—")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 80, alignment: .trailing)
                            }
                            .font(.system(size: 11).monospacedDigit())
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(m.isOverBudget ? Color.red.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func budgetKPI(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
}
