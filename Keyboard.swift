import SwiftUI

enum KeyMode:String, CaseIterable {
    case adaptive = "Adaptatif", full = "Toujours visible", compact = "Compact", off = "Désactivé"
}
enum GestureGroup:String, CaseIterable {
    case history = "Historique", windows = "Fenêtres", tabs = "Onglets"
    var tint:Color {
        switch self {
        case .history: return Color(red:0.79,green:0.56,blue:1)
        case .windows: return Color(red:0.12,green:0.86,blue:1)
        case .tabs: return Color(red:0.35,green:0.95,blue:0.72)
        }
    }
}

extension Model {
    var motion:Bool { !lessMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var keyColor:Color { (cycling ? GestureGroup.history : gesture).tint }
    var expanded:Bool {
        keyMode == .full || (keyMode == .adaptive && !GestureGroup.allCases.contains(where:learned))
    }
    func learned(_ group:GestureGroup) -> Bool { (practice[group.rawValue] ?? 0) >= 3 }
    func learn(_ group:GestureGroup) {
        guard keyMode == .adaptive, !learned(group) else {return}
        practice[group.rawValue,default:0] += 1
        defaults.set(practice,forKey:"keyboardPractice")
    }
    func lift(_ code:UInt16) {
        guard pressed == code else {return}
        let token = flashID
        DispatchQueue.main.asyncAfter(deadline:.now()+0.07) { [weak self] in
            if self?.flashID == token {self?.pressed = nil}
        }
    }
    func resetPractice() {
        practice = [:]
        defaults.removeObject(forKey:"keyboardPractice")
        gesture = .windows
        pressed = nil
    }
    func press(_ code:UInt16, _ group:GestureGroup, _ move:()->Void) {
        let before = rows.indices.contains(selection) ? rows[selection] : nil
        gesture = group
        pressed = code
        if motion {
            withAnimation(.easeOut(duration:0.16)) {move()}
        } else {move()}
        if rows.indices.contains(selection), rows[selection] != before {learn(group)}
        flashID += 1
        let token = flashID
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak self] in
            if self?.flashID == token {self?.pressed = nil}
        }
    }
}

struct KeyCap:View {
    let title:String
    let tint:Color
    let down:Bool
    let large:Bool
    let motion:Bool
    let glow:Double
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:large ? 8:6)
        Text(title).lineLimit(1).fixedSize().font(.system(size:large ? 16:13,weight:.semibold))
            .padding(.horizontal,large ? 10:7)
            .frame(minWidth:large ? 39:29,minHeight:large ? 34:25)
            .foregroundStyle(down ? Color.black : Color.primary)
            .background(down ? tint : tint.opacity(0.08),in:shape)
            .overlay(shape.stroke(tint.opacity(scheme == .dark ? 0.9:0.68),lineWidth:1.3))
            .shadow(color:tint.opacity((down ? 0.72:0.25)*glow),radius:down ? 7:3)
            .scaleEffect(down && motion ? 0.94:1)
            .offset(y:down && motion ? 1:0)
            .animation(motion ? .easeOut(duration:0.09):nil,value:down)
    }
}

struct LivingKeyboard:View {
    @ObservedObject var m:Model
    @Environment(\.colorScheme) var scheme
    var large:Bool {m.expanded && !m.cycling}
    func cap(_ text:String,_ g:GestureGroup,_ code:UInt16) -> some View {
        KeyCap(title:text,tint:g.tint,down:m.pressed == code && m.gesture == g,
               large:large,motion:m.motion,glow:m.glow)
    }
    func keys(_ g:GestureGroup) -> some View {
        HStack(spacing:7) {
            switch g {
            case .history:
                let parts = m.shortcut.label.components(separatedBy:" ")
                KeyCap(title:parts.first ?? m.releaseKey,tint:g.tint,down:m.cycling,large:large,motion:m.motion,glow:m.glow)
                cap(parts.last ?? "Tab",g,UInt16(m.shortcut.code))
            case .windows:
                cap("Tab",g,48)
                Text("ou").font(.caption).foregroundStyle(.secondary)
                cap("←",g,123)
                cap("→",g,124)
            case .tabs:
                cap("↑",g,126)
                cap("↓",g,125)
            }
        }
    }
    func group(_ g:GestureGroup) -> some View {
        let active = m.gesture == g
        let dim = !large && !active && (m.learned(g) || m.keyMode == .compact)
        let layout = large ? AnyLayout(VStackLayout(spacing:7)) : AnyLayout(HStackLayout(spacing:8))
        return layout {
            keys(g)
            if large || (m.keyMode == .adaptive && (active || !m.learned(g))) {
                Text(g.rawValue).font(.system(size:large ? 13:11,weight:.semibold))
                    .foregroundStyle(scheme == .dark ? g.tint:Color.primary)
            }
        }.fixedSize(horizontal:true,vertical:false).frame(maxWidth:g == .windows ? 270:210)
        .opacity(dim ? (scheme == .dark ? 0.63:0.82):1).accessibilityElement(children:.combine)
        .accessibilityLabel(g.rawValue).help(g == .history ? "Répète "+m.shortcut.label+" puis relâche "+m.releaseKey+" pour ouvrir" : g.rawValue)
    }
    var body:some View {
        Group {
            if m.keyMode == .off {
                Text(m.cycling ? "Relâche "+m.releaseKey+" pour ouvrir · Échap pour annuler" : "↑ ↓  Sélection     ↩  Ouvrir     ⌘C  Copier     ⌘W  Fermer     esc  Masquer")
                    .font(.caption).frame(height:34)
            } else if m.cycling {
                let violet = GestureGroup.history.tint
                HStack(spacing:14) {
                    keys(.history)
                    Text("Historique").bold()
                    TimelineView(.animation(minimumInterval:1/24,paused:!m.motion || m.glow == 0)) { ctx in
                        Circle().fill(violet).frame(width:8,height:8)
                            .opacity(m.motion ? 0.75 + 0.25*sin(ctx.date.timeIntervalSinceReferenceDate*6)*m.glow:1)
                    }
                    Spacer()
                    Text("Relâche "+m.releaseKey+" pour ouvrir").font(.headline)
                    Spacer()
                    Text("esc   Annuler").foregroundStyle(.secondary)
                }.padding(.horizontal,16).frame(height:45)
                .background(violet.opacity(0.13),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(violet.opacity(0.8)))
                .padding(9).transition(.opacity)
            } else {
                HStack(spacing:8) {
                    group(.history)
                    Divider().frame(height:large ? 54:24)
                    if m.overview {group(.windows); Divider().frame(height:large ? 54:24)}
                    group(.tabs)
                }.frame(maxWidth:.infinity).frame(height:large ? 88:52)
            }
        }.animation(m.motion ? .easeInOut(duration:0.18):nil,value:m.cycling)
        .animation(m.motion ? .easeInOut(duration:0.2):nil,value:large)
    }
}

struct KeyboardSettings:View {
    @ObservedObject var m:Model
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Clavier vivant").font(.headline)
                Spacer()
                Button("Réinitialiser l’apprentissage") {m.resetPractice()}.disabled(m.practice.isEmpty)
            }
            Picker("Clavier vivant",selection:$m.keyMode) {
                ForEach(KeyMode.allCases,id:\.self) {Text($0.rawValue).tag($0)}
            }.labelsHidden().pickerStyle(.segmented)
            Text("En mode adaptatif, l’aide s’allège après trois utilisations de chaque geste. Seuls les compteurs restent sur ce Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text("Lueur")
                Slider(value:$m.glow,in:0...1).frame(width:145).accessibilityLabel("Intensité de la lueur")
                Spacer()
                Toggle("Réduire les animations",isOn:$m.lessMotion).toggleStyle(.switch)
            }
        }
    }
}
