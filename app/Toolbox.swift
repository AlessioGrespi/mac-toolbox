import Cocoa
import ServiceManagement

// Toolbox: menu-bar control panel for this Mac's maintenance and utility scripts.
// The app holds no logic of its own; it draws what the scripts describe:
//   ~/.toolbox                             set up from Contents/Resources when missing or from
//                                          another build (bin/setup.sh, shared with install.sh)
//   ~/.toolbox/status.sh + status.d/*.sh   status rows at the top (s=, badge=, notify=)
//   ~/.toolbox/actions/<Section>/*.sh      one script = one menu item (header comments)
//   ~/.toolbox/my-actions/<Section>/*.sh   your own scripts, same format
// See README.md for the header keys and the dynamic-menu protocol.
// `Toolbox --setup-only` does the set-up without the menu (files only, no launchctl) and exits.

// $HOME first, like the scripts: NSHomeDirectory() ignores it.
let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory()
let root = home + "/.toolbox"
let actionRoots = [root + "/actions", root + "/my-actions"]
let statusScript = root + "/status.sh"
let logsDir = root + "/logs"
let refreshEvery: TimeInterval = 60
let scriptPATH = "/opt/homebrew/bin:/opt/homebrew/sbin:\(home)/.local/bin:\(home)/.lmstudio/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

struct Action {
    let path: String
    let id: String
    let section: String
    let title: String
    let output: String          // notify | window | none | menu
    let confirm: String?
    let admin: Bool
    let input: String?          // folder | path
    let state: String?          // bash test, exit 0 = checkmark
    let when: String?           // bash test, exit 0 = visible
}

struct DynItem {                // one line of an `output: menu` script
    enum Kind { case header, sep, item }
    let kind: Kind
    let title: String
    let on: Bool?
    let mode: String
    let arg: String
}

struct StatusRow { let id, sev, text, click: String }

final class Run {
    let action: Action
    let label: String
    let arg: String?
    let mode: String
    let started = Date()
    var output = ""
    var exit: Int32?
    var process: Process?
    var window: OutputWindow?
    init(action: Action, label: String, arg: String?, mode: String) {
        self.action = action; self.label = label; self.arg = arg; self.mode = mode
    }
}

// MARK: - helpers

func stripPrefix(_ s: String) -> String {
    var t = s
    if t.hasSuffix(".sh") { t = String(t.dropLast(3)) }
    if let r = t.range(of: "^[0-9]+[ _-]+", options: .regularExpression) { t.removeSubrange(r) }
    return t
}

func shellEnv() -> [String: String] {
    var e = ProcessInfo.processInfo.environment
    e["PATH"] = scriptPATH
    e["TOOLBOX_DIR"] = root
    e["HOME"] = home
    return e
}

/// Run a command with a time limit; stdout captured, stderr dropped.
func runCapture(_ exe: String, _ args: [String], timeout: TimeInterval) -> (String, Int32) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.environment = shellEnv()
    p.currentDirectoryURL = URL(fileURLWithPath: home)
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return ("", -1) }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (String(decoding: data, as: UTF8.self), p.terminationStatus)
}

/// Exit status of a bash test with lib.sh loaded (for `state:` and `when:`).
func test(_ cmd: String) -> Bool {
    let (_, code) = runCapture("/bin/bash", ["-c", ". \"$TOOLBOX_DIR/lib.sh\" >/dev/null 2>&1; " + cmd + " >/dev/null 2>&1"], timeout: 4)
    return code == 0
}

/// Set up or update ~/.toolbox from this app's Resources if needed.
func setUp(_ extra: [String] = []) -> (ok: Bool, output: String) {
    guard let script = Bundle.main.resourceURL?.appendingPathComponent("bin/setup.sh").path,
          FileManager.default.fileExists(atPath: script) else {
        return (false, "This copy of Toolbox.app is incomplete: its scripts are missing. Download it again.")
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = [script, "--if-needed"] + extra
    var env = shellEnv()
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (false, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

func loadActions() -> [Action] {
    let fm = FileManager.default
    var out: [Action] = []
    for base in actionRoots {
        guard let sections = try? fm.contentsOfDirectory(atPath: base) else { continue }
        for sec in sections.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            var isDir: ObjCBool = false
            let secPath = base + "/" + sec
            guard fm.fileExists(atPath: secPath, isDirectory: &isDir), isDir.boolValue,
                  let files = try? fm.contentsOfDirectory(atPath: secPath) else { continue }
            for f in files.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where f.hasSuffix(".sh") {
                let path = secPath + "/" + f
                var h: [String: String] = [:]
                if let text = try? String(contentsOfFile: path, encoding: .utf8) {
                    for sub in text.split(separator: "\n", omittingEmptySubsequences: false).prefix(30) {
                        let line = String(sub)
                        guard line.hasPrefix("# "), let c = line.firstIndex(of: ":") else { continue }
                        let key = String(line[line.index(line.startIndex, offsetBy: 2)..<c]).trimmingCharacters(in: .whitespaces)
                        guard key.range(of: "^[a-z]+$", options: .regularExpression) != nil, h[key] == nil else { continue }
                        h[key] = String(line[line.index(after: c)...]).trimmingCharacters(in: .whitespaces)
                    }
                }
                let id = stripPrefix(f)
                out.append(Action(path: path, id: id, section: stripPrefix(sec), title: h["title"] ?? id,
                                  output: h["output"] ?? "notify", confirm: h["confirm"],
                                  admin: h["admin"] == "yes", input: h["input"],
                                  state: h["state"], when: h["when"]))
            }
        }
    }
    return out
}

func parseKV(_ s: String) -> [(String, String)] {
    s.split(separator: "\n").compactMap { (line: Substring) -> (String, String)? in
        guard let i = line.firstIndex(of: "=") else { return nil }
        return (String(line[..<i]), String(line[line.index(after: i)...]))
    }
}

func notify(_ title: String, _ body: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "on run argv", "-e", "display notification (item 2 of argv) with title (item 1 of argv)",
                   "-e", "end run", title, body.isEmpty ? " " : body]
    try? p.run()
}

let ansi = try! NSRegularExpression(pattern: "\u{1B}\\[[0-9;?]*[A-Za-z]")
func clean(_ s: String) -> String {
    ansi.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
}

// MARK: - output window

final class OutputWindow: NSWindowController {
    let textView: NSTextView
    init(title: String, text: String) {
        let scroll = NSTextView.scrollableTextView()
        textView = scroll.documentView as! NSTextView
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.contentView = scroll
        w.title = title
        w.isReleasedWhenClosed = false
        w.center()
        super.init(window: w)
        append(text)
    }
    required init?(coder: NSCoder) { fatalError() }
    func append(_ s: String) {
        guard !s.isEmpty else { return }
        let atEnd = textView.visibleRect.maxY >= textView.bounds.maxY - 20
        textView.textStorage?.append(NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.textColor]))
        if atEnd { textView.scrollToEndOfDocument(nil) }
    }
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - app

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    let menu = NSMenu()
    var actions: [Action] = []
    var rows: [StatusRow] = []
    var badge = ""
    var states: [String: Bool] = [:]        // path -> checkmark
    var visible: [String: Bool] = [:]       // path -> shown
    var dynamic: [String: [DynItem]] = [:]  // path -> items
    var runs: [Run] = []
    var refreshing = false
    var lastRefresh = Date.distantPast
    var lastCrit = Set<String>()
    let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ n: Notification) {
        installMainMenu()
        let setup = setUp()
        if !setup.ok {
            NSApp.activate(ignoringOtherApps: true)
            let al = NSAlert()
            al.alertStyle = .critical
            al.messageText = "Toolbox couldn't set up ~/.toolbox"
            al.informativeText = setup.output + "\n\nIt will try again the next time it opens."
            al.runModal()
        }
        try? FileManager.default.createDirectory(atPath: logsDir, withIntermediateDirectories: true)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "wrench.and.screwdriver", accessibilityDescription: "Toolbox") {
            img.isTemplate = true
            statusItem.button?.image = img
            statusItem.button?.imagePosition = .imageLeading
        } else {
            statusItem.button?.title = "🧰"
        }
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        actions = loadActions()
        rebuild()
        refresh()
        Timer.scheduledTimer(withTimeInterval: refreshEvery, repeats: true) { [weak self] _ in self?.refresh() }
    }

    // Accessory apps have no menu bar, so Copy / Select All / Close need a hidden main menu.
    func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    // MARK: refresh (background)

    func refresh() {
        if refreshing { return }
        refreshing = true
        DispatchQueue.global(qos: .utility).async {
            let acts = loadActions()
            let (out, _) = runCapture("/bin/bash", [statusScript], timeout: 20)
            let kv = parseKV(out)
            var st: [String: Bool] = [:], vis: [String: Bool] = [:], dyn: [String: [DynItem]] = [:]
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: acts.count) { i in
                let a = acts[i]
                let v = a.when.map { test($0) } ?? true
                let s = (v ? a.state.map { test($0) } : nil) ?? false
                var items: [DynItem] = []
                if v && a.output == "menu" {
                    let (m, _) = runCapture("/bin/bash", [a.path, "menu"], timeout: 6)
                    items = self.parseDyn(m)
                }
                lock.lock(); vis[a.path] = v; st[a.path] = s; dyn[a.path] = items; lock.unlock()
            }
            DispatchQueue.main.async {
                self.actions = acts
                self.rows = kv.filter { $0.0 == "s" }.compactMap { kvp in
                    let f = kvp.1.components(separatedBy: "|")
                    guard f.count >= 3 else { return nil }
                    return StatusRow(id: f[0], sev: f[1], text: f[2], click: f.count > 3 ? f[3] : "")
                }
                self.badge = kv.filter { $0.0 == "badge" }.map { $0.1 }.joined(separator: " ")
                self.states = st; self.visible = vis; self.dynamic = dyn
                self.handleNotifies(kv.filter { $0.0 == "notify" }.map { $0.1 })
                self.refreshing = false
                self.lastRefresh = Date()
                self.rebuild()
            }
        }
    }

    func parseDyn(_ s: String) -> [DynItem] {
        parseKV(s).compactMap { k, v in
            switch k {
            case "header": return DynItem(kind: .header, title: v, on: nil, mode: "", arg: "")
            case "sep": return DynItem(kind: .sep, title: "", on: nil, mode: "", arg: "")
            case "item":
                let f = v.components(separatedBy: "|")
                guard f.count >= 4 else { return nil }
                let on: Bool? = f[1] == "on" ? true : (f[1] == "off" ? false : nil)
                return DynItem(kind: .item, title: f[0], on: on, mode: f[2], arg: f[3...].joined(separator: "|"))
            default: return nil
            }
        }
    }

    /// notify=<id>|<text>: shown once per new id; ids that disappear are forgotten.
    /// Plus a notification when a status row turns crit.
    func handleNotifies(_ list: [String]) {
        let seen = Set(defaults.stringArray(forKey: "seenNotifies") ?? [])
        var active: [String] = []
        for n in list {
            let f = n.components(separatedBy: "|")
            guard f.count >= 2 else { continue }
            active.append(f[0])
            if !seen.contains(f[0]) { notify("Toolbox", f[1...].joined(separator: "|")) }
        }
        defaults.set(active, forKey: "seenNotifies")
        let crit = Set(rows.filter { $0.sev == "crit" }.map { $0.id })
        for r in rows where r.sev == "crit" && !lastCrit.contains(r.id) { notify("Toolbox", r.text) }
        lastCrit = crit
    }

    // MARK: menu

    func menuNeedsUpdate(_ m: NSMenu) {
        if Date().timeIntervalSince(lastRefresh) > 15 { refresh() }
        rebuild()
    }

    func dot(_ sev: String) -> String {
        switch sev { case "crit": return "🔴"; case "warn": return "🟡"; case "ok": return "🟢"; default: return "⚪" }
    }

    func updateButton() {
        let loud = rows.filter { $0.sev == "warn" || $0.sev == "crit" }.count
        var parts: [String] = []
        if runs.contains(where: { $0.exit == nil }) { parts.append("⏳") }
        if !badge.isEmpty { parts.append(badge) }
        if loud > 0 { parts.append("\(loud)") }
        statusItem.button?.title = parts.isEmpty ? "" : " " + parts.joined(separator: " ")
        statusItem.button?.toolTip = rows.filter { $0.sev == "warn" || $0.sev == "crit" }.map { $0.text }.joined(separator: "\n")
    }

    func rebuild() {
        updateButton()
        menu.removeAllItems()

        func info(_ t: String, into m: NSMenu) {
            let it = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            it.isEnabled = false
            m.addItem(it)
        }

        // Status rows
        if rows.isEmpty {
            info(refreshing || lastRefresh == .distantPast ? "Checking…" : "No status (is ~/.toolbox installed?)", into: menu)
        }
        for r in rows {
            let it = NSMenuItem(title: "\(dot(r.sev)) \(r.text)", action: nil, keyEquivalent: "")
            if !r.click.isEmpty, let a = actions.first(where: { $0.id == r.click }) {
                it.action = #selector(onAction(_:)); it.target = self; it.representedObject = a.path
                it.toolTip = "Click: \(a.title)"
            }
            it.isEnabled = true
            menu.addItem(it)
        }
        if lastRefresh != .distantPast {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            info("Updated \(f.string(from: lastRefresh))", into: menu)
        }
        menu.addItem(.separator())

        // Sections
        var order: [String] = []
        var bySection: [String: [Action]] = [:]
        for a in actions where visible[a.path] ?? (a.when == nil) {
            if bySection[a.section] == nil { order.append(a.section) }
            bySection[a.section, default: []].append(a)
        }
        for sec in order {
            let sub = NSMenu(); sub.autoenablesItems = false
            for a in bySection[sec] ?? [] {
                if a.output == "menu" {
                    for d in dynamic[a.path] ?? [] {
                        switch d.kind {
                        case .header: info(d.title, into: sub)
                        case .sep: sub.addItem(.separator())
                        case .item:
                            let it = NSMenuItem(title: d.title, action: #selector(onDynamic(_:)), keyEquivalent: "")
                            it.target = self
                            it.representedObject = [a.path, d.mode, d.arg]
                            if let on = d.on { it.state = on ? .on : .off }
                            sub.addItem(it)
                        }
                    }
                    continue
                }
                let running = runs.contains { $0.action.path == a.path && $0.exit == nil }
                let dots = (a.confirm != nil || a.input != nil || a.admin) ? "…" : ""
                let it = NSMenuItem(title: (running ? "⏳ " : "") + a.title + dots, action: #selector(onAction(_:)), keyEquivalent: "")
                it.target = self
                it.representedObject = a.path
                if states[a.path] == true { it.state = .on }
                sub.addItem(it)
            }
            if sub.items.isEmpty { continue }
            let it = NSMenuItem(title: sec, action: nil, keyEquivalent: "")
            menu.addItem(it)
            menu.setSubmenu(sub, for: it)
        }
        menu.addItem(.separator())

        // Recent runs
        let recent = NSMenu(); recent.autoenablesItems = false
        if runs.isEmpty { info("Nothing run yet", into: recent) }
        let tf = DateFormatter(); tf.dateFormat = "HH:mm"
        for (i, r) in runs.enumerated().reversed() {
            let mark = r.exit == nil ? "⏳" : (r.exit == 0 ? "✓" : "✗")
            let it = NSMenuItem(title: "\(mark) \(tf.string(from: r.started))  \(r.label)", action: #selector(onShowRun(_:)), keyEquivalent: "")
            it.target = self; it.tag = i
            recent.addItem(it)
            if r.exit == nil {
                let stop = NSMenuItem(title: "      Stop \(r.label)", action: #selector(onStopRun(_:)), keyEquivalent: "")
                stop.target = self; stop.tag = i
                recent.addItem(stop)
            }
        }
        recent.addItem(.separator())
        let logs = NSMenuItem(title: "Open logs folder", action: #selector(onOpenPath(_:)), keyEquivalent: "")
        logs.target = self; logs.representedObject = logsDir
        recent.addItem(logs)
        let ri = NSMenuItem(title: "Recent runs", action: nil, keyEquivalent: "")
        menu.addItem(ri); menu.setSubmenu(recent, for: ri)

        let mine = NSMenuItem(title: "Open my scripts folder", action: #selector(onOpenPath(_:)), keyEquivalent: "")
        mine.target = self; mine.representedObject = root + "/my-actions"
        menu.addItem(mine)
        let login = NSMenuItem(title: "Open at Login", action: #selector(onToggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let r = NSMenuItem(title: "Refresh", action: #selector(onRefresh), keyEquivalent: "r"); r.target = self
        menu.addItem(r)
        let q = NSMenuItem(title: "Quit Toolbox", action: #selector(onQuit), keyEquivalent: "q"); q.target = self
        menu.addItem(q)
    }

    // MARK: running scripts

    @objc func onAction(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String, let a = actions.first(where: { $0.path == path }) else { return }
        if let r = runs.last(where: { $0.action.path == path && $0.exit == nil }) { showRun(r); return }
        if let q = a.confirm, !confirm(a.title, q) { return }
        var arg: String? = nil
        if let kind = a.input {
            guard let p = pick(kind, a.title) else { return }
            arg = p
        }
        start(a, label: a.title, arg: arg, mode: a.output, admin: a.admin)
    }

    @objc func onDynamic(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? [String], v.count == 3,
              let a = actions.first(where: { $0.path == v[0] }) else { return }
        let mode = v[1]
        start(a, label: sender.title, arg: v[2], mode: mode == "admin" ? "notify" : mode, admin: mode == "admin")
    }

    func confirm(_ title: String, _ question: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let al = NSAlert()
        al.messageText = title
        al.informativeText = question
        al.addButton(withTitle: "Run")
        al.addButton(withTitle: "Cancel")
        return al.runModal() == .alertFirstButtonReturn
    }

    func pick(_ kind: String, _ title: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel()
        p.title = title
        p.prompt = "Choose"
        p.canChooseDirectories = true
        p.canChooseFiles = kind == "path"
        p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url?.path : nil
    }

    func start(_ a: Action, label: String, arg: String?, mode: String, admin: Bool) {
        let run = Run(action: a, label: label, arg: arg, mode: mode)
        let p = Process()
        if admin {
            // Root via the standard password / Touch ID prompt. Root's environment is bare,
            // so pass the user's paths explicitly.
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            var script = ["on run argv",
                          "set cmd to \"PATH=/usr/bin:/bin:/usr/sbin:/sbin TOOLBOX_DIR=\" & quoted form of (item 1 of argv) & \" TOOLBOX_HOME=\" & quoted form of (item 2 of argv) & \" TOOLBOX_UID=\" & (item 3 of argv) & \" /bin/bash \" & quoted form of (item 4 of argv)",
                          "if (count of argv) > 4 then set cmd to cmd & \" \" & quoted form of (item 5 of argv)",
                          "do shell script cmd & \" 2>&1\" with administrator privileges",
                          "end run"].flatMap { ["-e", $0] }
            script += [root, home, String(getuid()), a.path]
            if let arg = arg { script.append(arg) }
            p.arguments = script
        } else {
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [a.path] + (arg.map { [$0] } ?? [])
        }
        p.environment = shellEnv()
        p.currentDirectoryURL = URL(fileURLWithPath: home)
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            let s = clean(String(decoding: d, as: UTF8.self))
            DispatchQueue.main.async { run.output += s; run.window?.append(s) }
        }
        p.terminationHandler = { pr in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.finish(run, pr.terminationStatus) }
        }
        run.process = p
        runs.append(run)
        if runs.count > 15 { runs.removeFirst(runs.count - 15) }
        if mode == "window" { showRun(run) }
        do { try p.run() } catch {
            run.output += "Could not start: \(error.localizedDescription)\n"
            finish(run, -1)
        }
        rebuild()
    }

    func finish(_ run: Run, _ code: Int32) {
        guard run.exit == nil else { return }
        run.exit = code
        let ok = code == 0
        run.window?.append("\n— \(ok ? "done" : "failed (exit \(code))") —\n")
        run.window?.window?.title = "\(ok ? "✓" : "✗") \(run.label)"
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        let log = "\(logsDir)/\(f.string(from: run.started))-\(run.action.id).log"
        try? run.output.write(toFile: log, atomically: true, encoding: .utf8)

        var last = run.output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        if last.contains("User canceled") || last.contains("(-128)") { last = "Cancelled" }
        if run.mode == "notify" || (run.mode == "none" && !ok) {
            notify(ok ? run.label : "✗ \(run.label) failed", last + (ok ? "" : " (Recent runs has the output)"))
        }
        refresh()
        rebuild()
    }

    func showRun(_ r: Run) {
        if r.window == nil {
            r.window = OutputWindow(title: (r.exit == nil ? "⏳ " : (r.exit == 0 ? "✓ " : "✗ ")) + r.label, text: r.output)
        }
        r.window?.show()
    }

    @objc func onShowRun(_ sender: NSMenuItem) { if runs.indices.contains(sender.tag) { showRun(runs[sender.tag]) } }
    @objc func onStopRun(_ sender: NSMenuItem) {
        guard runs.indices.contains(sender.tag), let p = runs[sender.tag].process, p.isRunning else { return }
        p.terminate()
    }
    @objc func onOpenPath(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
    @objc func onToggleLogin() {
        let s = SMAppService.mainApp
        // A disk image or a translocated copy is gone after a restart.
        let path = Bundle.main.bundlePath
        if s.status != .enabled && (path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")) {
            NSApp.activate(ignoringOtherApps: true)
            let al = NSAlert(); al.messageText = "Move Toolbox to Applications first"
            al.informativeText = "This copy is running from a temporary place. Quit it, drag Toolbox to Applications and open it from there."
            al.runModal()
            return
        }
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch {
            NSApp.activate(ignoringOtherApps: true)
            let al = NSAlert(); al.messageText = "Couldn't change Open at Login"
            al.informativeText = error.localizedDescription + "\n\nYou can add Toolbox in System Settings > General > Login Items."
            al.runModal()
        }
        rebuild()
    }
    @objc func onRefresh() { refresh() }
    @objc func onQuit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--setup-only") {
    let r = setUp(["--no-launch"])
    (r.ok ? FileHandle.standardOutput : FileHandle.standardError).write(Data((r.output + "\n").utf8))
    exit(r.ok ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu-bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
