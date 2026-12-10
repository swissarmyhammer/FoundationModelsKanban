// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

/// The name of the package under test, of its library product, and of the directory that `..` holds.
///
/// The root manifest holds the same name in its own `packageName` constant.
private let productPackageName = "FoundationModelsKanban"

/// The name of the package of the one folder watcher of a process, and of its product. The root manifest holds the
/// same name in its own `folderWatchPackage` constant.
private let folderWatchPackage = "FolderWatch"

/// The name of the package of the GraphQL toolkit, and of its product. The root manifest holds the same name in its
/// own `extrasPackage` constant. A test states its caller with a `GraphQLViewer` of this package, because the door of
/// the board refuses a mutation of an unknown caller (divergence.md §51).
private let extrasPackage = "FoundationModelsExtras"

/// The URL prefix of the swissarmyhammer packages on GitHub. The root manifest holds the same prefix in its own
/// `swissArmyHammerOrg` constant.
private let swissArmyHammerOrg = "git@github.com:swissarmyhammer/"

/// The SwiftPM manifest of the integration suite of FoundationModelsKanban.
///
/// **Why this is a package of its own.** The org test contract (the README of swissarmyhammer/workflows) says:
/// `swift test` at the root runs all the unit tests, and only the unit tests. An environment variable must not select
/// the tests. SwiftPM has no manifest setting that keeps a target out of the default run, so each test target of the
/// root package runs on a bare `swift test`. The root manifest does not name this package, so the root `swift test`
/// cannot see it. Thus the split is a property of the build graph, not a convention. Nothing here reads the
/// environment.
///
/// The two commands are:
///
///     swift test                                     # unit tests
///     swift test --package-path IntegrationTests     # this suite
///
/// **What this suite holds.** The tests that need a real external system, for example real git repos side by side.
/// The first test is a smoke test: it makes a `KanbanGraph` in a temporary git repo and reads the board. Thus the
/// package builds and runs on its own. The suite has no model test: a model reaches the board through the `graphql`
/// tool of a host, and the host tests that tool.
///
/// **The compile coupling that CI needs.** The root build does not compile the files of this package.
/// `.github/workflows/ci.yml` gives `integration-package-path: IntegrationTests` to the shared `swift-ci.yaml`
/// workflow. That input makes the unit job of the shared workflow build this package on each run, and makes the
/// integration job run it.
///
/// **The pinned versions.** The root package follows the `main` branch of its sibling packages, and the committed
/// `../Package.resolved` pins one revision of each. A new resolution of this package gets the newest `main`, which
/// can have an API that the root sources do not compile against. Thus `Package.resolved` of this package is
/// committed, and it pins the same revisions as `../Package.resolved`. When the root pins change, copy them here.
let package = Package(
    name: "\(productPackageName)IntegrationTests",
    // Commit to macOS 27, the same floor as `../Package.swift`. A lower floor here does not resolve against it.
    platforms: [
        .macOS("27.0")
    ],
    dependencies: [
        .package(path: ".."),
        // The host of the tests watches with the one `FolderWatcher` of the test process, as an app does.
        .package(url: "\(swissArmyHammerOrg)\(folderWatchPackage).git", branch: "main"),
        // The viewer of a person, which each test that changes a board gives to the door of the board.
        .package(url: "\(swissArmyHammerOrg)\(extrasPackage).git", branch: "main"),
    ],
    targets: [
        // The integration suite. It links the library product of the root package.
        .testTarget(
            name: "\(productPackageName)IntegrationTests",
            dependencies: [
                .product(name: productPackageName, package: productPackageName),
                .product(name: folderWatchPackage, package: folderWatchPackage),
                .product(name: extrasPackage, package: extrasPackage),
            ],
            path: "Tests/\(productPackageName)IntegrationTests"
        )
    ],
    // Swift 6 language mode, the same as the root package. It turns on the complete strict concurrency checks.
    swiftLanguageModes: [.v6]
)

// No target here takes C++ interoperability. The library product of the root package has none, and this package
// links no llama.cpp module. Thus this package is a Swift-only consumer of the library, and its build in CI proves
// that a consumer needs no C++ interoperability to import `FoundationModelsKanban`.
