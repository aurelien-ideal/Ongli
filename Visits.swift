import SwiftUI

struct VisitKey: Hashable {
    let browser, identity, url: String
    init(_ t: Tab) {
        browser = t.browser
        identity = t.uid ?? "\(t.win):\(t.index)"
        url = t.url
    }
}

extension Model {
    func record(_ tab: Tab, at date: Date) {
        let key = VisitKey(tab)
        guard date > (visits[key] ?? .distantPast) else {return}
        visits[key] = date
        if visits.count > 1500, let oldest = visits.min(by: {$0.value < $1.value}) {
            visits.removeValue(forKey: oldest.key)
        }
    }

    func observe(_ tab:Tab,current:Set<Int>) {
        guard current.count == 1, let space = current.first, observed[tab.windowKey] != space else {return}
        observed[tab.windowKey] = space
        if overview && !busy && NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Bundle.main.bundleIdentifier {filter()}
    }

    func sample() {
        guard !sampling, let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              let browser = ["com.apple.Safari":"Safari","com.google.Chrome":"Google Chrome"][id] else {return}
        sampling = true
        let locate = overview && browser == "Google Chrome"
        let current = locate ? DeskMap.scan([]).current : []
        let date = Date()
        DispatchQueue.global(qos:.utility).async {
            let tab = try? execute(browser,nil,"active").first
            DispatchQueue.main.async {
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if let tab, current.count == 1, front == id || front == Bundle.main.bundleIdentifier {
                    self.observe(tab,current:current)
                }
                self.sampling = false
                if let tab { self.record(tab,at:date) }
            }
        }
    }
}

struct VisitBadge: View {
    let date: Date?
    let latest: Bool
    static func label(_ seconds: Int) -> String {
        if seconds < 10 {return "À l’instant"}
        if seconds < 60 {return "\(seconds) s"}
        if seconds < 3600 {return "\(seconds/60) min"}
        if seconds < 86400 {return "\(seconds/3600) h \(seconds%3600/60) min"}
        return "\(seconds/86400) j"
    }
    var body: some View {
        TimelineView(.periodic(from:.now, by:5)) { context in
            HStack(spacing:4) {
                if latest {Image(systemName:"clock.fill")}
                Text(date.map { Self.label(Int(context.date.timeIntervalSince($0))) } ?? "—")
            }.font(.caption.monospacedDigit()).foregroundStyle(latest ? Color.teal : Color.secondary)
        }
        .frame(width:88, alignment:.trailing)
        .help(date.map { "Dernière consultation · "+$0.formatted(date:.abbreviated,time:.standard) } ?? "Pas encore observé au premier plan")
    }
}
