import SwiftUI

struct DeskMap {
    static let hidden = -2
    struct Candidate {
        let rect:[Int], title:String?, space:Int
    }
    static func resolve(_ t:Tab, _ windows:[Tab], _ candidates:[Candidate]) -> Int? {
        guard t.hidden != true, let rect = t.rect else {return nil}
        let peers = windows.filter{$0.hidden != true && $0.rect == rect}
        let possible = candidates.filter{$0.rect == rect}
        guard !possible.isEmpty else {return nil}
        // One Chrome window can be detached while another has identical bounds.
        if t.front == true, !t.title.isEmpty,
           peers.allSatisfy({$0.front == true}),
           peers.filter({$0.title == t.title}).count == 1 {
            let exact = possible.filter{$0.title == t.title}
            if exact.count == 1 {return exact[0].space}
        }
        guard possible.count == peers.count else {return nil}
        let ids = Set(possible.map{$0.space})
        if ids.count == 1 {return ids.first}
        return nil
    }
    var ids = [Int]()
    var current = Set<Int>()
    var windows = [String:Int]()
    static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY)
    static func scan(_ tabs:[Tab]) -> Self {
        var map = Self()
        guard let h = library, let connect = dlsym(h,"SLSMainConnectionID"),
              let displays = dlsym(h,"SLSCopyManagedDisplaySpaces"),
              let lookup = dlsym(h,"SLSCopySpacesForWindows") else {return map}
        let cid = unsafeBitCast(connect,to:(@convention(c)()->Int32).self)()
        let read = unsafeBitCast(displays,to:(@convention(c)(Int32)->Unmanaged<CFArray>?).self)
        let find = unsafeBitCast(lookup,to:(@convention(c)(Int32,Int32,CFArray)->Unmanaged<CFArray>?).self)
        guard let screens = read(cid)?.takeRetainedValue() as? [NSDictionary] else {return map}
        for screen in screens {
            if let id = (screen["Current Space"] as? NSDictionary)?["id64"] as? Int { map.current.insert(id) }
            for space in screen["Spaces"] as? [NSDictionary] ?? [] {
                if let id = space["id64"] as? Int, space["type"] as? Int == 0, !map.ids.contains(id) { map.ids.append(id) }
            }
        }
        guard !tabs.isEmpty else {return map}
        func space(_ n:Int) -> Int? {
            guard let found = find(cid,7,[NSNumber(value:n)] as CFArray)?.takeRetainedValue() as? [Int],
                  found.count == 1, map.ids.contains(found[0]) else {return nil}
            return found[0]
        }
        let reps = Dictionary(grouping:tabs,by:{$0.windowKey}).compactMap { pair in
            pair.value.first(where:{$0.front == true}) ?? pair.value.first
        }
        for t in reps where t.browser == "Safari" {
            if let number = Int(t.win) {map.windows[t.windowKey] = space(number)}
        }
        let chrome = reps.filter{$0.browser == "Google Chrome" && $0.hidden != true}
        guard !chrome.isEmpty else {return map}
        let system = CGWindowListCopyWindowInfo(.optionAll,0) as? [NSDictionary] ?? []
        let candidates:[Candidate] = system.compactMap { w in
            guard w["kCGWindowOwnerName"] as? String == "Google Chrome",
                  w["kCGWindowLayer"] as? Int == 0,
                  let r = w["kCGWindowBounds"] as? NSDictionary,
                  let number = w["kCGWindowNumber"] as? Int else {return nil}
            let rect = ["X","Y","Width","Height"].compactMap{r[$0] as? Int}
            guard rect.count == 4, chrome.contains(where:{$0.rect == rect}),
                  let id = space(number) else {return nil}
            return Candidate(rect:rect,title:w["kCGWindowName"] as? String,space:id)
        }
        for tab in chrome {
            map.windows[tab.windowKey] = resolve(tab,chrome,candidates)
        }
        return map
    }
}
extension Tab {var windowKey:String {browser+":"+win}}
extension Model {
    func desk(_ t:Tab) -> Int {
        if let id = manual[t.windowKey], map.ids.contains(id) {return id}
        if t.hidden == true {return DeskMap.hidden}
        let id = map.windows[t.windowKey] ?? observed[t.windowKey] ?? 0
        return map.ids.contains(id) ? id : 0
    }
    func estimated(_ t:Tab) -> Bool {
        manual[t.windowKey] == nil && map.windows[t.windowKey] == nil && desk(t) > 0
    }
    func label(_ id:Int) -> String {
        if id == DeskMap.hidden {return "Masquée"}
        guard let i = map.ids.firstIndex(of:id) else {return "Autres fenêtres"}
        return "Bureau "+String(i+1)
    }
    func choose(_ id:Int) {
        chosen = id
        rows = groups[id] ?? []
        selection = 0
    }
    func stepWindow(_ delta:Int) {
        guard rows.indices.contains(selection) else {return}
        let current = rows[selection].windowKey
        let windows = desks.flatMap { id in
            Set((groups[id] ?? []).map{$0.windowKey}).sorted().map{(id,$0)}
        }
        guard windows.count > 1, let i = windows.firstIndex(where:{$0.1 == current}) else {return}
        let (id,key) = windows[(i+delta+windows.count)%windows.count]
        if chosen != id {choose(id)}
        selection = rows.firstIndex{$0.windowKey == key} ?? 0
    }
    func step(_ delta:Int) {
        let keys = desks.filter{$0 == chosen || groups[$0] != nil}
        guard let i = keys.firstIndex(of:chosen) else {return}
        choose(keys[(i+delta+keys.count)%keys.count])
    }
    func assign(_ t:Tab,_ id:Int?) {
        manual[t.windowKey] = id
        chosen = desk(t)
        filter()
    }
    func toggleMode() {
        overview.toggle()
        chosen = -1
        filter()
        refresh()
    }
}
struct BrowserMark: View {
    let tab:Tab
    static let icons = ["Safari":"com.apple.Safari","Google Chrome":"com.google.Chrome"].compactMapValues { id in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier:id).map{NSWorkspace.shared.icon(forFile:$0.path)}
    }
    var body: some View {
        if let icon = Self.icons[tab.browser] { Image(nsImage:icon).resizable().frame(width:24,height:24).help(tab.browser) }
    }
}
struct DeskCard: View {
    @ObservedObject var m:Model
    let id:Int
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        let tabs = m.groups[id] ?? []
        let reps = Dictionary(grouping:tabs,by:{$0.windowKey}).compactMap{$0.value.first}.sorted{$0.windowKey < $1.windowKey}
        let selected = id == m.chosen
        Button {m.choose(id)} label:{
            VStack(spacing:4) {
                ZStack {
                    if reps.isEmpty {Image(systemName:"rectangle.dashed").foregroundStyle(.secondary)}
                    ForEach(Array(reps.prefix(2).enumerated()),id:\.element.windowKey) { i,t in
                        VStack(alignment:.leading,spacing:3) {
                            HStack(spacing:3) {
                                ForEach([Color.red,.orange,.green],id:\.self) { color in Circle().fill(color).frame(width:5,height:5) }
                                Spacer()
                            }
                            Text(t.displayTitle).lineLimit(1).font(.system(size:10,weight:.semibold))
                            Capsule().fill(.blue.opacity(0.35)).frame(height:4)
                        }.padding(7).frame(width:112,height:49).foregroundStyle(.black)
                        .background(Color(red:0.87,green:0.92,blue:0.99),in:RoundedRectangle(cornerRadius:6))
                        .overlay(alignment:.topTrailing){BrowserMark(tab:t).offset(x:5,y:-6)}
                        .shadow(radius:3).offset(x:reps.count == 1 ? 0 : (i == 0 ? -12 : 12),y:reps.count == 1 ? 0 : (i == 0 ? -9 : 9))
                    }
                }.frame(height:76)
                HStack(spacing:5) {
                    Circle().fill([Color.cyan,.purple,.orange,.mint][(m.map.ids.firstIndex(of:id) ?? 0)%4]).frame(width:8,height:8)
                    Text(m.label(id)).bold()
                    if m.map.current.contains(id) { Text("Ici").foregroundStyle(.teal) }
                }.font(.callout)
            }.frame(width:166,height:111)
            .background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(selected ? (m.cycling ? GestureGroup.history.tint : Color.cyan) : Color.secondary.opacity(0.25),lineWidth:selected ? 2:1).shadow(color:selected ? (m.cycling ? GestureGroup.history.tint : Color.cyan):.clear,radius:4*m.glow))
            .scaleEffect(selected || reduce || m.lessMotion ? 1:0.96).animation(reduce || m.lessMotion ? nil:.spring(duration:0.28),value:selected)
        }.buttonStyle(.plain).disabled(tabs.isEmpty)
    }
}
struct DeskStrip:View {
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        VStack(spacing:0) {
            ScrollViewReader { reader in
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:11) {
                        ForEach(m.map.ids,id:\.self) { id in DeskCard(m:m,id:id).id(m.groups[id] ?? []).id(id) }
                    }.padding(.horizontal,16).padding(.vertical,9)
                }.onChange(of:m.chosen,initial:true) {_,id in
                    guard m.map.ids.contains(id) else {return}
                    withAnimation(reduce || m.lessMotion ? nil:.easeInOut(duration:0.2)){reader.scrollTo(id,anchor:.center)}
                }
            }.frame(height:130)
            HStack {
                Text(m.label(m.chosen)).bold()
                Spacer()
                ForEach([DeskMap.hidden,0],id:\.self) { id in
                    if m.groups[id] != nil {
                        Button {m.choose(id)} label:{
                            Image(systemName:id == 0 ? "rectangle.stack" : "eye.slash")
                        }.tint(m.chosen == id ? .cyan : .secondary)
                        .help(id == 0 ? "Fenêtres sans bureau confirmé · Clic droit pour associer" : "Fenêtres masquées")
                    }
                }
                Text("⌥ ← →  Bureau").font(.caption)
            }.padding(.horizontal,18).padding(.bottom,5)
        }
    }
}
