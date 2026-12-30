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

    public mutating func toggleTaskDone(on id: UUID) {
        guard var node = nodes[id] else { return }
        if var task = node.task {
            task.isDone.toggle()
            task.progress = task.isDone ? 100 : 0
            node.task = task
        } else {
            node.task = TaskInfo(isDone: true, progress: 100)
        }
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
        return ordered
    }
}
