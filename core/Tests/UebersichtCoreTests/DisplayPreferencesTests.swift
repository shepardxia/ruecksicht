import XCTest
@testable import UebersichtCore

final class DisplayPreferencesTests: XCTestCase {
    private let widget = Widget(id: "clock", path: "/clock.jsx", modified: Date(), directory: "/",
                                name: "clock", workingDirectory: "/", schedule: nil)

    private func settings(_ model: DisplayPreferences) throws -> [String: Any] {
        let snapshot = model.snapshot(widgets: [widget])
        let settings = try XCTUnwrap(snapshot["settings"] as? [String: [String: Any]])
        return try XCTUnwrap(settings[widget.id])
    }

    func testDefaultsAndIndependentVisibilityAndLayer() throws {
        var model = DisplayPreferences()
        XCTAssertEqual(try settings(model)["showOnAllScreens"] as? Bool, true)
        XCTAssertTrue(model.apply("WIDGET_SET_TO_HIDE", payload: widget.id))
        XCTAssertTrue(model.apply("WIDGET_SET_TO_BACKGROUND", payload: widget.id))
        XCTAssertEqual(try settings(model)["hidden"] as? Bool, true)
        XCTAssertTrue(model.apply("WIDGET_SET_TO_SHOW", payload: widget.id))
        let visible = try settings(model)
        XCTAssertEqual(visible["hidden"] as? Bool, false)
        XCTAssertEqual(visible["inBackground"] as? Bool, true)
        XCTAssertTrue(model.apply("WIDGET_SET_TO_FOREGROUND", payload: widget.id))
        XCTAssertEqual(try settings(model)["inBackground"] as? Bool, false)
    }

    func testScreenSelectionIsAtomicAndValueBased() throws {
        var model = DisplayPreferences()
        let data: [String: Any] = ["id": widget.id, "screenId": UInt32(4096)]
        XCTAssertTrue(model.apply("WIDGET_SET_TO_HIDE", payload: widget.id))
        XCTAssertTrue(model.apply("SCREEN_SELECTED_FOR_WIDGET", payload: data))
        XCTAssertTrue(model.apply("SCREEN_SELECTED_FOR_WIDGET", payload: data))
        let selected = try settings(model)
        XCTAssertEqual(selected["screens"] as? [UInt32], [4096])
        XCTAssertEqual(selected["showOnSelectedScreens"] as? Bool, true)
        XCTAssertEqual(selected["showOnAllScreens"] as? Bool, false)
        XCTAssertEqual(selected["hidden"] as? Bool, false)
        XCTAssertTrue(model.apply("SCREEN_DESELECTED_FOR_WIDGET", payload: data))
        XCTAssertEqual(try settings(model)["screens"] as? [UInt32], [])
        XCTAssertTrue(model.apply("SCREEN_SELECTED_FOR_WIDGET", payload: data))
        XCTAssertTrue(model.apply("WIDGET_SET_TO_MAIN_SCREEN", payload: widget.id))
        XCTAssertEqual(try settings(model)["screens"] as? [UInt32], [])
        XCTAssertEqual(try settings(model)["showOnMainScreen"] as? Bool, true)
    }

    func testSnapshotReflectsCatalogAndOrderedDisplays() throws {
        var model = DisplayPreferences()
        XCTAssertTrue(model.apply("SCREENS_DID_CHANGE", payload: [UInt32(2000), 1000]))
        XCTAssertTrue(model.apply("WIDGET_SET_TO_HIDE", payload: widget.id))
        let empty = model.snapshot(widgets: [])
        XCTAssertEqual((empty["widgets"] as? [String: Any])?.count, 0)
        XCTAssertEqual(empty["screens"] as? [UInt32], [2000, 1000])
        XCTAssertEqual(try settings(model)["hidden"] as? Bool, true)
        XCTAssertFalse(model.apply("WIDGET_WANTS_REFRESH", payload: widget.id))
    }
}
