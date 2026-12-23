import XCTest

/// Every text in the interface has to be present in every translation, and nothing else.
final class LocalizationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testTranslationsMatchTheSource() throws {
        let sources = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Sources/DockPinned"), includingPropertiesForKeys: nil)
        var used: Set<String> = []
        for file in sources where file.pathExtension == "swift" {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: #/\btext\("([^"]+)"\)/#) { used.insert(String(match.1)) }
        }
        XCTAssertFalse(used.isEmpty)

        let languages = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Resources"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
        XCTAssertTrue(languages.contains { $0.lastPathComponent == "en.lproj" })
        for language in languages {
            let table = NSDictionary(contentsOf: language.appendingPathComponent("Localizable.strings")) as? [String: String]
            XCTAssertEqual(Set(table?.keys.map { $0 } ?? []), used, language.lastPathComponent)
        }
    }
}
