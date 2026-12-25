import UIKit

/// Apple's own tab bar (iPhone, iPhone Duo) and side menu (iPad, open Duo), so the glass, the shrinking on scroll and
/// VoiceOver are the system's. Every tab shows the same web page view.
final class ShellController: UITabBarController, UITabBarControllerDelegate {
    private static let scan = "#scan", menu = "#menu"
    let web = WebController()
    private(set) var page: Page?
    private var built: Page.Menus?
    private var shown = false
    private var modal = false
    private let touch = UISelectionFeedbackGenerator()
    private var cover: UIView?
    private lazy var menuPage = HostController(shell: self)
    private lazy var menuList = MenuController(shell: self)

    private var compact: Bool { traitCollection.horizontalSizeClass == .compact }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        mode = .tabSidebar
        view.tintColor = .brand
        tabBarMinimizeBehavior = .onScrollDown
        web.shell = self
        // The Duo opened or closed, or an iPad window changed width.
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (shell: ShellController, _) in shell.follow(resized: true) }
        tabs = [UITab(title: "", image: nil, identifier: "start") { [unowned self] _ in host() }]
        setTabBarHidden(true, animated: false)
        sidebar.isHidden = true
        coverUp()
    }

    // MARK: The start screen, kept until the first page is drawn: no white flash

    private func coverUp() {
        let start = UIView(frame: view.bounds)
        start.backgroundColor = UIColor(named: "Launch")
        start.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let mark = UIImageView(image: UIImage(named: "LaunchMark"))
        mark.translatesAutoresizingMaskIntoConstraints = false
        start.addSubview(mark)
        NSLayoutConstraint.activate([mark.centerXAnchor.constraint(equalTo: start.centerXAnchor), mark.centerYAnchor.constraint(equalTo: start.centerYAnchor)])
        view.addSubview(start)
        cover = start
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.uncover() }
    }

    func uncover() {
        guard let start = cover else { return }
        cover = nil
        UIView.animate(withDuration: 0.25, animations: { start.alpha = 0 }) { _ in start.removeFromSuperview() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let cover { view.bringSubviewToFront(cover) }
    }

    // MARK: Colours

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        followSystemLook()
        view.window?.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindow, _: UITraitCollection) in self?.followSystemLook() }
    }

    /// The menus follow the look chosen on the website; the page itself must keep seeing the phone's own light or dark.
    private func followSystemLook() {
        web.view.overrideUserInterfaceStyle = view.window?.traitCollection.userInterfaceStyle ?? .unspecified
    }

    /// The page's own colour runs on under the glass bars, and the clock stays readable on it.
    private func paint(_ page: Page) {
        let g = page.ground ?? []
        let colour = g.count == 3 ? UIColor(red: CGFloat(g[0]) / 255, green: CGFloat(g[1]) / 255, blue: CGFloat(g[2]) / 255, alpha: 1) : page.dark ? .black : .white
        guard view.backgroundColor != colour else { return }
        view.backgroundColor = colour
        web.parent?.view.backgroundColor = colour
        web.webView?.underPageBackgroundColor = colour
        web.setStatusBarStyle(colour.isDark ? .lightContent : .darkContent)
    }

    override var childForStatusBarStyle: UIViewController? { web }

    // MARK: From the page

    func show(_ next: Page) {
        let first = page?.menus == nil
        page = next
        let look: UIUserInterfaceStyle = next.dark ? .dark : .light
        if overrideUserInterfaceStyle != look { overrideUserInterfaceStyle = look }
        paint(next)
        guard let menus = next.menus else { return setShown(false) }
        setShown(true) // before the tabs are made: a tab made while the bars are hidden keeps too much room at the top on iPad
        if built.map({ !$0.sameTabs(as: menus) }) ?? true { build(menus) }
        built = menus
        tab(forIdentifier: "/inbox")?.badgeValue = menus.inbox
        follow(resized: first)
        (web.parent as? HostController)?.refresh(next)
        menuList.refresh(menus)
    }

    /// A dialog of the page is open: the tab bar makes room for the form and takes no taps.
    func setModal(_ open: Bool) {
        guard modal != open else { return }
        modal = open
        setTabBarHidden(!shown || modal, animated: true)
        web.navigationController?.navigationBar.isUserInteractionEnabled = !modal
    }

    private func setShown(_ value: Bool) {
        guard shown != value else { return }
        shown = value
        web.navigationController?.setNavigationBarHidden(!value, animated: false)
        // Open from the start on a wide window; on a narrower or upright one it would lie over the page.
        sidebar.isHidden = !value || view.bounds.width < 1000 || view.bounds.width < view.bounds.height
        setTabBarHidden(!value || modal, animated: false)
    }

    private func host() -> UIViewController { navigation(HostController(shell: self)) }

    private func navigation(_ root: UIViewController) -> UINavigationController {
        let nav = UINavigationController(rootViewController: root)
        nav.setNavigationBarHidden(!shown && root is HostController, animated: false)
        return nav
    }

    private func build(_ m: Page.Menus) {
        func make(_ p: Page.Place) -> UITab { UITab(title: p.title, image: symbol(p.symbol), identifier: p.path) { [unowned self] _ in host() } }
        var all = m.bar.map(make)
        if let title = m.scan {
            all.insert(UITab(title: title, image: symbol("barcode.viewfinder"), identifier: Self.scan) { _ in UIViewController() }, at: min(2, all.count))
        }
        all.append(UITab(title: m.menu, image: symbol("list.bullet"), identifier: Self.menu) { [unowned self] _ in
            menuList.navigationController ?? navigation(menuList)
        })
        compactTabIdentifiers = nil
        let bar = all.map(\.identifier)
        for (n, group) in m.groups.enumerated() {
            let items = group.items.filter { !bar.contains($0.path) }.map { place in
                let tab = UITab(title: place.title, image: symbol(place.symbol), identifier: "side:" + place.path) { [unowned self] _ in self.host() }
                tab.preferredPlacement = .sidebarOnly
                return tab
            }
            if group.title.isEmpty { all += items; continue }
            let section = UITabGroup(title: group.title, image: nil, identifier: "group.\(n)", children: items) { [unowned self] _ in self.host() }
            section.preferredPlacement = .sidebarOnly
            all.append(section)
        }
        setTabs(all, animated: false)
        compactTabIdentifiers = bar
    }

    /// On a phone a tab stays where the person put it, as in Apple's own apps. The side menu follows the page.
    private func follow(resized: Bool) {
        guard let m = page?.menus else { return }
        let bar = m.bar.map(\.path) + [Self.menu]
        if compact {
            let now = selectedTab?.identifier ?? ""
            if resized, !bar.contains(now) {
                if let open = m.openBar, let tab = tab(forIdentifier: open) { selectedTab = tab } else { showInMenu() }
            }
        } else if let id = m.open.map({ "side:" + $0 }), let tab = tab(forIdentifier: id) {
            if selectedTab?.identifier != id { selectedTab = tab }
        } else if let open = m.openBar, selectedTab?.identifier != open, let tab = tab(forIdentifier: open) {
            selectedTab = tab
        }
    }

    // MARK: From the person

    /// Only called for a real tap, on the open tab too (then the page returns to its start or scrolls to its top).
    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        guard !modal else { return false }
        touch.selectionChanged()
        switch tab.identifier {
        case Self.scan:
            // The scanner is a sheet of the page, so the page must be in sight.
            if selectedTab?.identifier == Self.menu { showInMenu(animated: false) }
            web.run("scan")
            return false
        case Self.menu:
            if selectedTab?.identifier == Self.menu { menuList.navigationController?.popToRootViewController(animated: true) }
            return true
        default:
            let path = tab.identifier.replacingOccurrences(of: "side:", with: "")
            guard path.hasPrefix("/") else { return false }
            web.run("go", path)
            return true
        }
    }

    /// From the menu list, an alert or the Live Activity.
    func open(_ path: String) {
        if selectedTab?.identifier == Self.menu { showInMenu() }
        page?.menus == nil ? web.load(path) : web.run("go", path)
    }

    private func showInMenu(animated: Bool = true) {
        guard let tab = tab(forIdentifier: Self.menu) else { return }
        let nav = menuList.navigationController ?? (tab.viewController as? UINavigationController)
        if nav?.topViewController !== menuPage { nav?.pushViewController(menuPage, animated: animated && selectedTab === tab) }
        if selectedTab !== tab { selectedTab = tab }
    }

    fileprivate func adopted(by host: HostController) {
        host.navigationController?.setNavigationBarHidden(!shown, animated: false)
        host.navigationController?.navigationBar.isUserInteractionEnabled = !modal
        if let page { host.refresh(page) }
    }

    func settings() {
        guard presentedViewController == nil else { return }
        present(SettingsView.sheet(), animated: true)
    }
}

/// One tab's place for the shared page view, with the glass buttons above it.
final class HostController: UIViewController {
    private unowned let shell: ShellController
    private var drawn: Page?

    init(shell: ShellController) {
        self.shell = shell
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // The edge swipe belongs to the page's own way back.
        navigationController?.interactivePopGestureRecognizer?.isEnabled = false
        navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = false
        adopt()
    }

    private func adopt() {
        let web = shell.web
        guard web.parent !== self, let page = web.view else { return }
        web.willMove(toParent: nil)
        web.removeFromParent()
        addChild(web)
        page.frame = view.bounds
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(page) // moves it straight from the old tab, so the page never goes blank or reloads
        web.didMove(toParent: self)
        setContentScrollView(web.webView?.scrollView)
        view.backgroundColor = shell.view.backgroundColor
        shell.adopted(by: self)
        shell.setNeedsStatusBarAppearanceUpdate()
    }

    func refresh(_ page: Page) {
        // The glass buttons stay as they are from page to page: new ones would blink.
        guard let m = page.menus, drawn?.lang != page.lang || !(drawn?.menus?.sameButtons(as: m) ?? false) else { return }
        drawn = page
        navigationItem.title = m.unit
        navigationItem.subtitle = m.season
        let inMenu = navigationController?.viewControllers.first !== self
        navigationItem.leftBarButtonItems = m.back ? [button("chevron.backward", say("Back", "পেছনে")) { $0.web.run("back") }] : inMenu ? nil : [account(m)]
        var right = [season(m)]
        if let search = m.search { right.append(button(search.symbol, search.title) { $0.web.run("go", search.path) }) }
        navigationItem.rightBarButtonItems = right
    }

    private func button(_ name: String, _ label: String, _ act: @escaping (ShellController) -> Void) -> UIBarButtonItem {
        let item = UIBarButtonItem(primaryAction: UIAction(image: symbol(name)) { [weak shell] _ in shell.map(act) })
        item.accessibilityLabel = label
        return item
    }

    /// The unit and season switcher of the website.
    private func season(_ m: Page.Menus) -> UIBarButtonItem {
        func list(_ title: String, _ field: String, _ choices: [Page.Choice]) -> UIMenu {
            UIMenu(title: title, options: .displayInline, children: choices.map { choice in
                UIAction(title: choice.title, subtitle: choice.detail, state: choice.current == true ? .on : .off) { [weak shell] _ in
                    if choice.current != true { shell?.web.run("choose", field, choice.id) }
                }
            })
        }
        var parts = [list(say("Season", "মৌসুম"), "season_id", m.seasons)]
        if m.units.count > 1 { parts.insert(list(say("Storage unit", "হিমাগার"), "unit_id", m.units), at: 0) }
        let item = UIBarButtonItem(image: symbol("calendar"), menu: UIMenu(children: parts))
        item.accessibilityLabel = say("Switch unit or season", "হিমাগার বা মৌসুম বদলান")
        return item
    }

    private func account(_ m: Page.Menus) -> UIBarButtonItem {
        let shell = shell
        let item = UIBarButtonItem(image: symbol("person.crop.circle"), menu: AccountMenu.make(m, shell))
        item.accessibilityLabel = say("Account menu", "ব্যবহারকারীর মেনু")
        return item
    }
}

@MainActor enum AccountMenu {
    static func make(_ m: Page.Menus, _ shell: ShellController) -> UIMenu {
        let pages = m.account.map { place in UIAction(title: place.title, image: symbol(place.symbol)) { [weak shell] _ in shell?.open(place.path) } }
        let looks = ["light": "sun.max", "dark": "moon", "system": "circle.lefthalf.filled"]
        let look = UIMenu(title: say("Appearance", "রঙের ধরন"), image: symbol("circle.lefthalf.filled"), children: m.themes.map { choice in
            UIAction(title: choice.title, image: symbol(looks[choice.id] ?? "circle"), state: choice.id == m.theme ? .on : .off) { [weak shell] _ in shell?.web.run("theme", choice.id) }
        })
        let language = UIMenu(title: say("Language", "ভাষা"), image: symbol("globe"), children: [("bn", "বাংলা"), ("en", "English")].map { id, title in
            UIAction(title: title, state: (id == "bn") == Words.bangla ? .on : .off) { [weak shell] _ in shell?.web.run("language", id) }
        })
        let settings = UIAction(title: say("Live Activity and alerts", "লাইভ অ্যাক্টিভিটি ও সতর্কবার্তা"), image: symbol("bell.badge")) { [weak shell] _ in shell?.settings() }
        let out = UIAction(title: m.signOut, image: symbol("rectangle.portrait.and.arrow.right"), attributes: .destructive) { [weak shell] _ in shell?.web.run("signOut") }
        return UIMenu(title: m.name, children: [UIMenu(options: .displayInline, children: pages), UIMenu(options: .displayInline, children: [settings, look, language]), UIMenu(options: .displayInline, children: [out])])
    }
}
