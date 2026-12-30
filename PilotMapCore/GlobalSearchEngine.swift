import Foundation

public struct SearchHit: Identifiable, Equatable, Sendable {
    public let id: String
    public let mapID: UUID
    public let mapTitle: String
    public let packageURL: URL?
    public let topicID: UUID
    public let topicTitle: String
    public let breadcrumb: [String]
    public let matchField: String
    public let snippet: String

    public init(
        id: String,
        mapID: UUID,
        mapTitle: String,
        packageURL: URL?,
        topicID: UUID,
        topicTitle: String,
        breadcrumb: [String],
        matchField: String,
        snippet: String
    ) {
        self.id = id
        self.mapID = mapID
        self.mapTitle = mapTitle
        self.packageURL = packageURL
        self.topicID = topicID
        self.topicTitle = topicTitle
        self.breadcrumb = breadcrumb
        self.matchField = matchField
        self.snippet = snippet
    }
}

public enum GlobalSearchEngine {
    public static func search(
        query: String,
        activeMap: MindMapData,
        activeURL: URL?,
        libraryEntries: [LibraryMapEntry],
        currentMapOnly: Bool = false
    ) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let q = trimmed.lowercased()

        var hits: [SearchHit] = []
        var searchedMapIDs = Set<UUID>()

        // Always search live in-memory active map first
        searchedMapIDs.insert(activeMap.id)
        hits.append(contentsOf: searchMap(activeMap, url: activeURL, lowerQuery: q))

        guard !currentMapOnly else { return hits }

        for entry in libraryEntries {
            if searchedMapIDs.contains(entry.meta.id) { continue }
            if let activeURL, entry.url.standardizedFileURL == activeURL.standardizedFileURL { continue }
            guard let map = try? MapPackageStore.load(from: entry.url) else { continue }
            searchedMapIDs.insert(map.id)
            hits.append(contentsOf: searchMap(map, url: entry.url, lowerQuery: q))
        }

        return hits
    }

    private static func searchMap(_ map: MindMapData, url: URL?, lowerQuery q: String) -> [SearchHit] {
        var hits: [SearchHit] = []
        var visited = Set<UUID>()
        let evaluation = FormulaEngine.evaluateAll(map: map)

        func walk(_ id: UUID) {
            guard !visited.contains(id), let node = map.nodes[id] else { return }
            visited.insert(id)
            var cachedCrumb: [String]?
            func crumb() -> [String] {
                if let c = cachedCrumb { return c }
                let c = map.breadcrumb(to: id)
                cachedCrumb = c
                return c
            }

            if node.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|title",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Title",
                    snippet: node.title
                ))
            } else if let notes = node.notesMarkdown, notes.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|notes",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Notes",
                    snippet: makeSnippet(from: notes, matching: q)
                ))
            } else if let link = node.links.first(where: { $0.title.lowercased().contains(q) || $0.urlString.lowercased().contains(q) }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|link|\(link.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Link",
                    snippet: "\(link.title) — \(link.urlString)"
                ))
            } else if let email = node.emails.first(where: {
                $0.subject.lowercased().contains(q) ||
                $0.fromName.lowercased().contains(q) ||
                $0.snippet.lowercased().contains(q)
            }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|email|\(email.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Email",
                    snippet: "\(email.subject)\(email.fromName.isEmpty ? "" : " — \(email.fromName)")"
                ))
            } else if let folder = node.mailFolders.first(where: {
                $0.name.lowercased().contains(q) || $0.path.lowercased().contains(q)
            }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|mailfolder|\(folder.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Mail Folder",
                    snippet: "\(folder.name) — \(folder.path)"
                ))
            } else if let event = node.calendarEvents.first(where: {
                $0.title.lowercased().contains(q) ||
                ($0.location?.lowercased().contains(q) ?? false) ||
                $0.calendarName.lowercased().contains(q)
            }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|calendar|\(event.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Calendar",
                    snippet: "\(event.title)\(event.calendarName.isEmpty ? "" : " — \(event.calendarName)")"
                ))
            } else if let tag = node.tags.first(where: { $0.lowercased().contains(q) }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|tag|\(tag)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Tag",
                    snippet: tag
                ))
            } else if let prop = node.properties.first(where: { p in
                let display = evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value
                return p.name.lowercased().contains(q) || p.value.lowercased().contains(q) || display.lowercased().contains(q)
            }) {
                let display = evaluation.result(nodeID: id, propertyID: prop.id)?.displayText ?? prop.value
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|prop|\(prop.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Property",
                    snippet: "\(prop.name): \(display)"
                ))
            } else if let assignee = node.task?.assignees.first(where: { $0.lowercased().contains(q) }) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|assignee|\(assignee)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Assignee",
                    snippet: assignee
                ))
            } else if node.task?.isMilestone == true, "milestone".contains(q) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|milestone",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Milestone",
                    snippet: node.title
                ))
            }

            if let b = map.boundary(for: id), let label = b.label, label.lowercased().contains(q) {
                hits.append(SearchHit(
                    id: "\(map.id)|\(id)|boundary|\(b.id)",
                    mapID: map.id,
                    mapTitle: map.title,
                    packageURL: url,
                    topicID: id,
                    topicTitle: node.title,
                    breadcrumb: crumb(),
                    matchField: "Boundary",
                    snippet: label
                ))
            }

            for cid in node.childIDs {
                walk(cid)
            }
        }

        walk(map.rootID)
        for fid in map.floatingRootIDs {
            walk(fid)
        }
        for s in map.summaries {
            walk(s.summaryTopicID)
        }

        for rel in map.relationships {
            guard let label = rel.label, label.lowercased().contains(q),
                  let fromNode = map.nodes[rel.fromID] else { continue }
            hits.append(SearchHit(
                id: "\(map.id)|rel|\(rel.id)",
                mapID: map.id,
                mapTitle: map.title,
                packageURL: url,
                topicID: rel.fromID,
                topicTitle: fromNode.title,
                breadcrumb: map.breadcrumb(to: rel.fromID),
                matchField: "Relationship",
                snippet: label
            ))
        }

        return hits
    }

    private static func makeSnippet(from text: String, matching lowerQuery: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = flat.range(of: lowerQuery, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return String(flat.prefix(90))
        }
        let start = flat.index(range.lowerBound, offsetBy: -28, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(range.upperBound, offsetBy: 48, limitedBy: flat.endIndex) ?? flat.endIndex
        var snippet = String(flat[start..<end])
        if start > flat.startIndex { snippet = "…" + snippet }
        if end < flat.endIndex { snippet += "…" }
        return snippet
    }
}
