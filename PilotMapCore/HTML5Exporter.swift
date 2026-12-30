import Foundation

public enum HTML5Exporter {
    private struct TopicPayload: Encodable {
        let id: String
        let title: String
        let depth: Int
        let notes: String
        let tags: [String]
        let props: [[String]]
        let links: [[String]]
        let task: String?
        let isDone: Bool
        let isStrikethrough: Bool
        let cost: String?
    }

    public static func exportInteractiveHTML(
        map: MindMapData,
        layout: MapLayoutResult,
        theme: MapTheme,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        assetLoader: ((String) -> Data?)? = nil
    ) -> String {
        let svg = SVGExporter.export(
            map: map,
            layout: layout,
            theme: theme,
            evaluation: evaluation,
            smartRules: smartRules,
            projectPlan: projectPlan,
            assetLoader: assetLoader
        )

        var topics: [TopicPayload] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let raw = map.nodes[id] else { return }
            visited.insert(id)
            let n = smartRules.effectiveNode(raw)
            let props = n.properties.map { p in
                [p.name, evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value]
            }
            let links = n.links.map { [$0.title, $0.urlString] }
            let taskText: String? = n.task.map { t in
                t.isMilestone ? "Milestone" : (t.isDone ? "Completed" : "Open Task (\(t.progress ?? 0)%)")
            }
            let costStr: String? = {
                guard let m = projectPlan.metrics(for: id), m.totalPlannedCost > 0 else { return nil }
                return FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol)
            }()
            topics.append(TopicPayload(
                id: id.uuidString,
                title: n.title,
                depth: depth,
                notes: n.notesMarkdown ?? "",
                tags: n.tags,
                props: props,
                links: links,
                task: taskText,
                isDone: n.task?.isDone ?? false,
                isStrikethrough: n.style?.isStrikethrough == true,
                cost: costStr
            ))
            for cid in n.childIDs {
                walk(cid, depth: depth + 1)
            }
        }
        walk(map.rootID, depth: 0)
        for fid in map.floatingRootIDs {
            walk(fid, depth: 1)
        }

        let jsonData = (try? JSONEncoder().encode(topics)) ?? Data("[]".utf8)
        let jsonString = String(data: jsonData, encoding: .utf8) ?? "[]"
        let safeJSON = jsonString.replacingOccurrences(of: "</script", with: "<\\/script", options: .caseInsensitive)
        let titleEsc = OutlineExporter.escapeXML(map.title)
        let bg = theme.isDarkAppearance ? "#0F172A" : "#F8FAFC"
        let barBg = theme.isDarkAppearance ? "#1E293B" : "#FFFFFF"
        let fg = theme.isDarkAppearance ? "#F1F5F9" : "#0F172A"
        let muted = theme.isDarkAppearance ? "#94A3B8" : "#64748B"
        let border = theme.isDarkAppearance ? "#334155" : "#E2E8F0"

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>\(titleEsc) — PilotMap</title>
        <style>
          * { box-sizing: border-box; }
          body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: \(bg); color: \(fg); height: 100vh; display: flex; flex-direction: column; overflow: hidden; }
          header { height: 48px; padding: 0 14px; background: \(barBg); border-bottom: 1px solid \(border); display: flex; align-items: center; gap: 10px; z-index: 5; }
          header h1 { font-size: 14px; font-weight: 600; margin: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 280px; }
          header .spacer { flex: 1; }
          button { background: transparent; border: 1px solid \(border); color: \(fg); border-radius: 6px; padding: 4px 10px; font-size: 12px; cursor: pointer; }
          button.active, button:hover { background: #4F46E5; border-color: #4F46E5; color: #FFF; }
          input[type=search] { background: \(bg); color: \(fg); border: 1px solid \(border); border-radius: 6px; padding: 4px 9px; font-size: 12px; width: 180px; }
          main { flex: 1; display: flex; position: relative; overflow: hidden; }
          #viewport { flex: 1; overflow: hidden; cursor: grab; position: relative; }
          #viewport.dragging { cursor: grabbing; }
          #stage { transform-origin: 0 0; position: absolute; left: 0; top: 0; }
          #outline { display: none; flex: 1; overflow-y: auto; padding: 20px 28px; }
          .outline-item { padding: 6px 10px; border-radius: 6px; cursor: pointer; font-size: 13px; }
          .outline-item:hover { background: rgba(79,70,229,0.12); }
          aside { width: 290px; background: \(barBg); border-left: 1px solid \(border); padding: 16px; overflow-y: auto; }
          aside h2 { margin: 0 0 8px 0; font-size: 15px; }
          .badge { display: inline-block; padding: 2px 8px; border-radius: 99px; font-size: 11px; margin: 2px 4px 2px 0; background: rgba(20,158,163,0.15); color: #0F766E; }
          .prop-row { display: flex; justify-content: space-between; font-size: 12px; padding: 4px 0; border-bottom: 1px solid \(border); }
          .notes { font-size: 12.5px; white-space: pre-wrap; line-height: 1.45; color: \(fg); margin-top: 10px; }
          .muted { color: \(muted); font-size: 12px; }
          a { color: #4F46E5; }
        </style>
        </head>
        <body>
        <header>
          <h1>\(titleEsc)</h1>
          <button id="btnMap" class="active">Map</button>
          <button id="btnOutline">Outline</button>
          <div class="spacer"></div>
          <input id="search" type="search" placeholder="Search topics…">
          <button id="btnOut">−</button>
          <button id="btnReset">100%</button>
          <button id="btnIn">+</button>
          <button id="btnFit">Fit</button>
        </header>
        <main>
          <div id="viewport"><div id="stage">\(svg)</div></div>
          <div id="outline"></div>
          <aside id="details"><div class="muted">Click a topic in the Outline or search to inspect notes, tasks, properties, and links.</div></aside>
        </main>
        <script>
        const TOPICS = \(safeJSON);
        const vp = document.getElementById('viewport');
        const stage = document.getElementById('stage');
        const outlineEl = document.getElementById('outline');
        const detailsEl = document.getElementById('details');
        const searchEl = document.getElementById('search');
        const svgEl = stage.querySelector('svg');
        let scale = 1, tx = 0, ty = 0, dragging = false, sx = 0, sy = 0;

        function apply() { stage.style.transform = `translate(${tx}px, ${ty}px) scale(${scale})`; }
        function fit() {
          if (!svgEl) return;
          const sw = parseFloat(svgEl.getAttribute('width')) || 800;
          const sh = parseFloat(svgEl.getAttribute('height')) || 600;
          const r = vp.getBoundingClientRect();
          scale = Math.min(1.2, Math.max(0.15, Math.min((r.width - 60) / sw, (r.height - 60) / sh)));
          tx = (r.width - sw * scale) / 2; ty = (r.height - sh * scale) / 2;
          apply();
        }
        function isSafeURL(u) {
          const s = String(u || '').trim().toLowerCase();
          return s.startsWith('https://') || s.startsWith('http://') || s.startsWith('mailto:');
        }
        function showDetails(t) {
          let html = `<h2>${escapeHtml(t.title)}</h2>`;
          if (t.task) html += `<div class="muted">${escapeHtml(t.task)}${t.cost ? ' · ' + escapeHtml(t.cost) : ''}</div>`;
          if (t.tags.length) html += '<div style="margin:6px 0">' + t.tags.map(g => `<span class="badge">${escapeHtml(g)}</span>`).join('') + '</div>';
          if (t.props.length) html += '<div style="margin:8px 0">' + t.props.map(([k,v]) => `<div class="prop-row"><span class="muted">${escapeHtml(k)}</span><strong>${escapeHtml(v)}</strong></div>`).join('') + '</div>';
          if (t.links.length) html += '<div style="margin:8px 0">' + t.links.map(([l,u]) => isSafeURL(u) ? `<div><a href="${escapeHtml(u)}" target="_blank" rel="noopener noreferrer">${escapeHtml(l || u)}</a></div>` : `<div class="muted">${escapeHtml(l || u)}</div>`).join('') + '</div>';
          if (t.notes) html += `<div class="notes">${escapeHtml(t.notes)}</div>`;
          detailsEl.innerHTML = html;
        }
        function escapeHtml(s) { return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;'); }
        function renderOutline(q) {
          const lower = (q || '').trim().toLowerCase();
          outlineEl.innerHTML = '';
          TOPICS.forEach(t => {
            if (lower && !(t.title + ' ' + t.notes + ' ' + t.tags.join(' ')).toLowerCase().includes(lower)) return;
            const d = document.createElement('div');
            d.className = 'outline-item';
            d.style.paddingLeft = (10 + t.depth * 20) + 'px';
            d.style.fontWeight = t.depth <= 1 ? '600' : '400';
            d.textContent = (t.task ? (t.isDone ? '✓ ' : '○ ') : '') + t.title;
            if (t.isDone || t.isStrikethrough) d.style.textDecoration = 'line-through';
            d.onclick = () => showDetails(t);
            outlineEl.appendChild(d);
          });
        }
        vp.addEventListener('wheel', e => {
          e.preventDefault();
          const f = e.deltaY < 0 ? 1.12 : 0.89;
          const rect = vp.getBoundingClientRect();
          const px = e.clientX - rect.left, py = e.clientY - rect.top;
          const next = Math.min(3, Math.max(0.15, scale * f));
          tx = px - (px - tx) * (next / scale); ty = py - (py - ty) * (next / scale);
          scale = next; apply();
        }, { passive: false });
        vp.addEventListener('mousedown', e => { dragging = true; sx = e.clientX - tx; sy = e.clientY - ty; vp.classList.add('dragging'); });
        window.addEventListener('mousemove', e => { if (!dragging) return; tx = e.clientX - sx; ty = e.clientY - sy; apply(); });
        window.addEventListener('mouseup', () => { dragging = false; vp.classList.remove('dragging'); });
        document.getElementById('btnIn').onclick = () => { scale = Math.min(3, scale * 1.2); apply(); };
        document.getElementById('btnOut').onclick = () => { scale = Math.max(0.15, scale / 1.2); apply(); };
        document.getElementById('btnReset').onclick = () => { scale = 1; tx = 20; ty = 20; apply(); };
        document.getElementById('btnFit').onclick = fit;
        document.getElementById('btnMap').onclick = () => { vp.style.display='block'; outlineEl.style.display='none'; btnMap.classList.add('active'); btnOutline.classList.remove('active'); };
        document.getElementById('btnOutline').onclick = () => { vp.style.display='none'; outlineEl.style.display='block'; btnOutline.classList.add('active'); btnMap.classList.remove('active'); renderOutline(searchEl.value); };
        searchEl.addEventListener('input', () => { renderOutline(searchEl.value); if (searchEl.value.trim()) { const hit = TOPICS.find(t => t.title.toLowerCase().includes(searchEl.value.toLowerCase())); if (hit) showDetails(hit); } });
        window.addEventListener('load', () => { fit(); renderOutline(''); if (TOPICS.length) showDetails(TOPICS[0]); });
        </script>
        </body>
        </html>
        """
    }
}
