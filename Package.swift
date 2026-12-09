// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// Repeated identifiers are named constants, so the manifest has a single
// source of truth for each identifier.
let packageName = "FoundationModelsKanban"

// The logging API (the OpenTelemetry design of 2026-09-28). The library links
// the API only and bootstraps no backend. Until a host executable bootstraps a
// backend, each logger of the library does nothing.
let loggingPackage = "swift-log"

// The GraphQL engine: the parser, the validator, and the executor (plan.md
// §12, item 9). FoundationModelsExtras holds the GraphQL toolkit of the family
// and owns the pin of this package (EXTRAS-9 rev 2, rule 2). Extras does not
// re-export it, and a target can link only a product of a package that its own
// manifest declares, so this manifest declares it too. The URL and the version
// floor follow Extras; they are not a choice of this package. The same URL keeps
// one package identity, so `Package.resolved` holds one copy.
let graphQLPackage = "GraphQL"

// The version floor of `graphQLPackage`: the floor that FoundationModelsExtras
// declares.
let graphQLVersionFloor: Version = "4.3.0"

// The schema builder. It makes the GraphQL schema from Swift types, so that
// the Swift types are the one source of truth (plan.md §12, item 9). As for
// `graphQLPackage`, the URL and the version floor follow FoundationModelsExtras,
// which owns the pin.
let graphitiPackage = "Graphiti"

// The version floor of `graphitiPackage`: the floor that FoundationModelsExtras
// declares.
let graphitiVersionFloor: Version = "3.1.0"

// The GitHub organization of the GraphQL engine and the schema builder, as the
// manifest of FoundationModelsExtras names it.
let graphQLSwiftOrg = "https://github.com/GraphQLSwift/"

// The ordered dictionary that a GraphQL `Map` object holds. A patch value
// sorts the keys of each object, so it names this type directly. The loader
// also uses its `Heap` for the k-way merge of the event lists (plan.md §5.3).
let collectionsPackage = "swift-collections"

// The time-sortable identifier package. It is the same package and the same
// version floor as FoundationModelsMultitool (plan.md §8). Each task, each
// comment, each event and each transaction has a ULID (plan.md §3.2, §5.1).
let ulidPackage = "ULID.swift"

// The ranked search of `searchTasks` (plan.md §6.4, §12 item 6). The package
// also brings FoundationModelsRanker (BM25, trigram, cosine, and RRF), which it
// re-exports.
let metadataRegistryPackage = "FoundationModelsMetadataRegistry"

// The embedder protocol `PooledEmbedding` of `searchTasks` (plan.md §6.4).
// FoundationModelsMetadataRegistry takes this protocol, but it does not
// re-export it. Thus the library names this package to name the type. The
// package is already in the graph through FoundationModelsMetadataRegistry.
let extrasPackage = "FoundationModelsExtras"

// The product of FoundationModelsExtras with the operation form of a tool: `@Operation`, `OperationTool`, and
// `OperationResolver`. The tool `kanban` is an `OperationTool` (catalog contract, the noun `task`) with no model
// operation: each operation is GraphQL only.
let operationsProduct = "Operations"

// The host of the `graphql` tool and of code mode in the tests (plan.md §9). The
// tests mount `KanbanOperationTool` in a `MultiTool`, and run the documents of
// the group `kanban` with the `graphql` tool and with `tools.graphql` in a
// `runCode` script. Only the test target links this package. The library does
// not depend on it.
let multitoolPackage = "FoundationModelsMultitool"

// The libgit2 package. The board key reads the git state of a folder with the
// libgit2 C API in the process, and starts no `git` program. Thus the read
// works in the App Sandbox and on a Mac with no developer tools (D128).
// FoundationModelsExtras and FoundationModelsMultitool declare the same URL with
// the same exact version, and two exact versions that are not equal do not
// resolve. Thus a change of the version here needs the same change in those two
// packages. The package compiles libgit2 from C source, so there is no binary
// artifact and no host setup.
let libgit2Package = "swift-libgit2"

// The exact version of `libgit2Package`: the version that FoundationModelsExtras
// and FoundationModelsMultitool declare.
let libgit2Version: Version = "1.9.7"

// The shared folder watcher of the swissarmyhammer family: one FSEvents stream
// for all the watched folders of a process, and the proof that the stream
// gives the events of each folder (card ^rwsx52k). Each board, scan place, and
// folder of a path ref of a host is a folder of one `FolderWatcher`, and the
// host shares that watcher with the other packages of the process. The package
// links swift-log with the same version floor as this manifest.
let folderWatchPackage = "FolderWatch"

// The product of `folderWatchPackage` with the fakes of the FSEvents service and
// of the clock. Only the test target links it.
let folderWatchTestSupportProduct = "FolderWatchTestSupport"

// The URL base of the sibling packages of the swissarmyhammer family. The same
// base as FoundationModelsCodeContext uses.
let swissArmyHammerOrg = "git@github.com:swissarmyhammer/"

let package = Package(
    name: packageName,
    // Commit to macOS 27. FoundationModels v2 and the sibling packages need
    // this floor.
    platforms: [
        .macOS("27.0")
    ],
    products: [
        .library(
            name: packageName,
            targets: [packageName]
        ),
    ],
    dependencies: [
        // The same version ranges as FoundationModelsCodeContext,
        // FoundationModelsExtras and FoundationModelsACPClient, so that one
        // graph resolves each package to one version. Each sibling package
        // that a later step adds is referenced by URL, not by a local path,
        // for the CI reason that FoundationModelsCodeContext states.
        .package(url: "https://github.com/apple/\(loggingPackage).git", from: "1.15.1"),
        // The GraphQL engine and the schema builder follow
        // FoundationModelsExtras: its URLs and its version floors.
        .package(url: "\(graphQLSwiftOrg)\(graphQLPackage).git", from: graphQLVersionFloor),
        .package(url: "\(graphQLSwiftOrg)\(graphitiPackage).git", from: graphitiVersionFloor),
        .package(url: "https://github.com/apple/\(collectionsPackage).git", from: "1.0.0"),
        .package(url: "https://github.com/yaslab/\(ulidPackage).git", from: "1.3.1"),
        .package(url: "https://github.com/danielctull-forks/\(libgit2Package).git", exact: libgit2Version),
        .package(url: "\(swissArmyHammerOrg)\(metadataRegistryPackage).git", branch: "main"),
        .package(url: "\(swissArmyHammerOrg)\(extrasPackage).git", branch: "main"),
        .package(url: "\(swissArmyHammerOrg)\(multitoolPackage).git", branch: "main"),
        .package(url: "\(swissArmyHammerOrg)\(folderWatchPackage).git", branch: "main"),
    ],
    targets: [
        .target(
            name: packageName,
            dependencies: [
                .product(name: "Logging", package: loggingPackage),
                .product(name: graphQLPackage, package: graphQLPackage),
                .product(name: graphitiPackage, package: graphitiPackage),
                .product(name: "OrderedCollections", package: collectionsPackage),
                .product(name: "HeapModule", package: collectionsPackage),
                .product(name: "ULID", package: ulidPackage),
                .product(name: metadataRegistryPackage, package: metadataRegistryPackage),
                .product(name: extrasPackage, package: extrasPackage),
                // The operation form of the tool `kanban` (`KanbanOperationTool`): the `@Operation` types and
                // `OperationTool` of FoundationModelsExtras.
                .product(name: operationsProduct, package: extrasPackage),
                // The C API of libgit2, for the read of the board key.
                .product(name: "libgit2", package: libgit2Package),
                // The file watchers of the boards: `FolderWatcher`, its batches, and the states of the folders.
                .product(name: folderWatchPackage, package: folderWatchPackage),
            ],
            path: "Sources/\(packageName)"
        ),
        // Swift Testing only (plan.md §11). This target holds the unit tests,
        // which need no external system.
        .testTarget(
            name: "\(packageName)Tests",
            dependencies: [
                .target(name: packageName),
                // The tests give variables to the engine as GraphQL `Map`
                // values, and they call the scalar types of the schema.
                .product(name: graphQLPackage, package: graphQLPackage),
                // The warnings tests add a test field to the Graphiti builder
                // of the public schema.
                .product(name: graphitiPackage, package: graphitiPackage),
                // The identity tests make and read `ULID` values.
                .product(name: "ULID", package: ulidPackage),
                // The search tests give a fake `PooledEmbedding` to the engine,
                // and the GraphQL tests read the types of the GraphQL toolkit.
                .product(name: extrasPackage, package: extrasPackage),
                // The tests run the documents of the group `kanban` with the `graphql` tool of a `MultiTool`.
                .product(name: multitoolPackage, package: multitoolPackage),
                // The watcher tests make their own `FolderWatcher` and read its batches and states.
                .product(name: folderWatchPackage, package: folderWatchPackage),
                // The fakes of the FSEvents service: the tests give each event themselves, so no test waits for
                // fseventsd.
                .product(name: folderWatchTestSupportProduct, package: folderWatchPackage),
            ],
            path: "Tests/\(packageName)Tests"
        ),
    ],
    // Swift 6 language mode. It turns on the complete strict concurrency
    // checks for each target.
    swiftLanguageModes: [.v6]
)

// The test target links FoundationModelsMultitool, which reaches
// FoundationModelsRouter and its llama.cpp C++ modules. A Swift module that
// imports a module that has C++ interoperability must also build with C++
// interoperability. Thus only the test target takes the mode. The library
// target stays Swift and C only (libgit2 is a C API), so a consumer of the
// library needs no C++ interoperability. `ManifestTests` pins this, and the
// nested `IntegrationTests/` package is a Swift-only consumer that CI builds.
for target in package.targets where target.type == .test {
    target.swiftSettings = (target.swiftSettings ?? []) + [.interoperabilityMode(.Cxx)]
}
