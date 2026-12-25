# ---------- create and edit: event, space; and where a project starts
def cam(n): return f'<button aria-label="Change the picture" style="position: absolute; left: 14px; top: 14px; height: 44px; padding: 0 16px 0 13px; border: 0; border-radius: 22px; background: rgba(16,14,14,.6); color: #ffffff; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("camera",20,t["ac"])}{n}</button>'
def ffld(x,h_,fs,on): return f'<div style="min-height: {h_}px; box-sizing: border-box; border-radius: 24px; background: {gl()}; padding: 14px 18px; font-size: {fs}px; line-height: 1.45; font-weight: {600 if fs>16 else 400}; color: {t["ink"] if on else "#d3cfca"}">{x}</div>'
def fpill(i,x,l): return f'<button aria-label="{l}: {x}" style="flex: 1; min-width: 0; height: 56px; border: 0; padding: 0 10px; border-radius: 28px; background: {gl()}; color: {t["ink"]}; font-family: inherit; font-size: 16px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 9px; white-space: nowrap">{ic(i,20,t["ac"])}{x}</button>'
def fcard(pic,a,b): return trow(pic,a,b,f'<span style="color: {t["ac"]}; display: flex">{ic("pencil",19)}</span>')
def fend(edit,l,what): return pbtn(l,'check') if not edit else f'<div style="display: flex; justify-content: center; gap: 12px">{rnd(t,"trash-2","Delete "+what,56,gl(),t["ac"])}{pbtn("Save","check")}<span style="width: 56px"></span></div>'
def frow(l,r): return f'<div style="display: flex; align-items: center; justify-content: space-between"><div style="display: flex; gap: 8px">{l}</div>{r}</div>'
EC=('#a63c68','#5a2540'); SC_=('#3d6c8c','#2a475c')
def newev(w,edit=False):
    pic=f'<div style="position: relative">{fb("Crafts",140)}{cam("1")}</div>'
    return S4(w,pic,*EC,'Edit event' if edit else 'New event','',ffld('Yarn and tea evening',52,18,True)+ffld('Bring your own project, there’s tea.' if edit else 'What happens there?',76 if edit else 76,16,edit)+f'<div style="display: flex; gap: 10px">{fpill("calendar","Fri, Oct 23","Day")}{fpill("clock","18:00 – 21:00","Time")}</div>'+fcard(fb('place',56),'xHain Hack &amp; Makespace','Grünberger Straße 16')+frow(icb(t,'tag','Tags',44)+icb(t,'ticket','Link to tickets or the event page',44)+icb(t,'clipboard-list','Sign-up',44)+icb(t,'user-plus','Invite people',44),aud(t,38,44))+fend(edit,'Create','event'))
def evwhen(w):
    days=''.join(f'<span style="font-size: 13px; color: #d3cfca; text-align: center">{d}</span>' for d in 'MTWTFSS')+'<span></span>'*3
    for d in range(1,32):
        on=d==23; days+=f'<button aria-label="October {d}" aria-pressed="{str(on).lower()}" style="height: 42px; border: 0; padding: 0; background: transparent; font-family: inherit; display: flex; align-items: center; justify-content: center"><span style="width: 42px; height: 42px; border-radius: 50%; background: {t["ac"] if on else "transparent"}; color: {t["on"] if on else t["ink"]}; font-size: 16px; font-weight: {600 if on else 500}; display: flex; align-items: center; justify-content: center">{d}</span></button>'
    cal=f'<div style="border-radius: 28px; background: {gl()}; padding: 12px 10px 10px"><div style="display: flex; align-items: center; justify-content: space-between; padding: 0 4px 8px">{rnd(t,"chevron-left","Previous month",40,"transparent",t["ac"])}<b style="font-size: 17px; font-weight: 600">October</b>{rnd(t,"chevron-right","Next month",40,"transparent",t["ac"])}</div><div style="display: grid; grid-template-columns: repeat(7, 1fr); gap: 2px 0">{days}</div></div>'
    tm=lambda x,l: f'<button aria-label="{l}: {x}" style="flex: 1; height: 64px; border: 0; border-radius: 32px; background: {gl()}; color: {t["ink"]}; font-family: inherit; font-size: 25px; font-weight: 600">{x}</button>'
    return S4(w,fb('Crafts',90),*EC,'When','',cal+f'<div style="display: flex; align-items: center; gap: 12px">{tm("18:00","From")}{ic("arrow-right",22,t["ac"])}{tm("21:00","To")}</div>'+pbtn('Save','check'))
def evwhere(w):
    ok=f'<span style="color: {t["ac"]}; display: flex">{ic("check",22,w=3)}</span>'
    fld=f'<div style="height: 52px; border-radius: 26px; background: {gl()}; display: flex; align-items: center; gap: 11px; padding: 0 18px; font-size: 16px; color: #d3cfca">{ic("search",20,t["ac"])}Search spaces</div>'
    ib=lambda i: f'<span style="width: 56px; height: 56px; background: {t["as_"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center">{ic(i,25)}</span>'
    return S4(w,fb('place',120),*SC_,'Where','',fld+col_(trow(fb('place',56),'xHain Hack &amp; Makespace','2.1 km',ok,True)+trow(fb('Learning',56),'The Open Studio','1.8 km')+trow(fb('Outdoors',56),'Neighbourhood Garden','3.4 km')+trow(ib('plus'),'Add a space','')+trow(ib('video'),'Online',''))+pbtn('Save','check'))
def evsign(w):
    g=fl_rows(('user-check','I confirm everyone','',True),('map-pin','Address after sign-up','',True)).replace(t['st']+'66',gl())
    q=f'<div style="display: flex; align-items: center; gap: 10px; min-height: 52px; border-radius: 26px; background: {gl()}; padding: 0 8px 0 16px">{ic("circle-help",20,t["ac"])}<span style="flex: 1; font-size: 16px">Do you bring your own yarn?</span>{rnd(t,"x","Remove question",38,"transparent",t["ac"])}</div><button style="height: 52px; border: 0; border-radius: 26px; background: {gl()}; color: {t["ink"]}; font-family: inherit; font-size: 16px; font-weight: 600; display: flex; align-items: center; gap: 10px; padding: 0 16px">{ic("plus",20,t["ac"],2.6)}Ask a question</button>'
    return S4(w,fb('Crafts',110),*EC,'Sign-up','',g+col_(q)+pbtn('Save','check'))
def hweek(big=False): return f'<span style="display: flex; align-items: flex-end; gap: 7px">'+''.join(f'<span style="display: flex; flex-direction: column; align-items: center; gap: 4px; font-size: 11px; font-weight: 600"><span style="width: 9px; height: {h_}px; border-radius: 5px; background: {t["ac"] if h_>9 else "#6b6460"}"></span>{d}</span>' for d,h_ in zip('MTWTFSS',(20,9,9,9,24,28,9)))+'</span>'
def newsp(w,edit=False):
    pic=f'<div style="position: relative">{fb("place",140)}{cam("4")}</div>'
    hrs=f'<button aria-label="Opening hours" style="width: 100%; min-height: 60px; border: 0; padding: 8px 16px; border-radius: 28px; background: {gl()}; color: {t["ink"]}; font-family: inherit; display: flex; align-items: center; gap: 11px">{ic("clock",20,t["ac"])}<span style="flex: 1; text-align: left; font-size: 16px; font-weight: 600">Opening hours</span>{hweek()}</button>'
    ty=fl_chips(('hammer','Makerspace',1),('heart-handshake','Community centre',0),('book-open','Library',0),('coffee','Community café',0),('wrench','Repair café',0),('sprout','Community garden',0),('drama','Youth and culture',0),('palette','Art studio',0)).replace(f'background: {t["st"]}',f'background: {gl()}')
    mp=f'<span style="display: block; width: 56px; height: 56px; overflow: hidden">{mmap(t,56)}</span>'
    return S4(w,pic,*SC_,'Edit space' if edit else 'New space','',ffld('xHain Hack &amp; Makespace',52,18,True)+ffld('A space for curious people to build, repair and learn.' if edit else 'What is it like there?',76,16,edit)+ty+col_(fcard(mp,'Grünberger Straße 16','Berlin')+hrs,10)+frow(icb(t,'tag','Tags',44)+icb(t,'link','Add a link',44)+icb(t,'map-pin','More places where you meet',44),'')+fend(edit,'Create','space'))
def sphours(w):
    r=''
    for i,(d,h_) in enumerate((('Monday','19:00 – 22:00'),('Tuesday',''),('Wednesday',''),('Thursday',''),('Friday','18:00 – 23:00'),('Saturday','14:00 – 23:00'),('Sunday',''))):
        r+=f'<div style="height: 54px; display: flex; align-items: center; gap: 10px; padding: 0 12px 0 16px; border-top: {"1px solid rgba(255,255,255,.09)" if i else "0"}"><span style="flex: 1; font-size: 16px; font-weight: 600; color: {t["ink"] if h_ else "#d3cfca"}">{d}</span>'+(f'<button aria-label="{d}: {h_}" style="height: 38px; border: 0; border-radius: 19px; padding: 0 14px; background: rgba(255,255,255,.1); color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600">{h_}</button>' if h_ else '')+swt(t,bool(h_))+'</div>'
    return S4(w,fb('place',90),*SC_,'Opening hours','',f'<div style="border-radius: 26px; overflow: hidden; background: {gl()}">{r}</div>'+pbtn('Save','check'))
for k_,src,fn_,ti_ in(('EvNew','Events',newev,'New event'),('EvEdit','Events',lambda w: newev(w,True),'Edit event'),('EvWhen','Events',evwhen,'When'),('EvWhere','Events',evwhere,'Where'),('EvSign','Events',evsign,'Sign-up'),('SpNew','Spaces',newsp,'New space'),('SpEdit','Spaces',lambda w: newsp(w,True),'Edit space'),('SpHours','Spaces',sphours,'Opening hours')):
    b_,o_=low(eventsE if src=='Events' else spacesE,src,'New'); page('Ph'+k_,ti_,t,b_,over=o_+fn_(False))
    for d_ in('Pad','Mac'): ins(d_+src,d_+k_,ti_,fn_(True))
# your own profile, projects: this is where a project starts
def mine(x):
    x=x.replace(av('Lena',156,t['bg']),av('Alex',156,t['bg'])).replace(av('Lena',172,t['bg']),av('Alex',172,t['bg'])).replace(av('Lena',172,BG2),av('Alex',172,BG2)).replace('font-weight: 600">Lena</h1>','font-weight: 600">Alex</h1>').replace('</span>Hamburg</div>','</span>Berlin</div>')
    x=x.replace(placepill("Outdoors","You met here in June 2025","Neighbourhood Garden",True),'').replace(trio(ttile('phone','Call','currentColor'),'Message','message-circle',relbtn(),'currentColor'),trio(ttile('qr-code','Show my code'),'Edit','pencil',ttile('share-2','Share','currentColor')))
    return x
def plusb(b_,r_=16): return f'<button aria-label="New project" style="position: absolute; right: {r_}px; bottom: {b_}px; z-index: 4; width: 62px; height: 62px; border: 0; padding: 0; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center; box-shadow: 0 8px 26px rgba(0,0,0,.45)">{ic("plus",30,w=2.6)}</button>'
ST[0]='3'; OWNP[0]=True
for nm,ti_,sh_ in(('MyProj','Your projects',None),('ProjNew','New project',newproj)):
    x,js=person(390,False,t['bg']); page('Ph'+nm,ti_,t,mine(x)+topb('People'),over=navb('People',False)+plusb(100)+(sh_(False) if sh_ else ''),h=844 if sh_ else 1160); setjs('Ph'+nm,js)
    x,js=person(820,True,t['bg']); page('Pad'+nm,ti_,t,mine(x)+topb('People'),h=1180,w=820,over=navb('People',True)+plusb(24,24)+(sh_(True) if sh_ else '')); setjs('Pad'+nm,js)
    x,js=person(1024,True,BG2); macpane('Mac'+nm,ti_,'People',lperson(400),mine(x),js,plusb(24,32)+(sh_(True) if sh_ else ''),0)
ST[0]='0'; OWNP[0]=False
