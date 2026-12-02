import XCTest
@testable import UebersichtCore

final class SourcesTests: XCTestCase {
    func testCollidingIDsHaveAStableWinnerAndCanFallBackToTheNextSource() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("z/clocks")
        let second = root.appendingPathComponent("a/clocks")
        for directory in [first, second] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: directory.appendingPathComponent("my.clock.jsx"))
        }
        let preferred = first.appendingPathComponent("my-clock.jsx")
        try Data().write(to: preferred)
        try fm.createDirectory(at: first.appendingPathComponent("library.js"), withIntermediateDirectories: false)

        let paths = [first.path, second.path, first.path]
        XCTAssertEqual(Sources.scan(paths).map(\.path), [preferred.path])
        try fm.removeItem(at: first)
        let remaining = Sources.scan(paths)
        XCTAssertEqual(remaining.map(\.id), ["clocks-my-clock-jsx"])
        XCTAssertEqual(remaining.map(\.path), [second.appendingPathComponent("my.clock.jsx").path])
    }
}
