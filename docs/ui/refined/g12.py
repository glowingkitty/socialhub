# ---------- a normal filter menu, the same for people, events and spaces
def fl_ic(i): return f'<span style="color: {t["ac"]}; display: flex">{ic(i,20)}</span>'
def fl_val(i,l,v,body): return f'<div style="display: flex; flex-direction: column; gap: 12px"><div style="display: flex; align-items: center; gap: 10px">{fl_ic(i)}<span style="flex: 1; font-size: 16px; font-weight: 600">{l}</span><span style="font-size: 15px; color: {t["mu"]}; display: flex; align-items: center">{v}</span></div>{body}</div>'
def hscr(x): return f'<div class="hs" style="display: flex; gap: 8px; overflow-x: auto; margin: 0 -18px; padding: 0 18px; scrollbar-width: none; -webkit-mask-image: linear-gradient(to right, transparent, #000 18px, #000 calc(100% - 40px), transparent); mask-image: linear-gradient(to right, transparent, #000 18px, #000 calc(100% - 40px), transparent)">{x}<span style="flex: 0 0 24px; order: 999"></span></div>'
def fl_chips(*a): return hscr(''.join(f'<button aria-pressed="{str(bool(s)).lower()}" style="flex: none; height: 42px; padding: 0 16px 0 12px; border: 0; border-radius: 21px; background: {t["ac"] if s else t["st"]}; color: {t["on"] if s else t["ink"]}; font-family: inherit; font-size: 15px; font-weight: {600 if s else 500}; display: flex; align-items: center; gap: 8px; white-space: nowrap"><span style="color: {t["on"] if s else t["ac"]}; display: flex">{ic(i,18)}</span>{l}</button>' for i,l,s in a))
# interests: the chosen ones first, then what fits them best; what does not fit is left out
INT=[('Climbing','mountain'),('Hiking','footprints'),('Camping','tent'),('Cycling','bike'),('Swimming','waves'),('Fitness','dumbbell'),('Nature','trees'),('Photography','camera'),('Art','palette'),('Ceramics','shapes'),('Design','pen-tool'),('Making','hammer'),('Board games','dices'),('Books','book-open'),('Cooking','chef-hat'),('Baking','croissant'),('Gardening','sprout'),('Music','music')]
REL={'Climbing':'Hiking Fitness Camping Nature Cycling Swimming Photography','Hiking':'Nature Camping Climbing Cycling Photography Swimming','Camping':'Hiking Nature Climbing Cycling Cooking Swimming','Cycling':'Hiking Fitness Nature Camping Climbing Swimming','Swimming':'Fitness Cycling Nature Hiking Climbing','Fitness':'Climbing Swimming Cycling Hiking','Nature':'Hiking Camping Gardening Photography Climbing','Photography':'Art Nature Design Hiking Music','Art':'Design Ceramics Photography Making Music Books','Ceramics':'Art Making Design Baking','Design':'Art Photography Making Ceramics Books','Making':'Design Ceramics Art Gardening Music','Board games':'Books Cooking Music Making','Books':'Board games Art Music Cooking','Cooking':'Baking Gardening Board games Books Camping','Baking':'Cooking Ceramics Gardening Board games','Gardening':'Nature Cooking Baking Making','Music':'Art Photography Books Board games'}
def rel_js(sel):
    import json
    n=[a for a,_ in INT]; m=[[ (lambda q: (8-q.index(b)) if b in q else 0)(re.findall('Board games|[A-Z][a-z]+',REL[a])) for b in n] for a in n]
    return """class Component extends DCLogic {
constructor(props) { super(props); this.state = { s: %s }; }
renderVals() {
const M = %s, s = this.state.s, o = { zcnt: s.length ? String(s.length) : 'Any' };
const score = M.map((_, i) => s.reduce((a, k) => a + M[k][i], 0));
const rest = M.map((_, i) => i).filter((i) => !s.includes(i) && (!s.length || score[i] > 0)).sort((a, b) => score[b] - score[a] || a - b), list = s.concat(rest);
for (let i = 0; i < M.length; i++) {
const on = s.includes(i), at = list.indexOf(i);
o['zo' + i] = String(at < 0 ? 900 : at); o['zv' + i] = at < 0 ? 'none' : 'flex'; o['zb' + i] = on ? '%s' : '%s'; o['zc' + i] = on ? '%s' : '%s'; o['zj' + i] = on ? '%s' : '%s'; o['zh' + i] = on ? 'flex' : 'none';
o['zn' + i] = () => this.setState({ s: on ? s.filter((k) => k !== i) : s.concat([i]) });
}
return o;
}
}"""%(json.dumps(sel),json.dumps(m),t['ac'],t['st'],t['on'],t['ink'],t['on'],t['ac'])
def intpills(): return hscr(''.join(f'<button onClick="{{{{zn{i}}}}}" style="order: {{{{zo{i}}}}}; display: {{{{zv{i}}}}}; flex: none; height: 42px; padding: 0 16px 0 12px; border: 0; border-radius: 21px; background: {{{{zb{i}}}}}; color: {{{{zc{i}}}}}; font-family: inherit; font-size: 15px; font-weight: 600; align-items: center; gap: 8px; white-space: nowrap"><span style="color: {{{{zj{i}}}}}; display: flex">{ic(c,18)}</span>{n}</button>' for i,(n,c) in enumerate(INT)))
def fl_slide(a,b,l):
    kn=lambda x,n: f'<span role="slider" aria-label="{n}" aria-valuenow="{x}" tabindex="0" style="position: absolute; left: calc({x}% - 14px); top: 0; width: 28px; height: 28px; border-radius: 50%; background: #fff3e4; box-shadow: 0 2px 8px rgba(0,0,0,.45)"></span>'
    return f'<div style="position: relative; height: 28px; margin: 0 14px"><span style="position: absolute; left: -14px; right: -14px; top: 11px; height: 6px; border-radius: 3px; background: {t["st"]}"></span><span style="position: absolute; left: {f"{a}%" if a is not None else "-14px"}; width: {f"{b-a}%" if a is not None else f"calc({b}% + 14px)"}; top: 11px; height: 6px; border-radius: 3px; background: {t["ac"]}"></span>{kn(a,l+", from") if a is not None else ""}{kn(b,l+(", to" if a is not None else ""))}</div>'
def fl_rows(*a):
    o=''
    for i,(ico_,l,v,sw_) in enumerate(a):
        end=swt(t,sw_) if sw_ is not None else f'<span style="font-size: 15px; color: {t["mu"]}; {EL}">{v}</span>{ic("chevron-right",19,t["mu"])}'
        o+=f'<button style="width: 100%; height: 54px; border: 0; border-top: {"1px solid "+t["ln"] if i else "0"}; padding: 0 14px 0 16px; background: transparent; color: {t["ink"]}; font-family: inherit; text-align: left; display: flex; align-items: center; gap: 10px">{fl_ic(ico_)}<span style="flex: 1; font-size: 16px; font-weight: 500; white-space: nowrap">{l}</span>{end}</button>'
    return f'<div style="border-radius: 22px; overflow: hidden; background: {t["st"]}66">{o}</div>'
def fmenu(W,title,inner,btn,left='Reset'):
    pos='left: 0; right: 0; bottom: 0; border-radius: 32px 32px 0 0; padding: 14px 18px 24px' if W<500 else 'left: 24px; bottom: 92px; width: 420px; border-radius: 32px; padding: 14px 18px 18px'
    lb=f'<button style="min-width: 72px; height: 44px; border: 0; padding: 0; background: transparent; color: {t["ac"]}; font-family: inherit; font-size: 16px; font-weight: 500; text-align: left; display: flex; align-items: center; gap: 6px">{ic("chevron-left",20)+"Back" if left=="Back" else ic("rotate-ccw",17)+left}</button>'
    return f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,{".55" if W<500 else ".4"}); z-index: 6"></div><div role="dialog" aria-label="{title}" style="position: absolute; z-index: 7; {pos}; box-sizing: border-box; background: {t["sf"]}; display: flex; flex-direction: column; gap: 22px; box-shadow: 0 18px 60px rgba(0,0,0,.55)"><div style="display: flex; align-items: center; justify-content: space-between">{lb}<h2 style="margin: 0; font-size: 18px; font-weight: 600">{title}</h2><div style="min-width: 72px; display: flex; justify-content: flex-end">{rnd(t,"x","Close",40)}</div></div>{inner}<button style="height: 56px; border: 0; border-radius: 28px; background: {t["ac"]}; color: {t["on"]}; font-family: inherit; font-size: 17px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 9px">{ic("check",21,w=2.6)}{btn}</button></div>'
F_INT=fl_val('sparkles','Interests','{{zcnt}}'+ic('chevron-right',19,t['mu']),intpills())
F_P=fl_val('users','Show','',fl_chips(('navigation','Nearby',1),('heart','Close friends',0),('users','Met',0),('bell','Following',0),('compass','Discover',0)))+F_INT+fl_val('route','Distance','25 km',fl_slide(None,42,'Distance'))+fl_val('cake','Age','25 – 45',fl_slide(18,58,'Age'))+fl_rows(('venus-and-mars','Gender','Any',None),('languages','Languages','2',None),('arrow-up-down','Sort by','Nearest',None))
F_E=fl_val('calendar-days','When','',fl_chips(('calendar-check','This week',1),('sun','Today',0),('sunrise','Tomorrow',0),('party-popper','Weekend',0),('calendar','Pick a day',0)))+F_INT.replace('>Interests</span>','>Tags</span>').replace(ic('sparkles',20),ic('tag',20))+fl_val('route','Distance','10 km',fl_slide(None,28,'Distance'))+fl_rows(('users','Friends are going','',True),('user-check','I’m going','',False),('arrow-up-down','Sort by','Soonest',None))
F_S=fl_val('layout-grid','Type','',fl_chips(('hammer','Makerspace',1),('heart-handshake','Community centre',0),('book-open','Library',0),('coffee','Community café',0),('wrench','Repair café',0),('sprout','Community garden',0),('drama','Youth and culture',0),('palette','Art studio',0)))+fl_val('route','Distance','10 km',fl_slide(None,28,'Distance'))+fl_rows(('door-open','Open now','',True),('bookmark','Saved','',False),('users','Friends have been here','',False),('arrow-up-down','Sort by','Nearest',None))
F_I=f'<div style="height: 48px; border-radius: 24px; background: {t["bg"]}; color: {t["mu"]}; display: flex; align-items: center; gap: 10px; padding: 0 16px; font-size: 16px">{ic("search",19)}Search interests</div><div style="height: 424px; overflow-y: auto; scrollbar-width: none; border-radius: 22px; background: {t["st"]}66; display: flex; flex-direction: column">'+''.join(f'<button onClick="{{{{zn{i}}}}}" style="order: {{{{zo{i}}}}}; display: {{{{zv{i}}}}}; flex: none; width: 100%; height: 53px; border: 0; border-bottom: 1px solid {t["ln"]}; padding: 0 16px; background: transparent; color: {t["ink"]}; font-family: inherit; font-size: 16px; font-weight: 500; text-align: left; align-items: center; gap: 12px"><span style="color: {t["ac"]}; display: flex">{ic(c,21)}</span><span style="flex: 1">{n}</span><span style="display: {{{{zh{i}}}}}">{ic("check",21,t["ac"],3)}</span></button>' for i,(n,c) in enumerate(INT))+'</div>'
def low(fn_,tab,plus): # the list on a phone, one screen high
    b,_=capture(fn_,t); return b,fade(t)+floats(t,T3,plus)+nav2(t,tab,False)
for k,f_,ti,bt,src in(('People',F_P,'Filter','Show 24 people',('R2People','PadPeople','MacPeople')),('Interests',F_I,'Interests','Done',('R2People','PadPeople','MacPeople')),('Events',F_E,'Filter','Show 8 events',(None,'PadEvents','MacEvents')),('Spaces',F_S,'Filter','Show 5 spaces',(None,'PadSpaces','MacSpaces'))):
    lf='Back' if k=='Interests' else 'Reset'
    for d_,s_,W in zip(('Ph','Pad','Mac'),src,(390,820,1440)):
        if s_: ins(s_,d_+'Filt'+k,ti,fmenu(W,ti,f_,bt,lf))
        else:
            b,o=low(eventsE if k=='Events' else spacesE,k,'New'); page(d_+'Filt'+k,ti,t,b,over=o+fmenu(W,ti,f_,bt,lf))
import subprocess,json
def freeze(name): # the page behind the menu stands still
    f=OUT+name+'.dc.html'; h=open(f).read(); keys=set(k for k in re.findall(r'\{\{(\w+)\}\}',h) if k[0]!='z')
    if not keys: return
    js=re.search(r'class Component extends DCLogic \{.*?\n\}\n(?=</script>)',h,re.S)[0]
    v=json.loads(subprocess.run(['node','-e','class DCLogic{constructor(p){this.props=p}setState(){}}\n'+js+'\nconst o=new Component({}).renderVals();const q={};for(const k in o)q[k]=typeof o[k]==="function"?null:String(o[k]);console.log(JSON.stringify(q))'],capture_output=True,text=True,check=True).stdout)
    for k in keys:
        if v.get(k) is None: h=re.sub(r' on\w+="\{\{'+k+r'\}\}"','',h)
        else: h=h.replace('{{'+k+'}}',v[k])
    open(f,'w').write(h)
for d_ in('Ph','Pad','Mac'):
    freeze(d_+'FiltPeople'); freeze(d_+'FiltInterests')
    for k_ in('People','Interests','Events'): setjs(d_+'Filt'+k_,rel_js([0]))
    f=OUT+d_+'FiltPeople.dc.html'; open(OUT+d_+'FiltPeople2.dc.html','w').write(re.sub('<title>.*?</title>','<title>Climbing and art chosen</title>',open(f).read())); setjs(d_+'FiltPeople2',rel_js([0,8]))
def wfr(a,b,i='sparkles'): return f'<button style="width: 100%; min-height: 50px; border: 0; padding: 7px 10px 7px 14px; border-radius: 20px; background: {WK["sf"]}; color: {WK["ink"]}; font-family: inherit; text-align: left; display: flex; align-items: center; gap: 10px"><span style="color: {WK["ac"]}; display: flex">{ic(i,20)}</span><span style="flex: 1"><span style="display: block; font-size: 15px; line-height: 19px; font-weight: 600">{a}</span><span style="display: block; font-size: 13px; line-height: 16px; color: {WK["ac"]}">{b}</span></span>{ic("chevron-right",18,WK["mu"])}</button>'
wpage('WFilter','Watch, filter',wtop(wback('Filter'))+wstack(wfr('Show','Nearby','users')+wfr('Interests','Climbing')+wfr('Distance','25 km','route')+wfr('Age','25 – 45','cake')+wfr('Sort by','Nearest','arrow-up-down'),6)+f'<div style="padding: 8px 8px 0">{pill(WK,"Show 24",None,"primary",48,False,None,16).replace("box-sizing: border-box; flex: none","box-sizing: border-box; width: 100%")}</div>',h=392)
for f_ in os.listdir(OUT):
    if re.match(r'(Ph|Pad|Mac)(Strip|Sentence)\.|S4(Ph|Pad|Mac)Filter\.',f_): os.remove(OUT+f_)
