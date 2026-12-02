import Foundation

/// Display choices for one daemon session. A widget can have exactly one placement.
public struct DisplayPreferences {
    private struct Settings {
        enum Placement { case all, main, selected }
        var placement = Placement.all
        var screens: [UInt32] = []
        var hidden = false
        var background = false

        mutating func show(on placement: Placement) {
            self.placement = placement
            hidden = false
            if placement != .selected { screens = [] }
        }

        var json: [String: Any] {
            ["showOnAllScreens": placement == .all, "showOnMainScreen": placement == .main,
             "showOnSelectedScreens": placement == .selected, "screens": screens,
             "hidden": hidden, "inBackground": background]
        }
    }

    private var settings: [String: Settings] = [:]
    private var screens: [UInt32] = []

    public init() {}

    public func snapshot(widgets: [Widget]) -> [String: Any] {
        var catalog: [String: [String: Any]] = [:]
        var display: [String: [String: Any]] = [:]
        for widget in widgets {
            catalog[widget.id] = ["id": widget.id, "filePath": widget.path, "serverDriven": widget.schedule != nil,
                                  "mtime": Int(widget.modified.timeIntervalSince1970 * 1000)]
            display[widget.id] = (settings[widget.id] ?? Settings()).json
        }
        return ["widgets": catalog, "settings": display, "screens": screens]
    }

    /// Returns true for a display command. Refresh and other transient events are relayed separately.
    public mutating func apply(_ type: String, payload: Any) -> Bool {
        if type == "SCREENS_DID_CHANGE", let ids = payload as? [UInt32] {
            screens = ids
            return true
        }
        if type == "SCREEN_SELECTED_FOR_WIDGET" || type == "SCREEN_DESELECTED_FOR_WIDGET" {
            guard let selection = payload as? [String: Any], let id = selection["id"] as? String,
                  let screen = selection["screenId"] as? UInt32 else { return false }
            var value = settings[id] ?? Settings()
            value.show(on: .selected)
            if type == "SCREEN_DESELECTED_FOR_WIDGET" {
                value.screens.removeAll { $0 == screen }
            } else if !value.screens.contains(screen) {
                value.screens.append(screen)
            }
            settings[id] = value
            return true
        }
        guard let id = payload as? String else { return false }
        var value = settings[id] ?? Settings()
        switch type {
        case "WIDGET_SET_TO_HIDE": value.hidden = true
        case "WIDGET_SET_TO_SHOW": value.hidden = false
        case "WIDGET_SET_TO_BACKGROUND": value.background = true
        case "WIDGET_SET_TO_FOREGROUND": value.background = false
        case "WIDGET_SET_TO_ALL_SCREENS": value.show(on: .all)
        case "WIDGET_SET_TO_MAIN_SCREEN": value.show(on: .main)
        default: return false
        }
        settings[id] = value
        return true
    }
}
