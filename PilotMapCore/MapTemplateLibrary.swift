import Foundation

public struct MapTemplate: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let category: String
    public let summary: String
    public let layout: MapLayoutKind
    public let symbolName: String
    public let accentHex: String
    private let builder: @Sendable () -> MindMapData

    public init(
        id: String,
        title: String,
        category: String,
        summary: String,
        layout: MapLayoutKind,
        symbolName: String,
        accentHex: String,
        builder: @escaping @Sendable () -> MindMapData
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.summary = summary
        self.layout = layout
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.builder = builder
    }

    public func makeMap() -> MindMapData {
        builder()
    }
}

public enum MapTemplateLibrary {
    public static let all: [MapTemplate] = [
        MapTemplate(
            id: "blank-radial",
            title: "Blank Mind Map",
            category: "Starter",
            summary: "Clean balanced radial map ready for any topic.",
            layout: .radial,
            symbolName: "point.3.connected.trianglepath.dotted",
            accentHex: "#4F46E5"
        ) {
            MindMapData.blank(title: "Central Topic", layout: .radial)
        },

        MapTemplate(
            id: "project-plan",
            title: "Project Plan",
            category: "Planning",
            summary: "Goals, milestones, tasks, risks & resources with a summary bracket.",
            layout: .radial,
            symbolName: "checklist",
            accentHex: "#149EA3"
        ) {
            var m = MindMapData.blank(title: "Project Name", layout: .radial)
            if let goals = m.addChild(to: m.rootID, title: "Goals & Success", preferredSide: .right) {
                if let g1 = m.addChild(to: goals, title: "Define clear outcome") {
                    m.addTag("#scope", to: [g1])
                }
                m.addChild(to: goals, title: "Key metrics & targets")
            }

            if let tasks = m.addChild(to: m.rootID, title: "Deliverables", preferredSide: .right) {
                let t1 = m.addChild(to: tasks, title: "Phase 1 Draft")
                let t2 = m.addChild(to: tasks, title: "Final Review")
                if let t1 { m.setTask(TaskInfo(isDone: false, priority: 1, progress: 0), on: [t1]) }
                if let t2 { m.setTask(TaskInfo(isDone: false, priority: 2, progress: 0), on: [t2]) }
                let summaryTargets = [t1, t2].compactMap { $0 }
                if summaryTargets.count == 2 {
                    m.addSummary(for: summaryTargets, title: "Key Milestones")
                }
            }

            if let risks = m.addChild(to: m.rootID, title: "Risks & Blockers", preferredSide: .left) {
                m.toggleIcon("warning", on: [risks])
                m.addChild(to: risks, title: "Schedule slip")
                m.addChild(to: risks, title: "External dependency")
            }

            if let people = m.addChild(to: m.rootID, title: "Stakeholders", preferredSide: .left),
               let p1 = m.addChild(to: people, title: "Project owner") {
                m.addTag("@owner", to: [p1])
            }
            return m
        },

        MapTemplate(
            id: "meeting-agenda",
            title: "Meeting Agenda",
            category: "Planning",
            summary: "Topics, decisions, action items & follow-ups in a crisp right-hand tree.",
            layout: .logicRight,
            symbolName: "person.2.fill",
            accentHex: "#2563EB"
        ) {
            var m = MindMapData.blank(title: "Meeting Title", layout: .logicRight)
            if let ctx = m.addChild(to: m.rootID, title: "Check-In & Updates") {
                m.addChild(to: ctx, title: "Wins since last meeting")
            }
            if let agenda = m.addChild(to: m.rootID, title: "Agenda Topics") {
                m.addChild(to: agenda, title: "Topic 1")
                m.addChild(to: agenda, title: "Topic 2")
            }
            if let actions = m.addChild(to: m.rootID, title: "Action Items"),
               let a1 = m.addChild(to: actions, title: "Send recap email") {
                m.setTask(TaskInfo(isDone: false, priority: 2, progress: 0), on: [a1])
            }
            return m
        },

        MapTemplate(
            id: "launch-timeline",
            title: "Product Launch Timeline",
            category: "Diagrams",
            summary: "Horizontal alternating milestone timeline with arrow axis.",
            layout: .timelineHorizontal,
            symbolName: "calendar.day.timeline.left",
            accentHex: "#7C3AED"
        ) {
            var m = MindMapData.blank(title: "Launch Plan", layout: .timelineHorizontal)
            if let q1 = m.addChild(to: m.rootID, title: "Week 1–2: Prep") {
                m.addChild(to: q1, title: "Confirm requirements")
            }
            if let q2 = m.addChild(to: m.rootID, title: "Week 3–4: Build") {
                m.addChild(to: q2, title: "Prototype & test")
            }
            if let q3 = m.addChild(to: m.rootID, title: "Week 5: Beta") {
                m.addChild(to: q3, title: "Gather feedback")
            }
            if let q4 = m.addChild(to: m.rootID, title: "Week 6: Launch") {
                m.toggleIcon("star", on: [q4])
                m.addChild(to: q4, title: "Announce release")
            }
            return m
        },

        MapTemplate(
            id: "process-flowchart",
            title: "Process Flowchart",
            category: "Diagrams",
            summary: "Top-down decision and step flow with directional arrows.",
            layout: .flowchart,
            symbolName: "flowchart",
            accentHex: "#0891B2"
        ) {
            var m = MindMapData.blank(title: "Start Process", layout: .flowchart)
            if let check = m.addChild(to: m.rootID, title: "Meets Criteria?") {
                m.updateStyle(for: [check]) { $0.shape = .diamond }
                if let yes = m.addChild(to: check, title: "Approve & Proceed") {
                    m.addChild(to: yes, title: "Archive Record")
                }
                if let no = m.addChild(to: check, title: "Request Revisions") {
                    m.addChild(to: no, title: "Resubmit")
                }
            }
            return m
        },

        MapTemplate(
            id: "swim-lanes",
            title: "Team Swim Lanes",
            category: "Diagrams",
            summary: "Cross-functional horizontal workflow bands for teams or departments.",
            layout: .swimlane,
            symbolName: "rectangle.split.1x2",
            accentHex: "#D97706"
        ) {
            var m = MindMapData.blank(title: "Workflow Overview", layout: .swimlane)
            if let sales = m.addChild(to: m.rootID, title: "Sales") {
                m.addChild(to: sales, title: "Qualify Lead")
                m.addChild(to: sales, title: "Send Quote")
            }
            if let ops = m.addChild(to: m.rootID, title: "Operations") {
                m.addChild(to: ops, title: "Provision Order")
                m.addChild(to: ops, title: "Deliver")
            }
            if let support = m.addChild(to: m.rootID, title: "Support") {
                m.addChild(to: support, title: "Onboarding Call")
            }
            return m
        },

        MapTemplate(
            id: "fishbone-rca",
            title: "Fishbone Root-Cause",
            category: "Analysis",
            summary: "Classic Ishikawa cause-and-effect diagram for troubleshooting.",
            layout: .fishbone,
            symbolName: "arrow.triangle.branch",
            accentHex: "#DC2626"
        ) {
            var m = MindMapData.blank(title: "Problem / Effect", layout: .fishbone)
            for (cat, sub) in [("People", "Training"), ("Process", "Handoff step"), ("Tools", "Software bug"), ("Environment", "Timing")] {
                if let c = m.addChild(to: m.rootID, title: cat) {
                    m.addChild(to: c, title: sub)
                }
            }
            return m
        },

        MapTemplate(
            id: "venn-compare",
            title: "Venn Comparison",
            category: "Analysis",
            summary: "Overlapping translucent circles to compare ideas or domains.",
            layout: .venn,
            symbolName: "circle.grid.cross",
            accentHex: "#9333EA"
        ) {
            var m = MindMapData.blank(title: "Idea Comparison", layout: .venn)
            if let a = m.addChild(to: m.rootID, title: "Option A") {
                m.addChild(to: a, title: "Fast to ship")
            }
            if let b = m.addChild(to: m.rootID, title: "Option B") {
                m.addChild(to: b, title: "Lower cost")
            }
            if let c = m.addChild(to: m.rootID, title: "Option C") {
                m.addChild(to: c, title: "Long-term scale")
            }
            return m
        }
    ]
}
