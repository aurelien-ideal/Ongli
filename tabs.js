function run(args) {
    const app = Application(args[0]), safari = args[0] === 'Safari'
    const active = args[1] === 'active'
    const target = !active && args[1] && JSON.parse(args[1])
    if (!app.running()) {
        if (target) throw Error('Navigateur fermé')
        return '[]'
    }
    const text = value => typeof value === 'string' ? value : ''
    const rows = []
    for (const w of app.windows()) {
        const win = String(w.id())
        if (target && target.win !== win) continue
        if (active) {
            try { if (w.minimized()) return '[]' } catch (_) {}
            const index = (safari ? w.currentTab().index() : w.activeTabIndex()) - 1
            const t = safari ? w.currentTab() : w.activeTab()
            return JSON.stringify([{browser:args[0],win,index,title:'',url:text(t.url()),uid:safari ? null : String(t.id())}])
        }
        const tabs = w.tabs()
        if (target) {
            let index = target.index
            if (args[2] === 'open' && !safari) {
                index = w.tabs.id().map(String).indexOf(target.uid)
                if (index < 0) throw Error('Onglet déplacé')
            } else if (args[2] === 'open' && (!tabs[index] || text(tabs[index].url()) !== target.url)) {
                const matches = w.tabs.url().flatMap((url,i)=>url === target.url ? [i] : [])
                if (matches.length !== 1) throw Error('Onglet déplacé')
                index = matches[0]
            }
            const t = tabs[index]
            // macOS may decompose accented characters in Process arguments.
            if (!t || text(t.url()) !== target.url ||
                ((args[2] !== 'open' || !target.url) && text(t.name()).normalize('NFC') !== target.title.normalize('NFC')))
                throw Error('Onglet modifié')
            if (args[2] === 'validate') return '[]'
            if (args[2] === 'close') {
                if (!safari && String(t.id()) !== target.uid) throw Error('Onglet déplacé')
                t.close()
                for (let attempt = 0; attempt < 6; attempt++) {
                    const remaining = app.windows().find(v => String(v.id()) === win)
                    if (!remaining || (safari ? remaining.tabs().length < tabs.length :
                        !remaining.tabs.id().map(String).includes(target.uid))) return '[]'
                    delay(0.1)
                }
                throw Error('Fermeture non confirmée')
            }
            else {
                try { if (w.minimized()) w.minimized = false } catch (_) {}
                if (!safari && target.hidden && !w.visible()) w.visible = true
                if (String(app.windows()[0].id()) !== win) w.index = 1
                app.activate()
                // Let macOS restore its last window before selecting the requested tab.
                for (let i=0; i<10 && !app.frontmost(); i++) delay(0.05)
                if (!app.frontmost()) throw Error('Activation refusée')
                const desired = app.windows().find(v => String(v.id()) === win)
                if (!desired) throw Error('Fenêtre fermée')
                if (String(app.windows()[0].id()) !== win) desired.index = 1
                const selected = desired.tabs()[index]
                if (!selected || (safari ? text(selected.url()) !== target.url : String(selected.id()) !== target.uid))
                    throw Error('Onglet déplacé')
                if (safari) desired.currentTab = selected
                else desired.activeTabIndex = index + 1
                function matches() {
                    const first = app.windows()[0]
                    if (!first || String(first.id()) !== win) return false
                    if (!safari) return String(first.activeTab().id()) === target.uid
                    const current = first.currentTab()
                    return current.index() === index + 1 && text(current.url()) === target.url
                }
                for (let attempt=0; attempt<12; attempt++) {
                    if (matches()) {
                        delay(0.32)
                        if (matches() && app.frontmost()) return '[]'
                        break
                    }
                    delay(0.06)
                }
                throw Error('Activation refusée')
            }
            return '[]'
        }
        if (!tabs.length) continue
        let rect = null, hidden = false, activeIndex = -1
        if (!safari) {
            try { hidden = !w.visible() && !w.minimized() } catch (_) {}
            try { activeIndex = w.activeTabIndex() - 1 } catch (_) {}
        }
        if (!safari) try {
            const b = w.bounds()
            rect = [b.x,b.y,b.width,b.height]
        } catch (_) {}
        const titles = w.tabs.name()
        const urls = w.tabs.url()
        const ids = safari ? [] : w.tabs.id()
        tabs.forEach((t,index) => {
            rows.push({browser:args[0],win,index,rect,hidden,front:index === activeIndex,uid:ids[index] == null ? null : String(ids[index]),title:text(titles[index]),url:text(urls[index])})
        })
    }
    if (target) throw Error('Fenêtre fermée')
    return JSON.stringify(rows)
}
