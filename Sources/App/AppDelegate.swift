import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let trayID = NSTouchBarItem.Identifier("ir.yarbar.tray")
    private static let panelID = NSTouchBarItem.Identifier("ir.yarbar.panel")

    // Touch Bar
    private let trayButton = NSButton(title: "", target: nil, action: nil)
    private var trayItem: NSCustomTouchBarItem?
    private let panel = NSTouchBar()
    private let catView = NSImageView()

    // Normal view: sections
    private let contextMeter = NSImageView()
    private let status = Section("READY", width: 128)
    private let tokens = Section("TOKENS", width: 112)
    private lazy var context = Section("CONTEXT", width: 70, beside: contextMeter)
    private let limits = Section("LIMITS", width: 104)
    private let openButton = NSButton(title: "Open", target: nil, action: nil)
    private let infoStack = NSStackView(views: [])

    // Question view: what Claude asks, and the buttons to answer
    private let askTitle = NSTextField(labelWithString: "")
    private let askDetail = NSTextField(labelWithString: "")
    private let askScroll = NSScrollView()
    private var askWidth: NSLayoutConstraint?
    private let askButtons = NSStackView(views: [])
    private let askStack = NSStackView(views: [])

    // Menu bar
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let stateLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let autoOpenItem = NSMenuItem(title: "Open Panel When Claude Needs You", action: nil, keyEquivalent: "")
    private let answerItem = NSMenuItem(title: "Answer Permissions from Touch Bar", action: nil, keyEquivalent: "")
    private let closeItem = NSMenuItem(title: "Close Panel After Answering", action: nil, keyEquivalent: "")
    private let soundItem = NSMenuItem(title: "Play Sounds", action: nil, keyEquivalent: "")

    private let loginItem = NSMenuItem(title: "Start at Login", action: nil, keyEquivalent: "")

    // State
    private var timer: Timer?
    private var tick = 0
    private var stamps: [Date?] = []
    private var sessions: [Session] = []
    private var plan: Limits?
    private var requests: [Request] = []
    private var shownRequest: Request?
    private var shownSince = 0
    private var lastPhases: [String: Phase] = [:]
    private var seenRequests: Set<String> = []
    private var current: Session?
    private var phase: Phase = .ready
    private var panelWanted = false    // stays true until the user taps the X
    private var openedByUs = false     // opened for a question, not by a tap on the cat
    private var seenVisible = false
    private var lastAppSwitch = -100
    private var usageTask: Process?
    private var usageAsked = 0.0
    private var previewStart: Int?
    private var lastDrawn = ""

    // MARK: Setup

    func applicationDidFinishLaunching(_ note: Notification) {
        UserDefaults.standard.register(defaults: ["autoOpen": true, "sound": true, "answers": true])
        Store.prepare()
        buildPanel()
        buildTray()
        buildMenu()
        writeAppInfo()
        reload(first: true)

        let t = Timer(timeInterval: 0.25, target: self, selector: #selector(onTick), userInfo: nil, repeats: true)
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(onWake), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(onAppSwitch), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        render(force: true)
        Setup.checkOnLaunch()
    }

    func applicationWillTerminate(_ note: Notification) {
        Store.remove(Store.appFile)
    }

    private func writeAppInfo() {
        let answers = UserDefaults.standard.bool(forKey: "answers") && SystemTouchBar.isAvailable
        Store.write(AppInfo(pid: getpid(), answers: answers), Store.appFile)
    }

    private func buildTray() {
        trayButton.target = self
        trayButton.action = #selector(showPanel)
        trayButton.imagePosition = .imageOnly
        let item = NSCustomTouchBarItem(identifier: Self.trayID)
        item.view = trayButton
        trayItem = item
        SystemTouchBar.addToControlStrip(item)
    }

    private func buildPanel() {
        openButton.target = self
        openButton.action = #selector(jump)
        for v in [status.view, divider(), tokens.view, divider(), context.view, divider(), limits.view, openButton] {
            infoStack.addArrangedSubview(v)
        }
        infoStack.orientation = .horizontal
        infoStack.alignment = .centerY
        infoStack.spacing = 8

        askTitle.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        askTitle.textColor = .systemOrange
        askDetail.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        // Long commands can be swiped sideways, so everything can be read before allowing it.
        askScroll.drawsBackground = false
        askScroll.hasHorizontalScroller = false
        askScroll.hasVerticalScroller = false
        askScroll.documentView = askDetail
        askScroll.heightAnchor.constraint(equalToConstant: 16).isActive = true
        let width = askScroll.widthAnchor.constraint(equalToConstant: 260)
        width.isActive = true
        askWidth = width
        let text = NSStackView(views: [askTitle, askScroll])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 0
        askButtons.orientation = .horizontal
        askButtons.spacing = 8
        askStack.addArrangedSubview(text)
        askStack.addArrangedSubview(askButtons)
        askStack.orientation = .horizontal
        askStack.alignment = .centerY
        askStack.spacing = 12
        askStack.isHidden = true

        let all = NSStackView(views: [catView, infoStack, askStack])
        all.orientation = .horizontal
        all.alignment = .centerY
        all.spacing = 10
        let item = NSCustomTouchBarItem(identifier: Self.panelID)
        item.view = all
        panel.templateItems = [item]
        panel.defaultItemIdentifiers = [Self.panelID]
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        stateLine.isEnabled = false
        menu.addItem(stateLine)
        if !SystemTouchBar.isAvailable {
            let warn = NSMenuItem(title: "Touch Bar is not available on this Mac", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
        }
        menu.addItem(.separator())
        menu.addItem(entry("Preview All States", #selector(preview)))
        menu.addItem(entry("Bring Cat Back to Touch Bar", #selector(onWake)))
        menu.addItem(.separator())
        for (item, action) in [(answerItem, #selector(toggleAnswers)), (autoOpenItem, #selector(toggleAutoOpen)),
                               (closeItem, #selector(toggleAutoClose)), (soundItem, #selector(toggleSound)),
                               (loginItem, #selector(toggleLogin))] {
            item.target = self
            item.action = action
            menu.addItem(item)
        }
        loginItem.isHidden = !Setup.canStartAtLogin
        menu.addItem(.separator())
        menu.addItem(entry("Connect to Claude Code…", #selector(connect)))
        menu.addItem(entry("Disconnect from Claude Code…", #selector(disconnect)))
        menu.addItem(.separator())
        menu.addItem(entry("Quit YarBar", #selector(quit)))
        statusItem.menu = menu
        refreshToggles()
    }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    // MARK: Main loop

    @objc private func onTick() {
        tick += 1
        keepPanelOpen()
        let now = [Store.sessionsDir, Store.requestsDir, Store.limitsFile].map { url -> Date? in
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        }
        // Also reload every 2 seconds, to age out old states and requests whose hook is gone.
        if now != stamps || tick % 8 == 0 {
            stamps = now
            reload(first: false)
        }
        render(force: false)
    }

    private func reload(first: Bool) {
        let now = Date().timeIntervalSince1970
        requests = Store.requests()
        plan = Store.read(Limits.self, Store.limitsFile)
        sessions = Store.sessions(now: now)
        let best = sessions.max {
            let a = $0.display(now: now).priority, b = $1.display(now: now).priority
            return a == b ? $0.updated < $1.updated : a < b
        }
        // While something can be answered, stay on the session that asked.
        current = requests.first.flatMap { r in sessions.first { $0.id == r.session } } ?? best
        phase = current?.display(now: now) ?? .ready

        var phases: [String: Phase] = [:]
        var needs = false, finished = false
        for s in sessions {
            let p = s.display(now: now)
            phases[s.id] = p
            if lastPhases[s.id] != p {
                if p == .needsYou { needs = true }
                if p == .done || p == .failed { finished = true }
            }
        }
        let ids = Set(requests.map { $0.id })
        if !ids.subtracting(seenRequests).isEmpty { needs = true }
        seenRequests = ids
        lastPhases = phases
        refreshUsage(now, soon: finished)
        if first { return }

        if UserDefaults.standard.bool(forKey: "sound") {
            if needs { _ = NSSound(named: NSSound.Name("Glass"))?.play() }
            else if finished { _ = NSSound(named: NSSound.Name("Pop"))?.play() }
        }
        if needs && UserDefaults.standard.bool(forKey: "autoOpen") {
            previewStart = nil
            openPanel(byUser: false)
        } else if openedByUs && phase != .needsYou && requests.isEmpty
                    && UserDefaults.standard.bool(forKey: "autoClose") {
            panelWanted = false
            openedByUs = false
            SystemTouchBar.close(panel)
        }
    }

    // MARK: Keeping the panel open

    private func openPanel(byUser: Bool) {
        if panelWanted && panel.isVisible {
            if byUser { openedByUs = false }
            return   // already on screen
        }
        openedByUs = !byUser
        panelWanted = true
        seenVisible = false
        SystemTouchBar.open(panel, from: Self.trayID)
    }

    /// The panel closes only when the user taps the X. If macOS drops it while
    /// switching apps, put it back.
    private func keepPanelOpen() {
        guard panelWanted else { return }
        if panel.isVisible {
            seenVisible = true
        } else if seenVisible {
            seenVisible = false
            if tick - lastAppSwitch <= 6 {
                SystemTouchBar.open(panel, from: Self.trayID)
            } else {
                panelWanted = false
                openedByUs = false
            }
        }
    }

    @objc private func onAppSwitch() { lastAppSwitch = tick }

    // MARK: Plan limits

    /// Asks for fresh limits every 5 minutes while Claude is in use, or sooner when a turn ends.
    private func refreshUsage(_ now: Double, soon: Bool) {
        guard usageTask?.isRunning != true, let s = current, now - s.updated < 15 * 60,
              now - usageAsked > (soon ? 60 : 300), now - (plan?.updated ?? 0) > 60,
              let tool = Bundle.main.url(forAuxiliaryExecutable: "yarbar-hook") else { return }
        usageAsked = now
        let p = Process()
        p.executableURL = tool
        p.arguments = ["usage"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        usageTask = p
    }

    // MARK: Drawing

    private func render(force: Bool) {
        var shown = phase
        var request = requests.first
        let previewing = previewStart != nil
        if let start = previewStart {
            let all: [Phase] = [.ready, .working, .needsYou, .done, .failed]
            let i = (tick - start) / 12
            if i < all.count {
                shown = all[i]
                request = shown == .needsYou ? Self.sampleRequest : nil
            } else {
                previewStart = nil
            }
        }
        if request != nil { shown = .needsYou }
        show(request)

        let s = previewing ? Self.sampleSession : current
        let l = previewing ? Self.sampleLimits : plan
        let now = Date().timeIntervalSince1970

        var caption = shown.title.uppercased()
        if shown == .working || shown == .needsYou, let t = s?.turnStarted {
            let sec = max(0, Int(now - t))
            caption += String(format: "  %d:%02d", sec / 60, sec % 60)
        }
        if sessions.count > 1 && !previewing { caption += "  +\(sessions.count - 1)" }
        if let t = s?.tool { caption += " · " + t }
        let line = s?.displayName ?? "Waiting for Claude"

        var tokenText = "–"
        if let u = s?.usage { tokenText = "↑\(short(u.input)) ↓\(short(u.output))" }
        var tokenCaption = "TOKENS"
        if let c = s?.usage?.cached, c > 0 { tokenCaption = "TOKENS · \(short(c)) cached" }

        func percent(_ v: Double?, _ reset: Double?) -> String {
            guard let v = v, (reset ?? .infinity) > now, now - (l?.updated ?? now) < 5 * 3600 else { return "–" }
            return "\(Int(v.rounded()))%"
        }
        var limitText = "5h \(percent(l?.fiveHour, l?.fiveHourReset))  7d \(percent(l?.sevenDay, l?.sevenDayReset))"
        if l?.fiveHour == nil && l?.sevenDay == nil {
            limitText = l?.note ?? (usageTask?.isRunning == true ? "Loading…" : "–")
        }
        let contextText = s?.contextPercent.map { "\($0)%" } ?? "–"

        // The sleeping cat moves more slowly, which also saves power.
        let key = "\(shown)|\(shown == .ready ? tick / 4 : tick)|\(caption)|\(line)|\(tokenText)|\(limitText)|\(contextText)"
        if !force && key == lastDrawn { return }
        lastDrawn = key

        trayButton.image = CatImage.make(shown, tick: tick, scale: 2)
        trayButton.bezelColor = shown == .needsYou ? .systemOrange : nil
        catView.image = CatImage.make(shown, tick: tick, scale: 2)
        status.caption.stringValue = caption
        status.value.stringValue = line
        tokens.caption.stringValue = tokenCaption
        tokens.value.stringValue = tokenText
        context.value.stringValue = contextText
        contextMeter.image = CatImage.meter(Double(s?.contextPercent ?? 0))
        limits.value.stringValue = limitText
        statusItem.button?.image = CatImage.make(shown, tick: 0, scale: 1)
        stateLine.title = shown.title + " – " + line
    }

    /// Switches between the sections and the question view.
    private func show(_ r: Request?) {
        if r?.id == shownRequest?.id { return }
        shownRequest = r
        shownSince = tick
        infoStack.isHidden = r != nil
        askStack.isHidden = r == nil
        for v in askButtons.arrangedSubviews { v.removeFromSuperview() }
        guard let r = r else { return }

        let more = requests.count > 1 ? "  (+\(requests.count - 1) more)" : ""
        askTitle.stringValue = r.title + "  ·  " + (current?.displayName ?? r.project) + more
        askDetail.stringValue = r.detail
        askDetail.sizeToFit()
        askWidth?.constant = r.choices.count > 3 ? 160 : 260
        askScroll.contentView.scroll(to: NSPoint(x: 0, y: 0))

        for (i, c) in r.choices.enumerated() {
            let label = c.label.count > 28 ? String(c.label.prefix(27)) + "…" : c.label
            let b = NSButton(title: label, target: self, action: #selector(answer(_:)))
            b.tag = i
            if c.id == "allow" { b.bezelColor = .systemGreen }
            if c.id == "deny" { b.bezelColor = .systemRed }
            askButtons.addArrangedSubview(b)
        }
        if r.choices.isEmpty {
            askButtons.addArrangedSubview(NSButton(title: "Open Claude", target: self, action: #selector(jump)))
        }
    }

    // MARK: Actions

    @objc private func answer(_ sender: NSButton) {
        // The panel can appear right under a finger, so ignore taps in the first moment.
        guard let r = shownRequest, tick - shownSince >= 3, r.choices.indices.contains(sender.tag) else { return }
        if previewStart != nil { previewStart = nil; return }
        try? Data(r.choices[sender.tag].id.utf8).write(to: Store.answerFile(r.id), options: .atomic)
        for v in askButtons.arrangedSubviews { (v as? NSButton)?.isEnabled = false }
    }

    @objc private func showPanel() { openPanel(byUser: true) }

    @objc private func jump() {
        lastAppSwitch = tick
        let candidates = [current?.hostApp, "com.anthropic.claudefordesktop", "com.apple.Terminal"].compactMap { $0 }
        for id in candidates {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
                return
            }
        }
    }

    @objc private func onWake() {
        // After sleep, macOS sometimes drops the item from the Control Strip.
        SystemTouchBar.showInControlStrip(Self.trayID)
        render(force: true)
    }

    @objc private func preview() {
        previewStart = tick
        showPanel()
    }

    @objc private func connect() { Setup.connect() }
    @objc private func disconnect() { Setup.disconnect() }
    @objc private func toggleLogin() { Setup.toggleStartAtLogin(); refreshToggles() }
    @objc private func toggleAutoOpen() { flip("autoOpen") }
    @objc private func toggleAutoClose() { flip("autoClose") }
    @objc private func toggleSound() { flip("sound") }
    @objc private func toggleAnswers() { flip("answers"); writeAppInfo() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func flip(_ key: String) {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: key), forKey: key)
        refreshToggles()
    }

    private func refreshToggles() {
        autoOpenItem.state = UserDefaults.standard.bool(forKey: "autoOpen") ? .on : .off
        answerItem.state = UserDefaults.standard.bool(forKey: "answers") ? .on : .off
        closeItem.state = UserDefaults.standard.bool(forKey: "autoClose") ? .on : .off
        loginItem.state = Setup.startsAtLogin ? .on : .off
        soundItem.state = UserDefaults.standard.bool(forKey: "sound") ? .on : .off
    }

    // MARK: Preview data

    private static let sampleSession: Session = {
        var s = Session(id: "preview")
        s.project = "my-project"
        s.tool = "Edit"
        s.usage = Usage(input: 48_200, cached: 1_240_000, output: 12_600)
        s.contextPercent = 42
        return s
    }()
    private static let sampleLimits = Limits(fiveHour: 23, fiveHourReset: nil, sevenDay: 41, sevenDayReset: nil)
    private static let sampleRequest = Request(
        id: "preview", session: "preview", project: "my-project", fromSubagent: false, tool: "Bash", key: "",
        title: "Allow Bash?", detail: "npm run build",
        choices: [Choice(id: "allow", label: "Allow"), Choice(id: "always", label: "Always: npm run build"),
                  Choice(id: "deny", label: "Deny")], pid: 0, created: 0)
}
