# PilotMap Agent Handoff Guide

*Last updated at the `v1.9.0` release point (2026-12-31). Read this and [`ROADMAP.md`](ROADMAP.md) first when resuming in a new chat.*

## Current Status
- **Latest release:** `v1.9.0` (Build `19`), tag `v1.9.0` — **ready for testing**.
- **Tests:** `65 / 65` PilotMap unit tests passing; **0 Swift compiler warnings** under `SWIFT_STRICT_CONCURRENCY = complete` across both macOS and iOS device targets.
- **Progress:** All 38 V1 features + Phases L1–L5 complete (**81 / 81 selected features done — 100%**), plus full 3-wave production-quality audit hardening, `v1.8.1` PilotMail silent pairing, `v1.8.2` thumbnail flicker fix, and `v1.9.0` fixed-width resizable bubbles + ongoing recurring to-dos.
- **PilotMail status:** Updated at commit `b72dac8` (Repeat controls + End Repeat in `TodoEditor`, improved `spawnNextRepeat`, back-link transfer, and repeat-rule bridge sync). **YES — rebuild PilotMail and PilotMapMobile. PilotPhone does NOT need to be rebuilt** (it already supports `RepeatRule`).

---

## Repositories & Key Locations
- **PilotMap repo:** `/Users/eriksr/Documents/GitHub/PilotMap`
  - Remote: `https://github.com/ArghBlah/PilotMap.git` (private, GitHub user `ArghBlah`, branch `main`).
  - Packaged Release app: `/Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app` *(gitignored)*.
  - Tags: `v0.2.0`, `v0.3.0`, `v0.4.0`, `v1.0.0`, `v1.1.0`, `v1.2.0`, `v1.3.0`, `v1.4.0`, `v1.4.1`, `v1.5.0`, `v1.6.0`, `v1.7.0`, `v1.7.1`, `v1.7.2`, `v1.8.0`, `v1.8.1`, `v1.8.2`, `v1.9.0`.
- **PilotMail repo (companion email app):** `/Users/eriksr/Documents/PilotMail/PilotMailv2`
  - Uses Xcode 27 JSON project format (`PIlotMail.xcodeproj/project.xcproj`, not `.pbxproj`).
  - Remote: `https://github.com/ArghBlah/PilotMail.git` (committed & pushed at `b72dac8`).
  - Local loopback HTTP bridge: `http://127.0.0.1:48721` (`ENABLE_INCOMING_NETWORK_CONNECTIONS = YES`, secured with silent `pilotmap://pair-bridge` secret token pairing, `Origin`/`Referer`/`Sec-Fetch-*`/`OPTIONS` rejection, and strict `Host` check).
  - **PilotPhone URL scheme (`10.5`):** `pilotmail://open-email`, `pilotmail://open-todo`, `pilotmail://open-calendar` (registered in `PilotPhone/Info.plist`, handled in `PilotPhone/PhoneApp.swift`).

---

## Environment & Build Workflow
- **Machine:** macOS 27.2.1 (26B131), Xcode 27.3 (27C47), Swift 6.4.4, `arm64`, `/opt/homebrew/bin/xcodegen`.
- **Sandbox note:** Commands touching `/Users/eriksr/Documents/GitHub/PilotMap` (git, xcodegen, ditto, codesign) and `xcodebuild` (macro plugin server) require `BypassSandbox: true`.
- **Single-source version bumping:** Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` under `settings.base` in `project.yml` (all targets and `Info.plist` files inherit `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)`). Also update the runtime fallback strings in `PilotMap/ContentView.swift` (`appVersion` / `appBuild`) and `PilotMap/QuickCaptureView.swift`.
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
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  touch /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app
  defaults read /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app/Contents/Info CFBundleShortVersionString
  defaults read /Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app/Contents/Info CFBundleVersion
  ```
- **Verify iOS real-device build (`PilotMapMobile` + `PilotMapCoreiOS` + `PilotMapShareExtension`):**
  ```bash
  xcodebuild -project /Users/eriksr/Documents/GitHub/PilotMap/PilotMap.xcodeproj \
    -scheme PilotMapMobile -configuration Debug -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath /tmp/PilotMapMobileDeviceDerivedData \
    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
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
  - `MapPackageStore.swift` — `.pilotmap` package bundle I/O (`map.json`, `meta.json`, `files/`, `emails/`, `assets/`, `backups/`, `previews/`), automatic snapshot backups/restore (`createSnapshotBackup`, `listSnapshotBackups`, `restoreSnapshotBackup`), conflict copies, `sharedLibraryURL()`, `ShareCaptureItem` inbox queue/ingestion, and `PilotPhoneDeepLink`.
  - `MapSyncCore.swift` — pure SHA-256 manifest builder, incremental file diff, sync ledger, and conflict-safe `MapSyncPlanner`.
  - `ViewportMath.swift` — pure cross-platform `CanvasViewportMath.zoomAroundAnchor(...)` helper for pinch-to-zoom around arbitrary anchor points.
  - `KeychainStore.swift` — cross-platform macOS & iOS Keychain helper.
  - `DropboxSyncEngine.swift` — Dropbox OAuth2 PKCE (`pilotmap-dropbox://auth`, plus code-paste fallback), API v2 client, periodic/debounced background sync engine, pre-sync snapshot backups & conflict-copy preservation.
  - `GlobalSearchEngine.swift` — searches titles, notes, tags, properties (names & evaluated values), files, emails, mail folders, and calendar events across all library maps.
  - `OutlineExporter.swift` — exports Markdown, Plain Text, and OPML outlines.
  - `OfficeExporter.swift` — exports native OOXML Word (`.docx`) outlines and 16:9 PowerPoint (`.pptx`) slide decks (`#if os(macOS)` guarded).
  - `HTML5Exporter.swift` — exports self-contained single-file interactive HTML5 viewers (zoom/pan, Map/Outline toggle, search, details drawer, zero external CDN dependencies).
  - `MapSanitizer.swift` — strips sensitive links/attachments/emails/notes/properties/costs, excludes private tags, and regex-redacts emails/phone numbers for private share exports.
  - `SVGExporter.swift`, `CSVCodec.swift`, `OfficeDocumentCodec.swift` (surgical `.docx`/`.xlsx` editing, `#if os(macOS)` guarded), `UndoHistory.swift`.
- **`PilotMap/`** (macOS SwiftUI + AppKit shell):
  - `Assets.xcassets/AppIcon.appiconset` — custom macOS App Icon across all 10 standard icon sizes (native Dock icon; `NSApp.applicationIconImage` is intentionally left unset).
  - `PilotMapApp.swift` — app entry, `WindowGroup(id: "main")`, `PilotMapAppDelegate` (`.regular` activation policy + cold-start `pilotmap://` deep link queue/dedup), `MenuBarExtra` Quick Capture clipper (with **Quit PilotMap** button), menus (`⇧⌘N` Templates, `⌘⇧D` Focus, `⌥⌘P` Properties, `⇧⌘R` SmartRules, `⌥⌘F` Power Filter, `⌥⌘M` Index Sidebar, `⇧⌘K` Quick Capture, `⌥⌘E` Sanitized Share Export, `⌥⌘S` Dropbox Sync & Backups, `⇧⌥⌘S` Sync Now).
  - `DropboxSyncSheet.swift` — macOS Dropbox Sync & Snapshot Backups sheet.
- **`PilotMapMobile/`** (iPhone/iPad SwiftUI companion app, depends on `PilotMapCoreiOS` & embeds `PilotMapShareExtension`):
  - `PilotMapMobileApp.swift`, `MobileLibraryStore.swift`, `MobileLibraryView.swift` (Maps + To-Dos tabs), `MobileMapWorkspaceView.swift` (Map | Outline), `MobileCanvasView.swift` (pinch/pan Canvas for all 11 layouts), `MobileOutlineView.swift`, `MobileTopicDetailSheet.swift`, `MobileAttachmentViews.swift` (sandboxed email reader + Quick Look + `PilotPhone` deep links), `MobileSyncSheet.swift`.
- **`PilotMapShareExtension/`** (iOS Share Sheet Extension):
  - `ShareViewController.swift`, `Info.plist` — accepts URLs, text, images, and files and queues/ingests into `.pilotmap` packages via `MapPackageStore.ShareCaptureItem`.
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
- **`PilotMapTests/PilotMapCoreTests.swift`** — 51 XCTest unit tests covering all 11 layouts (zero overlaps + 600-node perf), persistence, backward compatibility, undo/redo, search, SVG, `.docx`/`.xlsx`, PilotMail snapshots, resizable metadata, floating/callout/summary/split/merge/balance/tags, mixed layouts, templates, canvas backgrounds, custom properties, parent roll-ups, formulas & cycle/div-zero errors, SmartRules, Power Filtering, task roll-ups & milestones, dependencies & auto-schedule, CPM critical path, resource workload & budget tracking, offline preview snapshots, Markdown/Plain Text/OPML/DOCX/PPTX/HTML5 exporters, private/sanitized share export, snapshot backups/restore/conflict copies, sync planner & manifest hashing, PilotPhone deep links, Share Sheet inbox ingestion, pinch-to-zoom anchor math, strikethrough formatting persistence/SmartRules/exports, and `TaskInfo.syncWithPilotMail` compatibility.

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
   - Use `DropdownPicker.swift` instead of SwiftUI `Picker` inside `ScrollView` on macOS (avoids the macOS `NSPopUpButton` immediate-close bug).
   - Leave `NSApp.applicationIconImage` unset so macOS displays the native bundle `AppIcon` cleanly on the Dock (and always run `lsregister -f` + `touch` when replacing `Builds/PilotMap.app`).
   - Keep `PilotMapMobile`, `PilotMapCoreiOS`, and `PilotMapShareExtension` at `TARGETED_DEVICE_FAMILY: "1"` (iPhone only) and preserve all required `CFBundle*` keys (`CFBundleIdentifier`, `CFBundleExecutable`, `CFBundleName`, `CFBundlePackageType`, `CFBundleInfoDictionaryVersion`, `CFBundleDevelopmentRegion`) in their `Info.plist` files.
   - On `PilotMapMobile`, keep UIKit simultaneous `UIPinchGestureRecognizer` + `UIPanGestureRecognizer` anchored via `CanvasViewportMath.zoomAroundAnchor` so pinching always zooms toward the spot between the user's fingers.

## AI Code Quality Guardrails
When making future edits with AI tools, follow these project rules (also enforced via `project.yml`, `.swiftlint.yml`, and `.github/workflows/ci.yml`):
1. **Strict Concurrency:** Keep `SWIFT_STRICT_CONCURRENCY: complete` passing with **0 Swift compiler warnings** across macOS and iOS targets.
2. **No force-unwraps or force-casts** in production code (`force_cast: error`, `force_unwrapping: warning` in `.swiftlint.yml`).
3. **No synchronous disk I/O inside SwiftUI `body`** — move file loads, search, and sanitization into `.task(id:)` with `Task.detached` where heavy.
4. **Path safety:** Always validate relative bundle/archive/email/attachment paths via `MapPackageStore.safeSubpathURL(relativePath:inside:)`.
5. **Structured logging:** Log errors and notable events with `PilotMapLog` (`OSLog` + diagnostic ring buffer), never `print(...)` with sensitive user data.
6. **Test-first core changes:** Add XCTest regression tests in `PilotMapTests/PilotMapCoreTests.swift` for every core engine, sync, security, or persistence fix.
7. **Accessibility & Dark Mode:** Give every icon-only button an `.accessibilityLabel`, respect `accessibilityReduceMotion`, use layout-independent keyboard handling, and verify Light & Dark Mode contrast.
