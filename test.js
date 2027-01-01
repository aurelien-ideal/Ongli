const fs = require('fs'), assert = require('assert')
for (const browser of ['Google Chrome','Safari']) {
    let activated = false, closed = false
    const t = {index:()=>1,id:()=>13,name:()=> 'D’où vient l’été ?', url:()=> 'https://example.org/',close:()=>closed=true}
    const tabs = Object.assign(()=>closed ? [] : [t],{id:()=>closed ? [] : [13],url:()=>[t.url()]})
    Object.defineProperty(tabs,'name',{value:()=>[t.name()]})
    const w = {tabs,activeTab:()=>t,id:()=>42,minimized:()=>false}
    let current
    Object.defineProperty(w,'currentTab',{set:v=>{assert(activated);current=v},get:()=>()=>current})
    global.delay=()=>{}
    const run = Function('Application',fs.readFileSync('tabs.js','utf8')+';return run')(()=>({frontmost:()=>activated,running:()=>true,windows:()=>[w],activate:()=>activated=true}))
    const [row] = JSON.parse(run([browser]))
    assert.equal(row.title,t.name())
    const target = JSON.stringify(row)
    run([browser,target,'open'])
    assert(activated && (browser === 'Safari' ? w.currentTab() === t : w.activeTabIndex === 1))
    if (browser === 'Safari') {
        global.delay=()=>{current={index:()=>2,url:()=> 'https://other.invalid'}}
        assert.throws(()=>run([browser,target,'open']),/Activation refusée/)
        global.delay=()=>{}
    }
    if (browser === 'Google Chrome') {
        assert.throws(()=>run([browser,JSON.stringify({...row,uid:'99'}),'close']))
        assert(!closed)
        const duplicate = {...t,id:()=>14}
        w.tabs = Object.assign(()=>[duplicate,t],{id:()=>[14,13]})
        w.activeTab = ()=>w.tabs()[w.activeTabIndex-1]
        run([browser,target,'open'])
        assert.equal(w.activeTabIndex,2)
        assert.throws(()=>run([browser,JSON.stringify({...row,uid:'99'}),'open']),/déplacé/)
        w.tabs = tabs
    }
    run([browser,target.normalize('NFD'),'close'])
    assert(closed)
    closed = false
    t.name = ()=>'Autre'
    assert.throws(()=>run([browser,target,'close']))
    assert(!closed)
    t.url = ()=>null
    const [blank] = JSON.parse(run([browser]))
    assert.equal(blank.url,'')
    run([browser,JSON.stringify(blank),'validate'])
    t.url = ()=>'https://example.net/'
    assert.throws(()=>run([browser,JSON.stringify(blank),'close']))
    assert(!closed)
}
console.log('OK')
