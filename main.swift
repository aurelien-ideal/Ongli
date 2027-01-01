import SwiftUI
import Carbon

struct Tab: Codable, Hashable {
    let browser, win: String
    let index: Int
    let title, url: String
    var hidden: Bool? = nil
    var front: Bool? = nil
    var rect: [Int]? = nil
    var uid: String? = nil
    var displayTitle:String { title.isEmpty ? (url.isEmpty ? "Onglet sans adresse" : url) : title }
    func matches(_ query:String) -> Bool {
        let text = displayTitle+" "+url+" "+browser
        return query.split(whereSeparator: {$0.isWhitespace}).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

enum BrowserError: Error { case denied, unreadable, changed, inactive }

func execute(_ browser:String, _ tab:Tab? = nil, _ action:String = "") throws -> [Tab] {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
    var args = ["-l","JavaScript",Bundle.main.path(forResource:"tabs",ofType:"js")!,browser]
    if action == "active" { args.append(action) }
    if let tab { args += [String(decoding:try JSONEncoder().encode(tab),as:UTF8.self),action] }
    p.arguments = args
    p.standardOutput = pipe
    let diagnostic = Pipe()
    p.standardError = diagnostic
    try p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let error = String(decoding:diagnostic.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        if error.contains("Activation refusée") {throw BrowserError.inactive}
        if error.contains("Onglet modifié") || error.contains("Onglet déplacé") || error.contains("Fenêtre fermée") { throw BrowserError.changed }
        throw error.contains("-1743") ? BrowserError.denied : BrowserError.unreadable
    }
    return try JSONDecoder().decode([Tab].self,from:data)
}

class Model: ObservableObject {
    @Published var keyMode:KeyMode {didSet {defaults.set(keyMode.rawValue,forKey:"keyboardMode")}}
    @Published var lessMotion:Bool {didSet {defaults.set(lessMotion,forKey:"lessMotion")}}
    @Published var glow:Double {didSet {defaults.set(glow,forKey:"keyGlow")}}
    @Published var practice:[String:Int]
    @Published var gesture:GestureGroup = .windows
    @Published var pressed:UInt16?
    var flashID = 0
    var historyOpening = false
    let defaults: UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        keyMode = KeyMode(rawValue:defaults.string(forKey:"keyboardMode") ?? "") ?? .adaptive
        practice = defaults.dictionary(forKey:"keyboardPractice") as? [String:Int] ?? [:]
        lessMotion = defaults.bool(forKey:"lessMotion")
        glow = defaults.object(forKey:"keyGlow") as? Double ?? 0.8
        theme = Theme(rawValue:defaults.string(forKey:"theme") ?? "") ?? .sci
        shortcut = Shortcut.read(defaults)
        overview = defaults.object(forKey:"overview") as? Bool ?? true
        logos = defaults.bool(forKey:"logos")
        compact = defaults.bool(forKey:"compact")
    }
    var needsLogoChoice:Bool {defaults.object(forKey:"logos") == nil}
    @Published var theme:Theme {
        didSet {defaults.set(theme.rawValue,forKey:"theme")}
    }
    @Published var compact:Bool {
        didSet { defaults.set(compact,forKey:"compact") }
    }
    @Published var shortcut:Shortcut
    @Published var settings = false
    @Published var recording = false
    @Published var warning = ""
    func finish() { recording = false; settings = false; refresh() }
    @Published var logos:Bool { didSet { defaults.set(logos,forKey:"logos") } }
    @Published var query = "" { didSet { cancelCycle(); filter() } }
    @Published var rows = [Tab]()
    @Published var selection = 0
    @Published var note = ""
    @Published var busy = false
    var sampling = false
    var loadingPalette = false
    var pendingSteps = 0
    var pendingReturn = false
    var refreshID = 0

    @Published var cycling = false
    var releaseKey:String {
        shortcut.flags & UInt32(optionKey) != 0 ? "⌥" : shortcut.flags & UInt32(controlKey) != 0 ? "⌃" : "⌘"
    }
    var pendingRelease = false
    private var history = [Tab]()
    private var origin:VisitKey?

    func cancelCycle() {
        if cycling {gesture = .windows; pressed = nil}
        cycling = false
        pendingSteps = 0
        pendingRelease = false
        history.removeAll()
    }
    func cycle() {
        cycling = true
        if loadingPalette {pendingSteps += 1; return}
        advance(1)
    }
    private func advance(_ steps:Int) {
        let start = history.isEmpty
        if start {
            history = all.filter { $0.matches(query) && visits[VisitKey($0)] != nil }
                .sorted { visits[VisitKey($0)]! > visits[VisitKey($1)]! }
        }
        let current = start ? origin : (rows.indices.contains(selection) ? VisitKey(rows[selection]) : nil)
        let index = history.firstIndex {VisitKey($0) == current}
        guard !history.isEmpty, history.count > 1 || index == nil else {
            cancelCycle()
            note = "Aucun autre onglet consulté depuis le lancement"
            return
        }
        let target = history[((index ?? -1)+steps)%history.count]
        if overview {choose(desk(target))}
        guard let row = rows.firstIndex(of:target) else {cancelCycle(); return}
        selection = row
    }
    func released() -> Bool {
        guard cycling else {return false}
        if loadingPalette {pendingRelease = true; return false}
        cancelCycle()
        return rows.indices.contains(selection)
    }
    func beginPalette(_ current:Set<Int>) {
        pendingSteps = 0
        pendingReturn = false
        historyOpening = false
        gesture = .windows
        pressed = nil
        loadingPalette = true
        map.current = current
        chosen = map.ids.first(where:current.contains) ?? -1
        query = ""
    }
    func finishPalette(_ active:Tab?, at date:Date) {
        if let tab = active {
            record(tab,at:date)
            if map.current.count == 1, let space = map.current.first {
                observed[tab.windowKey] = space
                if map.ids.contains(space) {map.windows[tab.windowKey] = space}
            }
        }
        let preferred = active.flatMap {map.windows[$0.windowKey]}
        chosen = preferred.flatMap {map.current.contains($0) ? $0 : nil}
            ?? map.ids.first(where:map.current.contains) ?? -1
        filter()
        origin = active.map(VisitKey.init)
        loadingPalette = false
        if pendingSteps > 0 { advance(pendingSteps) }
        pendingSteps = 0
        if pendingRelease && released() {pendingReturn = true; historyOpening = true}
    }
    @Published var visits = [VisitKey:Date]()
    var all = [Tab]()
    @Published var overview:Bool {
        didSet {defaults.set(overview,forKey:"overview")}
    }
    @Published var chosen = -1
    var manual = [String:Int](), observed = [String:Int]()
    var map = DeskMap()
    @Published var groups = [Int:[Tab]]()
    var desks:[Int] {map.ids + [DeskMap.hidden,0].filter{groups[$0] != nil}}
    var numbers = [String:Int]()
    var summary:String {
        let searching = !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let n = searching ? (overview ? groups.values.reduce(0){$0+$1.count} : rows.count) : all.count
        let word = searching ? "résultat" : "onglet"
        return String(n)+" "+word+(n > 1 ? "s" : "")
    }
    func filter() {
        let matches = all.filter{$0.matches(query)}
        guard overview else { rows = matches; selection = 0; return }
        // Stable ordering preserves browser order for tabs with no observed visit.
        let recent = matches.sorted {
            (visits[VisitKey($0)] ?? .distantPast) > (visits[VisitKey($1)] ?? .distantPast)
        }
        groups = Dictionary(grouping:recent,by:desk)
        numbers.removeAll()
        for tabs in Dictionary(grouping:all,by:desk).values {
            for (i,key) in Set(tabs.map{$0.windowKey}).sorted().enumerated() { numbers[key] = i+1 }
        }
        let available = desks.filter{groups[$0] != nil}
        if query.isEmpty && map.ids.contains(chosen) {
            choose(chosen)
            return
        }
        choose(available.contains(chosen) ? chosen : available.first(where:map.current.contains) ?? available.first ?? map.ids.first ?? 0)
    }
    func refresh(_ message:String = "", opening:Set<Int>? = nil, browser:String? = nil) {
        guard !busy || (opening != nil && loadingPalette) else {return}
        refreshID += 1
        let request = refreshID
        let date = Date()
        if let opening {beginPalette(opening)}
        busy = true
        let scan = overview
        let previous = all
        note = "Recherche en cours…"
        DispatchQueue.global().async {
            let active = browser.flatMap {try? execute($0,nil,"active").first}
            var results = [Tab](), errors = [String]()
            for browser in ["Safari","Google Chrome"] {
                do { results += try execute(browser) } catch BrowserError.denied {errors.append(browser+" · Autoriser dans Automatisation")}
                catch {
                    results += previous.filter{$0.browser == browser}
                    errors.append(browser+" · Liste non actualisée, réessayer avec ⌘R")
                }
            }
            let snapshot = scan ? DeskMap.scan(results) : nil
            DispatchQueue.main.async { [results,errors] in
                guard self.refreshID == request else {return}
                if let snapshot {
                    self.map = snapshot
                    let live = Set(results.filter{$0.hidden != true}.map{$0.windowKey})
                    self.observed = self.observed.filter {live.contains($0.key)}
                    for (key,id) in snapshot.windows where key.hasPrefix("Google Chrome:") {
                        self.observed[key] = id
                    }
                }
                self.all = results
                if let opening {
                    if !opening.isEmpty {self.map.current = opening}
                    if !errors.isEmpty {self.cancelCycle(); self.pendingReturn = false}
                    self.finishPalette(active,at:date)
                } else {self.filter()}
                if opening == nil || self.note == "Recherche en cours…" || !errors.isEmpty {
                    self.note = errors.isEmpty ? message : errors.joined(separator:" • ")
                }
                self.busy = false
                if self.pendingReturn {
                    self.pendingReturn = false
                    if errors.isEmpty && delegate.panel.isVisible && delegate.panel.attachedSheet == nil {
                        self.act(self.selection)
                    }
                }
            }
        }
    }
    func actVisible(_ tab:Tab, close:Bool = false) {
        guard let i = rows.firstIndex(of:tab) else {return}
        act(i,close:close)
    }
    func act(_ i:Int, close:Bool = false) {
        cancelCycle()
        guard !busy, rows.indices.contains(i) else {return}
        let t = rows[i]
        if close {
            let alert = NSAlert()
            alert.messageText = "Fermer cet onglet dans "+t.browser+" ?"
            alert.informativeText = t.displayTitle
            alert.addButton(withTitle:"Annuler")
            alert.addButton(withTitle:"Fermer")
            busy = true
            alert.beginSheetModal(for:delegate.panel) { response in
                self.busy = false
                if response == .alertSecondButtonReturn { self.perform(t,close:true) }
            }
            return
        }
        perform(t,close:false)
    }
    private func perform(_ t: Tab, close: Bool) {
        busy = true
        let fromHistory = historyOpening && !close
        historyOpening = false
        // Dismiss before handing focus to the browser. Never hide a newly reopened palette.
        if fromHistory && motion && keyMode != .off {
                delegate.panel.contentView?.wantsLayer = true
                let zoom = CABasicAnimation(keyPath:"transform.scale")
                zoom.fromValue = 1.0
                zoom.toValue = 1.035
                zoom.duration = 0.1
                delegate.panel.contentView?.layer?.add(zoom,forKey:"exit")
                DispatchQueue.main.asyncAfter(deadline:.now()+0.09) {
                    self.completeAction(t,close:false,fromHistory:true)
                }
                return
        }
        completeAction(t,close:close,fromHistory:fromHistory)
    }
    private func completeAction(_ t:Tab, close:Bool, fromHistory:Bool) {
        if !close {delegate.panel.orderOut(nil)}
        DispatchQueue.global().async {
            let failure: String?
            do {
                _ = try execute(t.browser,t,close ? "close":"open")
                failure = nil
            } catch BrowserError.inactive {
                failure = "Activation non confirmée · Réessaie avec Entrée"
            } catch BrowserError.changed {
                failure = "Onglet modifié ou déplacé · Liste actualisée"
            } catch BrowserError.denied {
                failure = "Accès refusé · Vérifier Automatisation"
            } catch {
                failure = close ? "Fermeture non confirmée. Vérifie le navigateur." : "Impossible de sélectionner cet onglet"
            }
            DispatchQueue.main.async {
                self.busy = false
                if let failure {
                    if !close && !delegate.panel.isVisible {
                        NSApp.activate()
                        delegate.panel.makeKeyAndOrderFront(nil)
                    }
                    self.refresh(t.browser+" · "+failure)
                }
                else if close {self.refresh()}
                else {
                    if fromHistory {self.learn(.history)}
                    self.record(t,at:Date())
                    if self.overview && t.browser == "Google Chrome" {
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {self.sample()}
                    }
                }
            }
        }
    }
}

struct Palette: View {
    @ObservedObject var m:Model
    @FocusState var focus:Bool
    @ObservedObject var updates = ReleaseCheck.shared
    @Namespace var highlight
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.teal)
                TextField("Titre, adresse ou navigateur",text:$m.query).textFieldStyle(.plain).focused($focus)
                Button {
                    if m.logos { m.logos = false; return }
                    delegate.askForLogos()
                } label: { Label("Logos", systemImage:m.logos ? "checkmark.circle.fill":"circle").font(.callout) }
                Text(m.summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .help("Tous bureaux confondus, hors groupes Safari inactifs")
                Button {m.toggleMode()} label:{Image(systemName:m.overview ? "list.bullet":"rectangle.3.group")}.buttonStyle(.plain).help(m.overview ? "Afficher la liste" : "Mission Control")
                Button {m.refresh()} label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).help("Actualiser ⌘R")
                if let tag = updates.available {
                    Link(destination:updates.page) {Image(systemName:"arrow.down.circle.fill")}.help("Ongli "+tag+" disponible")
                }
                Button {delegate.settings()} label:{Image(systemName:"gearshape")}.buttonStyle(.plain).help("Réglages…")
            }.font(.title2).padding(18)
            Divider()
            if !m.note.isEmpty {Text(m.note).font(.callout).padding(8).textSelection(.enabled)}
            if m.overview {DeskStrip(m:m).transition(.move(edge:.top).combined(with:.opacity))}
            let latest = m.rows.compactMap { m.visits[VisitKey($0)] }.max()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(Array(m.rows.enumerated()),id:\.element) { i,t in
                            HStack(spacing:12) {
                                Button {m.actVisible(t)} label: {
                                    HStack(spacing:12) {
                                        SiteIcon(url:t.url,enabled:m.logos).id(m.logos)
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(t.displayTitle).fontWeight(.medium)
                                            Text(t.browser+"  ·  "+(t.url.isEmpty ? "Sans adresse" : t.url)).font(.caption).foregroundStyle(.secondary)
                                        }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                                        let seen = m.visits[VisitKey(t)]
                                        VisitBadge(date:seen, latest:seen != nil && seen == latest)
                                        if m.overview {
                                            if m.estimated(t) {Image(systemName:"clock.arrow.circlepath").help("Dernier bureau observé · estimation")}
                                            Text("Fenêtre "+String(m.numbers[t.windowKey] ?? 1)).font(.caption)
                                            BrowserMark(tab:t)
                                        } else if i < 9 {Text("⌘"+String(i+1)).foregroundStyle(.secondary)}
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button {m.actVisible(t,close:true)} label:{
                                    Image(systemName:"xmark.circle").frame(width:26,height:26).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel("Fermer cet onglet").help("Fermer cet onglet")
                            }.padding(m.compact ? 4 : 10)
                            .background {
                                if i == m.selection {
                                    RoundedRectangle(cornerRadius:10).fill(m.keyColor.opacity(0.19))
                                        .overlay(alignment:.leading) {
                                            Capsule().fill(m.keyColor).frame(width:4).padding(.vertical,4)
                                        }
                                        .matchedGeometryEffect(id:"selection",in:highlight)
                                }
                            }
                            .contextMenu {
                                if m.overview {
                                    Text("Associer cette fenêtre dans Ongli")
                                    ForEach(m.map.ids,id:\.self) {id in Button(m.label(id)){m.assign(t,id)}}
                                    Button("Détection automatique"){m.assign(t,nil)}
                                }
                            }.id(t)
                        }
                    }.padding(8).id(m.rows)
                }.overlay {
                    if m.rows.isEmpty && !m.busy {Text(m.all.isEmpty ? "Ouvrez Safari ou Chrome puis appuyez sur ⌘R":"Aucun résultat").foregroundStyle(.secondary)}
                }.onChange(of:m.rows.indices.contains(m.selection) ? m.rows[m.selection] : nil) { _, tab in
                    if let tab {reader.scrollTo(tab,anchor:m.selection == 0 ? .top : nil)}
                }
            }
            Divider()
            LivingKeyboard(m:m)
        }.animation(m.motion ? .spring(duration:0.32):nil,value:m.overview)
        .animation(m.motion ? .easeInOut(duration:0.16):nil,value:m.gesture)
        .frame(width:754,height:480).onAppear {focus = true}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)) {_ in focus = true}
    }
}
class Delegate:NSObject, NSApplicationDelegate {
    let m = Model()
    let panel = NSPanel(contentRect:.zero,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    let launcher = NSMenuItem()
    var item:NSStatusItem!
    var hot:EventHotKeyRef?
    private var releaseTimer:Timer?
    private var hotKeyDown = false
    func hotKey(_ pressed:Bool) {
        if !pressed {hotKeyDown = false; if m.gesture == .history {m.pressed = nil}; return}
        guard !hotKeyDown else {return}
        hotKeyDown = true
        show()
    }
    func checkRelease(_ flags:NSEvent.ModifierFlags) {
        guard m.cycling else {releaseTimer?.invalidate(); return}
        let held = m.shortcut.flags & UInt32(optionKey) != 0 ? flags.contains(.option)
            : m.shortcut.flags & UInt32(controlKey) != 0 ? flags.contains(.control) : flags.contains(.command)
        guard !held else {return}
        releaseTimer?.invalidate()
        guard panel.isVisible, !m.settings, panel.attachedSheet == nil else {m.cancelCycle();return}
        if m.released() {
            m.historyOpening = true
            m.act(m.selection)
        }
    }
    @objc func aboutOngli() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options:[
            .applicationName:"Ongli",
            .applicationVersion:ReleaseCheck.shared.installed,
            .init(rawValue:"Copyright"):"Une création d’Aurélien Boyer"
        ])
    }
    @objc func checkUpdates() {
        settings()
        ReleaseCheck.shared.check(manual:true)
    }
    @objc func supportOngli() {
        if let url = Preferences.paypalURL { NSWorkspace.shared.open(url) }
    }
    func statusMenu() -> NSMenu {
        let menu = NSMenu()
        launcher.action = #selector(show)
        launcher.target = self
        menu.addItem(launcher)
        menu.addItem(.separator())
        menu.addItem(withTitle:"À propos d’Ongli", action:#selector(aboutOngli), keyEquivalent:"").target = self
        menu.addItem(withTitle:"Rechercher les mises à jour…", action:#selector(checkUpdates), keyEquivalent:"").target = self
        menu.addItem(withTitle:"Réglages…",action:#selector(settings),keyEquivalent:",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"☕ Offrir un café", action:#selector(supportOngli), keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"Quitter Ongli",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        return menu
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification, object:panel, queue:.main) { [weak self] _ in
            self?.m.pendingReturn = false
            self?.m.cancelCycle()
        }
        ReleaseCheck.shared.start()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView:Root(m:m))
        panel.setContentSize(NSSize(width:754,height:480))
        panel.center()
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName:"rectangle.stack.fill",accessibilityDescription:"Ongli")
        var specs = [kEventHotKeyPressed,kEventHotKeyReleased].map {
            EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(),{_,event,_ in
            delegate.hotKey(GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        },2,&specs,nil,nil)
        NSEvent.addLocalMonitorForEvents(matching:.keyUp) { [weak self] event in
            self?.m.lift(event.keyCode)
            return event
        }
        NSEvent.addLocalMonitorForEvents(matching:.flagsChanged) { [weak self] event in
            self?.checkRelease(event.modifierFlags)
            return event
        }
        let menu = statusMenu()
        install(m.shortcut)
        item.menu = menu
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [self] e in
            guard (e.window === panel || panel.isKeyWindow), panel.attachedSheet == nil, NSApp.modalWindow == nil else {return e}
            if m.cycling && e.keyCode != UInt16(m.shortcut.code) {m.cancelCycle()}
            if m.settings {
                if e.keyCode == 53 {
                    if m.recording { m.recording = false } else { m.finish() }
                    return nil
                }
                if m.recording {
                    if let s = Shortcut(e) {install(s)}
                    else {m.warning = "Utilise ⌃, ⌥ ou ⌘ avec une lettre, Tab ou Espace."}
                    return nil
                }
                return e
            }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "," { settings(); return nil }
            if m.overview && e.keyCode == 48 && e.modifierFlags.intersection([.command,.option,.control]).isEmpty {
                m.press(48,.windows) {m.stepWindow(e.modifierFlags.contains(.shift) ? -1 : 1)}
                return nil
            }
            if m.overview && [123,124].contains(e.keyCode) &&
                e.modifierFlags.intersection([.option,.command,.shift,.control]).isEmpty {
                m.press(e.keyCode,.windows) {m.stepWindow(e.keyCode == 123 ? -1 : 1)}
                return nil
            }
            if m.overview && e.modifierFlags.contains(.option) && [123,124].contains(e.keyCode) {
                m.press(e.keyCode,.windows) {m.step(e.keyCode == 123 ? -1 : 1)}
                return nil
            }
            let i = m.selection
            if e.modifierFlags.contains(.command) {
                switch e.charactersIgnoringModifiers?.lowercased() {
                case "w":
                    guard e.modifierFlags.intersection([.shift,.option,.control]).isEmpty else {return e}
                    if !e.isARepeat { m.act(i,close:true) }
                case "r": m.refresh()
                case "c":
                    guard m.rows.indices.contains(i) else {return e}
                    guard !m.rows[i].url.isEmpty else {m.note = "Cet onglet n’a pas d’adresse à copier"; return nil}
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(m.rows[i].url,forType:.string)
                    m.note = "Adresse copiée"
                default:
                    guard let j = [18,19,20,21,23,22,26,28,25].firstIndex(of:Int(e.keyCode)) else {return e}
                    m.act(j)
                }
            } else {
                switch e.keyCode {
                case 53: m.pendingReturn = false; panel.orderOut(nil)
                case 125: m.press(125,.tabs) {m.selection = max(0,min(i+1,m.rows.count-1))}
                case 126: m.press(126,.tabs) {m.selection = max(0,i-1)}
                case 36,76: if m.loadingPalette {m.pendingReturn = true} else {m.act(i)}
                default:return e
                }
            }
            return nil
        }
        let timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in self?.m.sample() }
        timer.tolerance = 0.3
        m.sample()
        if !CommandLine.arguments.contains("--background") { show() }
    }
    @objc func show() {
        if panel.attachedSheet != nil || (m.busy && !m.loadingPalette) {return}
        if m.settings { m.finish(); NSApp.activate(); panel.makeKeyAndOrderFront(nil); return }
        if panel.isKeyWindow || (panel.isVisible && m.loadingPalette) {
            guard hotKeyDown else {return}
            m.gesture = .history
            m.pressed = UInt16(m.shortcut.code)
            m.cycle()
            releaseTimer?.invalidate()
            // A quick release may predate the panel receiving modifier events.
            if m.cycling {
                releaseTimer = Timer.scheduledTimer(withTimeInterval:0.03,repeats:true) { [weak self] timer in
                    guard let self, self.m.cycling, !self.m.pendingRelease else {timer.invalidate(); return}
                    self.checkRelease(NSEvent.modifierFlags)
                }
            }
            return
        }
        // Capture the source desktop before our floating panel takes focus.
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let browser = ["com.apple.Safari":"Safari","com.google.Chrome":"Google Chrome"][source]
        let current = m.overview ? DeskMap.scan([]).current : []
        m.refresh(opening:current,browser:browser)

        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        if m.overview && m.motion {
            panel.contentView?.wantsLayer = true
            let zoom = CABasicAnimation(keyPath:"transform.scale")
            zoom.fromValue = 0.9
            zoom.toValue = 1.0
            zoom.duration = 0.24
            zoom.timingFunction = CAMediaTimingFunction(name:.easeOut)
            panel.contentView?.layer?.add(zoom,forKey:"overview")
        }
        if m.needsLogoChoice {askForLogos()}
    }
}
if CommandLine.arguments.contains("--test") {
    let t = Tab(browser:"Safari",win:"1",index:0,title:"Été",url:"https://example.org")
    precondition(t.matches("ete EXAMPLE saf") && !t.matches("Chrome"))
    let copy = Tab(browser:"Safari",win:"1",index:1,title:t.title,url:t.url)
    let suite = "OngliTest-" + UUID().uuidString
    let prefs = UserDefaults(suiteName:suite)!
    let model = Model(defaults:prefs)
    precondition(model.keyMode == .adaptive && model.expanded)
    model.press(125,.tabs) {}
    precondition(model.practice.isEmpty)
    for _ in 0..<3 { model.learn(.tabs) }
    precondition(!model.expanded && model.learned(.tabs) && !model.learned(.history))
    let trained = Model(defaults:prefs)
    precondition(trained.learned(.tabs))
    trained.keyMode = .full
    precondition(trained.expanded)
    trained.keyMode = .compact
    trained.lessMotion = true
    trained.glow = 0.3
    let restored = Model(defaults:prefs)
    precondition(!restored.expanded && !restored.motion && restored.glow == 0.3)
    restored.keyMode = .adaptive
    restored.resetPractice()
    precondition(Model(defaults:prefs).expanded)
    precondition(model.overview && model.theme == .sci && model.shortcut == .standard)
    precondition(!model.logos && model.needsLogoChoice)
    model.logos = false
    precondition(!Model(defaults:prefs).needsLogoChoice)
    model.logos = true
    precondition(Model(defaults:prefs).logos)
    model.map = DeskMap(ids:[1,2],current:[1],windows:[t.windowKey:1])
    model.all = [t,copy]
    model.filter()
    precondition(model.summary == "2 onglets")
    model.query = "ete"
    precondition(model.summary == "2 résultats")
    model.query = "absent"
    precondition(model.summary == "0 résultat")
    model.record(t,at:Date(timeIntervalSince1970:100))
    model.record(copy,at:Date(timeIntervalSince1970:200))
    model.record(copy,at:Date(timeIntervalSince1970:150))
    precondition(model.visits.count == 2 && model.visits[VisitKey(copy)]?.timeIntervalSince1970 == 200)
    let other = Tab(browser:"Safari",win:"2",index:0,title:"Autre",url:"about:blank")
    let next = Tab(browser:"Safari",win:"2",index:1,title:"Autre",url:"about:blank")
    model.map.windows[other.windowKey] = 2
    model.all += [other,next]
    model.record(next,at:Date(timeIntervalSince1970:300))
    model.query = ""
    precondition(model.rows == [copy,t] && model.groups[2] == [next,other])
    model.query = "ete"
    precondition(model.rows == [copy,t])
    model.beginPalette([2])
    model.finishPalette(other,at:Date(timeIntervalSince1970:400))
    precondition(model.chosen == 2 && model.rows == [other,next] && model.selection == 0)
    precondition(!model.released())
    model.cycle()
    precondition(model.rows[model.selection] == next)
    model.cycle()
    precondition(model.chosen == 1 && model.rows[model.selection] == copy)
    model.cycle()
    model.cycle()
    precondition(model.chosen == 2 && model.rows[model.selection] == other)
    precondition(model.released() && !model.released())
    model.beginPalette([1])
    model.cycle()
    precondition(!model.released())
    model.finishPalette(t,at:Date(timeIntervalSince1970:500))
    precondition(model.pendingReturn && model.chosen == 2 && model.rows[model.selection] == other)
    model.map.ids.append(3)
    model.beginPalette([3])
    model.finishPalette(nil,at:Date())
    precondition(model.chosen == 3 && model.rows.isEmpty)
    model.overview = false
    model.theme = .light
    let saved = Model(defaults:prefs)
    precondition(!saved.overview && saved.theme == .light)
    prefs.removePersistentDomain(forName:suite)
    precondition(VisitBadge.label(121) == "2 min")
    let r = [0,0,800,600]
    var a = Tab(browser:"Google Chrome",win:"1",index:0,title:"Alpha",url:"about:blank",front:true,rect:r)
    let b = Tab(browser:"Google Chrome",win:"2",index:0,title:"Bravo",url:"about:blank",front:true,rect:r)
    let x = DeskMap.Candidate(rect:r,title:"Alpha",space:3)
    let y = DeskMap.Candidate(rect:r,title:"Bravo",space:4)
    precondition(DeskMap.resolve(a,[a,b],[x]) == 3)
    precondition(DeskMap.resolve(b,[a,b],[x]) == nil)
    precondition(DeskMap.resolve(a,[a,b],[y,x]) == 3)
    precondition(DeskMap.resolve(b,[a,b],[y,x]) == 4)
    precondition(DeskMap.resolve(b,[a,b],[x,x]) == 3)
    a = Tab(browser:"Google Chrome",win:"1",index:0,title:"Bravo",url:"about:blank",front:true,rect:r)
    precondition(DeskMap.resolve(b,[a,b],[y,x]) == nil)
    a.hidden = true
    precondition(DeskMap.resolve(b,[a,b],[y]) == 4 && model.desk(a) == DeskMap.hidden)
    precondition(ReleaseCheck.newer("v1.10.0",than:"1.9.9"))
    for tag in ["v1.10.0","v1.9.0","v2.0.0-beta","invalid"] {
        precondition(!ReleaseCheck.newer(tag,than:"1.10.0"))
    }
    print("OK")
    exit(0)
}
if CommandLine.arguments.contains("--check") {
    DispatchQueue.global().async {
        for b in ["Safari","Google Chrome"] {
            do {
                let tabs = try execute(b)
                let map = DeskMap.scan(tabs)
                print(b,tabs.count,map.ids.count,map.current.count,map.windows.count)
                if CommandLine.arguments.contains("--verify-desks") {
                    let model = Model()
                    model.map = map
                    for (id,group) in Dictionary(grouping:tabs,by:model.desk) {
                        print(model.label(id),group.count)
                    }
                }
            } catch {print(b, error is BrowserError ? String(describing:error) : "Erreur")}
        }
        exit(0)
    }
    dispatchMain()
}
let app = NSApplication.shared
let delegate = Delegate()
if CommandLine.arguments.contains("--test-menu") {
    let menu = delegate.statusMenu()
    let actions = menu.items.filter { $0.action != nil }.compactMap { $0.action }
    precondition(actions == [#selector(Delegate.show), #selector(Delegate.aboutOngli),
        #selector(Delegate.checkUpdates), #selector(Delegate.settings),
        #selector(Delegate.supportOngli), #selector(NSApplication.terminate(_:))])
    precondition(menu.items.filter { $0.action != nil }.prefix(5).allSatisfy { $0.target === delegate })
    precondition(Preferences.paypalURL?.host == "paypal.me")
    print("Menu OK", ReleaseCheck.shared.installed)
    exit(0)
}
app.delegate = delegate
app.run()
