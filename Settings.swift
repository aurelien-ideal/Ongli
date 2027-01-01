import SwiftUI
import Carbon

enum Theme: String, CaseIterable {
    case system = "Système", light = "Clair", dark = "Sombre", sci = "Sci-Fi"
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
}

struct Shortcut: Codable, Equatable {
    let code, flags: UInt32
    let label: String
    static let standard = Shortcut(code:UInt32(kVK_Tab),flags:UInt32(optionKey),label:"⌥ Tab")
    static func read(_ defaults:UserDefaults = .standard) -> Shortcut {
        guard let data = defaults.data(forKey:"shortcut"),
              let value = try? JSONDecoder().decode(Self.self,from:data) else {return .standard}
        return value
    }
    init(code:UInt32, flags:UInt32, label:String) {
        self.code = code; self.flags = flags; self.label = label
    }
    init?(_ e:NSEvent) {
        var mask:UInt32 = 0
        var name = ""
        let pairs:[(NSEvent.ModifierFlags,Int,String)] = [(.control,controlKey,"⌃"),(.option,optionKey,"⌥"),(.shift,shiftKey,"⇧"),(.command,cmdKey,"⌘")]
        for (flag,value,symbol) in pairs where e.modifierFlags.contains(flag) {
            mask |= UInt32(value); name += symbol
        }
        guard !e.modifierFlags.intersection([.control,.option,.command]).isEmpty else {return nil}
        let key = e.keyCode == 48 ? "Tab" : e.keyCode == 49 ? "Espace" : (e.characters(byApplyingModifiers:[]) ?? "").uppercased()
        guard key == "Tab" || key == "Espace" || (key.count == 1 && key.first!.isLetter || key.count == 1 && key.first!.isNumber) else {return nil}
        self.init(code:UInt32(e.keyCode),flags:mask,label:name+" "+key)
    }
}

extension Delegate {
    func askForLogos() {
        guard panel.attachedSheet == nil else {return}
        let alert = NSAlert()
        alert.messageText = "Afficher les logos des sites dans Ongli ?"
        alert.informativeText = "Ongli demandera les icônes aux sites HTTPS visibles, y compris en navigation privée. Les sites verront ton adresse IP et l’heure de la demande. Tu pourras changer ce choix avec le bouton Logos."
        alert.addButton(withTitle:"Afficher les logos")
        alert.addButton(withTitle:"Garder les initiales").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for:panel) { [self] response in
            m.logos = response == .alertFirstButtonReturn
        }
    }

    @objc func settings() {
        m.settings = true
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
    func install(_ s: Shortcut) {
        m.recording = false
        m.warning = ""
        if hot == nil || s.code != m.shortcut.code || s.flags != m.shortcut.flags {
            var next:EventHotKeyRef?
            let result = RegisterEventHotKey(s.code,s.flags,EventHotKeyID(signature:123456,id:s.code+1),GetApplicationEventTarget(),0,&next)
            guard result == noErr else {
                m.warning = "Raccourci indisponible. Choisis une autre combinaison."
                launcher.title = hot == nil ? "Ouvrir Ongli · sans raccourci" : launcher.title
                return
            }
            if let hot { UnregisterEventHotKey(hot) }
            hot = next
            m.shortcut = s
            m.defaults.set(try? JSONEncoder().encode(s),forKey:"shortcut")
        }
        launcher.title = "Ouvrir Ongli     "+s.label
    }
}

struct Preferences: View {
    private static let paypalURL = URL(string:"https://paypal.me/aurelienboyer")
    @ObservedObject var updates = ReleaseCheck.shared
    @ObservedObject var m:Model
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"rectangle.stack.fill").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment:.leading) {
                    Text("Ongli").font(.title.bold())
                    Text("Une création d’Aurélien Boyer").foregroundStyle(.secondary)
                }
                Spacer()
                if let url = Self.paypalURL {
                    Link("Offrir un café via PayPal",destination:url)
                        .help("Si Ongli te plaît, tu peux soutenir son développement.")
                }
                Button("Terminé") { m.finish() }.buttonStyle(.borderedProminent)
            }
            Divider()
            ScrollView { VStack(alignment:.leading,spacing:15) {
            HStack {
                Text("Ongli " + updates.installed).bold()
                if let tag = updates.available { Link("Télécharger " + tag, destination:updates.page) }
                Text(updates.status).font(.caption)
                Spacer()
                Button("Vérifier maintenant") {updates.check(manual:true)}.disabled(updates.busy)
            }
            Toggle("Vérifier chaque jour sur GitHub · Installation manuelle",isOn:$updates.automatic)
            Divider()
            Text("Apparence").font(.headline)
            HStack(spacing:12) {
                ForEach(Theme.allCases,id:\.self) { theme in
                    Button {m.theme = theme} label:{
                        VStack {
                            HStack {
                                Image(systemName:"safari.fill")
                                VStack { Capsule().frame(height:4); Capsule().opacity(0.45).frame(height:3) }
                            }.padding(16).frame(height:60)
                            .foregroundStyle(theme == .sci ? Color.cyan : Color.primary)
                            .background(theme == .sci ? Color.black : Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:9))
                            .overlay(RoundedRectangle(cornerRadius:9).stroke(theme == .sci ? Color.cyan : Color.secondary.opacity(0.35)))
                            .environment(\.colorScheme,theme.scheme ?? (NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? .dark : .light))
                            Label(theme.rawValue,systemImage:m.theme == theme ? "checkmark.circle.fill":"circle")
                                .foregroundStyle(m.theme == theme ? Color.teal : Color.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Toggle("Affichage compact",isOn:$m.compact)
                Spacer()
                Toggle("Mission Control · Bureaux",isOn:$m.overview)
            }.toggleStyle(.switch)
            Divider()
            HStack {
                Text("Afficher Ongli").font(.headline)
                Spacer()
                Button(m.recording ? "Tape le raccourci…" : m.shortcut.label) {m.recording.toggle();m.warning = ""}
                Button("Rétablir ⌥ Tab") {delegate.install(.standard)}
            }
            Text("Une fois pour rechercher. Répète le raccourci pour parcourir les onglets récents sur tous les bureaux, puis relâche \(m.releaseKey) pour ouvrir. Échap annule.")
                .font(.callout).fixedSize(horizontal:false,vertical:true)
            Text(m.warning.isEmpty ? "Clique sur le raccourci puis combine ⌃, ⌥ ou ⌘ avec une lettre, Tab ou Espace. Échap annule." : m.warning)
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            KeyboardSettings(m:m)
            }.padding(.horizontal,6).padding(.bottom,12) }
        }.padding(24)
    }
}

struct Root: View {
    @ObservedObject var m: Model
    @Environment(\.colorScheme) var system
    var body: some View {
        let sci = m.theme == .sci
        ZStack {
            if sci {
                LinearGradient(colors:[Color(red:0.03,green:0.095,blue:0.15),Color(red:0.015,green:0.03,blue:0.07)],startPoint:.topLeading,endPoint:.bottomTrailing)
            } else {Color(nsColor:.windowBackgroundColor)}
            if m.settings {Preferences(m:m)} else {Palette(m:m)}
        }.frame(width:754,height:480)
        .overlay {
            if sci {
                RoundedRectangle(cornerRadius:17).inset(by:3).stroke(Color.cyan,lineWidth:1.6)
                    .shadow(color:.cyan,radius:5).shadow(color:.cyan.opacity(0.65),radius:12).allowsHitTesting(false)
            }
        }.tint(sci ? .cyan : .teal)
        .environment(\.colorScheme,m.theme.scheme ?? system)
    }
}

final class ReleaseCheck: ObservableObject {
    static let shared = ReleaseCheck()
    let installed = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.0.0"
    let page = URL(string:"https://github.com/aurelien-ideal/Ongli/releases/latest")!
    @Published var available:String?
    @Published var status = ""
    @Published var busy = false
    @Published var automatic = UserDefaults.standard.object(forKey:"automaticUpdates") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(automatic,forKey:"automaticUpdates")
            if automatic { check() }
        }
    }
    static func newer(_ tag:String, than local:String) -> Bool {
        guard tag.range(of:#"^v[0-9]+\.[0-9]+\.[0-9]+$"#,options:.regularExpression) != nil else { return false }
        return String(tag.dropFirst()).compare(local,options:.numeric) == .orderedDescending
    }
    func start() {
        check()
        Timer.scheduledTimer(withTimeInterval:3600,repeats:true) { _ in self.check() }
    }
    func check(manual:Bool = false) {
        let defaults = UserDefaults.standard
        let elapsed = Date().timeIntervalSince1970 - defaults.double(forKey:"releaseChecked")
        guard !busy, manual || (automatic && (elapsed >= 86400 || elapsed < 0)) else {return}
        busy = true
        status = "Vérification…"
        let request = URLRequest(url:URL(string:"https://api.github.com/repos/aurelien-ideal/Ongli/releases/latest")!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        let session = URLSession(configuration:.ephemeral)
        session.dataTask(with:request) { data,response,_ in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                defer { self.busy = false }
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                      let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let tag = json["tag_name"] as? String,
                      Self.newer(tag,than:"0.0.0") else {
                    self.status = "Vérification impossible. Réessaie plus tard."
                    return
                }
                defaults.set(Date().timeIntervalSince1970,forKey:"releaseChecked")
                defaults.set(tag,forKey:"lastRelease")
                self.available = Self.newer(tag,than:self.installed) ? tag : nil
                self.status = self.available == nil ? "Ongli est à jour." : ""
            }
        }.resume()
    }
    init() {
        if let tag = UserDefaults.standard.string(forKey:"lastRelease"), Self.newer(tag,than:installed) {available = tag}
    }
}
