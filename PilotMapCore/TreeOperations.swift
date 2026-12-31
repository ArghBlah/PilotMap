import Foundation

private struct SubtreeClipboardItem: Codable, Sendable {
    var nodes: [TopicNode]
    var rootID: UUID
}

private struct SubtreeClipboardPayload: Codable, Sendable {
    var items: [SubtreeClipboardItem]
}

extension MindMapData {
    // MARK: - Creating Topics

    @discardableResult
    public mutating func addChild(
        to parentID: UUID,
        title: String = "New Topic",
        preferredSide: BranchSide? = nil
    ) -> UUID? {
        guard var parent = nodes[parentID] else { return nil }
        let newID = UUID()

        var assignedSide: BranchSide? = nil
        var assignedColorIndex: Int? = nil

        if parentID == rootID {
            if let preferredSide {
                assignedSide = preferredSide
            } else {
                let rootChildren = parent.childIDs.compactMap { nodes[$0] }
                let rightCount = rootChildren.filter { $0.side != .left }.count
                let leftCount = rootChildren.filter { $0.side == .left }.count
                assignedSide = rightCount <= leftCount ? .right : .left
            }
            assignedColorIndex = nextBranchColorIndex()
        }

        let newNode = TopicNode(
            id: newID,
            parentID: parentID,
            childIDs: [],
            title: title,
            isCollapsed: false,
            side: assignedSide,
            branchColorIndex: assignedColorIndex
        )

        nodes[newID] = newNode
        parent.childIDs.append(newID)
        parent.isCollapsed = false
        nodes[parentID] = parent
        modifiedAt = Date()
        return newID
    }

    @discardableResult
    public mutating func addSibling(
        of nodeID: UUID,
        after: Bool = true,
        title: String = "New Topic"
    ) -> UUID? {
        if nodeID == rootID {
            return addChild(to: rootID, title: title)
        }
        guard let node = nodes[nodeID],
              let parentID = node.parentID,
              var parent = nodes[parentID],
              let idx = parent.childIDs.firstIndex(of: nodeID) else {
            return nil
        }

        let newID = UUID()
        let insertIndex = after ? idx + 1 : idx

        let assignedSide: BranchSide? = (parentID == rootID) ? (node.side ?? .right) : nil
        let assignedColorIndex: Int? = (parentID == rootID) ? nextBranchColorIndex() : nil

        let newNode = TopicNode(
            id: newID,
            parentID: parentID,
            childIDs: [],
            title: title,
            isCollapsed: false,
            side: assignedSide,
            branchColorIndex: assignedColorIndex
        )

        nodes[newID] = newNode
        parent.childIDs.insert(newID, at: insertIndex)
        nodes[parentID] = parent
        modifiedAt = Date()
        return newID
    }

    private func nextBranchColorIndex() -> Int {
        guard let root = nodes[rootID] else { return 0 }
        var counts = Array(repeating: 0, count: Self.branchPaletteCount)
        for cid in root.childIDs {
            if let idx = nodes[cid]?.branchColorIndex {
                counts[abs(idx) % Self.branchPaletteCount] += 1
            }
        }
        let minCount = counts.min() ?? 0
        let start = root.childIDs.count % Self.branchPaletteCount
        for offset in 0..<Self.branchPaletteCount {
            let candidate = (start + offset) % Self.branchPaletteCount
            if counts[candidate] == minCount {
                return candidate
            }
        }
        return start
    }

    // MARK: - Renaming

    public mutating func renameNode(_ id: UUID, to newTitle: String) {
        guard var node = nodes[id] else { return }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Untitled Topic" : trimmed
        node.title = finalTitle
        nodes[id] = node
        if id == rootID {
            title = finalTitle
        }
        modifiedAt = Date()
    }

    // MARK: - Deleting

    @discardableResult
    public mutating func deleteNodes(_ ids: Set<UUID>) -> UUID? {
        let deletable = topLevelIDs(from: ids).filter { $0 != rootID && nodes[$0] != nil }
        guard !deletable.isEmpty else { return nil }

        var nextSelection: UUID? = rootID
        if let first = deletable.first,
           let node = nodes[first],
           let parentID = node.parentID,
           let parent = nodes[parentID] {
            let remaining = parent.childIDs.filter { !deletable.contains($0) }
            if let oldIdx = parent.childIDs.firstIndex(of: first) {
                if let prev = parent.childIDs[..<oldIdx].last(where: { remaining.contains($0) }) {
                    nextSelection = prev
                } else if let next = parent.childIDs[oldIdx...].first(where: { remaining.contains($0) }) {
                    nextSelection = next
                } else {
                    nextSelection = parentID
                }
            } else {
                nextSelection = parentID
            }
        }

        var toRemove = Set<UUID>()
        for id in deletable {
            toRemove.insert(id)
            for desc in allDescendants(of: id) {
                toRemove.insert(desc)
            }
        }

        for id in deletable {
            if let parentID = nodes[id]?.parentID, var parent = nodes[parentID] {
                parent.childIDs.removeAll { toRemove.contains($0) }
                nodes[parentID] = parent
            }
        }

        for id in toRemove {
            nodes.removeValue(forKey: id)
        }

        boundaries.removeAll { toRemove.contains($0.topicID) }
        relationships.removeAll { toRemove.contains($0.fromID) || toRemove.contains($0.toID) }
        floatingRootIDs.removeAll { toRemove.contains($0) }
        var removedSummaryTopics = Set<UUID>()
        summaries.removeAll { s in
            let gone = toRemove.contains(s.summaryTopicID) || s.childIDs.allSatisfy { toRemove.contains($0) }
            if gone { removedSummaryTopics.insert(s.summaryTopicID) }
            return gone
        }
        for sid in removedSummaryTopics {
            nodes.removeValue(forKey: sid)
        }
        for i in summaries.indices {
            summaries[i].childIDs.removeAll { toRemove.contains($0) }
        }
        // Clean up dangling task dependencies pointing at removed nodes
        for key in Array(nodes.keys) {
            if var t = nodes[key]?.task, !t.dependencies.isEmpty {
                let before = t.dependencies.count
                t.dependencies.removeAll { toRemove.contains($0.predecessorID) }
                if t.dependencies.count != before {
                    nodes[key]?.task = t
                }
            }
        }
        modifiedAt = Date()

        if let next = nextSelection, nodes[next] != nil {
            return next
        }
        return rootID
    }

    // MARK: - Reparenting & Reordering

    @discardableResult
    public mutating func reparent(
        nodeIDs: [UUID],
        to newParentID: UUID,
        atIndex: Int? = nil,
        side: BranchSide? = nil
    ) -> Bool {
        guard nodes[newParentID] != nil else { return false }

        var seen = Set<UUID>()
        let unique = nodeIDs.filter { id in
            guard id != rootID, nodes[id] != nil, !seen.contains(id) else { return false }
            seen.insert(id)
            return true
        }
        let idSet = Set(unique)
        let moving = unique.filter { id in
            !idSet.contains(where: { other in other != id && isDescendant(id, of: other) })
        }
        guard !moving.isEmpty else { return false }

        for id in moving {
            if newParentID == id || isDescendant(newParentID, of: id) {
                return false
            }
        }

        var adjustedIndex: Int? = atIndex
        if let rawIdx = atIndex, let destParent = nodes[newParentID] {
            let removedBefore = destParent.childIDs.prefix(min(rawIdx, destParent.childIDs.count))
                .filter { moving.contains($0) }.count
            adjustedIndex = max(0, rawIdx - removedBefore)
        }

        for id in moving {
            if let oldParentID = nodes[id]?.parentID, var oldParent = nodes[oldParentID] {
                oldParent.childIDs.removeAll { $0 == id }
                nodes[oldParentID] = oldParent
            }
        }

        guard var destParent = nodes[newParentID] else { return false }
        let insertAt = min(adjustedIndex ?? destParent.childIDs.count, destParent.childIDs.count)
        destParent.childIDs.insert(contentsOf: moving, at: insertAt)
        destParent.isCollapsed = false
        nodes[newParentID] = destParent

        for id in moving {
            guard var node = nodes[id] else { continue }
            node.parentID = newParentID
            node.floatingOrigin = nil
            floatingRootIDs.removeAll { $0 == id }
            if newParentID == rootID {
                if let side {
                    node.side = side
                } else if node.side == nil {
                    node.side = .right
                }
                if node.branchColorIndex == nil {
                    node.branchColorIndex = nextBranchColorIndex()
                }
            } else {
                node.side = nil
            }
            nodes[id] = node
        }

        modifiedAt = Date()
        return true
    }

    @discardableResult
    public mutating func reorderSibling(_ nodeID: UUID, toIndex: Int) -> Bool {
        guard nodeID != rootID,
              let node = nodes[nodeID],
              let parentID = node.parentID,
              let parent = nodes[parentID],
              parent.childIDs.contains(nodeID) else {
            return false
        }
        return reparent(nodeIDs: [nodeID], to: parentID, atIndex: toIndex, side: node.side)
    }

    // MARK: - Collapse / Expand

    public mutating func toggleCollapse(_ ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id], !node.childIDs.isEmpty else { continue }
            if id == rootID { continue }
            node.isCollapsed.toggle()
            nodes[id] = node
            changed = true
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func setCollapsed(_ ids: Set<UUID>, collapsed: Bool) {
        var changed = false
        for id in ids {
            guard var node = nodes[id], !node.childIDs.isEmpty else { continue }
            if id == rootID && collapsed { continue }
            if node.isCollapsed != collapsed {
                node.isCollapsed = collapsed
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func expandAncestors(of id: UUID) {
        var current = nodes[id]?.parentID
        var visited = Set<UUID>()
        var changed = false
        while let parentID = current, !visited.contains(parentID) {
            visited.insert(parentID)
            if var parent = nodes[parentID], parent.isCollapsed {
                parent.isCollapsed = false
                nodes[parentID] = parent
                changed = true
            }
            current = nodes[parentID]?.parentID
        }
        if changed { modifiedAt = Date() }
    }

    // MARK: - Layout & Theme

    public mutating func setLayout(_ newLayout: MapLayoutKind) {
        guard layout != newLayout else { return }
        layout = newLayout
        if newLayout == .radial, let root = nodes[rootID] {
            let needsSides = root.childIDs.contains { nodes[$0]?.side == nil }
            if needsSides {
                let half = (root.childIDs.count + 1) / 2
                for (i, cid) in root.childIDs.enumerated() {
                    if var child = nodes[cid] {
                        child.side = (i < half) ? .right : .left
                        nodes[cid] = child
                    }
                }
            }
        }
        modifiedAt = Date()
    }

    public mutating func setTheme(_ theme: MapTheme) {
        themeID = theme.id
        if MapTheme.presets.contains(where: { $0.id == theme.id && $0 == theme }) {
            customTheme = nil
        } else {
            customTheme = theme
        }
        modifiedAt = Date()
    }

    // MARK: - Styling & Format Painter

    public mutating func updateStyle(for ids: Set<UUID>, _ transform: (inout TopicStyle) -> Void) {
        var changed = false
        for id in ids {
            guard var node = nodes[id] else { continue }
            var style = node.style ?? TopicStyle()
            let before = style
            transform(&style)
            if style != before {
                node.style = style.isEmpty ? nil : style
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func applyStyle(_ style: TopicStyle?, to ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id] else { continue }
            let clean = (style?.isEmpty == true) ? nil : style
            if node.style != clean {
                node.style = clean
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    // MARK: - Boundaries

    public mutating func toggleBoundary(
        on topicID: UUID,
        label: String? = nil,
        colorHex: String? = nil,
        shape: BoundaryShape = .roundedBox
    ) {
        guard nodes[topicID] != nil else { return }
        if let idx = boundaries.firstIndex(where: { $0.topicID == topicID }) {
            boundaries.remove(at: idx)
        } else {
            boundaries.append(MapBoundary(topicID: topicID, label: label, colorHex: colorHex, shape: shape))
        }
        modifiedAt = Date()
    }

    public mutating func updateBoundary(_ id: UUID, label: String?, colorHex: String?, shape: BoundaryShape) {
        guard let idx = boundaries.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        boundaries[idx].label = (trimmed?.isEmpty == true) ? nil : trimmed
        boundaries[idx].colorHex = colorHex
        boundaries[idx].shape = shape
        modifiedAt = Date()
    }

    public mutating func removeBoundary(id: UUID) {
        let before = boundaries.count
        boundaries.removeAll { $0.id == id }
        if boundaries.count != before { modifiedAt = Date() }
    }

    // MARK: - Relationships

    @discardableResult
    public mutating func addRelationship(
        from fromID: UUID,
        to toID: UUID,
        label: String? = nil,
        colorHex: String? = nil,
        isDashed: Bool = true,
        arrowStyle: RelationshipArrowStyle = .end
    ) -> UUID? {
        guard fromID != toID, nodes[fromID] != nil, nodes[toID] != nil else { return nil }
        let rel = MapRelationship(fromID: fromID, toID: toID, label: label, colorHex: colorHex, isDashed: isDashed, arrowStyle: arrowStyle)
        relationships.append(rel)
        modifiedAt = Date()
        return rel.id
    }

    public mutating func updateRelationship(
        _ id: UUID,
        label: String?,
        colorHex: String?,
        isDashed: Bool,
        arrowStyle: RelationshipArrowStyle
    ) {
        guard let idx = relationships.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        relationships[idx].label = (trimmed?.isEmpty == true) ? nil : trimmed
        relationships[idx].colorHex = colorHex
        relationships[idx].isDashed = isDashed
        relationships[idx].arrowStyle = arrowStyle
        modifiedAt = Date()
    }

    public mutating func removeRelationship(id: UUID) {
        let before = relationships.count
        relationships.removeAll { $0.id == id }
        if relationships.count != before { modifiedAt = Date() }
    }

    public mutating func updateRelationshipGeometry(
        _ id: UUID,
        startAnchor: Point2D?,
        endAnchor: Point2D?,
        controlOffset: Point2D?
    ) {
        guard let idx = relationships.firstIndex(where: { $0.id == id }) else { return }
        relationships[idx].startAnchor = startAnchor
        relationships[idx].endAnchor = endAnchor
        relationships[idx].controlOffset = controlOffset
        modifiedAt = Date()
    }

    public mutating func resetRelationshipGeometry(_ id: UUID) {
        updateRelationshipGeometry(id, startAnchor: nil, endAnchor: nil, controlOffset: nil)
    }

    // MARK: - Attachments (Documents)

    public mutating func addAttachment(_ attachment: TopicAttachment, to nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        node.attachments.append(attachment)
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func updateAttachment(_ attachment: TopicAttachment, on nodeID: UUID) {
        guard var node = nodes[nodeID],
              let idx = node.attachments.firstIndex(where: { $0.id == attachment.id }) else { return }
        node.attachments[idx] = attachment
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func removeAttachment(_ attachmentID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let before = node.attachments.count
        node.attachments.removeAll { $0.id == attachmentID }
        if node.attachments.count != before {
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    // MARK: - PilotMail Emails, Folders & Calendar Events

    public mutating func addEmail(_ email: EmbeddedEmailRef, to nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        if let existing = node.emails.firstIndex(where: { $0.conversationKey == email.conversationKey && !email.conversationKey.isEmpty }) {
            node.emails[existing] = email
        } else {
            node.emails.append(email)
        }
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func removeEmail(_ emailID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let before = node.emails.count
        node.emails.removeAll { $0.id == emailID }
        if node.emails.count != before {
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public mutating func addMailFolder(_ folder: LinkedMailFolderRef, to nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        if !node.mailFolders.contains(where: { $0.account == folder.account && $0.path == folder.path }) {
            node.mailFolders.append(folder)
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public mutating func removeMailFolder(_ folderID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let before = node.mailFolders.count
        node.mailFolders.removeAll { $0.id == folderID }
        if node.mailFolders.count != before {
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public mutating func updateMailFolder(_ folder: LinkedMailFolderRef, on nodeID: UUID) {
        guard var node = nodes[nodeID],
              let idx = node.mailFolders.firstIndex(where: { $0.id == folder.id }) else { return }
        node.mailFolders[idx] = folder
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func addCalendarEvent(_ event: LinkedCalendarEventRef, to nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let alreadyExists = node.calendarEvents.contains { existing in
            if event.linkWholeSeries, let s = event.seriesKey, existing.seriesKey == s && existing.linkWholeSeries {
                return true
            }
            return existing.eventID == event.eventID && existing.calendarID == event.calendarID
        }
        if !alreadyExists {
            node.calendarEvents.append(event)
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public mutating func removeCalendarEvent(_ eventRefID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let before = node.calendarEvents.count
        node.calendarEvents.removeAll { $0.id == eventRefID }
        if node.calendarEvents.count != before {
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    // MARK: - Icons, Images, Notes, Tasks & Links

    public mutating func toggleIcon(_ iconID: String, on ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id] else { continue }
            if let idx = node.icons.firstIndex(of: iconID) {
                node.icons.remove(at: idx)
            } else {
                // Keep only one priority badge at a time
                if iconID.hasPrefix("p"), iconID.count == 2 {
                    node.icons.removeAll { $0.hasPrefix("p") && $0.count == 2 }
                }
                node.icons.append(iconID)
            }
            nodes[id] = node
            changed = true
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func clearIcons(on ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id], !node.icons.isEmpty else { continue }
            node.icons.removeAll()
            nodes[id] = node
            changed = true
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func setImage(_ image: TopicImage?, on id: UUID) {
        guard var node = nodes[id], node.image != image else { return }
        node.image = image
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func setNotes(_ markdown: String?, on id: UUID) {
        guard var node = nodes[id] else { return }
        let normalized = (markdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true) ? nil : markdown
        guard node.notesMarkdown != normalized else { return }
        node.notesMarkdown = normalized
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func setTask(_ task: TaskInfo?, on ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id], node.task != task else { continue }
            node.task = task
            nodes[id] = node
            changed = true
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func setCustomWidth(_ width: Double?, on ids: Set<UUID>) {
        var changed = false
        let clamped = width.map { max(80.0, min(900.0, $0)) }
        for id in ids {
            guard var node = nodes[id] else { continue }
            if node.customWidth != clamped {
                node.customWidth = clamped
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func toggleTaskDone(on id: UUID, now: Date = Date(), calendar cal: Calendar = .current) {
        guard var node = nodes[id] else { return }
        if var task = node.task {
            if let rule = task.repeatRule, !task.isDone {
                let todayStart = cal.startOfDay(for: now)
                let base = rule.fromLastDone ? now : max(cal.startOfDay(for: task.dueDate ?? now), todayStart)
                if let nextDue = rule.nextDueDate(after: base, timeSource: task.dueDate, now: now, calendar: cal) {
                    if let oldStart = task.startDate, let oldDue = task.dueDate {
                        let dayShift = cal.dateComponents([.day], from: cal.startOfDay(for: oldDue), to: cal.startOfDay(for: nextDue)).day ?? 0
                        task.startDate = cal.date(byAdding: .day, value: dayShift, to: oldStart)
                    }
                    task.dueDate = nextDue
                }
                task.lastCompletedAt = now
                task.isDone = false
                task.progress = 0
            } else {
                task.isDone.toggle()
                task.progress = task.isDone ? 100 : 0
                if task.isDone { task.lastCompletedAt = now }
            }
            node.task = task
        } else {
            node.task = TaskInfo(isDone: true, progress: 100, lastCompletedAt: now)
        }
        nodes[id] = node
        modifiedAt = now
    }

    public mutating func endTaskRepeat(on id: UUID, markDone: Bool = false) {
        guard var node = nodes[id], var task = node.task else { return }
        task.repeatRule = nil
        if markDone {
            task.isDone = true
            task.progress = 100
            task.lastCompletedAt = Date()
        }
        node.task = task
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func addLink(_ link: TopicLink, to id: UUID) {
        guard var node = nodes[id] else { return }
        node.links.append(link)
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func removeLink(_ linkID: UUID, from id: UUID) {
        guard var node = nodes[id] else { return }
        let before = node.links.count
        node.links.removeAll { $0.id == linkID }
        if node.links.count != before {
            nodes[id] = node
            modifiedAt = Date()
        }
    }

    // MARK: - Duplicate, Copy & Paste

    @discardableResult
    public mutating func duplicateNodes(_ ids: Set<UUID>) -> [UUID] {
        let targets = topLevelIDs(from: ids).filter { $0 != rootID && nodes[$0] != nil }
        guard !targets.isEmpty else { return [] }
        var created: [UUID] = []

        for id in targets {
            guard let original = nodes[id],
                  let parentID = original.parentID,
                  var parent = nodes[parentID],
                  let idx = parent.childIDs.firstIndex(of: id) else { continue }

            let clonedRootID = cloneSubtree(from: id, newParentID: parentID)
            parent.childIDs.insert(clonedRootID, at: idx + 1)
            nodes[parentID] = parent
            if parentID == rootID, var cloned = nodes[clonedRootID] {
                cloned.side = original.side ?? .right
                cloned.branchColorIndex = nextBranchColorIndex()
                nodes[clonedRootID] = cloned
            }
            created.append(clonedRootID)
        }

        if !created.isEmpty { modifiedAt = Date() }
        return created
    }

    private mutating func cloneSubtree(from sourceID: UUID, newParentID: UUID?) -> UUID {
        let newID = UUID()
        guard let source = nodes[sourceID] else { return newID }
        var copy = source
        copy.id = newID
        copy.parentID = newParentID
        copy.childIDs = []
        nodes[newID] = copy

        var newChildIDs: [UUID] = []
        for cid in source.childIDs where nodes[cid] != nil {
            newChildIDs.append(cloneSubtree(from: cid, newParentID: newID))
        }
        copy.childIDs = newChildIDs
        nodes[newID] = copy
        return newID
    }

    public func copySubtrees(_ ids: Set<UUID>) -> Data? {
        let targets = topLevelIDs(from: ids).filter { $0 != rootID && nodes[$0] != nil }
        guard !targets.isEmpty else { return nil }

        var items: [SubtreeClipboardItem] = []
        for root in targets {
            var collected: [TopicNode] = []
            var visited = Set<UUID>()
            func collect(_ id: UUID) {
                guard !visited.contains(id), let node = nodes[id] else { return }
                visited.insert(id)
                collected.append(node)
                for cid in node.childIDs { collect(cid) }
            }
            collect(root)
            items.append(SubtreeClipboardItem(nodes: collected, rootID: root))
        }
        return try? JSONEncoder().encode(SubtreeClipboardPayload(items: items))
    }

    @discardableResult
    public mutating func pasteSubtrees(_ data: Data, into parentID: UUID) -> [UUID] {
        guard var parent = nodes[parentID],
              let payload = try? JSONDecoder().decode(SubtreeClipboardPayload.self, from: data) else {
            return []
        }

        var pastedRoots: [UUID] = []
        for item in payload.items {
            var idMap: [UUID: UUID] = [:]
            for old in item.nodes {
                idMap[old.id] = UUID()
            }
            guard let newRootID = idMap[item.rootID] else { continue }
            for old in item.nodes {
                guard let newID = idMap[old.id] else { continue }
                var copy = old
                copy.id = newID
                if old.id == item.rootID {
                    copy.parentID = parentID
                    if parentID == rootID {
                        if copy.side == nil { copy.side = .right }
                        copy.branchColorIndex = nextBranchColorIndex()
                    } else {
                        copy.side = nil
                        copy.branchColorIndex = nil
                    }
                } else if let oldParent = old.parentID {
                    copy.parentID = idMap[oldParent]
                }
                copy.childIDs = old.childIDs.compactMap { idMap[$0] }
                nodes[newID] = copy
            }
            parent.childIDs.append(newRootID)
            nodes[parentID] = parent
            pastedRoots.append(newRootID)
        }

        if !pastedRoots.isEmpty {
            parent.isCollapsed = false
            nodes[parentID] = parent
            modifiedAt = Date()
        }
        return pastedRoots
    }

    // MARK: - Helpers

    public func topLevelIDs(from ids: Set<UUID>) -> [UUID] {
        var ordered: [UUID] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID) {
            guard !visited.contains(id), let node = nodes[id] else { return }
            visited.insert(id)
            if ids.contains(id) {
                ordered.append(id)
                return
            }
            for cid in node.childIDs {
                walk(cid)
            }
        }
        walk(rootID)
        for fid in floatingRootIDs {
            walk(fid)
        }
        for s in summaries {
            walk(s.summaryTopicID)
        }
        // Fallback so orphaned/detached special nodes can still be deleted or moved
        for id in ids where nodes[id] != nil && !visited.contains(id) {
            ordered.append(id)
        }
        return ordered
    }

    // MARK: - Phase L1a: Floating Topics, Callouts, Summary Brackets, Split/Merge, Balance & Tags

    @discardableResult
    public mutating func addFloatingTopic(at origin: Point2D, title: String = "Floating Topic") -> UUID {
        let id = UUID()
        let node = TopicNode(
            id: id,
            parentID: nil,
            childIDs: [],
            title: title,
            branchColorIndex: nextBranchColorIndex(),
            floatingOrigin: origin
        )
        nodes[id] = node
        floatingRootIDs.append(id)
        modifiedAt = Date()
        return id
    }

    public mutating func moveFloatingTopic(_ id: UUID, to origin: Point2D) {
        guard floatingRootIDs.contains(id), var node = nodes[id] else { return }
        node.floatingOrigin = origin
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func moveCallout(_ id: UUID, offsetFromParent: Point2D) {
        guard var node = nodes[id], node.isCallout else { return }
        node.manualOffset = offsetFromParent
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func resetCalloutOffset(_ id: UUID) {
        guard var node = nodes[id], node.isCallout else { return }
        node.manualOffset = nil
        nodes[id] = node
        modifiedAt = Date()
    }

    public mutating func removeSummary(id: UUID) {
        guard let idx = summaries.firstIndex(where: { $0.id == id }) else { return }
        let topicID = summaries[idx].summaryTopicID
        summaries.remove(at: idx)
        var toRemove = Set<UUID>([topicID])
        for desc in allDescendants(of: topicID) {
            toRemove.insert(desc)
        }
        for rid in toRemove {
            nodes.removeValue(forKey: rid)
        }
        boundaries.removeAll { toRemove.contains($0.topicID) }
        relationships.removeAll { toRemove.contains($0.fromID) || toRemove.contains($0.toID) }
        modifiedAt = Date()
    }

    public mutating func setSubLayout(_ subLayout: MapLayoutKind?, on ids: Set<UUID>) {
        var changed = false
        for id in ids where id != rootID {
            guard var node = nodes[id], node.subLayout != subLayout else { continue }
            node.subLayout = subLayout
            nodes[id] = node
            changed = true
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func setBackground(_ bg: CanvasBackground?) {
        guard background != bg else { return }
        background = bg
        modifiedAt = Date()
    }

    @discardableResult
    public mutating func addCallout(to parentID: UUID, title: String = "Callout") -> UUID? {
        guard var parent = nodes[parentID] else { return nil }
        let id = UUID()
        let callout = TopicNode(
            id: id,
            parentID: parentID,
            childIDs: [],
            title: title,
            isCallout: true
        )
        nodes[id] = callout
        parent.childIDs.append(id)
        nodes[parentID] = parent
        modifiedAt = Date()
        return id
    }

    @discardableResult
    public mutating func addSummary(for selectedChildIDs: [UUID], title: String = "Summary") -> UUID? {
        let unique = selectedChildIDs.filter { id in
            guard let n = nodes[id], !n.isCallout, !n.isSummary, id != rootID else { return false }
            return true
        }
        guard let first = unique.first, let parentID = nodes[first]?.parentID, let parent = nodes[parentID] else {
            return nil
        }
        let siblings = unique.filter { nodes[$0]?.parentID == parentID }
        guard !siblings.isEmpty else { return nil }
        let ordered = parent.childIDs.filter { siblings.contains($0) }
        guard !ordered.isEmpty else { return nil }

        let summaryNodeID = UUID()
        let summaryNode = TopicNode(
            id: summaryNodeID,
            parentID: parentID,
            childIDs: [],
            title: title,
            isSummary: true
        )
        nodes[summaryNodeID] = summaryNode
        let summary = MapSummary(
            parentID: parentID,
            childIDs: ordered,
            summaryTopicID: summaryNodeID,
            colorHex: nil
        )
        summaries.append(summary)
        modifiedAt = Date()
        return summaryNodeID
    }

    @discardableResult
    public mutating func splitNode(_ id: UUID) -> [UUID] {
        guard let node = nodes[id] else { return [] }
        let raw = node.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }

        var parts: [String] = []
        if raw.contains("\n") {
            parts = raw.components(separatedBy: .newlines)
        } else if raw.contains(";") {
            parts = raw.components(separatedBy: ";")
        } else if raw.contains("|") {
            parts = raw.components(separatedBy: "|")
        } else if raw.contains(",") {
            parts = raw.components(separatedBy: ",")
        } else {
            let words = raw.split(separator: " ").map(String.init)
            guard words.count >= 2 else { return [] }
            let mid = words.count / 2
            parts = [words[..<mid].joined(separator: " "), words[mid...].joined(separator: " ")]
        }

        let clean = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard clean.count >= 2 else { return [] }

        var created: [UUID] = []
        for piece in clean {
            if let cid = addChild(to: id, title: piece) {
                created.append(cid)
            }
        }
        return created
    }

    @discardableResult
    public mutating func mergeNodes(_ ids: Set<UUID>, into primaryID: UUID) -> UUID? {
        guard var primary = nodes[primaryID] else { return nil }
        let absorbed = ids.filter { id in
            id != primaryID && id != rootID && nodes[id] != nil && !isDescendant(primaryID, of: id)
        }
        guard !absorbed.isEmpty else { return nil }

        var titles = [primary.title]
        var notesList = primary.notesMarkdown.map { [$0] } ?? []

        for otherID in absorbed {
            guard let other = nodes[otherID] else { continue }
            titles.append(other.title)
            if let n = other.notesMarkdown, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                notesList.append(n)
            }
            for icon in other.icons where !primary.icons.contains(icon) { primary.icons.append(icon) }
            for tag in other.tags where !primary.tags.contains(tag) { primary.tags.append(tag) }
            primary.links.append(contentsOf: other.links)
            primary.attachments.append(contentsOf: other.attachments)
            for em in other.emails where !primary.emails.contains(where: { $0.conversationKey == em.conversationKey }) {
                primary.emails.append(em)
            }
            for f in other.mailFolders where !primary.mailFolders.contains(where: { $0.account == f.account && $0.path == f.path }) {
                primary.mailFolders.append(f)
            }
            for ev in other.calendarEvents where !primary.calendarEvents.contains(where: { $0.eventID == ev.eventID && $0.calendarID == ev.calendarID }) {
                primary.calendarEvents.append(ev)
            }
            for prop in other.properties where !primary.properties.contains(where: { $0.name.caseInsensitiveCompare(prop.name) == .orderedSame }) {
                primary.properties.append(prop)
            }
            if primary.task == nil, let t = other.task {
                primary.task = t
            }
            if primary.image == nil, let img = other.image {
                primary.image = img
            }
            // Reparent other's children into primary
            for cid in other.childIDs where nodes[cid] != nil {
                if !primary.childIDs.contains(cid) {
                    primary.childIDs.append(cid)
                    nodes[cid]?.parentID = primaryID
                }
            }
        }

        primary.title = titles.joined(separator: " / ")
        primary.notesMarkdown = notesList.isEmpty ? nil : notesList.joined(separator: "\n\n---\n\n")
        nodes[primaryID] = primary

        // Remove absorbed nodes directly (their children are already reparented)
        for otherID in absorbed {
            if let pID = nodes[otherID]?.parentID, var parent = nodes[pID] {
                parent.childIDs.removeAll { $0 == otherID }
                nodes[pID] = parent
            }
            nodes.removeValue(forKey: otherID)
            floatingRootIDs.removeAll { $0 == otherID }
            boundaries.removeAll { $0.topicID == otherID }
            for i in relationships.indices {
                if relationships[i].fromID == otherID { relationships[i].fromID = primaryID }
                if relationships[i].toID == otherID { relationships[i].toID = primaryID }
            }
        }
        relationships.removeAll { $0.fromID == $0.toID }
        // Clean up dangling summary references and dependencies pointing at absorbed IDs
        let absorbedSet = Set(absorbed)
        summaries.removeAll { absorbedSet.contains($0.summaryTopicID) || absorbedSet.contains($0.parentID) }
        for i in summaries.indices {
            summaries[i].childIDs.removeAll { absorbedSet.contains($0) }
        }
        summaries.removeAll { $0.childIDs.isEmpty }
        for id in Array(nodes.keys) {
            if var node = nodes[id], var task = node.task, !task.dependencies.isEmpty {
                let before = task.dependencies.count
                task.dependencies.removeAll { absorbedSet.contains($0.predecessorID) }
                if task.dependencies.count != before {
                    node.task = task
                    nodes[id] = node
                }
            }
        }
        modifiedAt = Date()
        return primaryID
    }

    public mutating func balanceMap() {
        guard let root = nodes[rootID] else { return }
        let mainIDs = root.childIDs.filter { id in
            guard let n = nodes[id] else { return false }
            return !n.isCallout && !n.isSummary
        }
        guard !mainIDs.isEmpty else { return }

        // Weight each main branch by its total visible node count
        let weighted = mainIDs.map { id -> (UUID, Int) in
            (id, 1 + allDescendants(of: id).count)
        }.sorted { $0.1 > $1.1 }

        var rightWeight = 0
        var leftWeight = 0
        for (id, weight) in weighted {
            guard var node = nodes[id] else { continue }
            if rightWeight <= leftWeight {
                node.side = .right
                rightWeight += weight
            } else {
                node.side = .left
                leftWeight += weight
            }
            node.manualOffset = nil
            nodes[id] = node
        }
        modifiedAt = Date()
    }

    public mutating func addTag(_ rawTag: String, to ids: Set<UUID>) {
        let cleaned = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let normalized = (cleaned.hasPrefix("#") || cleaned.hasPrefix("@")) ? cleaned : "#\(cleaned)"
        var changed = false
        for id in ids {
            guard var node = nodes[id] else { continue }
            if !node.tags.contains(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) {
                node.tags.append(normalized)
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    public mutating func removeTag(_ tag: String, from ids: Set<UUID>) {
        var changed = false
        for id in ids {
            guard var node = nodes[id] else { continue }
            let before = node.tags.count
            node.tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
            if node.tags.count != before {
                nodes[id] = node
                changed = true
            }
        }
        if changed { modifiedAt = Date() }
    }

    /// Extracts inline `#tag` and `@person` accelerators from a typed topic title.
    public static func extractInlineTags(from rawTitle: String) -> (cleanTitle: String, tags: [String]) {
        let tokens = rawTitle.components(separatedBy: .whitespaces)
        var kept: [String] = []
        var found: [String] = []
        for token in tokens {
            if token.count >= 2 && (token.hasPrefix("#") || token.hasPrefix("@")) {
                let body = token.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}"))
                if !body.isEmpty && !body.contains(where: { $0 == "#" || $0 == "@" }) {
                    let tag = String(token.prefix(1)) + body
                    if !found.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                        found.append(tag)
                    }
                    continue
                }
            }
            kept.append(token)
        }
        let cleaned = kept.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? rawTitle.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned, found)
    }

    // MARK: - Phase L2: Custom Properties, Roll-Ups, Formulas & SmartRules

    public mutating func addProperty(_ property: TopicProperty, to nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        node.properties.append(property)
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func updateProperty(_ property: TopicProperty, on nodeID: UUID) {
        guard var node = nodes[nodeID],
              let idx = node.properties.firstIndex(where: { $0.id == property.id }) else { return }
        node.properties[idx] = property
        nodes[nodeID] = node
        modifiedAt = Date()
    }

    public mutating func removeProperty(_ propertyID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID] else { return }
        let before = node.properties.count
        node.properties.removeAll { $0.id == propertyID }
        if node.properties.count != before {
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public func allPropertyNames() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for node in nodes.values {
            for p in node.properties {
                let trimmed = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let lower = trimmed.lowercased()
                if !seen.contains(lower) {
                    seen.insert(lower)
                    result.append(trimmed)
                }
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func allTags(smartRulesResult: SmartRulesResult = .empty) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for node in nodes.values {
            let eff = smartRulesResult.effectiveNode(node)
            for tag in eff.tags {
                let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let lower = trimmed.lowercased()
                if !seen.contains(lower) {
                    seen.insert(lower)
                    result.append(trimmed)
                }
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public mutating func addSmartRule(_ rule: SmartRule) {
        smartRules.append(rule)
        modifiedAt = Date()
    }

    public mutating func updateSmartRule(_ rule: SmartRule) {
        guard let idx = smartRules.firstIndex(where: { $0.id == rule.id }) else { return }
        smartRules[idx] = rule
        modifiedAt = Date()
    }

    public mutating func removeSmartRule(id: UUID) {
        let before = smartRules.count
        smartRules.removeAll { $0.id == id }
        if smartRules.count != before { modifiedAt = Date() }
    }

    public mutating func toggleSmartRule(id: UUID) {
        guard let idx = smartRules.firstIndex(where: { $0.id == id }) else { return }
        smartRules[idx].isEnabled.toggle()
        modifiedAt = Date()
    }

    public mutating func applySmartRulesPermanently(evaluation: MapEvaluationResult, now: Date = Date()) {
        let result = SmartRulesEngine.evaluate(map: self, evaluation: evaluation, now: now)
        guard !result.matchedRuleIDsByNode.isEmpty else { return }

        for (nodeID, ruleIDs) in result.matchedRuleIDsByNode {
            guard var node = nodes[nodeID] else { continue }
            let eff = result.effectiveNode(node)
            node.style = eff.style
            node.icons = eff.icons
            node.tags = eff.tags

            for ruleID in ruleIDs {
                guard let rule = smartRules.first(where: { $0.id == ruleID }) else { continue }
                for action in rule.actions where action.kind == .setProperty {
                    let key = (action.propertyName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { continue }
                    if let idx = node.properties.firstIndex(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame }) {
                        node.properties[idx].value = action.value
                    } else {
                        node.properties.append(TopicProperty(name: key, type: .text, value: action.value))
                    }
                }
            }
            nodes[nodeID] = node
        }
        modifiedAt = Date()
    }

    // MARK: - Phase L3: Task Dependencies, Resources, Project Settings & Auto-Schedule

    @discardableResult
    public mutating func addDependency(_ dependency: TaskDependency, to successorID: UUID) -> Bool {
        guard var succ = nodes[successorID],
              nodes[dependency.predecessorID] != nil,
              !ProjectPlanningEngine.wouldCreateCycle(predecessorID: dependency.predecessorID, successorID: successorID, in: self) else {
            return false
        }
        var task = succ.task ?? TaskInfo()
        if task.dependencies.contains(where: { $0.predecessorID == dependency.predecessorID && $0.type == dependency.type }) {
            return false
        }
        task.dependencies.append(dependency)
        succ.task = task
        nodes[successorID] = succ
        modifiedAt = Date()
        return true
    }

    public mutating func removeDependency(_ dependencyID: UUID, from nodeID: UUID) {
        guard var node = nodes[nodeID], var task = node.task else { return }
        let before = task.dependencies.count
        task.dependencies.removeAll { $0.id == dependencyID }
        if task.dependencies.count != before {
            node.task = task
            nodes[nodeID] = node
            modifiedAt = Date()
        }
    }

    public mutating func addProjectResource(_ resource: ProjectResource) {
        projectResources.append(resource)
        modifiedAt = Date()
    }

    public mutating func updateProjectResource(_ resource: ProjectResource) {
        guard let idx = projectResources.firstIndex(where: { $0.id == resource.id }) else { return }
        projectResources[idx] = resource
        modifiedAt = Date()
    }

    public mutating func removeProjectResource(id: UUID) {
        let before = projectResources.count
        projectResources.removeAll { $0.id == id }
        if projectResources.count != before { modifiedAt = Date() }
    }

    public mutating func updateProjectSettings(_ settings: ProjectSettings) {
        guard projectSettings != settings else { return }
        projectSettings = settings
        modifiedAt = Date()
    }

    /// Shifts successor tasks forward topologically so all predecessor constraints (FS/SS/FF/SF + lag) are satisfied.
    @discardableResult
    public mutating func autoScheduleTasks(calendar: Calendar = .current) -> Int {
        let plan = ProjectPlanningEngine.analyze(map: self, calendar: calendar)
        let leafIDs = Set(plan.tasksByNode.values.filter { !$0.isRollupParent }.map(\.nodeID))
        let topo = ProjectPlanningEngine.topologicalTaskOrder(leafIDs: leafIDs, map: self)

        var startMap: [UUID: Date] = [:]
        var endMap: [UUID: Date] = [:]
        var durMap: [UUID: Int] = [:]
        var milestoneSet = Set<UUID>()

        for id in topo {
            guard let m = plan.tasksByNode[id] else { continue }
            if m.isMilestone { milestoneSet.insert(id) }
            durMap[id] = m.isMilestone ? 0 : max(1, Int(m.effectiveDurationDays.rounded()))
            if let s = m.effectiveStart, let e = m.effectiveEnd {
                startMap[id] = ProjectPlanningEngine.startOfDay(s, calendar: calendar)
                endMap[id] = ProjectPlanningEngine.startOfDay(e, calendar: calendar)
            }
        }

        var changedCount = 0
        for succ in topo {
            guard let deps = nodes[succ]?.task?.dependencies, !deps.isEmpty else { continue }
            let dur = durMap[succ] ?? 1
            let isMile = milestoneSet.contains(succ)
            var requiredStart = startMap[succ]

            for dep in deps where leafIDs.contains(dep.predecessorID) {
                guard let ps = startMap[dep.predecessorID], let pe = endMap[dep.predecessorID] else { continue }
                let predIsMile = milestoneSet.contains(dep.predecessorID)
                let predFinishExcl = predIsMile ? pe : ProjectPlanningEngine.addDays(1, to: pe, calendar: calendar)
                let lag = dep.lagDays
                let candidateStart: Date
                switch dep.type {
                case .finishToStart:
                    candidateStart = ProjectPlanningEngine.addDays(lag, to: predFinishExcl, calendar: calendar)
                case .startToStart:
                    candidateStart = ProjectPlanningEngine.addDays(lag, to: ps, calendar: calendar)
                case .finishToFinish:
                    let reqFinishExcl = ProjectPlanningEngine.addDays(lag, to: predFinishExcl, calendar: calendar)
                    candidateStart = ProjectPlanningEngine.addDays(isMile ? 0 : -dur, to: reqFinishExcl, calendar: calendar)
                case .startToFinish:
                    let reqFinishExcl = ProjectPlanningEngine.addDays(lag, to: ps, calendar: calendar)
                    candidateStart = ProjectPlanningEngine.addDays(isMile ? 0 : -dur, to: reqFinishExcl, calendar: calendar)
                }
                if let cur = requiredStart {
                    if candidateStart > cur { requiredStart = candidateStart }
                } else {
                    requiredStart = candidateStart
                }
            }

            guard let finalStart = requiredStart else { continue }
            let oldStart = startMap[succ]
            if oldStart.map({ finalStart > $0 }) ?? true {
                let finalEnd = isMile ? finalStart : ProjectPlanningEngine.addDays(dur - 1, to: finalStart, calendar: calendar)
                startMap[succ] = finalStart
                endMap[succ] = finalEnd
                if var node = nodes[succ], var task = node.task {
                    task.startDate = finalStart
                    task.dueDate = finalEnd
                    task.durationDays = isMile ? 0 : Double(dur)
                    node.task = task
                    nodes[succ] = node
                    changedCount += 1
                }
            }
        }
        if changedCount > 0 { modifiedAt = Date() }
        return changedCount
    }
}
