import SwiftUI
import AppKit
import PilotMapCore

// MARK: - Inline Editor NSTextView

final class InlineEditorTextView: NSTextView {
    var onCommit: ((String, Bool) -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers ?? ""
        if let scalar = chars.unicodeScalars.first {
            switch Int(scalar.value) {
            case 13, 3: // Return / Enter
                if mods.contains(.shift) || mods.contains(.option) {
                    insertNewline(nil)
                    return
                }
                onCommit?(string, false)
                return
            case 9: // Tab
                onCommit?(string, true)
                return
            case 27: // Escape
                onCancel?()
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }
}

// MARK: - NSViewRepresentable (Direct NSTextView, no NSScrollView)

struct InlineTextViewRepresentable: NSViewRepresentable {
    @Bindable var controller: MapDocumentController
    let nodeID: UUID
    let initialText: String
    let depth: Int
    let zoom: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, nodeID: nodeID)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: InlineEditorTextView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeNSView(context: Context) -> InlineEditorTextView {
        let tv = InlineEditorTextView(frame: .zero)
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.drawsBackground = false
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.heightTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainerInset = NSSize(width: 8, height: 6)
        tv.string = initialText
        tv.textColor = .textColor
        tv.alignment = depth == 0 ? .center : .left
        tv.font = scaledFont()
        tv.onCommit = { [weak coord = context.coordinator] text, addChild in
            coord?.commit(text: text, addChildAfter: addChild)
        }
        tv.onCancel = { [weak coord = context.coordinator] in
            coord?.cancel()
        }

        DispatchQueue.main.async { [weak tv, weak coord = context.coordinator] in
            guard let tv, let coord, !coord.isFinishingEdit, !coord.didRequestFocus else { return }
            coord.didRequestFocus = true
            tv.window?.makeFirstResponder(tv)
            tv.selectAll(nil)
        }
        return tv
    }

    func updateNSView(_ nsView: InlineEditorTextView, context: Context) {
        context.coordinator.controller = controller
        let desiredFont = scaledFont()
        if nsView.font != desiredFont {
            nsView.font = desiredFont
        }
        let desiredAlignment: NSTextAlignment = depth == 0 ? .center : .left
        if nsView.alignment != desiredAlignment {
            nsView.alignment = desiredAlignment
        }
    }

    private func scaledFont() -> NSFont {
        let base = TopicTextMeasurer.font(for: depth, style: controller.map.nodes[nodeID]?.style)
        return NSFont(descriptor: base.fontDescriptor, size: max(11, base.pointSize * zoom)) ?? base
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var controller: MapDocumentController
        let nodeID: UUID
        var isFinishingEdit: Bool = false
        var didRequestFocus: Bool = false

        init(controller: MapDocumentController, nodeID: UUID) {
            self.controller = controller
            self.nodeID = nodeID
        }

        func commit(text: String, addChildAfter: Bool) {
            guard !isFinishingEdit, controller.editingNodeID == nodeID else { return }
            isFinishingEdit = true
            controller.commitEdit(nodeID, newTitle: text, addChildAfter: addChildAfter)
        }

        func cancel() {
            guard !isFinishingEdit, controller.editingNodeID == nodeID else { return }
            isFinishingEdit = true
            controller.cancelEdit()
        }

        func textDidEndEditing(_ notification: Notification) {
            guard !isFinishingEdit,
                  controller.editingNodeID == nodeID,
                  let tv = notification.object as? NSTextView else { return }
            isFinishingEdit = true
            let finalText = tv.string
            DispatchQueue.main.async { [weak controller] in
                guard let controller, controller.editingNodeID == self.nodeID else { return }
                controller.commitEdit(self.nodeID, newTitle: finalText, addChildAfter: false)
            }
        }
    }
}

// MARK: - SwiftUI Overlay Positioned Over the Edited Topic

struct InlineTopicEditorOverlay: View {
    @Bindable var controller: MapDocumentController
    let nodeID: UUID
    let nodeLayout: NodeLayout

    var body: some View {
        let zoom = controller.zoomScale
        let pan = controller.panOffset
        let viewport = controller.viewportSize
        let frame = nodeLayout.frame

        let midX = CGFloat(frame.midX) * zoom + pan.x + viewport.width / 2
        let midY = CGFloat(frame.midY) * zoom + pan.y + viewport.height / 2
        let width = max(CGFloat(frame.width) * zoom + 28, 170)
        let height = max(CGFloat(frame.height) * zoom + 12, 40)
        let initialTitle = controller.map.nodes[nodeID]?.title ?? ""

        InlineTextViewRepresentable(
            controller: controller,
            nodeID: nodeID,
            initialText: initialTitle,
            depth: nodeLayout.depth,
            zoom: zoom
        )
        .frame(width: width, height: height)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .position(x: midX, y: midY)
    }
}
