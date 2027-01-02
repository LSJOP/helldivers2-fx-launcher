import Foundation

extension ModManager {
    enum Section: Hashable {
        case online(Feed), library, imports
    }

    struct Browsing {
        var query = ""
        var category = ""
        var platform: ModPlatform?
        var officialOnly = false
        var filter: Filter = .all
        var favoriteItems = false
        var page = 1
    }

    var section: Section {
        switch tab {
        case .featured: .online(feed)
        case .installed: .library
        case .local: .imports
        }
    }

    private var selection: Browsing {
        get { browsing[section] ?? Browsing() }
        set { browsing[section] = newValue }
    }

    func rememberPosition() {
        if gallery == nil, let offset = readPosition?() { offsets[section] = offset }
    }

    func resumeSection() {
        gallery = nil
        // A new tab starts at the page header. Only a deliberate page
        // turn or jump to a related item targets the list anchor.
        restoreOffset = offsets[section] ?? 0
        scrollTicket &+= 1
        filterItems()
    }

    func page(for count: Int) -> ModPage {
        ModPage(count: count, size: pageSize, requested: selection.page)
    }
    var currentPage: Int { selection.page }

    func turn(to page: Int) {
        guard page != selection.page, page > 0 else { return }
        selection.page = page
        gallery = nil
        restoreOffset = nil
        offsets[section] = nil
        scrollTicket &+= 1
    }

    func resizePages(_ size: Int) {
        guard ModPage.sizes.contains(size), pageSize != size else { return }
        pageSize = size
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(size, forKey: "NativeModPageSize") }
        resetPages(in: Array(browsing.keys))
    }

    func resetPages(in sections: [Section]) {
        for key in sections {
            if key == section { turn(to: 1) }
            else { browsing[key]?.page = 1; offsets[key] = nil }
        }
    }

    private func set<Value: Equatable>(_ field: WritableKeyPath<Browsing, Value>, _ value: Value) {
        guard selection[keyPath: field] != value else { return }
        selection[keyPath: field] = value
        turn(to: 1)
        filterItems()
    }

    var query: String {
        get { selection.query }
        set { set(\.query, newValue) }
    }
    var category: String {
        get { selection.category }
        set { set(\.category, newValue) }
    }
    var filter: Filter {
        get { selection.filter }
        set { set(\.filter, newValue) }
    }
    var officialOnly: Bool {
        get { selection.officialOnly }
        set { set(\.officialOnly, newValue) }
    }
    var platform: ModPlatform? {
        get { selection.platform }
        set { set(\.platform, newValue) }
    }
    var favoritesOnly: Bool {
        get { tab == .featured ? feed == .favorites : selection.favoriteItems }
        set {
            if tab == .installed { set(\.favoriteItems, newValue) }
            else if tab == .featured && newValue != (feed == .favorites) {
                feed = newValue ? .favorites : .featured
            }
        }
    }

    func show(_ offer: ModOffer) {
        tab = .featured
        feed = .featured
        platform = nil
        filter = .all
        category = ""
        query = offer.entry.name
        expanded.insert(offer.id)
        viewed(offer)
        if let index = results.filter({ !$0.entry.component }).firstIndex(where: { $0.id == offer.id }) {
            turn(to: 1 + index / pageSize)
        }
        restoreOffset = nil
        scrollTicket &+= 1
    }

    func viewed(_ offer: ModOffer) {
        guard !NativeLocalization.isolatedUXSmoke, preferences.viewed.first != offer.id,
              section != .online(.viewed) else { return }
        change(.view(offer.id))
    }
}
