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
            if kind != .swimlane && kind != .venn {
                XCTAssertEqual(result.edges.count, map.nodes.count - 1, "Layout \(kind) should create N-1 edges")
            }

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

    // MARK: - v0.3.0 Tests (Relationship Handles + Milestone 3 Documents)

    func testRelationshipCustomAnchorsAndMidpointGeometry() {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A", preferredSide: .right)!
        let b = map.addChild(to: map.rootID, title: "B", preferredSide: .left)!
        let relID = map.addRelationship(from: a, to: b, label: "Flow")!

        let baseLayout = LayoutEngine.computeLayout(for: map)
        let aFrame = baseLayout.nodes[a]!.frame
        let bFrame = baseLayout.nodes[b]!.frame

        // Perimeter projection hits exact edge
        let topPoint = LayoutEngine.perimeterPoint(on: aFrame, normalized: Point2D(x: 0, y: -1))
        XCTAssertEqual(topPoint.y, aFrame.minY, accuracy: 0.01)
        XCTAssertEqual(topPoint.x, aFrame.midX, accuracy: 0.01)

        let anchor = LayoutEngine.normalizedAnchor(for: topPoint, on: aFrame)
        XCTAssertEqual(anchor.y, -1.0, accuracy: 0.01)

        // Custom midpoint makes quadratic Bezier pass EXACTLY through dragged point at t = 0.5
        let customOffset = Point2D(x: 20, y: -95)
        map.updateRelationshipGeometry(
            relID,
            startAnchor: Point2D(x: 0, y: -1),
            endAnchor: Point2D(x: 0, y: -1),
            controlOffset: customOffset
        )
        let customLayout = LayoutEngine.computeLayout(for: map)
        let rl = customLayout.relationships[0]
        let expectedMid = Point2D(
            x: (rl.start.x + rl.end.x) / 2.0 + customOffset.x,
            y: (rl.start.y + rl.end.y) / 2.0 + customOffset.y
        )
        let bezMidX = 0.25 * rl.start.x + 0.5 * rl.control.x + 0.25 * rl.end.x
        let bezMidY = 0.25 * rl.start.y + 0.5 * rl.control.y + 0.25 * rl.end.y
        XCTAssertEqual(bezMidX, expectedMid.x, accuracy: 0.01)
        XCTAssertEqual(bezMidY, expectedMid.y, accuracy: 0.01)
        XCTAssertEqual(rl.start.y, aFrame.minY, accuracy: 0.01)
        XCTAssertEqual(rl.end.y, bFrame.minY, accuracy: 0.01)

        map.resetRelationshipGeometry(relID)
        XCTAssertFalse(map.relationships[0].hasCustomGeometry)
    }

    func testAttachmentModelBackwardCompatAndPackageEmbed() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapEmbed-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, _) = try MapPackageStore.createNewMap(named: "Docs Map", in: tempDir)
        let sourceFile = tempDir.appendingPathComponent("notes.txt")
        try "Hello PilotMap".write(to: sourceFile, atomically: true, encoding: .utf8)

        let (relPath, size) = try MapPackageStore.embedFile(from: sourceFile, in: pkgURL)
        XCTAssertTrue(relPath.hasPrefix("files/"))
        XCTAssertGreaterThan(size, 0)
        let resolved = MapPackageStore.resolveEmbeddedFile(relativePath: relPath, in: pkgURL)
        XCTAssertEqual(try String(contentsOf: resolved, encoding: .utf8), "Hello PilotMap")

        let backup = try MapPackageStore.createSafetyBackup(of: resolved, in: pkgURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))

        // Legacy attachment JSON without new fields must decode cleanly
        let legacy = """
        {"id":"00000000-0000-0000-0000-000000000010","kind":"document","displayName":"Report.xlsx","externalPath":"/tmp/Report.xlsx"}
        """
        let decoded = try JSONDecoder().decode(TopicAttachment.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.kind, .document)
        XCTAssertEqual(decoded.storageMode, .linked)
        XCTAssertEqual(decoded.fileExtension, "xlsx")
    }

    func testCSVCodecRoundTrip() {
        let rows = [
            ["Name", "Note", "Amount"],
            ["Widget, Pro", "He said \"hi\"", "19.99"],
            ["Multi\nLine", "Plain", "42"]
        ]
        let serialized = CSVCodec.serialize(rows)
        let parsed = CSVCodec.parse(serialized)
        XCTAssertEqual(parsed, rows)
    }

    func testDocxSurgicalEditPreservesStructure() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapDocx-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir.appendingPathComponent("word"), withIntermediateDirectories: true)

        let docXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
            <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:rPr><w:b/></w:rPr><w:t>Original Heading</w:t></w:r></w:p>
            <w:p><w:r><w:rPr><w:i/></w:rPr><w:t>Untouched paragraph</w:t></w:r></w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
        """
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>
        """
        try docXML.write(to: tempDir.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        try contentTypes.write(to: tempDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)

        let docxURL = tempDir.deletingLastPathComponent().appendingPathComponent("sample-\(UUID().uuidString).docx")
        defer { try? FileManager.default.removeItem(at: docxURL) }
        try zipFolder(tempDir, to: docxURL)

        var model = try OfficeDocumentCodec.loadDocx(from: docxURL)
        XCTAssertEqual(model.paragraphs.count, 2)
        XCTAssertEqual(model.paragraphs[0].styleHint, "Heading1")
        XCTAssertEqual(model.paragraphs[0].text, "Original Heading")

        model.paragraphs[0].text = "Updated Heading"
        model.paragraphs[0].isModified = true
        model.appendedParagraphs.append("Brand new paragraph")

        let backup = try OfficeDocumentCodec.saveDocx(model, updating: docxURL, backupPackageURL: nil)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))

        let reloaded = try OfficeDocumentCodec.loadDocx(from: docxURL)
        XCTAssertEqual(reloaded.paragraphs.count, 3)
        XCTAssertEqual(reloaded.paragraphs[0].text, "Updated Heading")
        XCTAssertEqual(reloaded.paragraphs[0].styleHint, "Heading1")
        XCTAssertEqual(reloaded.paragraphs[1].text, "Untouched paragraph")
        XCTAssertEqual(reloaded.paragraphs[2].text, "Brand new paragraph")
    }

    func testXlsxSurgicalEditPreservesStylesAndFormulas() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapXlsx-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempDir.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="Budget" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """
        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
        let ssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>Item</t></si></sst>
        """
        let sheetXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="s"><v>0</v></c>
              <c r="B1" s="3"><v>10</v></c>
              <c r="C1"><f>B1*2</f><v>20</v></c>
            </row>
          </sheetData>
        </worksheet>
        """
        try workbookXML.write(to: tempDir.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try relsXML.write(to: tempDir.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try ssXML.write(to: tempDir.appendingPathComponent("xl/sharedStrings.xml"), atomically: true, encoding: .utf8)
        try sheetXML.write(to: tempDir.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)

        let xlsxURL = tempDir.deletingLastPathComponent().appendingPathComponent("sample-\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: xlsxURL) }
        try zipFolder(tempDir, to: xlsxURL)

        var wb = try OfficeDocumentCodec.loadXlsx(from: xlsxURL)
        XCTAssertEqual(wb.sheets.count, 1)
        XCTAssertEqual(wb.sheets[0].name, "Budget")
        XCTAssertEqual(wb.sheets[0].cells["A1"]?.displayValue, "Item")
        XCTAssertEqual(wb.sheets[0].cells["B1"]?.displayValue, "10")
        XCTAssertEqual(wb.sheets[0].cells["C1"]?.formula, "=B1*2")

        // Edit B1 to 25 and add D1 text
        wb.sheets[0].cells["B1"]?.displayValue = "25"
        wb.sheets[0].cells["B1"]?.isModified = true
        wb.sheets[0].cells["D1"] = XlsxCell(col: 4, row: 1, address: "D1", displayValue: "Updated", isModified: true)

        let backup = try OfficeDocumentCodec.saveXlsx(wb, updating: xlsxURL, backupPackageURL: nil)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))

        let reloaded = try OfficeDocumentCodec.loadXlsx(from: xlsxURL)
        XCTAssertEqual(reloaded.sheets[0].cells["A1"]?.displayValue, "Item")
        XCTAssertEqual(reloaded.sheets[0].cells["B1"]?.displayValue, "25")
        XCTAssertEqual(reloaded.sheets[0].cells["C1"]?.formula, "=B1*2")
        XCTAssertEqual(reloaded.sheets[0].cells["D1"]?.displayValue, "Updated")
    }

    private func zipFolder(_ dir: URL, to archive: URL) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = dir
        proc.arguments = ["-q", "-r", archive.path, "."]
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)
    }

    // MARK: - v0.4.0 Tests (PilotMail Integration)

    func testEmailSnapshotSaveLoadAndTopicMutations() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapMail-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, created) = try MapPackageStore.createNewMap(named: "Mail Map", in: tempDir)
        var map = created
        let topic = map.addChild(to: map.rootID, title: "Client Thread")!

        let snap = EmailSnapshotPackage(
            conversationKey: "me@example.com|thread-1",
            account: "me@example.com",
            subject: "Q1 Contract",
            messages: [
                EmailSnapshotMessage(
                    id: "m1",
                    from: "Alice <alice@example.com>",
                    to: "me@example.com",
                    subject: "Q1 Contract",
                    textBody: "Please review the attached terms.",
                    htmlBody: "<p>Please review the attached terms.</p>",
                    attachmentNames: ["Terms.docx"],
                    messageIDHeader: "<msg-1@example.com>"
                )
            ]
        )

        let relPath = try MapPackageStore.saveEmailSnapshot(snap, in: pkgURL)
        XCTAssertTrue(relPath.hasPrefix("emails/"))
        let loadedSnap = try MapPackageStore.loadEmailSnapshot(relativePath: relPath, in: pkgURL)
        XCTAssertEqual(loadedSnap.subject, "Q1 Contract")
        XCTAssertEqual(loadedSnap.messages.first?.attachmentNames, ["Terms.docx"])

        let emailRef = EmbeddedEmailRef(
            conversationKey: snap.conversationKey,
            account: snap.account,
            subject: snap.subject,
            fromName: "Alice",
            fromAddress: "alice@example.com",
            snippet: "Please review the attached terms.",
            snapshotRelativePath: relPath,
            messageIDHeader: "<msg-1@example.com>",
            messageCount: 1,
            hasAttachments: true
        )
        map.addEmail(emailRef, to: topic)
        let folderRef = LinkedMailFolderRef(account: "me@example.com", name: "Clients", path: "Work/Clients", isLabel: true)
        map.addMailFolder(folderRef, to: topic)
        let eventRef = LinkedCalendarEventRef(
            eventID: "evt-1",
            seriesKey: "series-1",
            linkWholeSeries: true,
            account: "me@example.com",
            calendarID: "primary",
            calendarName: "Work",
            title: "Weekly Sync",
            start: Date(),
            end: Date().addingTimeInterval(3600)
        )
        map.addCalendarEvent(eventRef, to: topic)
        try MapPackageStore.save(map, to: pkgURL)

        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.nodes[topic]?.emails.count, 1)
        XCTAssertEqual(reloaded.nodes[topic]?.mailFolders.count, 1)
        XCTAssertEqual(reloaded.nodes[topic]?.calendarEvents.count, 1)
        XCTAssertEqual(reloaded.nodes[topic]?.calendarEvents.first?.linkWholeSeries, true)

        var mutated = reloaded
        mutated.removeEmail(emailRef.id, from: topic)
        mutated.removeMailFolder(folderRef.id, from: topic)
        mutated.removeCalendarEvent(eventRef.id, from: topic)
        XCTAssertTrue(mutated.nodes[topic]!.emails.isEmpty)
        XCTAssertTrue(mutated.nodes[topic]!.mailFolders.isEmpty)
        XCTAssertTrue(mutated.nodes[topic]!.calendarEvents.isEmpty)
    }

    func testGlobalSearchMatchesEmailsFoldersAndCalendar() {
        var map = MindMapData.blank(title: "Project")
        let t1 = map.addChild(to: map.rootID, title: "Alpha")!
        let t2 = map.addChild(to: map.rootID, title: "Beta")!
        let t3 = map.addChild(to: map.rootID, title: "Gamma")!

        map.addEmail(EmbeddedEmailRef(conversationKey: "k1", subject: "Invoice #9941", fromName: "Billing"), to: t1)
        map.addMailFolder(LinkedMailFolderRef(account: "a@b.com", name: "Tax Receipts", path: "Finance/Tax Receipts", isLabel: true), to: t2)
        map.addCalendarEvent(LinkedCalendarEventRef(eventID: "e1", calendarName: "Personal", title: "Dentist Appointment", start: Date(), end: Date().addingTimeInterval(1800)), to: t3)

        let emailHits = GlobalSearchEngine.search(query: "9941", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(emailHits.first?.matchField, "Email")
        XCTAssertEqual(emailHits.first?.topicID, t1)

        let folderHits = GlobalSearchEngine.search(query: "receipts", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(folderHits.first?.matchField, "Mail Folder")
        XCTAssertEqual(folderHits.first?.topicID, t2)

        let calHits = GlobalSearchEngine.search(query: "dentist", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(calHits.first?.matchField, "Calendar")
        XCTAssertEqual(calHits.first?.topicID, t3)
    }

    // MARK: - v1.0.0 Tests (Milestone 5 Hardening)

    func testLargeMapLayoutAndPersistencePerformance() throws {
        var map = MindMapData.blank(title: "Stress Root")
        var total = 1
        let mainCount = 12
        for m in 0..<mainCount {
            let mainID = map.addChild(to: map.rootID, title: "Main \(m)")!
            total += 1
            for s in 0..<7 {
                let subID = map.addChild(to: mainID, title: "Branch \(m).\(s)")!
                total += 1
                for leaf in 0..<6 {
                    _ = map.addChild(to: subID, title: "Leaf \(m).\(s).\(leaf)")
                    total += 1
                }
            }
        }
        XCTAssertGreaterThanOrEqual(total, 600)

        for layoutKind in MapLayoutKind.allCases {
            map.setLayout(layoutKind)
            let result = LayoutEngine.computeLayout(for: map)
            XCTAssertEqual(result.orderedNodes.count, total, "Expected all nodes laid out for \(layoutKind)")
            for nl in result.orderedNodes {
                XCTAssertTrue(nl.frame.width.isFinite && nl.frame.width > 0)
                XCTAssertTrue(nl.frame.height.isFinite && nl.frame.height > 0)
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapStress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("Stress.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.nodes.count, total)
    }

    func testOfflineVolumeMetadataAndMovedEmailPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapRecovery-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, created) = try MapPackageStore.createNewMap(named: "Recovery Map", in: tempDir)
        var map = created
        let topic = map.addChild(to: map.rootID, title: "Assets")!

        let usbAtt = TopicAttachment(
            kind: .document,
            storageMode: .linked,
            displayName: "Archive.xlsx",
            externalPath: "/Volumes/MyUSB/Archive.xlsx",
            volumeName: "MyUSB",
            volumeKind: .usb
        )
        let smbAtt = TopicAttachment(
            kind: .document,
            storageMode: .linked,
            displayName: "SharedBudget.docx",
            externalPath: "/Volumes/HomeNAS/SharedBudget.docx",
            volumeName: "HomeNAS",
            volumeKind: .network,
            networkServerURL: "smb://nas.local/share"
        )
        let movedEmail = EmbeddedEmailRef(
            conversationKey: "me@example.com|old-thread",
            account: "me@example.com",
            subject: "Moved IMAP Message",
            fromName: "Bob",
            messageIDHeader: "<moved-42@example.com>"
        )

        map.addAttachment(usbAtt, to: topic)
        map.addAttachment(smbAtt, to: topic)
        map.addEmail(movedEmail, to: topic)
        try MapPackageStore.save(map, to: pkgURL)

        let reloaded = try MapPackageStore.load(from: pkgURL)
        let node = try XCTUnwrap(reloaded.nodes[topic])
        XCTAssertEqual(node.attachments.count, 2)
        XCTAssertEqual(node.attachments[0].volumeKind, .usb)
        XCTAssertEqual(node.attachments[0].volumeName, "MyUSB")
        XCTAssertEqual(node.attachments[1].volumeKind, .network)
        XCTAssertEqual(node.attachments[1].networkServerURL, "smb://nas.local/share")
        XCTAssertEqual(node.emails.first?.messageIDHeader, "<moved-42@example.com>")
    }

    // MARK: - v1.1.0 Tests (Resizable Thumbnails, Folders & To-Do Notes)

    func testResizableAttachmentAndFolderMetadataPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapResize-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, created) = try MapPackageStore.createNewMap(named: "Resize Map", in: tempDir)
        var map = created
        let topic = map.addChild(to: map.rootID, title: "Visuals")!

        let att = TopicAttachment(
            kind: .document,
            storageMode: .embedded,
            displayName: "diagram.png",
            relativePath: "files/diagram.png",
            displayWidth: 160,
            aspectRatio: 2.0
        )
        XCTAssertEqual(att.resolvedWidth, 160, accuracy: 0.01)
        XCTAssertEqual(att.resolvedHeight, 80, accuracy: 0.01)

        var folder = LinkedMailFolderRef(account: "me@example.com", name: "Projects", path: "Work/Projects", isLabel: true, iconSize: 64)
        XCTAssertEqual(folder.resolvedIconSize, 64, accuracy: 0.01)

        map.addAttachment(att, to: topic)
        map.addMailFolder(folder, to: topic)
        map.setTask(TaskInfo(isDone: false, dueDate: Date(), pilotMailTodoTitle: "Send proposal", notes: "Include Q1 numbers"), on: [topic])
        folder.iconSize = 80
        map.updateMailFolder(folder, on: topic)

        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        let node = try XCTUnwrap(reloaded.nodes[topic])

        XCTAssertEqual(node.attachments.first?.displayWidth, 160)
        XCTAssertEqual(node.attachments.first?.aspectRatio, 2.0)
        XCTAssertEqual(node.mailFolders.first?.iconSize, 80)
        XCTAssertEqual(node.task?.pilotMailTodoTitle, "Send proposal")
        XCTAssertEqual(node.task?.notes, "Include Q1 numbers")

        // Backward-compatibility check: older JSON without iconSize/displayWidth/aspectRatio/notes decodes cleanly
        let legacyFolderJSON = """
        {"id":"00000000-0000-0000-0000-000000000021","account":"a@b.com","name":"Inbox","path":"Inbox","isLabel":false,"addedAt":"2026-01-01T00:00:00Z"}
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let legacyFolder = try dec.decode(LinkedMailFolderRef.self, from: Data(legacyFolderJSON.utf8))
        XCTAssertNil(legacyFolder.iconSize)
        XCTAssertEqual(legacyFolder.resolvedIconSize, 32.0, accuracy: 0.01)
    }

    // MARK: - v1.2.0 Tests (Phase L1a: Floating, Callouts, Summaries, Focus, Split/Merge, Balance, Tags)

    func testFloatingTopicsCalloutsAndSummaryBracketsLayoutAndPersistence() throws {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "Alpha", preferredSide: .right)!
        let b = map.addChild(to: map.rootID, title: "Beta", preferredSide: .right)!
        let callout = try XCTUnwrap(map.addCallout(to: a, title: "Important note"))
        let summary = try XCTUnwrap(map.addSummary(for: [a, b], title: "Phase 1 Summary"))
        let floatID = map.addFloatingTopic(at: Point2D(x: 320, y: -200), title: "Side Idea")
        _ = map.addChild(to: floatID, title: "Sub Idea")

        let layout = LayoutEngine.computeLayout(for: map)
        XCTAssertNotNil(layout.nodes[floatID])
        XCTAssertNotNil(layout.nodes[callout])
        XCTAssertNotNil(layout.nodes[summary])
        XCTAssertEqual(layout.callouts.count, 1)
        XCTAssertEqual(layout.summaryBrackets.count, 1)
        XCTAssertEqual(layout.nodes[floatID]!.frame.minX, 320, accuracy: 0.5)

        // Focus mode omits floating topic & unrelated branches
        let focusedLayout = LayoutEngine.computeLayout(for: map, focusRootID: a)
        XCTAssertNotNil(focusedLayout.nodes[a])
        XCTAssertNotNil(focusedLayout.nodes[callout])
        XCTAssertNil(focusedLayout.nodes[b])
        XCTAssertNil(focusedLayout.nodes[floatID])

        // Persistence round-trip
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL1a-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("L1a.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.floatingRootIDs, [floatID])
        XCTAssertEqual(reloaded.summaries.count, 1)
        XCTAssertEqual(reloaded.nodes[callout]?.isCallout, true)
        XCTAssertEqual(reloaded.nodes[summary]?.isSummary, true)
    }

    func testSplitMergeBalanceAndTagExtraction() throws {
        // Inline #tag and @person accelerator extraction
        let parsed = MindMapData.extractInlineTags(from: "Launch campaign #marketing @alice #q1")
        XCTAssertEqual(parsed.cleanTitle, "Launch campaign")
        XCTAssertEqual(parsed.tags, ["#marketing", "@alice", "#q1"])

        var map = MindMapData.blank(title: "Root")
        // Split comma-separated topic
        let listNode = map.addChild(to: map.rootID, title: "Design, Build, Ship", preferredSide: .right)!
        let splitKids = map.splitNode(listNode)
        XCTAssertEqual(splitKids.count, 3)
        XCTAssertEqual(map.nodes[splitKids[0]]?.title, "Design")
        XCTAssertEqual(map.nodes[splitKids[2]]?.title, "Ship")

        // Merge two topics preserving tags & children
        let m1 = splitKids[0]
        let m2 = splitKids[1]
        map.addTag("#urgent", to: [m1])
        map.addTag("@bob", to: [m2])
        _ = map.addChild(to: m2, title: "Subtask")
        let kept = try XCTUnwrap(map.mergeNodes([m1, m2], into: m1))
        XCTAssertEqual(kept, m1)
        XCTAssertNil(map.nodes[m2])
        XCTAssertEqual(map.nodes[m1]?.tags, ["#urgent", "@bob"])
        XCTAssertEqual(map.nodes[m1]?.childIDs.count, 1)

        // Tag search hit
        let tagHits = GlobalSearchEngine.search(query: "@bob", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(tagHits.first?.matchField, "Tag")
        XCTAssertEqual(tagHits.first?.topicID, m1)

        // Balance puts branches on both sides
        let b2 = map.addChild(to: map.rootID, title: "Second", preferredSide: .right)!
        let b3 = map.addChild(to: map.rootID, title: "Third", preferredSide: .right)!
        _ = map.addChild(to: b2, title: "C1")
        _ = map.addChild(to: b3, title: "C2")
        map.balanceMap()
        let sides = Set([listNode, b2, b3].compactMap { map.nodes[$0]?.side })
        XCTAssertEqual(sides, [.left, .right])
    }

    // MARK: - v1.3.0 Tests (Summary Delete, Movable Callouts, Phase L1b Diagrams, Mixed Layouts, Templates & Background)

    func testDeleteSummaryBracketAndFloatingTopicAndMovableCallout() throws {
        var map = MindMapData.blank(title: "Root")
        let a = map.addChild(to: map.rootID, title: "A", preferredSide: .right)!
        let b = map.addChild(to: map.rootID, title: "B", preferredSide: .right)!
        let callout = try XCTUnwrap(map.addCallout(to: a, title: "Note"))
        let summaryTopic = try XCTUnwrap(map.addSummary(for: [a, b], title: "Sum"))
        let floatID = map.addFloatingTopic(at: Point2D(x: 200, y: -150), title: "Float")

        // Moving callout updates its layout position relative to parent
        let beforeLayout = LayoutEngine.computeLayout(for: map)
        let parentFrame = try XCTUnwrap(beforeLayout.nodes[a]?.frame)
        map.moveCallout(callout, offsetFromParent: Point2D(x: 120, y: 90))
        let movedLayout = LayoutEngine.computeLayout(for: map)
        let movedCalloutFrame = try XCTUnwrap(movedLayout.nodes[callout]?.frame)
        XCTAssertEqual(movedCalloutFrame.midX, parentFrame.midX + 120, accuracy: 0.5)
        XCTAssertEqual(movedCalloutFrame.midY, parentFrame.midY + 90, accuracy: 0.5)

        // Resetting callout returns it above parent
        map.resetCalloutOffset(callout)
        let resetLayout = LayoutEngine.computeLayout(for: map)
        let resetFrame = try XCTUnwrap(resetLayout.nodes[callout]?.frame)
        XCTAssertLessThan(resetFrame.maxY, parentFrame.minY)

        // Deleting summary topic via deleteNodes removes both summary bracket & topic (leaves siblings intact!)
        XCTAssertEqual(map.topLevelIDs(from: [summaryTopic]), [summaryTopic])
        _ = map.deleteNodes([summaryTopic])
        XCTAssertTrue(map.summaries.isEmpty)
        XCTAssertNil(map.nodes[summaryTopic])
        XCTAssertNotNil(map.nodes[a])
        XCTAssertNotNil(map.nodes[b])

        // Explicit removeSummary also cleans up bracket & topic
        let summary2Topic = try XCTUnwrap(map.addSummary(for: [a], title: "Sum 2"))
        let summary2ID = try XCTUnwrap(map.summaries.first?.id)
        map.removeSummary(id: summary2ID)
        XCTAssertTrue(map.summaries.isEmpty)
        XCTAssertNil(map.nodes[summary2Topic])

        // Deleting floating topic works cleanly via topLevelIDs + deleteNodes
        XCTAssertEqual(map.topLevelIDs(from: [floatID]), [floatID])
        _ = map.deleteNodes([floatID])
        XCTAssertNil(map.nodes[floatID])
        XCTAssertTrue(map.floatingRootIDs.isEmpty)
    }

    func testAllPhaseL1bDiagramLayoutsMixedLayoutTemplatesAndBackground() throws {
        // Build a rich sample map and test all 6 new diagram layouts
        var map = MindMapData.blank(title: "Diagram Test")
        let b1 = map.addChild(to: map.rootID, title: "Stage 1", preferredSide: .right)!
        let b2 = map.addChild(to: map.rootID, title: "Stage 2", preferredSide: .right)!
        let b3 = map.addChild(to: map.rootID, title: "Stage 3", preferredSide: .right)!
        _ = map.addChild(to: b1, title: "Task 1a")
        _ = map.addChild(to: b2, title: "Task 2a")
        _ = map.addChild(to: b3, title: "Task 3a")

        let newLayouts: [MapLayoutKind] = [.timelineHorizontal, .timelineVertical, .flowchart, .swimlane, .fishbone, .venn]
        for kind in newLayouts {
            map.setLayout(kind)
            let layout = LayoutEngine.computeLayout(for: map)
            XCTAssertEqual(layout.nodes.count, map.nodes.count, "All nodes placed for \(kind.rawValue)")
            switch kind {
            case .timelineHorizontal, .timelineVertical, .fishbone:
                XCTAssertEqual(layout.spines.count, 1, "Expected spine for \(kind.rawValue)")
            case .flowchart:
                XCTAssertTrue(layout.edges.allSatisfy(\.hasArrowhead), "Expected arrowheads for flowchart")
            case .swimlane:
                XCTAssertEqual(layout.swimLanes.count, 3)
            case .venn:
                XCTAssertEqual(layout.vennCircles.count, 3)
            default:
                break
            }
        }

        // Mixed Layout (2.13): branch with subLayout uses flowchart arrowheads inside a radial map
        map.setLayout(.radial)
        map.setSubLayout(.flowchart, on: [b1])
        let mixedLayout = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(mixedLayout.nodes.count, map.nodes.count)
        let subEdge = mixedLayout.edges.first { $0.parentID == b1 }
        XCTAssertEqual(subEdge?.hasArrowhead, true)

        // Templates Library (3.11)
        XCTAssertGreaterThanOrEqual(MapTemplateLibrary.all.count, 8)
        for tpl in MapTemplateLibrary.all {
            let created = tpl.makeMap()
            XCTAssertNotNil(created.rootNode)
            XCTAssertEqual(created.layout, tpl.layout)
        }

        // Canvas Background persistence (3.12)
        let bg = CanvasBackground(
            colorHex: "#1E293B",
            gridStyle: .crosshatch,
            gridOpacity: 0.65,
            imageAssetFileName: "bg.png",
            imageOpacity: 0.3,
            imageMode: .tile
        )
        map.setBackground(bg)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL1b-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("L1b.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.background, bg)
        XCTAssertEqual(reloaded.nodes[b1]?.subLayout, .flowchart)
    }

    // MARK: - v1.4.0 Tests (Phase L2: Properties, Roll-Ups, Formulas, SmartRules & Power Filtering)

    func testCustomPropertiesPersistenceAndSearch() throws {
        var map = MindMapData.blank(title: "Project Budget")
        let a = map.addChild(to: map.rootID, title: "Design", preferredSide: .right)!
        let b = map.addChild(to: map.rootID, title: "Engineering", preferredSide: .right)!

        map.addProperty(TopicProperty(name: "Owner", type: .text, value: "Alice"), to: a)
        map.addProperty(TopicProperty(name: "Budget", type: .currency, value: "1250", currencySymbol: "$"), to: a)
        map.addProperty(TopicProperty(name: "Owner", type: .text, value: "Bob"), to: b)
        map.addProperty(TopicProperty(name: "Notes Code", type: .text, value: "PX-900"), to: b)

        // All property names deduplicated & sorted
        XCTAssertEqual(map.allPropertyNames(), ["Budget", "Notes Code", "Owner"])

        // Search finds by property name and value
        let hitByVal = GlobalSearchEngine.search(query: "PX-900", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(hitByVal.first?.matchField, "Property")
        XCTAssertEqual(hitByVal.first?.topicID, b)
        XCTAssertEqual(hitByVal.first?.snippet, "Notes Code: PX-900")

        // Merge preserves unique properties without overwriting existing names
        let kept = try XCTUnwrap(map.mergeNodes([a, b], into: a))
        let mergedNames = Set(map.nodes[kept]?.properties.map(\.name) ?? [])
        XCTAssertEqual(mergedNames, ["Owner", "Budget", "Notes Code"])
        XCTAssertEqual(map.nodes[kept]?.properties.first(where: { $0.name == "Owner" })?.value, "Alice")

        // Persistence round-trip
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL2Props-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("Props.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.nodes[kept]?.properties.count, 3)

        // Backward-compatible decode of legacy TopicNode without `properties`
        let legacyNodeJSON = """
        {"id":"00000000-0000-0000-0000-000000000099","title":"Legacy","childIDs":[],"isCollapsed":false}
        """
        let legacy = try JSONDecoder().decode(TopicNode.self, from: Data(legacyNodeJSON.utf8))
        XCTAssertTrue(legacy.properties.isEmpty)
    }

    func testAutoCalcParentRollUpsAndCascading() throws {
        var map = MindMapData.blank(title: "Rollup Test")
        let phase1 = map.addChild(to: map.rootID, title: "Phase 1", preferredSide: .right)!
        let phase2 = map.addChild(to: map.rootID, title: "Phase 2", preferredSide: .right)!
        let t1 = map.addChild(to: phase1, title: "Task 1")!
        let t2 = map.addChild(to: phase1, title: "Task 2")!
        let t3 = map.addChild(to: phase2, title: "Task 3")!

        map.addProperty(TopicProperty(name: "Cost", type: .currency, value: "400", currencySymbol: "$"), to: t1)
        map.addProperty(TopicProperty(name: "Cost", type: .currency, value: "600", currencySymbol: "$"), to: t2)
        map.addProperty(TopicProperty(name: "Cost", type: .currency, value: "1500", currencySymbol: "$"), to: t3)

        // Phase 1 & Phase 2 roll up direct children
        let p1Sum = TopicProperty(name: "Cost", type: .currency, rollupOp: .sum, rollupScope: .directChildren, currencySymbol: "$")
        let p1Avg = TopicProperty(name: "AvgCost", type: .currency, rollupOp: .average, rollupScope: .directChildren, rollupSourceKey: "Cost", currencySymbol: "$")
        let p1Min = TopicProperty(name: "MinCost", type: .currency, rollupOp: .min, rollupScope: .directChildren, rollupSourceKey: "Cost", currencySymbol: "$")
        let p1Max = TopicProperty(name: "MaxCost", type: .currency, rollupOp: .max, rollupScope: .directChildren, rollupSourceKey: "Cost", currencySymbol: "$")
        let p1Count = TopicProperty(name: "Items", type: .number, rollupOp: .count, rollupScope: .directChildren, rollupSourceKey: "Cost")
        map.addProperty(p1Sum, to: phase1)
        map.addProperty(p1Avg, to: phase1)
        map.addProperty(p1Min, to: phase1)
        map.addProperty(p1Max, to: phase1)
        map.addProperty(p1Count, to: phase1)

        map.addProperty(TopicProperty(name: "Cost", type: .currency, rollupOp: .sum, rollupScope: .directChildren, currencySymbol: "$"), to: phase2)

        // Root rolls up direct children (cascades cleanly without double-counting)
        let rootTotal = TopicProperty(name: "Cost", type: .currency, rollupOp: .sum, rollupScope: .directChildren, currencySymbol: "$")
        map.addProperty(rootTotal, to: map.rootID)

        let eval = FormulaEngine.evaluateAll(map: map)
        XCTAssertEqual(eval.value(nodeID: phase1, propertyName: "Cost"), .number(1000))
        XCTAssertEqual(eval.result(nodeID: phase1, propertyID: p1Sum.id)?.displayText, "$1,000")
        XCTAssertEqual(eval.value(nodeID: phase1, propertyName: "AvgCost"), .number(500))
        XCTAssertEqual(eval.value(nodeID: phase1, propertyName: "MinCost"), .number(400))
        XCTAssertEqual(eval.value(nodeID: phase1, propertyName: "MaxCost"), .number(600))
        XCTAssertEqual(eval.value(nodeID: phase1, propertyName: "Items"), .number(2))
        XCTAssertEqual(eval.value(nodeID: phase2, propertyName: "Cost"), .number(1500))
        XCTAssertEqual(eval.value(nodeID: map.rootID, propertyName: "Cost"), .number(2500))
        XCTAssertEqual(eval.result(nodeID: map.rootID, propertyID: rootTotal.id)?.displayText, "$2,500")
    }

    func testSpreadsheetFormulasAndErrorHandling() throws {
        var map = MindMapData.blank(title: "Formulas")
        let item = map.addChild(to: map.rootID, title: "Widget", preferredSide: .right)!
        let sub1 = map.addChild(to: item, title: "Sub 1")!
        let sub2 = map.addChild(to: item, title: "Sub 2")!

        map.addProperty(TopicProperty(name: "Qty", type: .number, value: "4"), to: item)
        map.addProperty(TopicProperty(name: "Price", type: .currency, value: "25.50"), to: item)
        map.addProperty(TopicProperty(name: "Total", type: .formula, formula: "=[Qty] * [Price] + 10"), to: item)
        map.addProperty(TopicProperty(name: "Tier", type: .formula, formula: "=IF([Total] > 100, \"High\", \"Low\")"), to: item)
        map.addProperty(TopicProperty(name: "DivZero", type: .formula, formula: "=[Price] / 0"), to: item)
        map.addProperty(TopicProperty(name: "ChildSum", type: .formula, formula: "=SUM(CHILDREN.[Score])"), to: item)
        map.addProperty(TopicProperty(name: "Rounded", type: .formula, formula: "=ROUND(AVG(CHILDREN.[Score]), 1)"), to: item)
        map.addProperty(TopicProperty(name: "Label", type: .formula, formula: "=CONCAT([Tier], \"-\", [ChildrenCount])"), to: item)
        map.addProperty(TopicProperty(name: "FromParent", type: .formula, formula: "=PARENT.[Qty] * 2"), to: sub1)

        map.addProperty(TopicProperty(name: "Score", type: .number, value: "10"), to: sub1)
        map.addProperty(TopicProperty(name: "Score", type: .number, value: "15"), to: sub2)

        // Circular reference test
        map.addProperty(TopicProperty(name: "A", type: .formula, formula: "=[B] + 1"), to: map.rootID)
        map.addProperty(TopicProperty(name: "B", type: .formula, formula: "=[A] + 1"), to: map.rootID)

        let eval = FormulaEngine.evaluateAll(map: map)
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "Total"), .number(112))
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "Tier"), .text("High"))
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "DivZero"), .error("#DIV/0!"))
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "ChildSum"), .number(25))
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "Rounded"), .number(12.5))
        XCTAssertEqual(eval.value(nodeID: item, propertyName: "Label"), .text("High-2"))
        XCTAssertEqual(eval.value(nodeID: sub1, propertyName: "FromParent"), .number(8))
        XCTAssertEqual(eval.value(nodeID: map.rootID, propertyName: "A"), .error("#CYCLE!"))
    }

    func testSmartRulesEvaluationPresetsAndPersistence() throws {
        var map = MindMapData.blank(title: "SmartRules Map")
        let overdue = map.addChild(to: map.rootID, title: "Late Invoice", preferredSide: .right)!
        let bigBudget = map.addChild(to: map.rootID, title: "Server Upgrade", preferredSide: .right)!
        map.setTask(TaskInfo(isDone: false, dueDate: Date(timeIntervalSinceNow: -86400)), on: [overdue])
        map.addProperty(TopicProperty(name: "Budget", type: .currency, value: "2500"), to: bigBudget)

        // Add built-in presets
        XCTAssertGreaterThanOrEqual(SmartRulesEngine.starterPresets.count, 4)
        for preset in SmartRulesEngine.starterPresets {
            map.addSmartRule(preset)
        }

        let eval = FormulaEngine.evaluateAll(map: map)
        let rulesResult = SmartRulesEngine.evaluate(map: map, evaluation: eval)

        let effOverdue = rulesResult.effectiveNode(map.nodes[overdue]!)
        XCTAssertEqual(effOverdue.style?.fillHex, "#FEE2E2")
        XCTAssertTrue(effOverdue.icons.contains("flag.red"))
        // Original node remains untouched (non-destructive)
        XCTAssertNil(map.nodes[overdue]?.style?.fillHex)

        let effBudget = rulesResult.effectiveNode(map.nodes[bigBudget]!)
        XCTAssertEqual(effBudget.style?.fillHex, "#FFEDD5")
        XCTAssertTrue(effBudget.icons.contains("warning"))

        // Permanent bake writes style & icon onto the node
        map.applySmartRulesPermanently(evaluation: eval)
        XCTAssertEqual(map.nodes[overdue]?.style?.fillHex, "#FEE2E2")
        XCTAssertTrue(map.nodes[overdue]?.icons.contains("flag.red") == true)

        // Round-trip persistence
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapRules-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("Rules.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.smartRules.count, SmartRulesEngine.starterPresets.count)
    }

    func testPowerFilteringShowFadeHideAndLayout() throws {
        var map = MindMapData.blank(title: "Filter Map")
        let parent = map.addChild(to: map.rootID, title: "Department", preferredSide: .right)!
        let match = map.addChild(to: parent, title: "Target Item")!
        let other = map.addChild(to: parent, title: "Other Item")!
        map.addTag("#urgent", to: [match])
        map.addProperty(TopicProperty(name: "Cost", type: .number, value: "500"), to: match)

        let eval = FormulaEngine.evaluateAll(map: map)
        var criteria = MapFilterCriteria()
        criteria.selectedTags = ["#urgent"]

        // Show mode keeps match + ancestors (parent & root), hides `other`
        let showRes = MapFilterEngine.evaluate(map: map, criteria: criteria, mode: .show, enabled: true, evaluation: eval)
        XCTAssertTrue(showRes.isActive)
        XCTAssertEqual(showRes.matchingIDs, [match])
        XCTAssertEqual(showRes.hiddenIDs, [other])
        XCTAssertTrue(showRes.dimmedIDs.isEmpty)

        let showLayout = LayoutEngine.computeLayout(for: map, hiddenNodeIDs: showRes.hiddenIDs)
        XCTAssertNotNil(showLayout.nodes[map.rootID])
        XCTAssertNotNil(showLayout.nodes[parent])
        XCTAssertNotNil(showLayout.nodes[match])
        XCTAssertNil(showLayout.nodes[other])

        // Fade mode keeps all visible, dims non-matches
        let fadeRes = MapFilterEngine.evaluate(map: map, criteria: criteria, mode: .fade, enabled: true, evaluation: eval)
        XCTAssertTrue(fadeRes.hiddenIDs.isEmpty)
        XCTAssertTrue(fadeRes.dimmedIDs.contains(other))
        XCTAssertFalse(fadeRes.dimmedIDs.contains(match))

        // Hide mode hides matches while protecting root
        let hideRes = MapFilterEngine.evaluate(map: map, criteria: criteria, mode: .hide, enabled: true, evaluation: eval)
        XCTAssertEqual(hideRes.hiddenIDs, [match])
        let hideLayout = LayoutEngine.computeLayout(for: map, hiddenNodeIDs: hideRes.hiddenIDs)
        XCTAssertNil(hideLayout.nodes[match])
        XCTAssertNotNil(hideLayout.nodes[other])
        XCTAssertNotNil(hideLayout.nodes[map.rootID])
    }

    // MARK: - v1.5.0 Tests (Phase L3: Task Roll-Ups, Dependencies, Critical Path, Resources, Budget & Milestones)

    func testTaskRollUpsAndMilestones() throws {
        let cal = Calendar.current
        let day0 = ProjectPlanningEngine.startOfDay(Date(timeIntervalSince1970: 1_767_225_600), calendar: cal) // 2026-01-01
        let day2 = ProjectPlanningEngine.addDays(2, to: day0, calendar: cal)
        let day3 = ProjectPlanningEngine.addDays(3, to: day0, calendar: cal)
        let day5 = ProjectPlanningEngine.addDays(5, to: day0, calendar: cal)

        var map = MindMapData.blank(title: "Project Plan")
        let phase = map.addChild(to: map.rootID, title: "Phase 1", preferredSide: .right)!
        let t1 = map.addChild(to: phase, title: "Design")!
        let t2 = map.addChild(to: phase, title: "Build")!
        let mile = map.addChild(to: phase, title: "Beta Release")!

        map.setTask(TaskInfo(isDone: true, progress: 100, startDate: day0, dueDate: day2, effortHours: 16), on: [t1])
        map.setTask(TaskInfo(isDone: false, progress: 50, startDate: day3, dueDate: day5, effortHours: 24), on: [t2])
        map.setTask(TaskInfo(isDone: false, progress: 0, startDate: day5, dueDate: day5, isMilestone: true), on: [mile])

        let plan = ProjectPlanningEngine.analyze(map: map, calendar: cal)
        let pm = try XCTUnwrap(plan.metrics(for: phase))
        XCTAssertTrue(pm.isRollupParent)
        XCTAssertEqual(pm.childTaskCount, 3)
        XCTAssertEqual(pm.completedChildTaskCount, 1)
        XCTAssertEqual(pm.effectiveStart, day0)
        XCTAssertEqual(pm.effectiveEnd, day5)
        XCTAssertEqual(pm.effectiveEffortHours, 40, accuracy: 0.01)
        XCTAssertFalse(pm.effectiveIsDone)
        // Duration-weighted: t1 (3d*100) + t2 (3d*50) + mile (weight 1*0) = 450 / 7 ≈ 64.28%
        XCTAssertEqual(pm.effectiveProgress, 450.0 / 7.0, accuracy: 0.1)
        XCTAssertEqual(plan.milestoneCount, 1)
        XCTAssertEqual(plan.completedMilestoneCount, 0)
        XCTAssertEqual(plan.metrics(for: mile)?.effectiveDurationDays, 0)

        // Legacy TaskInfo JSON without Phase L3 fields decodes cleanly
        let legacyJSON = #"{"isDone":true,"priority":1,"progress":100}"#
        let legacyTask = try JSONDecoder().decode(TaskInfo.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(legacyTask.isDone)
        XCTAssertFalse(legacyTask.isMilestone)
        XCTAssertTrue(legacyTask.assignees.isEmpty)
        XCTAssertTrue(legacyTask.dependencies.isEmpty)
    }

    func testTaskDependenciesCyclePreventionAndAutoSchedule() throws {
        let cal = Calendar.current
        let d0 = ProjectPlanningEngine.startOfDay(Date(timeIntervalSince1970: 1_767_225_600), calendar: cal)
        var map = MindMapData.blank(title: "Schedule")
        let a = map.addChild(to: map.rootID, title: "A")!
        let b = map.addChild(to: map.rootID, title: "B")!
        let c = map.addChild(to: map.rootID, title: "C")!

        map.setTask(TaskInfo(startDate: d0, dueDate: ProjectPlanningEngine.addDays(2, to: d0, calendar: cal), durationDays: 3), on: [a])
        // Deliberately overlap B with A to trigger FS violation
        map.setTask(TaskInfo(startDate: ProjectPlanningEngine.addDays(1, to: d0, calendar: cal), dueDate: ProjectPlanningEngine.addDays(2, to: d0, calendar: cal), durationDays: 2), on: [b])
        map.setTask(TaskInfo(startDate: ProjectPlanningEngine.addDays(1, to: d0, calendar: cal), dueDate: ProjectPlanningEngine.addDays(1, to: d0, calendar: cal), durationDays: 1), on: [c])

        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: a, type: .finishToStart), to: b))
        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: b, type: .finishToStart, lagDays: 1), to: c))
        // Cycle C -> A must be rejected
        XCTAssertFalse(map.addDependency(TaskDependency(predecessorID: c, type: .finishToStart), to: a))

        let beforePlan = ProjectPlanningEngine.analyze(map: map, calendar: cal)
        XCTAssertEqual(beforePlan.metrics(for: b)?.dependencyViolation, true)

        let shifted = map.autoScheduleTasks(calendar: cal)
        XCTAssertGreaterThanOrEqual(shifted, 2)

        let afterPlan = ProjectPlanningEngine.analyze(map: map, calendar: cal)
        XCTAssertEqual(afterPlan.metrics(for: b)?.effectiveStart, ProjectPlanningEngine.addDays(3, to: d0, calendar: cal))
        XCTAssertEqual(afterPlan.metrics(for: c)?.effectiveStart, ProjectPlanningEngine.addDays(6, to: d0, calendar: cal))
        XCTAssertTrue(afterPlan.dependencies.allSatisfy { !$0.isViolated })

        // Deleting A cleans up B's dangling dependency
        _ = map.deleteNodes([a])
        XCTAssertTrue(map.nodes[b]?.task?.dependencies.isEmpty == true)
    }

    func testCriticalPathMethodCalculation() throws {
        let cal = Calendar.current
        let d0 = ProjectPlanningEngine.startOfDay(Date(timeIntervalSince1970: 1_767_225_600), calendar: cal)
        var map = MindMapData.blank(title: "CPM")
        let start = map.addChild(to: map.rootID, title: "Start")!
        let longBranch = map.addChild(to: map.rootID, title: "Long Path")!
        let shortBranch = map.addChild(to: map.rootID, title: "Short Path")!
        let finish = map.addChild(to: map.rootID, title: "Finish")!

        map.setTask(TaskInfo(startDate: d0, dueDate: ProjectPlanningEngine.addDays(1, to: d0, calendar: cal)), on: [start]) // 2d
        map.setTask(TaskInfo(startDate: ProjectPlanningEngine.addDays(2, to: d0, calendar: cal), dueDate: ProjectPlanningEngine.addDays(7, to: d0, calendar: cal)), on: [longBranch]) // 6d
        map.setTask(TaskInfo(startDate: ProjectPlanningEngine.addDays(2, to: d0, calendar: cal), dueDate: ProjectPlanningEngine.addDays(3, to: d0, calendar: cal)), on: [shortBranch]) // 2d
        map.setTask(TaskInfo(startDate: ProjectPlanningEngine.addDays(8, to: d0, calendar: cal), dueDate: ProjectPlanningEngine.addDays(9, to: d0, calendar: cal)), on: [finish]) // 2d

        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: start, type: .finishToStart), to: longBranch))
        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: start, type: .finishToStart), to: shortBranch))
        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: longBranch, type: .finishToStart), to: finish))
        XCTAssertTrue(map.addDependency(TaskDependency(predecessorID: shortBranch, type: .finishToStart), to: finish))

        let plan = ProjectPlanningEngine.analyze(map: map, calendar: cal)
        XCTAssertTrue(plan.criticalPathNodeIDs.contains(start))
        XCTAssertTrue(plan.criticalPathNodeIDs.contains(longBranch))
        XCTAssertTrue(plan.criticalPathNodeIDs.contains(finish))
        XCTAssertFalse(plan.criticalPathNodeIDs.contains(shortBranch))
        XCTAssertEqual(plan.metrics(for: shortBranch)?.totalFloatDays ?? 0, 4.0, accuracy: 0.1)
    }

    func testResourceWorkloadOverAllocationAndProjectBudget() throws {
        let cal = Calendar.current
        // Monday 2026-01-05
        let mon = ProjectPlanningEngine.startOfDay(Date(timeIntervalSince1970: 1_767_571_200), calendar: cal)
        let tue = ProjectPlanningEngine.addDays(1, to: mon, calendar: cal)

        var map = MindMapData.blank(title: "Budget & Workload")
        map.addProjectResource(ProjectResource(name: "Alex", role: "Engineer", hourlyRate: 100, dailyCapacityHours: 8))
        map.updateProjectSettings(ProjectSettings(currencySymbol: "$", totalBudget: 2000, workHoursPerDay: 8, skipWeekends: true, autoRollupTasks: true, highlightCriticalPath: true))

        let t1 = map.addChild(to: map.rootID, title: "Backend")!
        let t2 = map.addChild(to: map.rootID, title: "API")!
        // Overlapping 2-day tasks: 12h + 10h = 22h over 2 days = 11h/day > 8h/day capacity
        map.setTask(TaskInfo(startDate: mon, dueDate: tue, effortHours: 12, assignees: ["Alex"], fixedCost: 300, budget: 1600), on: [t1])
        map.setTask(TaskInfo(startDate: mon, dueDate: tue, effortHours: 10, assignees: ["Alex"], fixedCost: 100, budget: 800), on: [t2])

        let plan = ProjectPlanningEngine.analyze(map: map, calendar: cal)
        let alex = try XCTUnwrap(plan.resources.first { $0.name == "Alex" })
        XCTAssertEqual(alex.totalEffortHours, 22, accuracy: 0.01)
        XCTAssertEqual(alex.totalLaborCost, 2200, accuracy: 0.01)
        XCTAssertTrue(alex.isOverallocated)
        XCTAssertGreaterThan(alex.peakDailyHours, 8.0)

        XCTAssertEqual(plan.totalPlannedCost, 2600, accuracy: 0.01) // 2200 labor + 400 fixed
        XCTAssertEqual(plan.totalBudget, 2000)
        XCTAssertEqual(plan.metrics(for: t2)?.isOverBudget, true) // 1000 labor + 100 fixed > 800 budget

        // Assignee search hit
        let hits = GlobalSearchEngine.search(query: "Alex", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(hits.first?.matchField, "Assignee")

        // Round-trip persistence
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL3-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pkgURL = tempDir.appendingPathComponent("L3.pilotmap", isDirectory: true)
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.projectResources.count, 1)
        XCTAssertEqual(reloaded.projectSettings.totalBudget, 2000)
        XCTAssertEqual(reloaded.nodes[t1]?.task?.assignees, ["Alex"])
    }

    // MARK: - v1.6.0 Tests (Phase L4: Offline Previews, Outline/Office/HTML5 Exports & Sanitized Share)

    func testOfflinePreviewSnapshotStorageAndPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL4Snap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, created) = try MapPackageStore.createNewMap(named: "Snapshots", in: tempDir)
        var map = created
        let nodeID = map.addChild(to: map.rootID, title: "USB Contract")!
        var att = TopicAttachment(
            kind: .document,
            storageMode: .linked,
            displayName: "contract.txt",
            externalPath: "/Volumes/OfflineUSB/contract.txt",
            volumeName: "OfflineUSB",
            volumeKind: .usb
        )
        let rel = try MapPackageStore.savePreviewSnapshot(
            data: Data("Offline snapshot body".utf8),
            fileExtension: "txt",
            attachmentID: att.id,
            in: pkgURL
        )
        att.cachedPreviewRelativePath = rel
        att.cachedPreviewCapturedAt = Date()
        map.addAttachment(att, to: nodeID)

        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        let loadedAtt = try XCTUnwrap(reloaded.nodes[nodeID]?.attachments.first)
        XCTAssertEqual(loadedAtt.cachedPreviewRelativePath, rel)
        XCTAssertNotNil(loadedAtt.cachedPreviewCapturedAt)

        let snapURL = MapPackageStore.resolvePreviewSnapshot(relativePath: rel, in: pkgURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapURL.path))
        XCTAssertEqual(try String(contentsOf: snapURL, encoding: .utf8), "Offline snapshot body")
    }

    func testOutlineExportersMarkdownPlainTextAndOPML() throws {
        var map = MindMapData.blank(title: "Product Roadmap")
        let b1 = map.addChild(to: map.rootID, title: "Phase 1")!
        let t1 = map.addChild(to: b1, title: "Ship MVP")!
        map.addTag("#launch", to: [t1])
        map.setNotes("Remember QA pass & sign-off <final>.", on: t1)
        map.setTask(TaskInfo(isDone: true, progress: 100), on: [t1])
        map.addProperty(TopicProperty(name: "Budget", type: .currency, value: "1500"), to: t1)

        let eval = FormulaEngine.evaluateAll(map: map)
        let md = OutlineExporter.exportMarkdown(map: map, evaluation: eval)
        XCTAssertTrue(md.contains("# Product Roadmap"))
        XCTAssertTrue(md.contains("## Phase 1"))
        XCTAssertTrue(md.contains("[x] Ship MVP #launch"))
        XCTAssertTrue(md.contains("**Budget:** $1,500"))

        let txt = OutlineExporter.exportPlainText(map: map, evaluation: eval)
        XCTAssertTrue(txt.contains("Product Roadmap"))
        XCTAssertTrue(txt.contains("[x] Ship MVP #launch"))

        let opml = OutlineExporter.exportOPML(map: map, evaluation: eval)
        XCTAssertTrue(opml.contains("<opml version=\"2.0\">"))
        XCTAssertTrue(opml.contains("_complete=\"true\""))
        XCTAssertTrue(opml.contains("&amp;"))
        XCTAssertTrue(opml.contains("&lt;final&gt;"))
    }

    func testOfficeExportersDocxAndPptx() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapL4Office-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        var map = MindMapData.blank(title: "Quarterly Review")
        let b1 = map.addChild(to: map.rootID, title: "Revenue")!
        let c1 = map.addChild(to: b1, title: "Q4 Target Hit")!
        map.setNotes("Strong renewal rate across enterprise accounts.", on: c1)
        map.addProperty(TopicProperty(name: "Amount", type: .currency, value: "250000"), to: c1)
        let eval = FormulaEngine.evaluateAll(map: map)

        let docxURL = tempDir.appendingPathComponent("Review.docx")
        try OfficeExporter.exportDocx(map: map, evaluation: eval, to: docxURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: docxURL.path))
        // Verify valid docx XML round-trip with existing OfficeDocumentCodec
        let parsedDocx = try OfficeDocumentCodec.loadDocx(from: docxURL)
        XCTAssertTrue(parsedDocx.paragraphs.contains { $0.text.contains("Quarterly Review") })
        XCTAssertTrue(parsedDocx.paragraphs.contains { $0.text.contains("Q4 Target Hit") })

        let pptxURL = tempDir.appendingPathComponent("Review.pptx")
        try OfficeExporter.exportPptx(map: map, evaluation: eval, to: pptxURL)
        let pptxSize = (try FileManager.default.attributesOfItem(atPath: pptxURL.path)[.size] as? Int64) ?? 0
        XCTAssertGreaterThan(pptxSize, 1500)
    }

    func testInteractiveHTML5Exporter() throws {
        var map = MindMapData.blank(title: "HTML5 Demo")
        let child = map.addChild(to: map.rootID, title: "Interactive Node")!
        map.setNotes("Searchable note payload", on: child)
        let layout = LayoutEngine.computeLayout(for: map)
        let html = HTML5Exporter.exportInteractiveHTML(map: map, layout: layout, theme: .classic)
        XCTAssertTrue(html.contains("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<svg"))
        XCTAssertTrue(html.contains("Interactive Node"))
        XCTAssertTrue(html.contains("Searchable note payload"))
        XCTAssertFalse(html.contains("https://cdn"))
    }

    func testPrivateSanitizedExportStrippingAndRedaction() throws {
        var map = MindMapData.blank(title: "Client Plan")
        let pub = map.addChild(to: map.rootID, title: "Contact alice@example.com or 555-867-5309")!
        let priv = map.addChild(to: map.rootID, title: "Internal Pricing")!
        map.addTag("#confidential", to: [priv])
        map.addEmail(EmbeddedEmailRef(conversationKey: "k1", subject: "Secret Thread"), to: pub)
        map.addAttachment(TopicAttachment(displayName: "private.pdf"), to: pub)
        map.setTask(TaskInfo(fixedCost: 500, budget: 1000, actualCost: 450), on: [pub])
        map.projectSettings.totalBudget = 5000

        var opts = SanitizeOptions()
        opts.stripCostsAndBudget = true
        let (clean, summary) = MapSanitizer.sanitize(map, options: opts)

        XCTAssertEqual(summary.removedBranches, 1)
        XCTAssertEqual(summary.removedEmails, 1)
        XCTAssertEqual(summary.removedAttachments, 1)
        XCTAssertEqual(summary.redactedStrings, 2)
        XCTAssertNil(clean.nodes[priv])
        XCTAssertNotNil(clean.nodes[pub])
        XCTAssertTrue(clean.nodes[pub]?.emails.isEmpty == true)
        XCTAssertTrue(clean.nodes[pub]?.attachments.isEmpty == true)
        XCTAssertNil(clean.nodes[pub]?.task?.fixedCost)
        XCTAssertNil(clean.projectSettings.totalBudget)
        XCTAssertTrue(clean.nodes[pub]?.title.contains("[email redacted]") == true)
        XCTAssertTrue(clean.nodes[pub]?.title.contains("[phone redacted]") == true)
        // Original map untouched
        XCTAssertNotNil(map.nodes[priv])
        XCTAssertEqual(map.nodes[pub]?.emails.count, 1)
    }

    // MARK: - Phase L5: Dropbox Sync, Backups, Deep Links & Share Sheet

    func testSnapshotBackupCreationListingPruningAndRestore() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapBackupTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (mapURL, original) = try MapPackageStore.createNewMap(named: "Backup Plan", in: tempDir)
        let firstBackup = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "initial", maxKeep: 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstBackup.url.path))

        // Mutate map and verify pruning beyond maxKeep
        var modified = original
        modified.title = "Changed Plan"
        modified.addChild(to: modified.rootID, title: "Extra Topic")
        try MapPackageStore.save(modified, to: mapURL)
        _ = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "edit-1", maxKeep: 5)
        _ = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "edit-2", maxKeep: 5)
        _ = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "edit-3", maxKeep: 5)

        // Restore firstBackup before testing pruning
        let restored = try MapPackageStore.restoreSnapshotBackup(firstBackup, into: mapURL)
        XCTAssertEqual(restored.title, "Backup Plan")
        XCTAssertEqual(restored.nodes.count, original.nodes.count)

        let reloaded = try MapPackageStore.load(from: mapURL)
        XCTAssertEqual(reloaded.title, "Backup Plan")
        XCTAssertEqual(reloaded.syncRevision, 1)

        // Now prune to 3 most recent backups
        _ = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "prune-check", maxKeep: 3)
        let listed = MapPackageStore.listSnapshotBackups(in: mapURL)
        XCTAssertEqual(listed.count, 3)

        // Conflict copy preserves distinct UUID and title suffix
        let conflictURL = try MapPackageStore.createConflictCopy(of: mapURL, sourceDeviceName: "Erik's iPhone", in: tempDir)
        let conflictMap = try MapPackageStore.load(from: conflictURL)
        XCTAssertNotEqual(conflictMap.id, original.id)
        XCTAssertTrue(conflictMap.title.contains("Conflict from Erik's iPhone"))
    }

    func testSyncPlannerUploadsDownloadsAndConflictCopyPreservation() throws {
        let now = Date()
        let earlier = now.addingTimeInterval(-600)
        let idUpload = UUID()
        let idDownloadNew = UUID()
        let idDownloadUpdate = UUID()
        let idConflict = UUID()

        let localUpload = MapSyncManifest(
            mapID: idUpload, title: "Local New", syncRevision: 1, modifiedAt: now,
            deviceID: "mac", deviceName: "Mac", mapJSONHash: "h1", files: []
        )
        let remoteDownloadNew = MapSyncManifest(
            mapID: idDownloadNew, title: "Remote New", syncRevision: 1, modifiedAt: now,
            deviceID: "ios", deviceName: "iPhone", mapJSONHash: "h2", files: []
        )
        let localStale = MapSyncManifest(
            mapID: idDownloadUpdate, title: "Shared", syncRevision: 1, modifiedAt: earlier,
            deviceID: "mac", deviceName: "Mac", mapJSONHash: "base", files: []
        )
        let remoteNewer = MapSyncManifest(
            mapID: idDownloadUpdate, title: "Shared", syncRevision: 2, modifiedAt: now,
            deviceID: "ios", deviceName: "iPhone", mapJSONHash: "remote-v2", files: []
        )
        let localConflict = MapSyncManifest(
            mapID: idConflict, title: "Both Edited", syncRevision: 2, modifiedAt: earlier,
            deviceID: "mac", deviceName: "Mac", mapJSONHash: "local-v2", files: []
        )
        let remoteConflict = MapSyncManifest(
            mapID: idConflict, title: "Both Edited", syncRevision: 2, modifiedAt: now,
            deviceID: "ios", deviceName: "iPhone", mapJSONHash: "remote-v2", files: []
        )

        let ledger = MapSyncLedger(entries: [
            idDownloadUpdate.uuidString: MapSyncLedgerEntry(lastSyncedMapHash: "base", lastSyncedRevision: 1),
            idConflict.uuidString: MapSyncLedgerEntry(lastSyncedMapHash: "base", lastSyncedRevision: 1)
        ])

        let actions = MapSyncPlanner.plan(
            localMaps: [localUpload, localStale, localConflict],
            remoteManifests: [remoteDownloadNew, remoteNewer, remoteConflict],
            ledger: ledger
        )
        let byID = Dictionary(uniqueKeysWithValues: actions.map { ($0.mapID, $0.kind) })
        XCTAssertEqual(byID[idUpload], .uploadNewMap)
        XCTAssertEqual(byID[idDownloadNew], .downloadNewMap)
        XCTAssertEqual(byID[idDownloadUpdate], .downloadUpdate)
        XCTAssertEqual(byID[idConflict], .resolveConflict(winner: .remote))
    }

    func testSyncManifestHashingAndIncrementalFileDiff() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapManifestTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (mapURL, _) = try MapPackageStore.createNewMap(named: "Sync Assets", in: tempDir)
        let fileA = tempDir.appendingPathComponent("a.txt")
        let fileB = tempDir.appendingPathComponent("b.txt")
        try Data("alpha".utf8).write(to: fileA)
        try Data("beta".utf8).write(to: fileB)
        let (relA, _) = try MapPackageStore.embedFile(from: fileA, in: mapURL)
        let (relB, _) = try MapPackageStore.embedFile(from: fileB, in: mapURL)

        // Create a backup file — must NOT appear in synced manifest files
        _ = try MapPackageStore.createSnapshotBackup(of: mapURL, reason: "manual")

        let localManifest = try MapSyncPlanner.buildManifest(for: mapURL, deviceID: "mac", deviceName: "MacBook")
        XCTAssertEqual(localManifest.files.count, 2)
        XCTAssertTrue(localManifest.files.contains(where: { $0.relativePath == relA }))
        XCTAssertTrue(localManifest.files.contains(where: { $0.relativePath == relB }))
        XCTAssertFalse(localManifest.files.contains(where: { $0.relativePath.hasPrefix("backups/") }))

        // Suppose relA is unchanged, relB changed locally
        let unchangedA = localManifest.files.first(where: { $0.relativePath == relA })!
        let oldB = MapSyncFileEntry(relativePath: relB, sha256: "oldhash", size: 4, modifiedAt: Date())
        let remoteManifest = MapSyncManifest(
            mapID: localManifest.mapID,
            title: localManifest.title,
            syncRevision: 1,
            modifiedAt: localManifest.modifiedAt,
            deviceID: "ios",
            deviceName: "iPhone",
            mapJSONHash: localManifest.mapJSONHash,
            files: [unchangedA, oldB]
        )
        let ledgerEntry = MapSyncLedgerEntry(
            lastSyncedMapHash: localManifest.mapJSONHash,
            lastSyncedRevision: 1,
            fileHashes: [relA: unchangedA.sha256, relB: "oldhash"]
        )
        let diff = MapSyncPlanner.fileDiff(local: localManifest, remote: remoteManifest, ledger: ledgerEntry)
        XCTAssertEqual(diff.toUpload, [relB])
        XCTAssertTrue(diff.toDownload.isEmpty)
    }

    func testPilotPhoneDeepLinkURLConstruction() {
        let emailURL = PilotPhoneDeepLink.emailURL(
            account: "alice@example.com",
            conversationKey: "conv-123",
            subject: "Quarterly Report",
            messageIDHeader: "<abc@example.com>"
        )
        XCTAssertNotNil(emailURL)
        XCTAssertEqual(emailURL?.scheme, "pilotmail")
        XCTAssertEqual(emailURL?.host, "open-email")
        let comps = URLComponents(url: emailURL!, resolvingAgainstBaseURL: false)
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "key" })?.value, "conv-123")
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "messageID" })?.value, "<abc@example.com>")

        let todoID = UUID()
        let todoURL = PilotPhoneDeepLink.todoURL(id: todoID)
        XCTAssertEqual(todoURL?.scheme, "pilotmail")
        XCTAssertEqual(todoURL?.host, "open-todo")
        XCTAssertTrue(todoURL?.absoluteString.contains(todoID.uuidString) == true)

        XCTAssertEqual(PilotPhoneDeepLink.calendarURL()?.absoluteString, "pilotmail://open-calendar")
    }

    func testShareCaptureInboxIngestionIntoMap() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapShareTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (mapURL, map) = try MapPackageStore.createNewMap(named: "Inbox Map", in: tempDir)
        let item = MapPackageStore.ShareCaptureItem(
            title: "Check out SwiftUI #ios",
            notes: "Shared from Safari",
            linkURL: "https://developer.apple.com/xcode/swiftui/",
            asTask: true,
            targetMapID: map.id,
            attachmentFileName: "snippet.txt",
            attachmentBase64: Data("hello share".utf8).base64EncodedString(),
            isImage: false
        )
        let queuedURL = try MapPackageStore.enqueueShareCapture(item, in: tempDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: queuedURL.path))

        let modifiedIDs = MapPackageStore.ingestPendingShareCaptures(in: tempDir)
        XCTAssertEqual(modifiedIDs, [map.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: queuedURL.path))

        let reloaded = try MapPackageStore.load(from: mapURL)
        let captured = reloaded.nodes.values.first(where: { $0.title == "Check out SwiftUI" })
        XCTAssertNotNil(captured)
        XCTAssertEqual(captured?.tags, ["#ios"])
        XCTAssertEqual(captured?.notesMarkdown, "Shared from Safari")
        XCTAssertNotNil(captured?.task)
        XCTAssertEqual(captured?.links.count, 1)
        XCTAssertEqual(captured?.attachments.count, 1)
        XCTAssertEqual(captured?.attachments.first?.storageMode, .embedded)
    }

    func testPinchZoomKeepsAnchorPointFixed() {
        let viewport = Size2D(width: 390, height: 760)
        let anchor = Point2D(x: 310, y: 185)
        let startScale = 0.85
        let startOffset = Point2D(x: -40, y: 25)

        // Canvas coordinate under anchor before zoom
        let canvasBefore = Point2D(
            x: (anchor.x - viewport.width / 2.0 - startOffset.x) / startScale,
            y: (anchor.y - viewport.height / 2.0 - startOffset.y) / startScale
        )

        // Zoom in around off-center anchor
        let zoomedIn = CanvasViewportMath.zoomAroundAnchor(
            anchor: anchor,
            viewportSize: viewport,
            currentScale: startScale,
            currentOffset: startOffset,
            scaleFactor: 1.8
        )
        let canvasAfterIn = Point2D(
            x: (anchor.x - viewport.width / 2.0 - zoomedIn.offset.x) / zoomedIn.scale,
            y: (anchor.y - viewport.height / 2.0 - zoomedIn.offset.y) / zoomedIn.scale
        )
        XCTAssertEqual(canvasAfterIn.x, canvasBefore.x, accuracy: 1e-6)
        XCTAssertEqual(canvasAfterIn.y, canvasBefore.y, accuracy: 1e-6)

        // Zoom out around same anchor
        let zoomedOut = CanvasViewportMath.zoomAroundAnchor(
            anchor: anchor,
            viewportSize: viewport,
            currentScale: zoomedIn.scale,
            currentOffset: zoomedIn.offset,
            scaleFactor: 0.45
        )
        let canvasAfterOut = Point2D(
            x: (anchor.x - viewport.width / 2.0 - zoomedOut.offset.x) / zoomedOut.scale,
            y: (anchor.y - viewport.height / 2.0 - zoomedOut.offset.y) / zoomedOut.scale
        )
        XCTAssertEqual(canvasAfterOut.x, canvasBefore.x, accuracy: 1e-6)
        XCTAssertEqual(canvasAfterOut.y, canvasBefore.y, accuracy: 1e-6)

        // Clamping respects minScale and maxScale
        let clampedHigh = CanvasViewportMath.zoomAroundAnchor(
            anchor: anchor,
            viewportSize: viewport,
            currentScale: 3.0,
            currentOffset: .zero,
            scaleFactor: 5.0
        )
        XCTAssertEqual(clampedHigh.scale, 3.5, accuracy: 1e-6)

        let clampedLow = CanvasViewportMath.zoomAroundAnchor(
            anchor: anchor,
            viewportSize: viewport,
            currentScale: 0.4,
            currentOffset: .zero,
            scaleFactor: 0.1
        )
        XCTAssertEqual(clampedLow.scale, 0.25, accuracy: 1e-6)
    }

    // MARK: - v1.7.2 Tests (Strikethrough Formatting & Task Auto-Sync Flag)

    func testStrikethroughStylePersistenceSmartRulesAndExports() throws {
        var style = TopicStyle()
        XCTAssertTrue(style.isEmpty)
        style.isStrikethrough = true
        XCTAssertFalse(style.isEmpty)

        // Round-trip encode/decode
        let encoded = try JSONEncoder().encode(style)
        let decoded = try JSONDecoder().decode(TopicStyle.self, from: encoded)
        XCTAssertEqual(decoded.isStrikethrough, true)

        // Legacy JSON without isStrikethrough decodes as nil
        let legacyJSON = #"{"isBold":true,"isItalic":false}"#
        let legacy = try JSONDecoder().decode(TopicStyle.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.isStrikethrough)
        XCTAssertEqual(legacy.isBold, true)

        // SmartRulesResult.effectiveNode merges isStrikethrough
        var map = MindMapData.blank(title: "Strike Test")
        let child = map.addChild(to: map.rootID, title: "Crossed Out")!
        let ruleResult = SmartRulesResult(
            styleOverrides: [child: TopicStyle(isStrikethrough: true)],
            addedIcons: [:],
            addedTags: [:],
            matchedRuleIDsByNode: [:],
            matchedNodeIDsByRule: [:]
        )
        let eff = ruleResult.effectiveNode(map.nodes[child]!)
        XCTAssertEqual(eff.style?.isStrikethrough, true)
        XCTAssertNil(map.nodes[child]?.style?.isStrikethrough)

        // SVG & HTML5 export emit strikethrough
        map.updateStyle(for: [child]) { $0.isStrikethrough = true }
        let layout = LayoutEngine.computeLayout(for: map)
        let theme = MapTheme.classic
        let svg = SVGExporter.export(map: map, layout: layout, theme: theme)
        XCTAssertTrue(svg.contains(#"text-decoration="line-through""#))

        let html = HTML5Exporter.exportInteractiveHTML(map: map, layout: layout, theme: theme)
        XCTAssertTrue(html.contains(#"text-decoration="line-through""#))
        XCTAssertTrue(html.contains(#""isStrikethrough":true"#))
    }

    func testTaskInfoSyncWithPilotMailFlagCompatibility() throws {
        // Round-trip true, false, and nil
        for flag in [Bool?.some(true), Bool?.some(false), nil] {
            let task = TaskInfo(isDone: false, progress: 25, syncWithPilotMail: flag)
            let data = try JSONEncoder().encode(task)
            let decoded = try JSONDecoder().decode(TaskInfo.self, from: data)
            XCTAssertEqual(decoded.syncWithPilotMail, flag)
        }

        // Legacy TaskInfo JSON without syncWithPilotMail decodes cleanly as nil
        let legacyJSON = #"{"isDone":false,"progress":50,"pilotMailTodoID":"abc-123"}"#
        let legacy = try JSONDecoder().decode(TaskInfo.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.syncWithPilotMail)
        XCTAssertEqual(legacy.pilotMailTodoID, "abc-123")
    }

    // MARK: - Wave 1 Hardening Regression Tests

    func testSafeSubpathURLBlocksPathTraversal() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapSafePath-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let ok = try MapPackageStore.safeSubpathURL(relativePath: "emails/abc.json", inside: base)
        XCTAssertTrue(ok.path.hasPrefix(base.standardizedFileURL.path + "/"))

        for bad in ["../secret.txt", "emails/../../secret.txt", "/etc/passwd", "files\\evil", "files/a\0b", "", "."] {
            XCTAssertThrowsError(try MapPackageStore.safeSubpathURL(relativePath: bad, inside: base), "Expected traversal error for \(bad)")
        }

        XCTAssertThrowsError(try MapPackageStore.loadEmailSnapshot(relativePath: "../../etc/passwd", in: base))
    }

    func testHTML5ExporterPreventsScriptAndJavascriptXSS() {
        var map = MindMapData.blank(title: "XSS Test")
        let child = map.addChild(to: map.rootID, title: "</SCRIPT><script>alert(1)</script>")!
        map.addLink(TopicLink(title: "Evil", urlString: "javascript:alert(1)", kind: .web), to: child)
        map.addLink(TopicLink(title: "Good", urlString: "https://example.com", kind: .web), to: child)
        let layout = LayoutEngine.computeLayout(for: map)
        let html = HTML5Exporter.exportInteractiveHTML(map: map, layout: layout, theme: .classic)
        XCTAssertFalse(html.contains("</SCRIPT><script>"))
        XCTAssertTrue(html.contains("function isSafeURL"))
        XCTAssertTrue(html.contains("noopener noreferrer"))
    }

    func testGlobalSearchSnippetUnicodeSafety() {
        var map = MindMapData.blank(title: "Unicode Search")
        let child = map.addChild(to: map.rootID, title: "Notes Topic")!
        map.setNotes("Trip to İSTANBUL and Straße / ẞ test notes with extra context padding around the word.", on: child)
        let hits1 = GlobalSearchEngine.search(query: "istanbul", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertEqual(hits1.count, 1)
        let hits2 = GlobalSearchEngine.search(query: "ss", activeMap: map, activeURL: nil, libraryEntries: [])
        XCTAssertFalse(hits2.isEmpty)
    }

    func testFormulaOverflowAndLeadingDecimals() {
        var map = MindMapData.blank(title: "Formula Edge Cases")
        map.addProperty(TopicProperty(name: "Huge", type: .formula, formula: "=10^20"), to: map.rootID)
        map.addProperty(TopicProperty(name: "Frac", type: .formula, formula: "=.5 + .25"), to: map.rootID)
        let eval = FormulaEngine.evaluateAll(map: map)
        XCTAssertEqual(eval.value(nodeID: map.rootID, propertyName: "Frac"), .number(0.75))
        let hugeDisplay = eval.result(nodeID: map.rootID, propertyID: map.nodes[map.rootID]!.properties[0].id)?.displayText ?? ""
        XCTAssertFalse(hugeDisplay.isEmpty)
        XCTAssertNotEqual(hugeDisplay, "#NUM!")
        XCTAssertFalse(FormulaEngine.formatCurrency(1e20, symbol: "$").isEmpty)
    }

    func testDropboxArgHeaderEmojiAndSyncPlannerEdgeCases() throws {
        // Emoji encodes as valid JSON UTF-16 surrogate pair
        let header = DropboxClient.argHeader(["path": "/maps/🚀.pilotmap"])
        XCTAssertTrue(header.contains(#"\ud83d\ude80"#))
        let parsed = try JSONSerialization.jsonObject(with: Data(header.utf8)) as? [String: String]
        XCTAssertEqual(parsed?["path"], "/maps/🚀.pilotmap")

        // Duplicate mapIDs never crash planner
        let sharedID = UUID()
        let m1 = MapSyncManifest(mapID: sharedID, title: "Old", syncRevision: 1, modifiedAt: Date(timeIntervalSince1970: 10), deviceID: "a", deviceName: "A", mapJSONHash: "h1")
        let m2 = MapSyncManifest(mapID: sharedID, title: "New", syncRevision: 2, modifiedAt: Date(timeIntervalSince1970: 20), deviceID: "a", deviceName: "A", mapJSONHash: "h2")
        let actions = MapSyncPlanner.plan(localMaps: [m1, m2], remoteManifests: [], ledger: MapSyncLedger())
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(actions[0].title, "New")

        // Deletion tombstone plans .deleteRemote
        var ledger = MapSyncLedger()
        ledger[sharedID] = MapSyncLedgerEntry(lastSyncedMapHash: "h2", lastSyncedRevision: 2, deletedAt: Date())
        let delActions = MapSyncPlanner.plan(localMaps: [], remoteManifests: [m2], ledger: ledger)
        XCTAssertEqual(delActions.first?.kind, .deleteRemote)
    }

    func testMapSanitizerPreservesDatesAndScrubsExtendedFields() {
        var map = MindMapData.blank(title: "Call (415) 555-1234 on 2026-12-30")
        map.lastEditedByDeviceName = "Erik's MacBook"
        let child = map.addChild(to: map.rootID, title: "Deadline 2026-12-30 reach alice@example.com")!
        map.addProperty(TopicProperty(name: "Contact", type: .text, value: "bob@example.com"), to: child)
        map.addTag("#tel-415-555-9999", to: [child])

        let sanitized = MapSanitizer.sanitize(map, options: SanitizeOptions(redactEmailsAndPhones: true)).map
        XCTAssertTrue(sanitized.title.contains("2026-12-30"))
        XCTAssertTrue(sanitized.title.contains("[phone redacted]"))
        XCTAssertNil(sanitized.lastEditedByDeviceName)
        let n = sanitized.nodes[child]!
        XCTAssertTrue(n.title.contains("2026-12-30"))
        XCTAssertTrue(n.title.contains("[email redacted]"))
        XCTAssertEqual(n.properties.first?.value, "[email redacted]")
    }

    func testStreamedShareCaptureAndSingleFallbackMap() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapStreamShare-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let attDir = MapPackageStore.shareInboxAttachmentsURL(in: tempDir)
        try FileManager.default.createDirectory(at: attDir, withIntermediateDirectories: true)
        let stagedFile = attDir.appendingPathComponent("sample.txt")
        try Data("streamed content".utf8).write(to: stagedFile)

        let item1 = MapPackageStore.ShareCaptureItem(
            title: "First item",
            attachmentFileName: "sample.txt",
            stagedAttachmentRelativePath: "attachments/sample.txt",
            isImage: false
        )
        let item2 = MapPackageStore.ShareCaptureItem(title: "Second item")
        try MapPackageStore.enqueueShareCapture(item1, in: tempDir)
        try MapPackageStore.enqueueShareCapture(item2, in: tempDir)

        let modified = MapPackageStore.ingestPendingShareCaptures(in: tempDir)
        XCTAssertEqual(modified.count, 1)
        let maps = MapPackageStore.listMaps(in: tempDir)
        XCTAssertEqual(maps.count, 1)
        let loaded = try MapPackageStore.load(from: maps[0].url)
        let firstNode = try XCTUnwrap(loaded.nodes.values.first { $0.title == "First item" })
        XCTAssertEqual(firstNode.attachments.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedFile.path))
    }

    func testDeepFloatingSubtreeLayoutAndMergeCleanupAndMultiLevelCriticalPath() throws {
        // 25-level deep floating tree must finish quickly (memoized height)
        var map = MindMapData.blank(title: "Deep Float")
        var cur = map.addFloatingTopic(at: Point2D(x: 200, y: 0), title: "F0")
        for i in 1...25 {
            cur = map.addChild(to: cur, title: "F\(i)")!
        }
        let start = Date()
        let layout = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(layout.nodes.count, 27)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)

        // Merge cleans dangling dependencies
        var m2 = MindMapData.blank(title: "Merge Clean")
        let a = m2.addChild(to: m2.rootID, title: "A")!
        let b = m2.addChild(to: m2.rootID, title: "B")!
        let c = m2.addChild(to: m2.rootID, title: "C")!
        m2.setTask(TaskInfo(isDone: false), on: [a, b, c])
        XCTAssertTrue(m2.addDependency(TaskDependency(predecessorID: b), to: c))
        _ = m2.mergeNodes([a, b], into: a)
        XCTAssertTrue(m2.nodes[c]?.task?.dependencies.isEmpty == true)

        // 3-level ancestor critical path propagation
        let cal = Calendar.current
        let d0 = ProjectPlanningEngine.startOfDay(Date(timeIntervalSince1970: 1_767_225_600), calendar: cal)
        var m3 = MindMapData.blank(title: "Crit Ancestor")
        let top = m3.addChild(to: m3.rootID, title: "Top")!
        let mid = m3.addChild(to: top, title: "Mid")!
        let leaf = m3.addChild(to: mid, title: "Leaf")!
        m3.setTask(TaskInfo(startDate: d0, dueDate: ProjectPlanningEngine.addDays(4, to: d0, calendar: cal)), on: [leaf])
        let plan = ProjectPlanningEngine.analyze(map: m3, calendar: cal)
        XCTAssertEqual(plan.metrics(for: leaf)?.isCritical, true)
        XCTAssertEqual(plan.metrics(for: mid)?.isCritical, true)
        XCTAssertEqual(plan.metrics(for: top)?.isCritical, true)
    }

    // MARK: - Wave 2 Tests (UndoHistory Coalescing & Future Stack Cap)

    func testUndoHistoryCoalescesWithinWindowAndSeparatesOutsideOrDifferentKeys() {
        var history = UndoHistory<String>(maxSteps: 10)
        let t0 = Date(timeIntervalSince1970: 1_000)

        // First edit records "v0" with coalesceKey "notes|1"
        history.record(previousState: "v0", label: "Edit Notes", coalesceKey: "notes|1", coalesceWindow: 0.65, now: t0)
        // Second edit 0.3s later with same key must coalesce, preserving "v0"
        history.record(previousState: "v1", label: "Edit Notes", coalesceKey: "notes|1", coalesceWindow: 0.65, now: t0.addingTimeInterval(0.30))
        XCTAssertEqual(history.past.count, 1)
        XCTAssertEqual(history.past.first?.state, "v0")

        // Edit 0.5s after the previous (still within 0.65s window of last) also coalesces
        history.record(previousState: "v2", label: "Edit Notes", coalesceKey: "notes|1", coalesceWindow: 0.65, now: t0.addingTimeInterval(0.80))
        XCTAssertEqual(history.past.count, 1)
        XCTAssertEqual(history.past.first?.state, "v0")

        // Edit outside the 0.65s window creates a new undo step
        history.record(previousState: "v3", label: "Edit Notes", coalesceKey: "notes|1", coalesceWindow: 0.65, now: t0.addingTimeInterval(2.00))
        XCTAssertEqual(history.past.count, 2)
        XCTAssertEqual(history.past.last?.state, "v3")

        // Different key within window creates a new undo step
        history.record(previousState: "v4", label: "Change Style", coalesceKey: "style|1", coalesceWindow: 0.65, now: t0.addingTimeInterval(2.10))
        XCTAssertEqual(history.past.count, 3)

        // Undo sequence returns v4, v3, v0
        XCTAssertEqual(history.undo(current: "v5")?.state, "v4")
        XCTAssertEqual(history.undo(current: "v4")?.state, "v3")
        XCTAssertEqual(history.undo(current: "v3")?.state, "v0")
        XCTAssertNil(history.undo(current: "v0"))
    }

    func testUndoHistoryCapsFutureStackAtMaxSteps() {
        var history = UndoHistory<Int>(maxSteps: 3)
        history.record(previousState: 0, label: "Step 1")
        history.record(previousState: 1, label: "Step 2")
        history.record(previousState: 2, label: "Step 3")
        history.record(previousState: 3, label: "Step 4")
        XCTAssertEqual(history.past.count, 3)

        _ = history.undo(current: 4)
        _ = history.undo(current: 3)
        _ = history.undo(current: 2)
        XCTAssertEqual(history.future.count, 3)
        XCTAssertEqual(history.future.last?.state, 2)

        // Record new action clears future
        history.record(previousState: 1, label: "Branch")
        XCTAssertTrue(history.future.isEmpty)
    }

    // MARK: - Wave 3 Tests (Mocked Dropbox Retry & Diagnostics Ring Buffer)

    func testDropboxClientRetries429And500WithURLProtocol() async throws {
        final class RetryMockURLProtocol: URLProtocol, @unchecked Sendable {
            nonisolated(unsafe) static var responses: [(Int, [String: String], Data)] = []
            nonisolated(unsafe) static var callCount: Int = 0
            private static let lock = NSLock()

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

            override func startLoading() {
                let (status, headers, body): (Int, [String: String], Data) = Self.lock.withLock {
                    Self.callCount += 1
                    if Self.responses.isEmpty {
                        return (500, [:], Data())
                    }
                    return Self.responses.removeFirst()
                }
                guard let url = request.url ?? URL(string: "https://api.dropboxapi.com/2/files/list_folder"),
                      let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }

            override func stopLoading() {}
        }

        let okJSON = Data(#"{"entries":[{"tag":"file",".tag":"file","name":"map.json","path_lower":"/map.json","path_display":"/map.json","rev":"r1"}],"cursor":"c","has_more":false}"#.utf8)
        RetryMockURLProtocol.callCount = 0
        RetryMockURLProtocol.responses = [
            (429, ["Retry-After": "0"], Data()),
            (500, [:], Data()),
            (200, ["Content-Type": "application/json"], okJSON)
        ]

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [RetryMockURLProtocol.self]
        let mockSession = URLSession(configuration: cfg)
        let client = DropboxClient(session: mockSession, tokenProvider: { "test-token" })

        let entries = try await client.listFolder(path: "", recursive: false)
        XCTAssertEqual(RetryMockURLProtocol.callCount, 3)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].name, "map.json")
    }

    func testPilotMapLogRingBufferAndExportDiagnostics() {
        for i in 1...170 {
            PilotMapLog.record("test", "event-\(i)")
        }
        let recent = PilotMapLog.recentEntries()
        XCTAssertEqual(recent.count, 150)
        XCTAssertFalse(recent.contains { $0.contains("event-1]") || $0.hasSuffix("event-1") })
        XCTAssertTrue(recent.last?.contains("event-170") == true)
        let exported = PilotMapLog.exportDiagnostics()
        XCTAssertTrue(exported.contains("[test] event-170"))
        XCTAssertEqual(exported.components(separatedBy: "\n").count, 150)
    }

    // MARK: - v1.9.0 Tests (Custom Bubble Width & Ongoing Recurring To-Dos)

    func testCustomBubbleWidthPersistenceAndLayout() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PilotMapWidth-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (pkgURL, created) = try MapPackageStore.createNewMap(named: "Custom Widths", in: tempDir)
        var map = created
        let child = try XCTUnwrap(map.addChild(to: map.rootID, title: "A short topic with a custom wide bubble"))
        map.addAttachment(TopicAttachment(displayName: "big-file.xlsx", displayWidth: 260), to: child)
        map.setCustomWidth(420, on: [child])

        let layoutWide = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(layoutWide.nodes[child]?.frame.width ?? 0, 420, accuracy: 0.5)

        // Even narrower than attachment width, fixed width stays exact!
        map.setCustomWidth(120, on: [child])
        let layoutNarrow = LayoutEngine.computeLayout(for: map)
        XCTAssertEqual(layoutNarrow.nodes[child]?.frame.width ?? 0, 120, accuracy: 0.5)

        // Clamping guards
        map.setCustomWidth(10, on: [child])
        XCTAssertEqual(map.nodes[child]?.customWidth, 80)
        map.setCustomWidth(2000, on: [child])
        XCTAssertEqual(map.nodes[child]?.customWidth, 900)

        // Round-trip persistence
        map.setCustomWidth(345, on: [child])
        try MapPackageStore.save(map, to: pkgURL)
        let reloaded = try MapPackageStore.load(from: pkgURL)
        XCTAssertEqual(reloaded.nodes[child]?.customWidth, 345)

        // Reset back to Auto
        var resetMap = reloaded
        resetMap.setCustomWidth(nil, on: [child])
        XCTAssertNil(resetMap.nodes[child]?.customWidth)
    }

    func testTaskRepeatRuleSchedulesAndOngoingCompletion() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        // Sunday, Jan 3, 2027 at 09:30 UTC
        let sundayJan3 = try XCTUnwrap(cal.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 9, minute: 30)))
        let sundayRule = TaskRepeatRule.weekly([1]) // 1 = Sunday
        XCTAssertEqual(sundayRule.summary, "Every Sunday")
        XCTAssertTrue(sundayRule.occurs(on: sundayJan3, calendar: cal))

        let mondayJan4 = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: sundayJan3))
        XCTAssertFalse(sundayRule.occurs(on: mondayJan4, calendar: cal))

        // Completing Sunday's task advances it to next Sunday (Jan 10) at 09:30 and keeps it active!
        var map = MindMapData.blank(title: "Ongoing")
        let nodeID = try XCTUnwrap(map.addChild(to: map.rootID, title: "Find networking events"))
        map.setTask(TaskInfo(isDone: false, progress: 0, dueDate: sundayJan3, repeatRule: sundayRule), on: [nodeID])
        map.toggleTaskDone(on: nodeID, now: sundayJan3, calendar: cal)

        let updatedTask = try XCTUnwrap(map.nodes[nodeID]?.task)
        XCTAssertFalse(updatedTask.isDone)
        XCTAssertEqual(updatedTask.progress, 0)
        XCTAssertNotNil(updatedTask.lastCompletedAt)
        let expectedNext = try XCTUnwrap(cal.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 9, minute: 30)))
        XCTAssertEqual(updatedTask.dueDate, expectedNext)

        // Ending repeat clears rule and can mark task done
        map.endTaskRepeat(on: nodeID, markDone: true)
        XCTAssertNil(map.nodes[nodeID]?.task?.repeatRule)
        XCTAssertEqual(map.nodes[nodeID]?.task?.isDone, true)

        // Verify JSON schema matches PilotMail's RepeatRule keys
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(sundayRule)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["kind"] as? String, "On certain weekdays")
        XCTAssertEqual(obj["interval"] as? Int, 1)
        XCTAssertEqual(obj["weekdays"] as? [Int], [1])
        XCTAssertEqual(obj["fromLastDone"] as? Bool, false)
        XCTAssertNotNil(obj["anchor"])

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(TaskRepeatRule.self, from: data)
        XCTAssertEqual(decoded.kind, sundayRule.kind)
        XCTAssertEqual(decoded.weekdays, sundayRule.weekdays)
    }
}
