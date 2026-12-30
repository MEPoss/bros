import Foundation

// What this copy of the app is called. Pathfinder (Bros until 1.0.8) is this checkout's own build of
// Search (MIT, Office Commun): the same code under a name, a bundle
// identifier, a folder for its data and an icon of its own, so that it sits
// beside Search without sharing its settings or its files, and takes no
// updates from it. Anything else, including a test run, is Search.

enum Brand {
    /// The bundle identifier build.sh gives Pathfinder. It keeps the old name,
    /// as the data folder does (Store.folder): with another, an installed Bros
    /// would refuse the update, and lose its settings, passwords and sites.
    static let forkIdentifier = "app.bros.browser"

    /// The intro's test copy (intro-copy.sh) has an identifier of its own, so it opens beside the real one.
    static let introIdentifier = forkIdentifier + ".intro"

    static var isFork: Bool { [forkIdentifier, introIdentifier].contains(Bundle.main.bundleIdentifier) }

    /// The name shown in the app's own menus and windows.
    static var name: String { isFork ? "Pathfinder" : "Search" }
}
