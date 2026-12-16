import SwiftUI
import UIKit

/// Lets a screen reach its editor: put a picture's [IMG=key] where the cursor is, or focus it.
@MainActor
final class AltMarkEditorController {
    fileprivate weak var textView: UITextView?
    fileprivate var bar: UIView?

    /// On its own line after the cursor, like the bar's Insert menu (and undoable).
    func insertOnOwnLine(_ text: String) -> Bool {
        guard let bar, textView != nil else { return false }
        AAEditorBarInsert(bar, text)
        return true
    }

    func focus() { textView?.becomeFirstResponder() }
}

/// A text editor for long AltMark text (posts, bios) with ios-xp's AltMark bar above the keyboard.
/// It grows with its text, so it can sit inside a scroll view or a form.
struct AltMarkEditor: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var font: UIFont = .systemFont(ofSize: 17)
    var minHeight: CGFloat = 160
    var controller: AltMarkEditorController?

    func makeUIView(context: Context) -> PlaceholderTextView {
        let view = PlaceholderTextView()
        view.font = font
        view.textColor = .white
        view.tintColor = UIColor(Theme.accent)
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.autocorrectionType = .yes
        view.smartQuotesType = .no // AltMark tags use straight characters
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = AAEditorBarCreate(view)
        view.inputAccessoryView = bar
        context.coordinator.bar = bar
        controller?.textView = view
        controller?.bar = bar
        return view
    }

    func updateUIView(_ view: PlaceholderTextView, context: Context) {
        context.coordinator.parent = self
        view.placeholder = placeholder
        // Never while composing a character (marked text), or the input method loses it.
        if view.text != text, view.markedTextRange == nil {
            view.text = text
        }
        view.showsPlaceholder = text.isEmpty
        controller?.textView = view
        controller?.bar = context.coordinator.bar
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: PlaceholderTextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 320
        let fitted = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(minHeight, ceil(fitted.height)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    static func dismantleUIView(_ view: PlaceholderTextView, coordinator: Coordinator) {
        view.resignFirstResponder()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AltMarkEditor
        var bar: UIView?

        init(parent: AltMarkEditor) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            (view as? PlaceholderTextView)?.showsPlaceholder = view.text.isEmpty
            if let bar { AAEditorBarRefresh(bar) }
        }
    }
}

/// A text view with a grey placeholder while it's empty.
final class PlaceholderTextView: UITextView {
    private let label = UILabel()

    var placeholder = "" { didSet { label.text = placeholder } }
    var showsPlaceholder = true { didSet { label.isHidden = !showsPlaceholder } }

    override var font: UIFont? { didSet { label.font = font } }

    init() {
        super.init(frame: .zero, textContainer: nil)
        label.textColor = UIColor.white.withAlphaComponent(0.35)
        label.numberOfLines = 0
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // Leaving the screen (sheet closed, Preview shown) while typing would leave the editor bar
    // docked with no keyboard, and every screen after it would keep room for a keyboard that
    // isn't there. Giving up the keyboard first takes the bar away with it.
    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil, isFirstResponder { resignFirstResponder() }
        super.willMove(toWindow: newWindow)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width - textContainerInset.left - textContainerInset.right
        let size = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        label.frame = CGRect(x: textContainerInset.left, y: textContainerInset.top, width: width, height: size.height)
    }
}
