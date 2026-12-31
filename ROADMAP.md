# PilotMap Development Roadmap

**Target Platforms:** macOS & iPhone (all phases complete!)  
**Project Folder:** `/Users/eriksr/Documents/GitHub/PilotMap`  
**GitHub Repository:** https://github.com/ArghBlah/PilotMap (private, tagged releases)  
**Current Version:** `v1.7.2` (Build `15`) — *Ready for testing*  
**Ready-to-Launch Build:** `/Users/eriksr/Documents/GitHub/PilotMap/Builds/PilotMap.app` *(gitignored)*

> **Overall progress:** 81 features selected (38 V1 + 43 Later), 13 skipped out of 94.  
> **Completed:** **81 / 81** (all 38 V1 features + Phases L1–L5).  
> **Remaining:** **0** features — all selected roadmap features complete!

---

## Completed Releases

### ✅ Milestone 1 — Core Canvas, Layouts & Folder Storage *(v0.2.0)*
- `1.1` Central Topic, Main Topics & Unlimited Subtopics
- `1.2` Fast Keyboard Entry (`Tab`, `Return`, Arrow keys, `Space`/`F2`/double-click edit, `Delete`, `Escape`)
- `1.3` Drag-and-Drop Reorganizing & Reparenting (with cycle prevention)
- `1.5` Collapse & Expand Branches (with hidden-count badge)
- `1.7` Multi-Select & Bulk Actions (marquee drag box, `⌘`/`⇧`-click, duplicate, copy/paste subtrees)
- `1.8` Full Undo / Redo & Debounced Auto-Save (+ save on quit/resign)
- `1.9` Smooth Pan, Zoom, Fit-to-Screen & Interactive Mini-Map Navigator (plus L+R mouse button chord pan & two-finger trackpad pan)
- `2.1` Radial / Balanced Mind Map
- `2.2` Right-Only & Left-Only Logic Tree
- `2.3` Organization Chart (Top-Down & Bottom-Up)
- `5.1` Live-Synced Outline View (Map / Split / Outline modes)
- `7.1` Mind Map Folder Bundles (`.pilotmap` macOS package with `map.json`, `meta.json`, `files/`, `emails/`, `assets/`)
- *Follow-up fixes:* Resolved `Tab` inline-editor crash via SwiftUI `InlineTopicEditorOverlay`; added Left+Right mouse button chord panning.

### ✅ Milestone 2 — Visual Polish, Notes, Links, Tasks, Search & Export *(v0.2.0)*
- *User tweak:* Mousewheel scroll up/down zooms in/out toward/away from the mouse pointer (trackpad two-finger scroll pans).
- `3.1` Topic Shapes (`Rounded`, `Pill`, `Rectangle`, `Diamond`, `Underline`), Colors, Borders & Fonts
- `3.2` Branch Line Styles (`Curved`, `Tapered`, `Straight`, `Elbow`, Dashed, custom colors)
- `3.3` Boundaries (Rounded Box, Cloud, Dashed Box with labels)
- `3.5` Relationship Arrows (cross-links with labels, colors, dashed toggle, arrowheads)
- `3.7` Icons, Markers & Priority Badges (P1–P5, flags, status symbols)
- `3.9` Embedded Images & Thumbnails on Topics (file picker, paste, drag-and-drop into `assets/`)
- `3.10` Map Themes & Custom Theme Editor (6 presets + save custom themes)
- `3.13` Format Painter (copy & stamp topic styling)
- `4.1` Rich Topic Notes (Markdown editor with formatting toolbar & live preview)
- `4.3` Web Hyperlinks & Cross-Map / Topic Links (`pilotmap://`)
- `5.7` Global Search Across All Maps (`⌘⇧F` / `⌘F`, jumps straight to map & topic)
- `6.1` Basic Task Fields on Topics (done checkbox, progress %, priority, start & due dates)
- `9.1` Export to PDF & High-Res PNG / SVG

### ✅ Milestone 3 — Documents, Drives, Previews & Editing *(v0.3.0)*
- *User additions:* Unobtrusive bottom-right version badge; MindManager-style **3-handle draggable Relationship Arrows** (start, midpoint, tip); versioned private GitHub repo.
- `7.1` Linked vs. Embedded file chooser inside each `.pilotmap` package (`files/`)
- `7.2` Local Mac, USB Drive & SMB/NFS Network Links (smart macOS bookmarks + offline badges + Reconnect Share)
- `7.3` One-Click Open in Host App (Excel, Word, PDF, Numbers, etc.)
- `7.4` One-Click Reveal Folder in Finder
- `7.5` Built-in Quick Look Previews inside the app (`QLPreviewView`)
- `7.6` Inline Editing for Simple Files (`.txt`, `.md`, `.rtf`, `.csv` grid editor) with conflict detection
- `7.7` Word (`.docx`) & Excel (`.xlsx`) Safe Surgical In-App Editing (XML-preserving edits + automatic safety backups in `backups/`)
- `7.9` Drag-and-Drop Files from Finder onto topics (Link / Embed / Thumbnail prompt)

### ✅ Milestone 4 — PilotMail Two-Way Integration *(v0.4.0)*
- *User tweaks:* Embedded files/images show a thumbnail with **no paperclip**; linked files/images show a thumbnail with a **paperclip badge** (blue online, orange offline); clicking a thumbnail or banner image selects it without auto-opening Quick Look, and **Spacebar** toggles Quick Look (`QLPreviewPanel`).
- `8.1` Embed Emails on Topics (with offline snapshot stored in `emails/`)
- `8.2` Read Embedded Emails Inside PilotMap (sandboxed reader with JS disabled, multi-message browser & attachment chips)
- `8.3` Click to Open Email in PilotMail (local loopback bridge on `127.0.0.1:48721`, resilient to moved IMAP emails via `Message-ID`)
- `8.4` Link PilotMail Folders / Labels (with in-app folder browser to add emails as subtopics)
- `8.5` Two-Way To-Do Sync with PilotMail (live sync + clickable PilotMap back-link chips in PilotMail)
- `8.6` Two-Way Calendar Event Links with PilotMail (Google & Apple Calendar; single date vs. whole repeating series)

### ✅ Milestone 5 — V1 Hardening & Packaging *(v1.0.0)*
- Large-map viewport culling + `DocumentAvailabilityCache` (600-node stress test passes across all layouts)
- Automatic USB / SMB / NFS drive mount & unmount detection + manual **Refresh Drives** button in the Inspector
- Cold-start deep link queuing, deduplication, and app activation (`pilotmap://` links from PilotMail)
- Moved-email lookup fallback inside PilotMail (`Message-ID` / Gmail `rfc822msgid:` search) + clickable PilotMap back-link chips on PilotMail Calendar events
- Outline View polish: clickable task completion circles, strikethrough done items, and subtle notes/file/email/folder/calendar indicators

### ✅ `v1.1.0` — Resizable Thumbnails, Safe Item Deletion & Rich Interactive Cards
- Proportional bottom-right corner resize handle on **embedded files**, **linked files**, **banner images**, and **mail folder icons** (`320×320@2x` aspect-preserving thumbnail cache)
- Safe **item-only deletion**: pressing Delete on a selected image, file, email, folder, to-do, or calendar item removes only that item — never the enclosing topic bubble, subtopics, flags, or colors
- Unified **1-click select** / **double-click or Spacebar open** across images, files, emails, folders, to-dos, and calendar items
- Larger **28×24pt envelope icons** on embedded email cards
- **Mail folders** displayed as resizable folder/tag icon + folder name label
- **Cream To-Do cards** (checkbox + headline + deadline left-aligned) with two-way PilotMail completion sync and full in-app **To-Do Editor**
- **Distinct Calendar cards** (calendar icon left + title + date/time next line, left-aligned)

### ✅ `v1.2.0` — Vector Icon Engine, Dark Mode Fix & Phase L1a
- Fixed Dark Mode legibility in the **To-Do Editor** (adaptive macOS window background with warm amber top accent bar)
- Fixed **Inspector** segmented picker vertical label wrapping (`.labelsHidden()`)
- Pure CoreGraphics **vector icon engine** (`VectorIconDrawer.swift`) — razor-sharp at any zoom level & PDF export
- Enlarged **Calendar card icon** to `28×28pt` matching the `28×24pt` Mail envelope icon
- `1.4` Floating Topics (double-click empty canvas or menu; drag freely)
- `1.6` Focus on Branch / Drill Down (`⌘⇧D` + clickable breadcrumb bar)
- `1.10` Split & Merge Topics (preserves tags, icons, notes, files, emails, links, and children)
- `1.11` Balance Map (toolbar button + menu; evens left/right branch weight)
- `3.4` Callouts (speech-bubble annotations with pointer tails)
- `3.6` Summary Brackets (curly braces enclosing sibling topics)
- `3.8` Tags & Tag Accelerators (`#tag` / `@person` parsed directly from titles + Inspector tag editor + search)

### ✅ `v1.3.0` — Movable Callouts, Summary Deletion Fix & Phase L1b *(Tested & Approved)*
- `3.4` **Movable Callouts:** Drag any callout anywhere around its host bubble (tail automatically attaches to the closest edge); right-click → **Reset Callout Position** restores default spot
- `3.6` **Summary Bracket Deletion Fix:** Fixed `topLevelIDs(from:)` to walk floating roots and summary topics; single-click bracket or topic and press **Delete**, or right-click → **Delete Summary Bracket**
- `2.4` Timeline (Horizontal & Vertical) — recursive arbitrary-depth layout with central arrow spine
- `2.5` Flowchart — top-down directional diagram with arrowheads
- `2.6` Swim Lanes — horizontal process rows with auto-sized headers and step-to-step arrows
- `2.10` Fishbone (Ishikawa) — diagonal cause-and-effect ribs with stacked cause subtrees
- `2.11` Venn / Onion — overlapping visual circles with strictly disjoint inner label blocks
- `2.13` Mixed Layouts Within One Map — per-branch **Branch Layout (Mixed)** picker in the Inspector
- `3.11` Map Templates Library — 8 starter templates (`⇧⌘N` or toolbar **Templates** button)
- `3.12` Canvas Background Colors, Grids & Images — custom color, Dots / Lines / Graph grid, opacity & embedded background images (Fill / Fit / Tile) in **Themes & Theme Editor**

### ✅ `v1.4.0` — Phase L2: Properties, Formulas, SmartRules, Filtering & Extra Views
- `4.4` **Custom Topic Properties** — key-value fields (`Text`, `Number`, `Currency`, `Percent`, `Date`, `Yes / No`, `Formula`) edited in the new **Data** Inspector tab, displayed right on topic bubbles (with eye toggle to show/hide), preserved on merge, and searchable in Global Search
- `4.5` **Auto-Calc & Parent Roll-Ups** — `Sum`, `Average`, `Min`, `Max`, and `Count` roll-ups over direct subtopics or all descendants, cascading cleanly across multiple levels with 1-click **Roll-Up** creation
- `4.6` **Spreadsheet-Style Formulas** — full formula parser supporting arithmetic, comparisons, `IF`, `SUM`, `AVG`, `MIN`, `MAX`, `COUNT`, `COUNTA`, `ROUND`, `ABS`, `FLOOR`, `CEIL`, `SQRT`, `POW`, `CONCAT`, `LEN`, `AND`/`OR`/`NOT`, `[Property]`, `PARENT.[Property]`, `CHILDREN.[Property]`, `DESCENDANTS.[Property]`, built-in fields, Insert menu, and `#DIV/0!` / `#CYCLE!` protection
- `4.7` **SmartRules (Conditional Automation)** — live, non-destructive rules (`ALL`/`ANY` conditions → color, border, text color, shape, bold, icon, tag, or property actions), 4 starter presets, live match counts, and optional **Bake Into Topics** (`⇧⌘R` or **Rules** toolbar button)
- `5.4` **Icon View & Tag View** — dedicated Kanban-style board views grouped by icons/markers or `#tags`/`@people` with drag-and-drop between columns, quick add, and double-click jump back to the map
- `5.5` **Power Filtering (Show / Fade / Hide)** — filter popover (`⌥⌘F` or **Filter** toolbar button) with quick presets, text, icons, tags, task status, property conditions, notes, and files/emails; live inline banner to switch between **Show Only**, **Fade Others**, and **Hide Matches**
- `5.6` **Map Index Sidebar** — toggle **Maps | Index** at the top of the left sidebar (`⌥⌘M`) to browse and search icons, tags, properties (with sums), SmartRules, tasks, notes, files, PilotMail links, and map elements with 1-click jump and quick-filter buttons

### ✅ `v1.4.1` — Dropdown Menu & Toolbar Spacing Fixes
- Replaced macOS popup dropdowns inside **Properties & Formulas** (`4.4`/`4.5`/`4.6`) and **SmartRules** (`4.7`) with reliable downward popover dropdowns (`DropdownPicker.swift`) that stay open cleanly on click
- Replaced the **Roll-Up** quick-add and formula **Insert…** menus inside the **Data** Inspector tab with stable downward popovers
- Widened the top toolbar 5-icon View switcher pill (`170pt` → `230pt`) so all 5 view icons have comfortable, even breathing room on both ends

### ✅ `v1.5.0` — Phase L3: Advanced Project Planning & Gantt
- `5.2` **Gantt Chart View** — synchronized task outline + interactive timeline (`⌥⌘G`), Day / Week / Month zoom, weekend shading, Today line, drag bars to reschedule, drag right edge to resize duration, summary bracket bars, milestone diamonds, dependency arrows, and live KPI pills
- `6.2` **Automatic Task Roll-Ups** — bottom-up date spans, duration-weighted progress %, completed counts, effort hours, labor/fixed/actual cost, and budget roll-ups displayed right on parent topics, the Tasks Inspector, and Gantt summary rows
- `6.3` **Task Dependencies** — `FS` / `SS` / `FF` / `SF` links with lag days, cycle prevention, violation alerts, dangling-link cleanup on delete, and 1-click **Auto-Schedule**
- `6.4` **Critical Path Highlighting** — automatic CPM forward/backward pass highlighting zero-float tasks and links in crimson across the Mind Map canvas, SVG export, Gantt chart, and Map Index
- `6.5` **Resources / Assignees & Workload Tracking** — team directory with roles, hourly rates, daily capacity hours, task assignees, live peak daily load bars, and red **Over-Allocated** alerts (`⇧⌘B`)
- `6.6` **Project Cost & Budget Tracking** — auto-calculated labor cost + fixed cost vs. actual spent & budget caps (per task and project-wide) with over-budget warnings and a breakdown table
- `6.7` **Milestones** — toggle any task into a gold/green diamond milestone (`◆`) with 0-day duration across the Mind Map canvas, Gantt chart, and Map Index

### ✅ `v1.6.0` — App Icon & Phase L4: Extended Capture, Previews & Exports
- **Custom macOS App Icon** — midnight-indigo compass-star hub with five glowing mind-map branches, packaged across all standard macOS icon sizes (`AppIcon.icns`)
- `7.8` **Cached Offline Preview Snapshots** — automatically captures and saves offline preview snapshots for linked USB/network files inside each map's `previews/` folder (text/CSV snippets, thumbnails, PDF first pages, and images) with read-only **View Snapshot** when drives are disconnected and **Refresh Offline Snapshot** when online
- `8.7` **"Send to PilotMap…" Action Inside PilotMail** — right-click any email in PilotMail's message list or thread view (or use the message action menu) to send it straight into PilotMap via `pilotmap://capture-email` and pick the target map & parent topic *(requires rebuilding PilotMail)*
- `8.8` **Global Quick Capture / Menu Bar Clipper** — menu bar PilotMap icon and **Topic → Quick Capture…** (`⇧⌘K`) popover to jot down ideas, paste links, add `#tags`/`@people`, mark as a task, and send directly to any map and parent topic
- `9.2` **Export to Markdown, Plain Text & OPML Outline** — new **File → Export** options producing clean indented outlines compatible with editors and other mind-mapping tools
- `9.3` **Export to Microsoft Word (`.docx`) & PowerPoint (`.pptx`)** — generates native Word outline documents and 16:9 PowerPoint slide decks (title slide + one slide per main branch)
- `9.5` **Interactive HTML5 Map Export** — saves a self-contained single `.html` file with zoom/pan, Map/Outline toggle, live search, and a topic details drawer (no internet connection required)
- `9.8` **Private / Sanitized Share Export** (`⌥⌘E`) — exports a clean copy of your map while leaving the original untouched, letting you strip emails, mail folders, attachments, calendar events, notes, properties, or costs, exclude tagged private branches, and redact email addresses and phone numbers

### ✅ `v1.7.0` — Dock Icon Fix, Menu Bar Quit & Phase L5: Dropbox Sync & iPhone Companion App
- **Dock Icon Fix** — explicitly renders the full-resolution `DockIcon` squircle icon onto the macOS Dock tile on launch so the PilotMap icon always appears sharply in both Finder and the Dock
- **Menu Bar Quick Capture Quit Button** — added **Quit PilotMap** at the bottom of the menu bar popover (saves all work before quitting), plus reopening the main window cleanly when clicking **Open PilotMap**
- `10.1` **Dropbox Sync for Map Folders & Embedded Files** (`⌥⌘S` / `⇧⌥⌘S`) — matching PilotMail's OAuth2 PKCE + App Folder setup (`pilotmap-dropbox://auth`), syncs maps, embedded files, emails, assets, and cached previews incrementally (only changed files transfer), with connected device tracking and a 1-click **Sync Now** toolbar button
- `10.2` **iPhone App (`PilotMapMobile`) — View & Navigate Maps** — native iOS SwiftUI companion app sharing `PilotMapCore` with pinch-to-zoom/pan interactive Mind Map canvas (supporting all 11 layouts) and live-synced **Outline** mode
- `10.3` **iPhone App — Edit Topics, Notes & Check Off To-Dos** — full topic editor (title, `#tag`/`@person` tags, Markdown notes with Edit/Preview, task status/progress/due date/milestone), add/delete subtopics, and a dedicated cross-map **To-Dos** tab
- `10.4` **iPhone App — View Embedded Emails & Embedded Files** — sandboxed offline email reader (multi-message, JS disabled) and native Quick Look preview for embedded files and cached offline snapshots
- `10.5` **iPhone App — Deep-Link to PilotPhone** — tap **PilotMail** inside embedded emails or Calendar button to jump directly into PilotPhone (`pilotmail://open-email`, `open-todo`, `open-calendar`) *(requires rebuilding PilotPhone)*
- `10.6` **iPhone Share Sheet Extension (`PilotMapShareExtension`)** — share web links, text, images, or files straight from Safari or any iOS app into any PilotMap mind map
- `10.7` **Conflict Safety & Automatic Snapshot Backups** — automatically saves timestamped `backups/snapshot-*.json` copies before sync updates, conflicts, and restores (with 1-click **Restore** & **Save Snapshot Now**); concurrent edits on two devices keep the newer copy AND preserve the other device's version as a separate `(Conflict from ...)` map so nothing is ever lost

### ✅ `v1.7.1` — Dock Icon & iPhone Pinch-to-Zoom Fixes *(Tested & Approved)*
- **Dock Icon Fix (macOS)** — removed the manual Dock tile override that turned transparent after launch so macOS displays PilotMap's crisp native `AppIcon` cleanly in both Finder and the Dock
- `10.2` **iPhone Pinch-to-Zoom Fix** — switched `PilotMapMobile` canvas gestures to simultaneous UIKit pinch/pan/tap recognizers powered by `CanvasViewportMath.zoomAroundAnchor`, so pinching zooms right toward the spot between your fingers instead of pulling toward the center topic

### ✅ `v1.7.2` — Automatic Task Sync to PilotMail & Strikethrough Font Option
- **Auto-Sync New Tasks to PilotMail** — toggling **Task Fields** ON in the right-hand **Tasks** tab (or creating a Quick Capture task / iPhone task) now automatically creates and links a matching to-do inside PilotMail when PilotMail is open, keeps edits synced both ways (including title, notes, priority, deadline, completion, and deleting/turning off the task), and shows a **"Waiting for PilotMail"** status with a **Retry** button if PilotMail isn't running yet
- **Strikethrough Font Formatting (`S`)** — added a Strikethrough button next to **B** and **I** under **Style → FONT**, rendered across the macOS canvas, PDF/PNG/SVG/HTML5 exports, Outline view, SmartRules, and the iPhone app (`PilotMapMobile`)

### ✅ `v1.8.0` — Production Quality, Security, Speed, Accessibility & iPhone Upgrade
- **Stronger Security & Data Safety** — protected the local PilotMail connection with a private shared passcode (`X-PilotMap-Token`) and cross-origin check *(requires rebuilding PilotMail)*; hardened embedded email viewers (remote image blocking with a **"Load Images"** toggle, safer links, Dark Mode support), Keychain storage, zip/XML handling, file path checks, HTML5 export safety, and private-export redaction (ISO dates are no longer mistaken for phone numbers)
- **Rock-Solid Sync & iPhone Share Sheet** — fixed Dropbox OAuth security checks, token rotation, emoji filenames, retry/backoff handling, and conflict protection; added an iOS App Group (`group.com.ErikSebellinRoss.PilotMap`), privacy manifest (`PrivacyInfo.xcprivacy`), and streamed attachment queuing so large shares never crash the Share Sheet *(requires rebuilding PilotMapMobile)*
- **Faster & Smoother on Mac and iPhone** — enabled strict Swift 6 concurrency checks with **0 compiler warnings**; added bounded thumbnail/image caches, background image downsampling, viewport culling on both macOS and iPhone canvases, a faster dot grid pattern, async search/capture/export previews, and lightweight drag updates
- **Polished Editors & Better iPhone Parity** — synchronized Gantt vertical scrolling with readable Light Mode bar labels, safer Document Workbench RTF/XLSX editing, Undo coalescing & iPhone Undo button, delete/restore confirmations, haptics, richer iPhone canvas rendering (spines, swimlane titles, boundary labels, elbow edges, arrowheads, callouts, summary brackets, SmartRules), VoiceOver support, layout-independent keyboard shortcuts, Reduce Motion support, and **"Copy Diagnostics"** buttons
- **Cleaner Codebase & Release Tooling** — split `InspectorView.swift` into per-tab files, consolidated `ContentView.swift` sheets into one enum, unified single-source versioning in `project.yml`, added `Localizable.xcstrings`, `.swiftlint.yml`, GitHub Actions CI (`.github/workflows/ci.yml`), and expanded unit tests to **63 / 63** passing (including mocked Dropbox retry and diagnostics buffer tests)

### ✅ `v1.8.1` — PilotMail Connection & Pairing Fix
- **Automatic Silent Pairing Between PilotMap & PilotMail** — macOS privacy protections prevented PilotMap from reading PilotMail's secret passcode file inside PilotMail's sandboxed folder (causing `error -1011` when sending emails and leaving new to-dos stuck at *"Waiting for PilotMail"*). PilotMail now hands the secret passcode to PilotMap automatically and silently behind the scenes, and PilotMap saves it in its own private folder so emails and to-dos sync seamlessly *(requires rebuilding PilotMail)*
- **Extra Local-Connection Safety** — PilotMail now also blocks `OPTIONS`, browser referrer/fetch headers, and unexpected `Host` headers on its local connection

### ✅ `v1.8.2` — Spreadsheet Thumbnail Flicker Fix
- **Fixed Rapid Thumbnail Flickering** — attaching two or more spreadsheets (or other large preview files) could cause their thumbnails to rapidly flicker back and forth between the preview and the file icon because oversized macOS QuickLook previews caused the cache to keep evicting each other. Thumbnails are now automatically scaled to a crisp compact size in the background and stored in a stable LRU cache, with failed previews remembered so they never loop

### ✅ `v1.9.0` — Resizable Topic Bubbles & Ongoing Recurring To-Dos
- **Drag-to-Resize Bubble Widths** — drag the left or right edge (or grabber pill when selected) of any topic bubble to set a custom fixed width (`80–900 pt`); the bubble stays at that exact width regardless of what's inside it, wraps its title naturally, clips overflow safely, saves across restarts and Dropbox sync, and can be reset to **Auto** by double-clicking the edge, right-clicking, or clicking **Reset to Auto** under **Style → WIDTH**
- **Ongoing / Recurring To-Dos (PilotMap + PilotMail + iPhone)** — set any to-do to repeat **Every Day**, **Weekdays (Mon–Fri)**, **Every Sunday** (or any weekday), **Every 2 Weeks**, **Monthly**, or **Custom Weekdays** right inside PilotMap's **Tasks** tab, To-Do editor, iPhone topic editor, or PilotMail's main **To-Do** editor *(requires rebuilding PilotMail and PilotMapMobile)*. Checking off an occurrence automatically schedules the next one (keeping both apps synced onto the next occurrence) and continues forever until you click **End Repeat**

---

## Remaining Post-V1 Roadmap (0 Features)

All 81 selected features across V1 and Phases L1–L5 are complete! Future enhancements can be added as needed based on real-world testing.

---

## Skipped Features (13)
- **Layouts:** `2.7` Concept Maps · `2.8` Kanban / Board Layout · `2.9` Matrices & Funnels · `2.12` Whiteboard / Sticky-Note Mode
- **Topic Metadata:** `4.2` Comments & Created/Modified Timestamps
- **Views:** `5.3` Schedule / Calendar View · `5.8` Presentation / Walkthrough Mode
- **Import/Export:** `9.4` Excel / CSV Data Mapper · `9.6` `.mmap` / `.xmind` Import/Export · `9.7` Multi-Page Poster / Tiled Printing
- **Enterprise / Team:** `11.1` Real-Time Co-Editing · `11.2` MS Teams / SharePoint / Jira / Outlook Connectors · `11.3` Public Web Publishing with Team Permissions
