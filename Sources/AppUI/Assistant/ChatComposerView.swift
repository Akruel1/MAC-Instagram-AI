import SwiftUI
import AppKit
import DesignSystem

/// AppKit-backed composer so Enter / Shift+Enter / IME composition behave correctly on macOS.
struct ChatComposerView: NSViewRepresentable {
    @Binding var text: String
    var isEnabled: Bool
    var isBusy: Bool
    var onSend: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isBusy: isBusy, onSend: onSend)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let textView = ComposerTextView()
        textView.delegate = context.coordinator
        textView.composerDelegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.string = text
        textView.isEditable = isEnabled && !isBusy
        textView.isSelectable = true
        textView.setAccessibilityLabel("Message Claude")

        scroll.documentView = textView
        context.coordinator.textView = textView
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parentText = $text
        context.coordinator.isBusy = isBusy
        context.coordinator.onSend = onSend
        guard let textView = scrollView.documentView as? ComposerTextView else { return }
        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let max = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, max), length: 0))
        }
        textView.isEditable = isEnabled && !isBusy
        if isEnabled, !isBusy, textView.window?.firstResponder !== textView {
            // Keep focus after send without stealing it from other fields mid-edit.
            if context.coordinator.shouldRestoreFocus {
                textView.window?.makeFirstResponder(textView)
                context.coordinator.shouldRestoreFocus = false
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, ComposerTextViewDelegate {
        var parentText: Binding<String>
        var isBusy: Bool
        var onSend: () -> Void
        var shouldRestoreFocus = false
        fileprivate weak var textView: ComposerTextView?

        init(text: Binding<String>, isBusy: Bool, onSend: @escaping () -> Void) {
            self.parentText = text
            self.isBusy = isBusy
            self.onSend = onSend
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            parentText.wrappedValue = textView.string
        }

        func composerHandleKeyDown(event: NSEvent) -> Bool {
            guard let textView, textView.isEditable else { return false }
            let isComposing = textView.hasMarkedText()
            let key: ChatComposerKey
            switch event.keyCode {
            case 36, 76: // Return / keypad Enter
                key = .return
            case 53: // Escape
                key = .escape
            default:
                return false
            }

            var modifiers = ChatComposerModifiers()
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }

            let action = ChatComposerKeyPolicy.action(
                key: key,
                modifiers: modifiers,
                draft: textView.string,
                isBusy: isBusy,
                isComposing: isComposing
            )
            switch action {
            case .send:
                shouldRestoreFocus = true
                onSend()
                return true
            case .insertNewline:
                textView.insertText("\n", replacementRange: textView.selectedRange())
                return true
            case .ignore:
                // Let IME finish composition; swallow Escape / bare Return when not submitting.
                if isComposing { return false }
                return key == .escape || (key == .return && !modifiers.contains(.shift))
            }
        }
    }
}

private protocol ComposerTextViewDelegate: AnyObject {
    func composerHandleKeyDown(event: NSEvent) -> Bool
}

private final class ComposerTextView: NSTextView {
    weak var composerDelegate: ComposerTextViewDelegate?

    override func keyDown(with event: NSEvent) {
        if composerDelegate?.composerHandleKeyDown(event: event) == true {
            return
        }
        super.keyDown(with: event)
    }
}
