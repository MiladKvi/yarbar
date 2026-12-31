// First-run setup and the menu items that connect YarBar to Claude Code.
import AppKit
import ServiceManagement

@MainActor
enum Setup {
    /// Runs the bundled hook tool and waits for it.
    static func runTool(_ args: [String]) -> (ok: Bool, output: String) {
        guard let tool = Bundle.main.url(forAuxiliaryExecutable: "yarbar-hook") else { return (false, "yarbar-hook is missing.") }
        let p = Process()
        p.executableURL = tool
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }

    static func checkOnLaunch() {
        // The hooks store the app's location, so it must be in its final place first.
        let path = Bundle.main.bundlePath
        if path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") {
            _ = ask("Move YarBar to Applications first",
                    "Drag YarBar into the Applications folder, then open it from there.", ["Quit"])
            NSApplication.shared.terminate(nil)
            return
        }
        if runTool(["check", toolPath]).ok || UserDefaults.standard.bool(forKey: "setupDeclined") { return }
        connect()
    }

    static func connect() {
        let yes = ask("Connect YarBar to Claude Code?",
                      "YarBar adds hooks to Claude Code's settings.json so the cat can see what Claude is doing. "
                      + "Your current settings are backed up first. You can undo this from the cat's menu.",
                      ["Connect", "Not Now"])
        UserDefaults.standard.set(!yes, forKey: "setupDeclined")
        guard yes else { return }
        let r = runTool(["install", toolPath])
        _ = ask(r.ok ? "YarBar is connected" : "Could not connect",
                r.ok ? "Close and reopen any Claude Code sessions that are already running." : r.output, ["OK"])
    }

    static func disconnect() {
        guard ask("Disconnect from Claude Code?",
                  "This removes YarBar's hooks from settings.json. To uninstall completely, quit YarBar afterwards and move it to the Trash.",
                  ["Disconnect", "Cancel"]) else { return }
        let r = runTool(["uninstall"])
        UserDefaults.standard.set(true, forKey: "setupDeclined")
        if !r.ok { _ = ask("Could not disconnect", r.output, ["OK"]) }
    }

    // MARK: Start at login (macOS 13 and later)

    static var canStartAtLogin: Bool {
        if #available(macOS 13.0, *) { return true }
        return false
    }

    static var startsAtLogin: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    static func toggleStartAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if startsAtLogin { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            _ = ask("Could not change the login item", error.localizedDescription, ["OK"])
        }
    }

    // MARK: Helpers

    private static var toolPath: String {
        Bundle.main.url(forAuxiliaryExecutable: "yarbar-hook")?.path ?? ""
    }

    /// True when the first button was chosen.
    private static func ask(_ title: String, _ text: String, _ buttons: [String]) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        for b in buttons { a.addButton(withTitle: b) }
        NSApplication.shared.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
}
