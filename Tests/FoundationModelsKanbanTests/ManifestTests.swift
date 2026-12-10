import Foundation
import Testing

/// Pins the C++ interoperability of the two manifests, and the pins of the nested package.
///
/// Only the test target of the root package takes `.interoperabilityMode(.Cxx)`, because only it links
/// FoundationModelsMultitool, which reaches the llama.cpp C++ modules. The library target must not take the mode. A
/// Swift module that imports a module with C++ interoperability must also build with C++ interoperability, so the mode
/// on the library breaks each Swift-only consumer.
///
/// The nested `IntegrationTests/` package links the library, FolderWatch, and FoundationModelsExtras. It does not link
/// FoundationModelsMultitool. It takes no mode, so it is a Swift-only consumer, and the CI unit job builds it on each
/// run. Its `Package.resolved` pins each package at the revision of the root `Package.resolved` (the README, "Run the
/// tests").
@Suite("Manifest")
struct ManifestTests {
    /// The root manifest, relative to the repository root.
    private static let rootManifestPath = "Package.swift"

    /// The manifest of the nested integration package, relative to the repository root.
    private static let integrationManifestPath = "IntegrationTests/Package.swift"

    /// The pins of the root package, relative to the repository root.
    private static let rootResolvedPath = "Package.resolved"

    /// The pins of the nested integration package, relative to the repository root.
    private static let integrationResolvedPath = "IntegrationTests/Package.resolved"

    /// The setting that turns on C++ interoperability.
    private static let cxxSetting = ".interoperabilityMode(.Cxx)"

    /// The one loop of the root manifest that sets C++ interoperability. It selects the test targets only.
    private static let testTargetLoop = "for target in package.targets where target.type == .test {"

    /// Reads the state of each pin of a `Package.resolved` file: its revision, and its branch or version.
    ///
    /// - Parameter path: The path of the file, relative to the repository root.
    /// - Returns: The state of each pin, by the identity of its package.
    /// - Throws: An error when the file cannot be read or is not a `Package.resolved` file.
    private static func pinStates(at path: String) throws -> [String: [String: String]] {
        let object = try JSONSerialization.jsonObject(with: Data(try RepositoryFile.text(at: path).utf8))
        let pins = try #require((object as? [String: Any])?["pins"] as? [[String: Any]], "\(path) has no pins")
        return Dictionary(
            uniqueKeysWithValues: pins.map { pin in
                (pin["identity"] as? String ?? "", pin["state"] as? [String: String] ?? [:])
            })
    }

    /// Gives the code lines of a manifest, with no comment lines.
    private static func codeLines(at path: String) throws -> [String] {
        try RepositoryFile.lines(at: path)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
    }

    /// The root manifest sets C++ interoperability one time, in the loop over the test targets.
    @Test("Package.swift sets C++ interoperability on the test targets only")
    func rootSetsTheModeOnTestTargetsOnly() throws {
        let lines = try Self.codeLines(at: Self.rootManifestPath)
        let settingIndices = lines.indices.filter { lines[$0].contains(Self.cxxSetting) }

        #expect(settingIndices.count == 1, "Package.swift must set \(Self.cxxSetting) one time; found \(settingIndices.count)")
        let settingIndex = try #require(settingIndices.first)
        #expect(
            settingIndex > 0 && lines[settingIndex - 1] == Self.testTargetLoop,
            "The line before \(Self.cxxSetting) must be \(Self.testTargetLoop)"
        )
    }

    /// The integration package sets no C++ interoperability, so its build proves a Swift-only consumer.
    @Test("IntegrationTests/Package.swift sets no C++ interoperability")
    func integrationPackageSetsNoMode() throws {
        let lines = try Self.codeLines(at: Self.integrationManifestPath)

        #expect(
            !lines.contains { $0.contains(Self.cxxSetting) },
            "IntegrationTests/Package.swift must not set \(Self.cxxSetting)"
        )
    }

    /// Each pin of the integration package has the state of the same pin of the root package, so the nested package
    /// builds the same revisions as the root package.
    @Test("IntegrationTests/Package.resolved pins each package at the revision of the root Package.resolved")
    func integrationPinsAreRootPins() throws {
        let root = try Self.pinStates(at: Self.rootResolvedPath)
        let integration = try Self.pinStates(at: Self.integrationResolvedPath)
        let differing = integration.filter { identity, state in root[identity] != state }.keys.sorted()
        #expect(!integration.isEmpty)
        #expect(differing == [], "These pins differ from the root pins: \(differing)")
    }
}
