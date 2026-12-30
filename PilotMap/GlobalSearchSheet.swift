import SwiftUI
import PilotMapCore

struct GlobalSearchSheet: View {
    @Bindable var controller: MapDocumentController
    @Bindable var library: LibraryManager
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var searchFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var hits: [SearchHit] {
        GlobalSearchEngine.search(
            query: query,
            activeMap: controller.map,
            activeURL: library.activeURL,
            libraryEntries: library.entries,
            currentMapOnly: controller.searchCurrentMapOnly
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search topics, notes, links, boundaries…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .onSubmit {
                        openSelectedHit()
                    }
                Picker("Scope", selection: $controller.searchCurrentMapOnly) {
                    Text("All Maps").tag(false)
                    Text("This Map").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView(
                    "Search Across Your Maps",
                    systemImage: "sparkle.magnifyingglass",
                    description: Text("Type to find any topic title, note, link, boundary label, or relationship.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if hits.isEmpty {
                ContentUnavailableView("No Matches", systemImage: "magnifyingglass", description: Text("Nothing matched “\(query)”."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                            let isSelected = index == selectedIndex
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(hit.topicTitle)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        Text(hit.matchField)
                                            .font(.system(size: 10, weight: .medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                        Spacer()
                                        Text(hit.mapTitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    if hit.breadcrumb.count > 1 {
                                        Text(hit.breadcrumb.dropLast().joined(separator: " › "))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                    if hit.matchField != "Title" {
                                        Text(hit.snippet)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                openHit(hit)
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(width: 600, height: 420)
        .onAppear { searchFocused = true }
        .onChange(of: query) { _, _ in selectedIndex = 0 }
        .onKeyPress(.downArrow) {
            if selectedIndex < hits.count - 1 { selectedIndex += 1 }
            return .handled
        }
        .onKeyPress(.upArrow) {
            if selectedIndex > 0 { selectedIndex -= 1 }
            return .handled
        }
    }

    private func openSelectedHit() {
        let list = hits
        guard list.indices.contains(selectedIndex) else { return }
        openHit(list[selectedIndex])
    }

    private func openHit(_ hit: SearchHit) {
        dismiss()
        if hit.mapID == controller.map.id {
            controller.focusTopic(hit.topicID)
        } else if let url = hit.packageURL {
            library.openMap(at: url, selectTopicID: hit.topicID)
        }
    }
}
