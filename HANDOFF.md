# PilotMap Agent Handoff Guide

*Last updated at the `v1.6.0` pause point (2026-12-30). Read this and [`ROADMAP.md`](ROADMAP.md) first when resuming in a new chat.*

## Current Status
- **Latest release:** `v1.6.0` (Build `12`), tag `v1.6.0` — **ready for user testing**.
- **Tests:** `43 / 43` unit tests passing in `~1.13s`, zero compiler warnings in PilotMap sources.
- **Progress:** All 38 V1 features complete + Phases L1–L4 complete (**74 / 81 selected features done**).
- **Next up:** **Phase L5** (`10.1` Dropbox Sync for Map Folders & Embedded Files, `10.2`–`10.6` iPhone Companion App, `10.7` Conflict Safety & Automatic Snapshot Backups).
- **PilotMail status:** Updated in `v1.6.0` (`8.7` **"Send to PilotMap…"** action in `MailView.swift`, `ThreadView.swift`, and `PilotMapBridge.swift`). **User DOES need to rebuild PilotMail** to pick up this action.

---

## Repositories & Key Locations
- **PilotMap repo:** `/Users/eriksr/Documents/GitHub/PilotMap`
  - Remote: `https://github.com/ArghBlah/PilotMap.git` (private, GitHub user `ArghBlah`, branch `main`).
  - Packaged Release app: `/Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app` *(gitignored)*.
  - Tags: `v0.2.0`, `v0.3.0`, `v0.4.0`, `v1.0.0`, `v1.1.0`, `v1.2.0`, `v1.3.0`, `v1.4.0`, `v1.4.1`, `v1.5.0`, `v1.6.0`.
- **PilotMail repo (companion email app):** `/Users/eriksr/Documents/PilotMail/PilotMailv2`
  - Uses Xcode 27 JSON project format (`PIlotMail.xcodeproj/project.xcproj`, not `.pbxproj`).
  - Local loopback HTTP bridge: `http://127.0.0.1:48721` (`ENABLE_INCOMING_NETWORK_CONNECTIONS = YES`).
  - **PilotMail files touched during PilotMap `v0.4.0`/`v1.0.0`/`v1.6.0` (uncommitted in `PilotMailv2`):**
    `PIlotMail/PilotMapBridge.swift` (new, extended in `v1.6.0` with `sendEmailToPilotMap`), `PIlotMail.xcodeproj/project.xcproj`, `PIlotMail/PilotMailApp.swift`, `PIlotMail/ContentView.swift`, `PIlotMail/AppModel.swift`, `PIlotMail/AppModel+Actions.swift`, `PIlotMail/TodoViews.swift`, `PIlotMail/CasecadeView.swift`, `PIlotMail/MailView.swift` (`v1.6.0`), `PIlotMail/ThreadView.swift` (`v1.6.0`).
  - **Important:** `PilotMailv2` also has unrelated pre-existing uncommitted user edits. **Never revert, discard, or commit those.**

---

## Environment & Build Workflow
- **Machine:** macOS 27.2.1 (26B131), Xcode 27.3 (27C47), Swift 6.4.4, `arm64`, `/opt/homebrew/bin/xcodegen`.
- **Sandbox note:** Commands touching `/Users/eriksr/Documents/GitHub/PilotMap` (git, xcodegen, ditto, codesign) and `xcodebuild` (macro plugin server) require `BypassSandbox: true`.
- **Version bumping:** Always update **both**:
  1. `project.yml` (`CFBundleShortVersionString` and `CFBundleVersion`)
  2. `PilotMap/ContentView.swift` (fallback `appVersion` / `appBuild` strings)
- **Important `xcodegen` rule:** Keep all version, UTI, and URL scheme (`pilotmap://`) keys inside `project.yml`'s `info.properties` because `xcodegen generate` regenerates `PilotMap/Info.plist`.
- **Generate project (run whenever files or versions change):**
  ```bash
  cd /Users/eriksr/Documents/GitHub/PilotMap && /opt/homebrew/bin/xcodegen generate
  ```
- **Run Debug unit tests:**
  ```bash
  xcodebuild -project /Users/eriksr/Documents/GitHub/PilotMap/PilotMap.xcodeproj \
    -scheme PilotMap -configuration Debug \
    -derivedDataPath /tmp/PilotMapDerivedData \
    CODE_SIGN_IDENTITY="-" CODE_SIGN_REQUIRED=NO CODE_SIGN_ALLOWED=NO test
  ```
- **Build Release, package & verify `Builds/PilotMap.app`:**
  ```bash
  xcodebuild -project /Users/eriksr/Documents/GitHub/PilotMap/PilotMap.xcodeproj \
    -scheme PilotMap -configuration Release \
    -derivedDataPath /tmp/PilotMapReleaseDerivedData \
    CODE_SIGN_IDENTITY="-" CODE_SIGN_REQUIRED=NO CODE_SIGN_ALLOWED=NO build
  rm -rf /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  ditto /tmp/PilotMapReleaseDerivedData/Build/Products/Release/PilotMap.app \
        /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  codesign --force --deep --sign - /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  codesign --verify --deep --strict /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  defaults read /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app/Contents/Info CFBundleShortVersionString
  defaults read /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app/Contents/Info CFBundleVersion
  ```
- **Release commit/tag/push:** Update `ROADMAP.md` and `HANDOFF.md`, commit all changes in `/Users/eriksr/Documents/GitHub/PilotMap`, create tag `vX.Y.Z`, and run `git push origin main vX.Y.Z`.

---

## Architecture Overview
- **`PilotMapCore/`** (platform-agnostic Swift framework, macOS & future iOS):
  - `MapModels.swift` — core models (`MindMapData`, `TopicNode`, `TopicStyle`, `TaskInfo` [incl. Phase L3 fields], `TaskDependency`, `ProjectResource`, `ProjectSettings`, `TopicProperty`, `PropertyValueType`, `PropertyRollupOp`, `PropertyRollupScope`, `SmartRule`, `SmartRuleCondition`, `SmartRuleAction`, `TopicAttachment`, `EmbeddedEmailRef`, `LinkedMailFolderRef`, `LinkedCalendarEventRef`, `MapLayoutKind` [11 layouts], `CanvasBackground`, `MapBoundary`, `MapSummary`, `MapRelationship`, `MapTheme`). All new fields must remain backward-compatible optional/defaulted in `CodingKeys`/`init(from:)`.
  - `FormulaEngine.swift` — evaluates custom properties, cascading parent roll-ups, and spreadsheet-style formulas (`#DIV/0!` / `#CYCLE!` protection).
  - `SmartRulesEngine.swift` — evaluates conditional automation rules non-destructively (`styleOverrides`, `addedIcons`, `addedTags`, `effectiveNode(_:)`) with 4 starter presets.
  - `MapFilterEngine.swift` — evaluates multi-criteria Power Filtering (`Show Only` / `Fade Others` / `Hide Matches`).
  - `ProjectPlanningEngine.swift` — Phase L3 bottom-up task roll-ups, dependency validation & cycle detection, CPM critical path pass, resource daily workload & over-allocation, and project cost/budget roll-ups.
  - `TreeOperations.swift` — pure mutating operations (add/delete/reparent/collapse, `topLevelIDs(from:)` covering root + floating + summary topics + fallback, callout move/reset, summary add/remove, split/merge/balance, tags w/ `#`/`@` extractor, mixed `subLayout`, canvas background, properties & SmartRules CRUD + permanent bake).
  - `LayoutEngine.swift` — recursive arbitrary-depth layout engine for all 11 layouts (`radial`, `logicRight`, `logicLeft`, `orgChartDown`, `orgChartUp`, `timelineHorizontal`, `timelineVertical`, `flowchart`, `swimlane`, `fishbone`, `venn`), mixed `subLayout` pass, `hiddenNodeIDs` filtering support, floating topics, movable callouts (host-bubble perimeter anchor), summary brackets, boundaries, 3-handle relationship curves, and keyboard navigation.
  - `MapTemplateLibrary.swift` — 8 starter map templates.
  - `MapPackageStore.swift` — `.pilotmap` package bundle I/O (`map.json`, `meta.json`, `files/`, `emails/`, `assets/`, `backups/`, `previews/`).
  - `GlobalSearchEngine.swift` — searches titles, notes, tags, properties (names & evaluated values), files, emails, mail folders, and calendar events across all library maps.
  - `OutlineExporter.swift` — exports Markdown, Plain Text, and OPML outlines.
  - `OfficeExporter.swift` — exports native OOXML Word (`.docx`) outlines and 16:9 PowerPoint (`.pptx`) slide decks.
  - `HTML5Exporter.swift` — exports self-contained single-file interactive HTML5 viewers (zoom/pan, Map/Outline toggle, search, details drawer, zero external CDN dependencies).
  - `MapSanitizer.swift` — strips sensitive links/attachments/emails/notes/properties/costs, excludes private tags, and regex-redacts emails/phone numbers for private share exports.
  - `SVGExporter.swift`, `CSVCodec.swift`, `OfficeDocumentCodec.swift` (surgical `.docx`/`.xlsx` editing), `UndoHistory.swift`.
- **`PilotMap/`** (macOS SwiftUI + AppKit shell):
  - `Assets.xcassets/AppIcon.appiconset` — custom macOS App Icon across all 10 standard icon sizes (`ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`).
  - `PilotMapApp.swift` — app entry, `PilotMapAppDelegate` (cold-start `pilotmap://` deep link queue/dedup), `MenuBarExtra` Quick Capture clipper, menus (`⇧⌘N` Templates, `⌘⇧D` Focus, `⌥⌘P` Properties, `⇧⌘R` SmartRules, `⌥⌘F` Power Filter, `⌥⌘M` Index Sidebar, `⇧⌘K` Quick Capture, `⌥⌘E` Sanitized Share Export).
  - `ContentView.swift` — `NavigationSplitView` (`Maps | Index` sidebar), toolbar (incl. Rules, Filter popover, 6-mode View picker), Focus breadcrumb bar, Active Filter banner, Inspector toggle, status bar with bottom-right version badge, sheets.
  - `LibraryManager.swift` — manages `~/Documents/PilotMaps` library, `createMapFromTemplate`, deep link routing (incl. `pilotmap://capture-email`), and `captureQuickNote`.
  - `MapDocumentController.swift` — `@Observable` document state, undo/redo, live formula/SmartRules/filter evaluation pipeline, debounced auto-save, PilotMail sync/back-links, canvas/drag/resize actions, background image picker, offline preview snapshot capture/refresh, and PDF/PNG/SVG/MD/TXT/OPML/DOCX/PPTX/HTML5 exports.
  - `MindMapCanvasView.swift` — AppKit `NSView` canvas with mousewheel zoom-to-pointer, L+R chord pan, trackpad pan, marquee select, reparent drag, floating topic drag, callout drag, 3-handle arrow drag, bottom-right resize handles, summary bracket hit-testing, Spacebar Quick Look (`QLPreviewPanel`), context menus.
  - `MapCanvasRenderer.swift` — shared CoreGraphics renderer for live canvas (viewport-culled), PDF, and PNG export; applies SmartRules overrides, draws swim lanes, Venn circles, timeline/fishbone spines, arrowheads, dynamic callout tails, canvas backgrounds/grids/images, custom property mini-tables, and rich inline cards.
  - `VectorIconDrawer.swift` — pure CoreGraphics vector paths (envelope, calendar, folder/tag) and SF Symbol palette outlines (no `lockFocus()` bitmaps).
  - `InspectorView.swift` — Style (incl. Branch Layout Mixed, Tags, Boundaries, Markers, Images), Data (`PropertiesInspectorTab`), Notes (Markdown), Files (linked/embedded, offline preview snapshots, drives, emails, folders), Tasks.
  - `PropertiesInspectorTab.swift`, `DropdownPicker.swift` (stable downward popover dropdowns replacing macOS `NSPopUpButton` inside `ScrollView`), `SmartRulesSheet.swift`, `PowerFilterView.swift`, `IconTagBoardView.swift` (Icon View & Tag View boards), `GanttChartView.swift`, `ProjectResourcesBudgetSheet.swift`, `MapIndexSidebarView.swift`, `QuickCaptureView.swift` (`QuickCapturePopoverView` & `IncomingEmailCaptureSheet`), `SanitizedExportSheet.swift`.
  - `InlineTopicEditorOverlay.swift` — SwiftUI inline editor (avoids AppKit `NSTextView` constraint crash on `Tab`).
  - `OutlineView.swift` (filter-aware with property indicators), `MiniMapView.swift`, `GlobalSearchSheet.swift`, `ThemeEditorSheet.swift` (includes `CanvasBackgroundEditorSection`), `TemplatePickerSheet.swift`, `DocumentWorkbenchSheet.swift`, `DocumentLinkResolver.swift`, `AttachmentThumbnailCache.swift`, `PilotMailBridgeClient.swift`, `PilotMailSheets.swift` (includes adaptive Dark Mode `TodoEditorSheet`), `AttachFilePromptSheet.swift`.
- **`PilotMapTests/PilotMapCoreTests.swift`** — 43 XCTest unit tests covering all 11 layouts (zero overlaps + 600-node perf), persistence, backward compatibility, undo/redo, search, SVG, `.docx`/`.xlsx`, PilotMail snapshots, resizable metadata, floating/callout/summary/split/merge/balance/tags, mixed layouts, templates, canvas backgrounds, custom properties, parent roll-ups, formulas & cycle/div-zero errors, SmartRules, Power Filtering, task roll-ups & milestones, dependencies & auto-schedule, CPM critical path, resource workload & budget tracking, offline preview snapshots, Markdown/Plain Text/OPML/DOCX/PPTX/HTML5 exporters, and private/sanitized share export.

---

## Standing User Rules & UX Conventions
1. **Plain English:** The user is not a software developer — keep explanations concise and jargon-free.
2. **PilotMail rebuild notice:** On **every** release/update, explicitly tell the user whether they **DO** or **DO NOT** need to rebuild PilotMail.
3. **Packaged builds:** Always replace, ad-hoc sign, and verify `/Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app` with the latest optimized Release build.
4. **Versioned releases:** Always bump version/build, update the bottom-right version badge fallback, run tests, update `ROADMAP.md` & `HANDOFF.md`, commit, tag `vX.Y.Z`, and push to GitHub.
5. **Clickable links:** Always use `file://` markdown links for local files referenced in replies.
6. **Preserve established UX behaviors:**
   - Mousewheel rolls zoom toward/away from cursor; trackpad two-finger scroll pans; Left+Right mouse button chord pans.
   - Single-click selects inline items (images, files, emails, folders, to-dos, calendar items) without auto-opening; double-click or Spacebar opens/toggles Quick Look.
   - Pressing Delete on a selected inline item removes **only** that item — never the enclosing topic bubble, subtopics, flags, or colors.
   - Proportional bottom-right corner resize handles on thumbnails, banner images, and mail folder icons.
   - Embedded files/images = clean thumbnail (no paperclip); linked files/images = thumbnail + paperclip badge (blue online, orange offline).
   - Keep icons razor-sharp via `VectorIconDrawer` (no blurry `lockFocus()` bitmaps) and ensure sheets/editors work cleanly in both Light & Dark Mode (avoid hardcoded light backgrounds behind adaptive text).
   - Never add empty/redundant `.labelsHidden()` omissions on segmented pickers in narrow Inspector panes (avoids vertical wrapping like `In-spec-tor`).
