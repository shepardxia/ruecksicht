import Foundation
import UebersichtCore

// Serves the widget pages, their bundles and their shell commands. Bundling
// shells out to the esbuild binary and commands run in persistent shells.

struct Options {
    var port: UInt16 = 41416
    var widgetDirectory = "\(NSHomeDirectory())/Library/Application Support/Rücksicht/widgets"
    var registry = "\(NSHomeDirectory())/Library/Application Support/Rücksicht/sources"
    var publicDirectory = "server/public"
    var loginShell = false
    var token: String?
}

func parseOptions() -> Options {
    var options = Options()
    var arguments = CommandLine.arguments.dropFirst()
    while let flag = arguments.popFirst() {
        switch flag {
        case "--login-shell": options.loginShell = true
        case "-p", "--port": options.port = arguments.popFirst().flatMap { UInt16($0) } ?? options.port
        case "-d", "--dir": options.widgetDirectory = arguments.popFirst() ?? options.widgetDirectory
        case "--public": options.publicDirectory = arguments.popFirst() ?? options.publicDirectory
        case "--sources": options.registry = arguments.popFirst() ?? options.registry
        case "--token", "--token-stdin":
            let token = flag == "--token-stdin" ? readLine() : arguments.popFirst()
            guard let token, !token.isEmpty else {
                FileHandle.standardError.write(Data("missing session token for \(flag)\n".utf8))
                exit(2)
            }
            options.token = token
        default: break
        }
    }
    return options
}

// The app reads this process's stdout through a pipe and watches for the
// startup line; buffered output would strand it waiting.
setvbuf(stdout, nil, _IONBF, 0)

let options = parseOptions()
let shells = ShellPool(loginShell: options.loginShell)
let bundler: Bundler
do {
    bundler = try Bundler(cacheDirectory: NSTemporaryDirectory() + "ubersichtd")
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
var preferences = DisplayPreferences()
let hub = WebSocketHub { text in
    DispatchQueue.main.async { handleMessage(text) }
}
let index = WidgetIndex(registry: options.registry, defaultDirectory: options.widgetDirectory)
let loop = CommandLoop(shells: shells)

func json(_ object: Any) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
}

@MainActor func stateMessage() -> String {
    json(["type": "STATE", "payload": preferences.snapshot(widgets: index.all)])
}

@MainActor func handleMessage(_ text: String) {
    if let event = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
       let type = event["type"] as? String {
        if type == "STATE" { return } // Only the daemon publishes a snapshot.
        if let payload = event["payload"], preferences.apply(type, payload: payload) {
            hub.broadcast(stateMessage())
            return
        }
    }
    hub.broadcast(text)
}

func message(_ id: String, _ result: TickResult) -> String {
    let body: [String: Any] = result.stderr.isEmpty
        ? ["id": id, "output": result.stdout]
        : ["id": id, "error": result.stderr]
    return json(["type": "WIDGET_COMMAND_RAN", "payload": body])
}

let server = HTTPServer(port: options.port, token: options.token) { request in
    let path = request.path.components(separatedBy: "?")[0]

    if request.method == "POST", path == "/run/" {
        do {
            let result = try shells.run(String(decoding: request.body, as: UTF8.self), in: options.widgetDirectory)
            return HTTPResponse.text(result.stdout + result.stderr, status: result.stderr.isEmpty ? 200 : 500)
        } catch {
            return HTTPResponse.text("\(error)", status: 500)
        }
    }

    if path == "/state/" {
        return DispatchQueue.main.sync {
            HTTPResponse.json(json(preferences.snapshot(widgets: index.all)))
        }
    }

    if path.hasPrefix("/widgets/") {
        guard let widget = index.widget(id: String(path.dropFirst("/widgets/".count))) else {
            return HTTPResponse.text("", status: 404)
        }
        do {
            return HTTPResponse(headers: ["Content-Type": "application/javascript; charset=utf-8"],
                                body: Data(try bundler.bundle(widget).utf8))
        } catch {
            return HTTPResponse.text("\(error)", status: 500)
        }
    }

    // A widget's files are served under its name, wherever it lives.
    let relative = String(path.drop { $0 == "/" })
    if !relative.isEmpty, !relative.contains("..") {
        let parts = relative.split(separator: "/", maxSplits: 1).map(String.init)
        if parts.count == 2, let directory = index.directory(named: parts[0]),
           let file = HTTPResponse.file(at: (directory as NSString).appendingPathComponent(parts[1]), for: request) {
            return file
        }
        for root in [options.publicDirectory, options.widgetDirectory] {
            if let file = HTTPResponse.file(at: (root as NSString).appendingPathComponent(relative), for: request) { return file }
        }
    }

    // Every screen and layer path renders the same page.
    return HTTPResponse.file(at: (options.publicDirectory as NSString).appendingPathComponent("index.html"), for: request)
        ?? HTTPResponse.text("not found", status: 404)
}

server.onFailure = { error in
    print("listener failed: \(error)")
    exit(1)
}
// The app watches this line for the port, so it is printed once the listener
// is actually bound rather than once start() has been called.
server.onReady = {
    let widgets = index.all
    print("server started on port \(server.port)")
    print("watching \(index.sources.joined(separator: ", "))")
    print("\(widgets.count) widget(s): \(widgets.map(\.id).joined(separator: ", "))")
}
// A page that has just connected gets every result already known; without
// this, one opened between two ticks shows placeholders until the next.
server.onUpgraded = { connection in
    DispatchQueue.main.async {
        hub.send(stateMessage(), to: connection)
        for (id, result) in loop.currentResults {
            hub.send(message(id, result), to: connection)
        }
        hub.add(connection)
    }
}
server.start()

// Widgets run on one timer armed for the next deadline.
let ticker = DispatchSource.makeTimerSource(queue: .main)
@MainActor func arm() {
    guard let deadline = loop.nextDeadline else { return }
    ticker.schedule(deadline: .now() + max(0, deadline - Date().timeIntervalSince1970), leeway: .milliseconds(50))
}

// Widget edits reach the pages over the live channel; without it a save would
// only show up on a reload. One watcher per source, and one on the registry's
// directory so adding a source takes effect without a restart.
var watchers: [String: DirectoryWatcher] = [:]

@MainActor func handle(_ changes: Set<DirectoryWatcher.Change>) {
    if changes.contains(.masterStyle) {
        hub.broadcast(json(["type": "MASTER_STYLE_CHANGED"]))
    }
    if changes.contains(.widgets) || changes.contains(.sources) {
        let widgets = index.refresh()
        if changes.contains(.sources) { watchSources() }
        loop.refresh(widgets: widgets, now: Date().timeIntervalSince1970)
        arm()
        hub.broadcast(stateMessage())
    }
}

@MainActor func watchSources() {
    let wanted = Set(index.sources)
    for gone in Set(watchers.keys).subtracting(wanted) { watchers.removeValue(forKey: gone)?.stop() }
    for source in wanted where watchers[source] == nil {
        let watcher = DirectoryWatcher(path: source, onChange: handle)
        watcher.start()
        watchers[source] = watcher
    }
}

let registryWatcher = DirectoryWatcher(
    path: (options.registry as NSString).deletingLastPathComponent,
    registry: options.registry,
    onChange: handle
)
DispatchQueue.main.async {
    ticker.setEventHandler {
        loop.tick(now: Date().timeIntervalSince1970) { id, result in
            hub.broadcast(message(id, result))
        }
        arm()
    }
    ticker.resume()
    registryWatcher.start()
    watchSources()

    loop.refresh(widgets: index.all, now: Date().timeIntervalSince1970)
    arm()
    let driven = loop.drivenWidgets
    print("driving \(driven.count) widget(s): \(driven.joined(separator: ", "))")
}

signal(SIGINT) { _ in exit(0) }
signal(SIGTERM) { _ in exit(0) }

// The app is the only reason this process exists. If it goes away without
// terminating us -- a crash, a kill -9 -- the daemon would otherwise keep the
// port bound and keep running widget commands forever.
let parentWatch = DispatchSource.makeProcessSource(identifier: getppid(), eventMask: .exit)
if getppid() != 1 {
    parentWatch.setEventHandler { exit(0) }
    parentWatch.resume()
}
dispatchMain()
