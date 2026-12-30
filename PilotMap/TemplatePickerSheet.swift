import SwiftUI
import PilotMapCore

struct TemplatePickerSheet: View {
    @Bindable var library: LibraryManager
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 185, maximum: 230), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("New Map from Template").font(.headline)
                    Text("Pick a starter structure — you can switch layouts or customize anytime.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(MapTemplateLibrary.all) { template in
                        Button {
                            library.createMapFromTemplate(template)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: template.symbolName)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(Color(hex: template.accentHex))
                                        .frame(width: 34, height: 34)
                                        .background(Color(hex: template.accentHex).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                                    Spacer()
                                    Text(template.category)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                                Text(template.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(template.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(3)
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 680, height: 500)
    }
}
