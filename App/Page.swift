import UIKit

/// What a page of the website told the app (page.js).
struct Page: Decodable, Equatable {
    struct Place: Decodable, Equatable, Hashable { let path: String; let title: String; let symbol: String }
    struct Group: Decodable, Equatable { let title: String; let items: [Place] }
    struct Choice: Decodable, Equatable { let id: String; let title: String; let detail: String?; let current: Bool? }
    struct Menus: Decodable, Equatable {
        let bar: [Place]
        let groups: [Group]
        let scan: String?
        let menu: String
        let inbox: String?
        let open: String?
        let openBar: String?
        let back: Bool
        let unit: String
        let season: String
        let units: [Choice]
        let seasons: [Choice]
        let name: String
        let account: [Place]
        let signOut: String
        let themes: [Choice]
        let theme: String
        let scope: String?

        var search: Place? { groups.flatMap(\.items).first { $0.path == "/search" } }
        func has(_ path: String) -> Bool { groups.contains { $0.items.contains { $0.path == path } } }
        /// Everything the buttons above the page hold.
        func sameButtons(as o: Menus) -> Bool {
            back == o.back && unit == o.unit && season == o.season && units == o.units && seasons == o.seasons && name == o.name
                && account == o.account && signOut == o.signOut && themes == o.themes && theme == o.theme && search == o.search
        }
        func sameTabs(as other: Menus) -> Bool { bar == other.bar && groups == other.groups && scan == other.scan && menu == other.menu }
    }
    let lang: String
    let dark: Bool
    /// The colour behind the page: red, green, blue. Nil when the page names none.
    let ground: [Int]?
    let path: String
    let title: String
    /// Nil on the sign-in and print pages.
    let menus: Menus?
}

/// The app's own few words follow the language chosen on the website.
enum Words {
    static var bangla: Bool {
        get { UserDefaults.standard.object(forKey: "bangla") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "bangla") }
    }
}

func say(_ english: String, _ bengali: String) -> String { Words.bangla ? bengali : english }

func symbol(_ name: String) -> UIImage? { UIImage(systemName: name) ?? UIImage(systemName: "circle") }

extension UIColor {
    static let brand = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.50, green: 0.84, blue: 0.66, alpha: 1) : UIColor(red: 0.12, green: 0.31, blue: 0.24, alpha: 1) }
    var isDark: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: nil)
        return 0.299 * r + 0.587 * g + 0.114 * b < 0.5
    }
}
