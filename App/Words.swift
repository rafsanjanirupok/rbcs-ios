import UIKit

/// The app's own few words follow the language chosen on the website.
enum Words {
    static var bangla: Bool {
        get { UserDefaults.standard.object(forKey: "bangla") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "bangla") }
    }
}

func say(_ english: String, _ bengali: String) -> String { Words.bangla ? bengali : english }

extension String {
    /// Bangla digits as 0–9.
    var ascii: String { String(String.UnicodeScalarView(unicodeScalars.map { (0x09E6...0x09EF).contains($0.value) ? Unicode.Scalar($0.value - 0x09E6 + 48)! : $0 })) }
    /// The figure in a text such as "৳ ১,২৩৪.৫০".
    var figure: Double? { Double(ascii.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }.trimmingCharacters(in: ["."])) }
}
