import SwiftUI

struct DropdownOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let symbolName: String?

    var id: Value { value }

    init(_ value: Value, title: String, symbolName: String? = nil) {
        self.value = value
        self.title = title
        self.symbolName = symbolName
    }
}

/// A native-styled downward dropdown button powered by a SwiftUI popover.
/// Avoids macOS 26/27 `NSPopUpButton` issues inside `ScrollView` (where `.controlSize(.small)`
/// menus open centered over the item and immediately dismiss on click).
struct DropdownPicker<SelectionValue: Hashable>: View {
    @Binding var selection: SelectionValue
    let options: [DropdownOption<SelectionValue>]
    var minWidth: CGFloat? = nil
    var fullWidth: Bool = false

    @State private var isPresented: Bool = false
    @State private var hoveredID: SelectionValue?
    @FocusState private var isFocused: Bool

    private var selectedOption: DropdownOption<SelectionValue>? {
        options.first { $0.value == selection }
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 5) {
                if let sym = selectedOption?.symbolName {
                    Image(systemName: sym)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text(selectedOption?.title ?? "")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if fullWidth {
                    Spacer(minLength: 4)
                } else {
                    Spacer(minLength: 2)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minWidth: minWidth, maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .background(Color(nsColor: .controlColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder((isPresented || isFocused) ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: (isPresented || isFocused) ? 1.4 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .accessibilityLabel("Selection menu")
        .accessibilityValue(selectedOption?.title ?? "")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(options) { option in
                        let isSelected = option.value == selection
                        let isHovered = hoveredID == option.value
                        Button {
                            selection = option.value
                            isPresented = false
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(isHovered ? .white : Color.accentColor)
                                    .opacity(isSelected ? 1 : 0)
                                    .frame(width: 12)
                                if let sym = option.symbolName {
                                    Image(systemName: sym)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(isHovered ? .white : .secondary)
                                        .frame(width: 14)
                                }
                                Text(option.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(isHovered ? .white : .primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isHovered ? Color.accentColor : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering {
                                hoveredID = option.value
                            } else if hoveredID == option.value {
                                hoveredID = nil
                            }
                        }
                    }
                }
                .padding(6)
            }
            .frame(minWidth: max(minWidth ?? 130, 140), maxHeight: 320)
        }
    }
}

/// A native-styled button that opens a downward popover of actions (immune to `Menu` dismissal glitches inside `ScrollView`).
struct DropdownActionPopover<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    @Binding var isPresented: Bool
    @ViewBuilder let content: () -> Content
    @FocusState private var isFocused: Bool

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11))
                }
                Text(title)
                    .font(.system(size: 11.5))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder((isPresented || isFocused) ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: (isPresented || isFocused) ? 1.4 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .accessibilityLabel(title)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            content()
        }
    }
}
