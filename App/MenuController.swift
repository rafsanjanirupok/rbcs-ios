import UIKit

/// The website's whole menu as a list of the phone's own, with a search field.
final class MenuController: UICollectionViewController, UISearchResultsUpdating {
    private unowned let shell: ShellController
    private var menus: Page.Menus?
    private var source: UICollectionViewDiffableDataSource<String, Row>!
    private let finder = UISearchController()

    /// The same page may stand in two groups, so a row carries its group.
    private struct Row: Hashable { let group: String; let place: Page.Place }

    init(shell: ShellController) {
        self.shell = shell
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout { section, environment in
            var list = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            list.headerMode = .supplementary
            return NSCollectionLayoutSection.list(using: list, layoutEnvironment: environment)
        })
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .always
        navigationController?.navigationBar.prefersLargeTitles = true
        finder.searchResultsUpdater = self
        finder.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = finder
        navigationItem.hidesSearchBarWhenScrolling = false
        collectionView.keyboardDismissMode = .onDrag
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { cell, _, row in
            var content = cell.defaultContentConfiguration()
            content.text = row.place.title
            content.image = symbol(row.place.symbol)
            content.imageProperties.tintColor = .brand
            content.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 0)
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.source.sectionIdentifier(for: path.section)
            view.contentConfiguration = content
        }
        source = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, path, row in list.dequeueConfiguredReusableCell(using: cell, for: path, item: row) }
        source.supplementaryViewProvider = { list, _, path in list.dequeueConfiguredReusableSupplementary(using: header, for: path) }
        draw()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: false)
    }

    func refresh(_ next: Page.Menus) {
        let same = menus.map { $0.sameTabs(as: next) && $0.sameButtons(as: next) } ?? false
        menus = next
        if isViewLoaded, !same { draw() }
    }

    func updateSearchResults(for searchController: UISearchController) { draw() }

    private func draw() {
        guard let menus else { return }
        title = menus.menu
        finder.searchBar.placeholder = say("Find a menu", "মেনু খুঁজুন")
        let account = UIBarButtonItem(image: symbol("person.crop.circle"), menu: AccountMenu.make(menus, shell))
        account.accessibilityLabel = say("Account menu", "ব্যবহারকারীর মেনু")
        navigationItem.rightBarButtonItem = account
        let words = (finder.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        var list = NSDiffableDataSourceSnapshot<String, Row>()
        for group in menus.groups {
            let name = group.title.isEmpty ? menus.bar.first?.title ?? "" : group.title
            let rows = group.items.filter { words.isEmpty || $0.title.localizedStandardContains(words) || name.localizedStandardContains(words) }
            guard !rows.isEmpty, !list.sectionIdentifiers.contains(name) else { continue }
            list.appendSections([name])
            list.appendItems(rows.map { Row(group: name, place: $0) }, toSection: name)
        }
        contentUnavailableConfiguration = list.numberOfItems == 0 ? UIContentUnavailableConfiguration.search() : nil
        source.apply(list, animatingDifferences: view.window != nil)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let row = source.itemIdentifier(for: indexPath) else { return }
        shell.open(row.place.path)
    }
}
