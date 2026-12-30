import XCTest
@testable import PilotMapCore

final class PilotMapCoreTests: XCTestCase {

    func testCreateAddChildAndSibling() {
        var map = MindMapData.blank(title: "Project")
        XCTAssertEqual(map.nodes.count, 1)
        XCTAssertEqual(map.rootNode?.title, "Project")

        let a = map.addChild(to: map.rootID, title: "Alpha")!
        let b = map.addChild(to: map.rootID, title: "Beta")!
        let c = map.addChild(to: map.rootID, title: "Gamma")!
        let a1 = map.addChild(to: a, title: "Alpha 1")!
        let a2 = map.addSibling(of: a1, title: "Alpha 2")!
        let a1a = map.addChild(to: a1, title: "Alpha 1a")!

        XCTAssertEqual(map.nodes.count, 7)
        XCTAssertEqual(map.nodes[a]?.side, .right)
        XCTAssertEqual(map.nodes[b]?.side, .left)
        XCTAssertEqual(map.nodes[c]?.side, .right)
        XCTAssertEqual(map.nodes[a]?.childIDs, [a1, a2])
        XCTAssertEqual(map.depth(of: a1a), 3)
        XCTAssertEqual(map.nodes[a1a]?.parentID, a1)
    }

    func testDeleteRemovesSubtreeAndProtectsRoot() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A")!
        let b = map.addChild(to: map.rootID, title: "B")!
        let a1 = map.addChild(to: a, title: "A1")!
        let a1x = map.addChild(to: a1, title: "A1x")!

        // Deleting root must be ignored
        let rootResult = map.deleteNodes([map.rootID])
        XCTAssertNil(rootResult)
        XCTAssertNotNil(map.nodes[map.rootID])

        // Deleting A removes A, A1, and A1x, and returns B as next selection
        let next = map.deleteNodes([a])
        XCTAssertEqual(next, b)
        XCTAssertNil(map.nodes[a])
        XCTAssertNil(map.nodes[a1])
        XCTAssertNil(map.nodes[a1x])
        XCTAssertEqual(map.rootNode?.childIDs, [b])
    }

    func testReparentAndCyclePrevention() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A", preferredSide: .right)!
        let b = map.addChild(to: map.rootID, title: "B", preferredSide: .left)!
        let a1 = map.addChild(to: a, title: "A1")!
        let a1a = map.addChild(to: a1, title: "A1a")!

        // Cannot move A into itself or its descendant A1a
        XCTAssertFalse(map.reparent(nodeIDs: [a], to: a))
        XCTAssertFalse(map.reparent(nodeIDs: [a], to: a1a))
        XCTAssertFalse(map.reparent(nodeIDs: [map.rootID], to: b))

        // Valid reparent: move A under B
        XCTAssertTrue(map.reparent(nodeIDs: [a], to: b))
        XCTAssertEqual(map.nodes[a]?.parentID, b)
        XCTAssertNil(map.nodes[a]?.side)
        XCTAssertEqual(map.effectiveSide(of: a1a), .left)
        XCTAssertEqual(map.rootNode?.childIDs, [b])
        XCTAssertEqual(map.nodes[b]?.childIDs, [a])

        // Move A1 back to root on right side
        XCTAssertTrue(map.reparent(nodeIDs: [a1], to: map.rootID, side: .right))
        XCTAssertEqual(map.nodes[a1]?.side, .right)
        XCTAssertEqual(map.nodes[a1]?.parentID, map.rootID)
    }

    func testCollapseExpandAndHiddenCount() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A")!
        let a1 = map.addChild(to: a, title: "A1")!
        _ = map.addChild(to: a1, title: "A1a")!
        _ = map.addChild(to: a1, title: "A1b")!

        XCTAssertEqual(map.visibleNodeIDs().count, 5)
        XCTAssertEqual(map.hiddenDescendantCount(of: a), 0)

        map.toggleCollapse([a])
        XCTAssertTrue(map.nodes[a]?.isCollapsed == true)
        XCTAssertEqual(map.hiddenDescendantCount(of: a), 3)
        XCTAssertEqual(map.visibleNodeIDs(), [map.rootID, a])

        // Adding a child automatically expands the parent
        _ = map.addChild(to: a, title: "A2")!
        XCTAssertFalse(map.nodes[a]?.isCollapsed == true)
        XCTAssertEqual(map.visibleNodeIDs().count, 6)
    }

    func testUndoRedoHistory() {
        var history = UndoHistory<MindMapData>(maxSteps: 10)
        var map = MindMapData.blank(title: "V0")
        let v0 = map

        history.record(previousState: map, label: "Add A")
        let a = map.addChild(to: map.rootID, title: "A")!
        let v1 = map

        history.record(previousState: map, label: "Add B")
        _ = map.addChild(to: map.rootID, title: "B")!
        let v2 = map

        XCTAssertTrue(history.canUndo)
        XCTAssertEqual(history.undoActionName, "Add B")

        let u1 = history.undo(current: map)!
        XCTAssertEqual(u1.state, v1)
        XCTAssertEqual(u1.label, "Add B")
        map = u1.state

        let u2 = history.undo(current: map)!
        XCTAssertEqual(u2.state, v0)
        map = u2.state
        XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo)

        let r1 = history.redo(current: map)!
        XCTAssertEqual(r1.state, v1)
        map = r1.state

        // New mutation clears redo stack
        history.record(previousState: map, label: "Rename A")
        map.renameNode(a, to: "Alpha")
        XCTAssertFalse(history.canRedo)
        XCTAssertNotEqual(map, v2)
    }

    func testAllFiveLayoutsHaveZeroOverlaps() {
        var map = MindMapData.blank(title: "Central Architecture Topic")
        for i in 1...6 {
            let side: BranchSide = i <= 3 ? .right : .left
            let main = map.addChild(to: map.rootID, title: "Main Branch \(i) With Extra Text", preferredSide: side)!
            for j in 1...3 {
                let sub = map.addChild(to: main, title: "Subtopic \(i).\(j)")!
                if j == 2 {
                    _ = map.addChild(to: sub, title: "Deep Leaf \(i).\(j).1")!
                }
            }
        }

        XCTAssertGreaterThanOrEqual(map.nodes.count, 30)

        for kind in MapLayoutKind.allCases {
            map.setLayout(kind)
            let result = LayoutEngine.computeLayout(for: map)
            XCTAssertEqual(result.orderedNodes.count, map.nodes.count, "Layout \(kind) should place all visible nodes")
            XCTAssertEqual(result.edges.count, map.nodes.count - 1, "Layout \(kind) should create N-1 edges")

            for i in 0..<result.orderedNodes.count {
                for j in (i + 1)..<result.orderedNodes.count {
                    let a = result.orderedNodes[i]
                    let b = result.orderedNodes[j]
                    XCTAssertFalse(
                        a.frame.intersects(b.frame),
                        "Overlap in \(kind) between \(a.id) \(a.frame) and \(b.id) \(b.frame)"
                    )
                }
            }
        }
    }

    func testDirectionalKeyboardNavigation() {
        var map = MindMapData.blank(title: "Root", layout: .radial)
        let r1 = map.addChild(to: map.rootID, title: "R1", preferredSide: .right)!
        let r2 = map.addChild(to: map.rootID, title: "R2", preferredSide: .right)!
        let r1a = map.addChild(to: r1, title: "R1a")!
        let l1 = map.addChild(to: map.rootID, title: "L1", preferredSide: .left)!

        let radial = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(LayoutEngine.navigate(from: map.rootID, direction: .left, in: map, layout: radial), l1)
        XCTAssertTrue([r1, r2].contains(LayoutEngine.navigate(from: map.rootID, direction: .right, in: map, layout: radial)!))
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .right, in: map, layout: radial), r1a)
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .left, in: map, layout: radial), map.rootID)
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .down, in: map, layout: radial), r2)
        XCTAssertEqual(LayoutEngine.navigate(from: r2, direction: .up, in: map, layout: radial), r1)

        map.setLayout(.orgChartDown)
        let org = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .down, in: map, layout: org), r1a)
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .up, in: map, layout: org), map.rootID)
        XCTAssertEqual(LayoutEngine.navigate(from: r1, direction: .right, in: map, layout: org), r2)
        XCTAssertEqual(LayoutEngine.navigate(from: r2, direction: .left, in: map, layout: org), r1)
    }

    func testPackageStoreRoundTripAndSubfolders() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sample = MindMapData.welcomeSample()
        let (url, created) = try MapPackageStore.createNewMap(named: "My Test Map", in: tempDir, initialData: sample)

        XCTAssertEqual(url.pathExtension, "pilotmap")
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: url.appendingPathComponent("map.json").path))
        XCTAssertTrue(fm.fileExists(atPath: url.appendingPathComponent("meta.json").path))
        XCTAssertTrue(fm.fileExists(atPath: url.appendingPathComponent("files").path))
        XCTAssertTrue(fm.fileExists(atPath: url.appendingPathComponent("emails").path))
        XCTAssertTrue(fm.fileExists(atPath: url.appendingPathComponent("assets").path))

        let loaded = try MapPackageStore.load(from: url)
        XCTAssertEqual(loaded.id, created.id)
        XCTAssertEqual(loaded.nodes.count, created.nodes.count)
        XCTAssertEqual(loaded.rootID, created.rootID)
        XCTAssertEqual(loaded.title, "My Test Map")

        let renamedURL = try MapPackageStore.renameMap(at: url, to: "Renamed Map")
        XCTAssertEqual(renamedURL.lastPathComponent, "Renamed Map.pilotmap")
        let renamedLoaded = try MapPackageStore.load(from: renamedURL)
        XCTAssertEqual(renamedLoaded.title, "Renamed Map")

        let copyURL = try MapPackageStore.duplicateMap(at: renamedURL)
        let copyLoaded = try MapPackageStore.load(from: copyURL)
        XCTAssertNotEqual(copyLoaded.id, renamedLoaded.id)
        XCTAssertEqual(copyLoaded.nodes.count, renamedLoaded.nodes.count)

        let listed = MapPackageStore.listMaps(in: tempDir)
        XCTAssertEqual(listed.count, 2)
    }

    func testCopyPasteAndDuplicateSubtree() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "Branch A")!
        let a1 = map.addChild(to: a, title: "Child A1")!
        let b = map.addChild(to: map.rootID, title: "Branch B")!

        let dupes = map.duplicateNodes([a])
        XCTAssertEqual(dupes.count, 1)
        let dupeID = dupes[0]
        XCTAssertNotEqual(dupeID, a)
        XCTAssertEqual(map.nodes[dupeID]?.title, "Branch A")
        XCTAssertEqual(map.nodes[dupeID]?.childIDs.count, 1)
        XCTAssertNotEqual(map.nodes[dupeID]?.childIDs.first, a1)

        guard let data = map.copySubtrees([a]) else {
            return XCTFail("Expected clipboard data")
        }
        let pasted = map.pasteSubtrees(data, into: b)
        XCTAssertEqual(pasted.count, 1)
        XCTAssertEqual(map.nodes[b]?.childIDs.count, 1)
        let pastedID = pasted[0]
        XCTAssertNotEqual(pastedID, a)
        XCTAssertEqual(map.nodes[pastedID]?.parentID, b)
        XCTAssertEqual(map.nodes[pastedID]?.childIDs.count, 1)
    }

    // MARK: - Milestone 2 Tests

    func testStyleAndFormatPainterAndBackwardCompatDecode() throws {
        var map = MindMapData.blank(title: "Styled")
        let a = map.addChild(to: map.rootID, title: "Source")!
        let b = map.addChild(to: map.rootID, title: "Target")!

        map.updateStyle(for: [a]) { s in
            s.shape = .pill
            s.fillHex = "#FEF3C7"
            s.fontFamily = .serif
            s.fontSize = 18
            s.isBold = true
            s.branchLineStyle = .tapered
            s.branchDashed = true
        }
        let copied = map.nodes[a]?.style
        map.applyStyle(copied, to: [b])
        XCTAssertEqual(map.nodes[b]?.style?.shape, .pill)
        XCTAssertEqual(map.nodes[b]?.style?.fillHex, "#FEF3C7")
        XCTAssertEqual(map.nodes[b]?.style?.branchLineStyle, .tapered)
        XCTAssertEqual(map.nodes[b]?.style?.branchDashed, true)

        // Legacy JSON missing M2 fields (customTheme, image, boundary shape, link kind) must decode cleanly
        let legacyJSON = """
        {
          "id": "\(UUID().uuidString)",
          "title": "Legacy",
          "rootID": "00000000-0000-0000-0000-000000000001",
          "nodes": {
            "00000000-0000-0000-0000-000000000001": {
              "id": "00000000-0000-0000-0000-000000000001",
              "title": "Old Root",
              "childIDs": [],
              "links": [{"id": "00000000-0000-0000-0000-000000000002", "title": "Docs", "urlString": "https://example.com"}]
            }
          },
          "boundaries": [{"id": "00000000-0000-0000-0000-000000000003", "topicID": "00000000-0000-0000-0000-000000000001"}],
          "relationships": []
        }
        """
        let decoded = try JSONDecoder().decode(MindMapData.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.rootNode?.links.first?.kind, .web)
        XCTAssertEqual(decoded.boundaries.first?.shape, .roundedBox)
        XCTAssertNil(decoded.customTheme)
        XCTAssertNil(decoded.rootNode?.image)
    }

    func testBoundariesAndRelationshipsLayout() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "Group A", preferredSide: .right)!
        let a1 = map.addChild(to: a, title: "Child A1")!
        let b = map.addChild(to: map.rootID, title: "Target B", preferredSide: .left)!

        map.toggleBoundary(on: a, label: "Phase 1", shape: .cloud)
        XCTAssertEqual(map.boundaries.count, 1)
        let relID = map.addRelationship(from: a1, to: b, label: "Depends on", arrowStyle: .both)
        XCTAssertNotNil(relID)
        XCTAssertNil(map.addRelationship(from: a, to: a))

        let layout = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(layout.boundaries.count, 1)
        XCTAssertEqual(layout.relationships.count, 1)
        let bRect = layout.boundaries[0].frame
        let aRect = layout.nodes[a]!.frame
        let a1Rect = layout.nodes[a1]!.frame
        XCTAssertLessThan(bRect.minX, aRect.minX)
        XCTAssertGreaterThan(bRect.maxX, a1Rect.maxX)

        // Deleting a node cleans up attached relationships & boundaries
        map.deleteNodes([a])
        XCTAssertTrue(map.boundaries.isEmpty)
        XCTAssertTrue(map.relationships.isEmpty)
    }

    func testIconsNotesTasksLinksAndExpandAncestors() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A")!
        let a1 = map.addChild(to: a, title: "A1")!

        // Priority icons replace each other cleanly
        map.toggleIcon("p1", on: [a1])
        map.toggleIcon("star", on: [a1])
        map.toggleIcon("p2", on: [a1])
        XCTAssertEqual(map.nodes[a1]?.icons, ["star", "p2"])

        map.setNotes("Some **important** notes", on: a1)
        XCTAssertEqual(map.nodes[a1]?.notesMarkdown, "Some **important** notes")

        map.toggleTaskDone(on: a1)
        XCTAssertEqual(map.nodes[a1]?.task?.isDone, true)
        XCTAssertEqual(map.nodes[a1]?.task?.progress, 100)
        map.toggleTaskDone(on: a1)
        XCTAssertEqual(map.nodes[a1]?.task?.isDone, false)
        XCTAssertEqual(map.nodes[a1]?.task?.progress, 0)

        let link = TopicLink(title: "Apple", urlString: "https://apple.com", kind: .web)
        map.addLink(link, to: a1)
        XCTAssertEqual(map.nodes[a1]?.links.count, 1)
        map.removeLink(link.id, from: a1)
        XCTAssertTrue(map.nodes[a1]?.links.isEmpty == true)

        map.setCollapsed([a], collapsed: true)
        XCTAssertTrue(map.nodes[a]?.isCollapsed == true)
        map.expandAncestors(of: a1)
        XCTAssertFalse(map.nodes[a]?.isCollapsed == true)
    }

    func testGlobalSearchAcrossMaps() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapSearch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var active = MindMapData.blank(title: "Active Map")
        let n1 = active.addChild(to: active.rootID, title: "Quarterly Budget")!
        active.setNotes("Review the Q4 unicorn expenses", on: n1)

        var other = MindMapData.blank(title: "Second Map")
        _ = other.addChild(to: other.rootID, title: "Unicorn Project Launch")!
        let (otherURL, _) = try MapPackageStore.createNewMap(named: "Second Map", in: tempDir, initialData: other)
        let entries = MapPackageStore.listMaps(in: tempDir)

        let allHits = GlobalSearchEngine.search(query: "unicorn", activeMap: active, activeURL: nil, libraryEntries: entries, currentMapOnly: false)
        XCTAssertEqual(allHits.count, 2)
        XCTAssertTrue(allHits.contains { $0.matchField == "Notes" && $0.mapID == active.id })
        XCTAssertTrue(allHits.contains { $0.matchField == "Title" && $0.packageURL?.standardizedFileURL == otherURL.standardizedFileURL })

        let localHits = GlobalSearchEngine.search(query: "unicorn", activeMap: active, activeURL: nil, libraryEntries: entries, currentMapOnly: true)
        XCTAssertEqual(localHits.count, 1)
    }

    func testSVGExporterProducesValidSVG() {
        var map = MindMapData.welcomeSample()
        let root = map.rootID
        map.renameNode(root, to: "R&D <Roadmap>")
        let layout = LayoutEngine.computeLayout(for: map, theme: .midnight)
        let svg = SVGExporter.export(map: map, layout: layout, theme: .midnight)

        XCTAssertTrue(svg.hasPrefix("<?xml version=\"1.0\""))
        XCTAssertTrue(svg.contains("<svg "))
        XCTAssertTrue(svg.contains("</svg>"))
        XCTAssertTrue(svg.contains("R&amp;D &lt;Roadmap&gt;"))
        XCTAssertTrue(svg.contains("Workflow Tips"))
        XCTAssertTrue(svg.contains("Try next"))
    }

    func testAssetSavingInPackageBundle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapAsset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (url, _) = try MapPackageStore.createNewMap(named: "Assets Map", in: tempDir)
        let payload = Data([0x89, 0x50, 0x4E, 0x47])
        let fileName = try MapPackageStore.saveAsset(data: payload, fileExtension: "png", in: url)
        let savedURL = MapPackageStore.assetURL(for: fileName, in: url)
        XCTAssertEqual(try Data(contentsOf: savedURL), payload)
    }
}
