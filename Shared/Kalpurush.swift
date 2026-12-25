import SwiftUI
import UIKit

/// Bangla letters and digits in Kalpurush, everything else in Apple's own font, as on the website.
extension UIFont {
    private static let made = NSCache<UIFont, UIFont>()

    var withKalpurush: UIFont {
        if let ready = Self.made.object(forKey: self) { return ready }
        // Labels ask for the same few fonts again and again, so every answer is kept.
        let done = familyName == "Kalpurush" || fontDescriptor.object(forKey: .cascadeList) != nil
        let font = done ? self : UIFont(descriptor: fontDescriptor.addingAttributes([.cascadeList: [UIFontDescriptor(name: isStrong ? "RBCSBangla-Bold" : "Kalpurush", size: pointSize)]]), size: pointSize)
        Self.made.setObject(font, forKey: self)
        Self.made.setObject(font, forKey: font)
        return font
    }

    /// Kalpurush has one weight only; headings and figures use the heavier cut made from it (tools/bold.py).
    private var isStrong: Bool {
        let traits = fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return (traits?[.weight] as? NSNumber).map { CGFloat($0.doubleValue) >= UIFont.Weight.semibold.rawValue - 0.01 } ?? fontDescriptor.symbolicTraits.contains(.traitBold)
    }
}

/// The same for SwiftUI: the settings sheet and the Live Activity.
func face(_ style: UIFont.TextStyle, _ weight: UIFont.Weight? = nil) -> Font {
    let base = UIFont.preferredFont(forTextStyle: style)
    return Font((weight.map { UIFont.systemFont(ofSize: base.pointSize, weight: $0) } ?? base).withKalpurush as CTFont)
}
