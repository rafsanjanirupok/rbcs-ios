import ObjectiveC
import UIKit

/// Apple's tab bar, side menu, titles, pop-up menus and questions take no font of ours, but they all write with UILabel.
/// So every label of the app gets Kalpurush for its Bangla.
enum BanglaLabels {
    static func start() {
        swap(UILabel.self, #selector(setter: UILabel.font), #selector(UILabel.rb_setFont(_:)))
        swap(UILabel.self, #selector(setter: UILabel.text), #selector(UILabel.rb_setText(_:)))
        swap(UILabel.self, #selector(setter: UILabel.attributedText), #selector(UILabel.rb_setAttributedText(_:)))
        swap(UITextField.self, #selector(setter: UITextField.font), #selector(UITextField.rb_setFont(_:)))
    }

    private static func swap(_ type: AnyClass, _ old: Selector, _ new: Selector) {
        guard let a = class_getInstanceMethod(type, old), let b = class_getInstanceMethod(type, new) else { return }
        method_exchangeImplementations(a, b)
    }

    fileprivate static func has(_ text: String?) -> Bool { text?.unicodeScalars.contains { (0x0964...0x09FF).contains($0.value) } ?? false }
}

private extension UIFont {
    /// Only the names in Apple's tab bar are 10 points; Kalpurush is drawn smaller than Apple's letters and needs more there.
    var readable: UIFont { Words.bangla && pointSize == 10 ? withSize(12.5).withKalpurush : withKalpurush }
}

// After the swap each of these names calls Apple's own method.
private extension UILabel {
    @objc func rb_setFont(_ font: UIFont?) { rb_setFont(font?.readable) }

    @objc func rb_setText(_ text: String?) {
        // A label that was never given a font still has Apple's.
        if BanglaLabels.has(text), let now = font, now.readable !== now { rb_setFont(now.readable) }
        rb_setText(text)
    }

    @objc func rb_setAttributedText(_ text: NSAttributedString?) {
        guard let text, BanglaLabels.has(text.string) else { return rb_setAttributedText(text) }
        let ours = NSMutableAttributedString(attributedString: text)
        ours.enumerateAttribute(.font, in: NSRange(location: 0, length: ours.length)) { value, range, _ in
            if let font = (value as? UIFont) ?? self.font { ours.addAttribute(.font, value: font.readable, range: range) }
        }
        rb_setAttributedText(ours)
    }
}

private extension UITextField {
    @objc func rb_setFont(_ font: UIFont?) { rb_setFont(font?.withKalpurush) }
}
