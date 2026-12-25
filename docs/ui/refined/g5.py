# ---------- three versions of the opened event and the opened space
BG2=t['bg2']; EC='#6b3d6e'; SC='#a63c68'
def cardl(x,ex=''): return f'<div style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; {ex}">{x}</div>'
def h3(i,s,r=''): return f'<div style="display: flex; align-items: center; justify-content: space-between">{hd(t,"",s,i)}{r}</div>'
def minimap(h,label=None):
    pin=f'<div style="position: absolute; left: 0; right: 0; top: {h//2-19}px; display: flex; justify-content: center"><span style="height: 38px; padding: 0 14px 0 9px; border-radius: 19px; background: {t["ac"]}; color: {t["on"]}; font-size: 14px; font-weight: 600; display: flex; align-items: center; gap: 6px">{ic("map-pin",18)}{label or "xHain"}</span></div>'
    return f'<div style="position: relative; height: {h}px; overflow: hidden; background: {t["map"]}"><svg aria-hidden="true" viewBox="0 0 400 160" preserveAspectRatio="xMidYMid slice" width="100%" height="{h}" style="display: block"><g stroke="{t["road"]}" fill="none"><path d="M-10 110C90 70 150 130 240 90S360 50 410 70" stroke-width="12"></path><path d="M70 -10C100 60 80 110 120 170M210 -10L250 170M330 -10C300 60 340 110 320 170M-10 40H410" stroke-width="6"></path></g></svg>{pin}</div>'
def spacelink(mp=100):
    return f'<a href="PhSpace.dc.html" aria-label="Open xHain Hack and Makespace" style="display: block; background: {t["sf"]}; border-radius: 24px; overflow: hidden; color: {t["ink"]}; text-decoration: none">{minimap(mp) if mp else ""}<div style="display: flex; align-items: center; gap: 14px; padding: 12px"><div style="width: 72px; height: 72px; border-radius: 18px; overflow: hidden; flex: none">{fb("place",72)}</div><div style="flex: 1; min-width: 0">{tx("xHain Hack &amp; Makespace",16,600,"inherit","line-height: 1.3")}{tx("Grünberger Straße 16 · 2.1 km",13,400,t["mu"],"margin-top: 2px")}<div style="display: flex; align-items: center; gap: 5px; font-size: 14px; font-weight: 600; margin-top: 3px">{ic("star",15,t["ac"],fill=t["ac"])}4.9</div></div>{ic("chevron-right",22,t["ac"])}</div></a>'
def ppl(ns,h=120):
    C={'Christopher':'#8a5468','Mira':'#a3495f','Lena':'#4f7a48','Marco':'#40619a','Amina':'#4d5f9c'}
    return '<div style="display: flex; gap: 10px">'+''.join(f'<a href="PhPerson.dc.html" aria-label="{n}" style="position: relative; flex: 1; min-width: 0; height: {h}px; border-radius: 22px; overflow: hidden; background: {C[n]}; color: #ffffff; text-decoration: none; display: block"><span aria-hidden="true" style="display: block; text-align: center; padding-top: {h//7}px; font-size: {h*4//10}px; line-height: 1; font-weight: 600; color: rgba(255,255,255,.88)">{n[0]}</span><span style="position: absolute; left: 0; right: 0; bottom: 0; padding: 18px 8px 9px; text-align: center; font-size: 13px; font-weight: 600; background: linear-gradient(to bottom, rgba(0,0,0,0), rgba(0,0,0,.6))">{n}</span></a>' for n in ns)+'</div>'
def qact(i,l,on=False): return f'<button style="flex: 1; border: 0; padding: 0; background: transparent; color: {t["ink"]}; font-family: inherit; font-size: 13px; font-weight: 500; display: flex; flex-direction: column; align-items: center; gap: 7px"><span style="width: 54px; height: 54px; border-radius: 50%; background: {t["ac"] if on else t["as_"]}; color: {t["on"] if on else t["ac"]}; display: flex; align-items: center; justify-content: center">{ic(i,23)}</span>{l}</button>'
def qrow(*a): return '<div style="display: flex">'+''.join(a)+'</div>'
ABOUT='A relaxed evening of making things together. Bring a project, start something new, or finish something old. Quiet corner available, all skill levels welcome.'
SABOUT='A space for curious people to build, repair, learn, and meet. Bring an idea or just your curiosity.'
def body(x): return f'<div style="font-size: 16px; line-height: 1.55">{x}</div>'
def tags(*a): return '<div style="display: flex; flex-wrap: wrap; gap: 8px">'+''.join(f'<span style="height: 38px; padding: 0 14px 0 11px; border-radius: 19px; background: {t["st"]}; font-size: 14px; font-weight: 500; display: flex; align-items: center; gap: 7px">{ic(i,17,t["ac"])}{l}</span>' for i,l in a)+'</div>'
def tile(x,ex=''): return f'<div style="background: {t["sf"]}; border-radius: 24px; padding: 14px; box-sizing: border-box; min-height: 148px; display: flex; flex-direction: column; justify-content: space-between; {ex}">{x}</div>'
def grid2(*a): return f'<div style="display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px">{"".join(a)}</div>'
def th(i,l): return f'<div style="display: flex; align-items: center; gap: 7px; font-size: 14px; font-weight: 500; color: {t["mu"]}">{ic(i,18,t["ac"])}{l}</div>'
def mini_ev(i,h=110): return evE(t,i,h)
def bars(*a): # evening as a line
    return f'<div style="display: flex; align-items: center; gap: 10px; font-size: 20px; font-weight: 600">18:00<span aria-hidden="true" style="flex: 1; height: 4px; border-radius: 2px; background: linear-gradient(to right, {t["ac"]}, {t["as_"]})"></span>21:00</div>'
WK7='<div style="display: flex; justify-content: space-between">'+''.join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px; font-size: 12px; color: {t["ink"] if o else t["mu"]}"><span style="width: 14px; height: {44 if o else 14}px; border-radius: 7px; background: {t["ac"] if o else t["st"]}"></span>{d}</div>' for d,o in zip('MTWTFSS',(1,0,0,0,1,1,0)))+'</div>'
def big_date(): return f'<div style="display: flex; align-items: center; gap: 14px"><div style="font-size: 56px; line-height: 56px; font-weight: 600; color: {t["ac"]}">23</div><div>{tx("October",17,600)}{tx("Friday",14,400,t["mu"])}</div></div>'
def evdetail(v,w,wide,bg):
    side=(w-min(w-32,640))//2 if wide else 16; pt='The poster'
    title=lambda al,sz=28: f'<h1 style="margin: 0; font-size: {sz}px; line-height: {sz+8}px; font-weight: 600; text-align: {al}">Neurodivergent Crafting Night</h1>'
    going_=h3('users','Who’s going',tx('3 people you know',14,400,t['mu']))+ppl(['Christopher','Mira','Lena'],150 if wide else 118)
    more=h3('calendar','More at xHain')+(f'<div style="display: flex; gap: 12px"><div style="flex: 1; min-width: 0">{mini_ev(4)}</div><div style="flex: 1; min-width: 0">{mini_ev(2)}</div></div>' if wide else mini_ev(4,130))
    wrap=lambda x,g=24,pt_=0: f'<main style="position: relative; padding: {pt_}px {side}px 130px; display: flex; flex-direction: column; gap: {g}px">{x}</main>'
    sec=lambda *a: f'<section style="display: flex; flex-direction: column; gap: 14px">{"".join(a)}</section>'
    if v=='A':
        s=300 if wide else 236
        glow=f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 640px; background: linear-gradient(to bottom, #8a4a86, {EC} 30%, {bg})"></div>'
        pic=f'<div style="display: flex; justify-content: center"><div style="width: {s}px; height: {s}px; border-radius: 32px; overflow: hidden; box-shadow: 0 18px 50px rgba(0,0,0,.45)">{art("sq",s)}</div></div>'
        when=f'<div style="display: flex; justify-content: center; gap: 8px; flex-wrap: wrap"><span style="height: 44px; padding: 0 16px 0 12px; border-radius: 22px; background: rgba(20,10,20,.42); font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("calendar",19,t["ac"])}Fri, Oct 23</span><span style="height: 44px; padding: 0 16px 0 12px; border-radius: 22px; background: rgba(20,10,20,.42); font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("clock",19,t["ac"])}18:00 – 21:00</span></div>'
        return glow+wrap(pic+f'<div style="display: flex; flex-direction: column; gap: 16px">{title("center")}{when}</div>'+sec(h3('map-pin','Where'),spacelink(120))+sec(going_)+sec(h3('sparkles','What it’s like'),body(ABOUT),tags(('scissors','Crafts'),('users','Community'),('ear-off','Quiet corner')))+sec(more),28,80)
    if v=='B':
        h=420 if wide else 380
        hero=f'<div style="position: relative; height: {h}px; overflow: hidden; background: {EC}"><div style="position: absolute; left: 0; right: 0; top: 0; display: flex; justify-content: center">{art("sq",h)}</div><div style="position: absolute; inset: 0; background: linear-gradient(to bottom, rgba(0,0,0,0) 35%, {bg} 98%)"></div><div style="position: absolute; left: {side}px; right: {side}px; bottom: 6px">{title("left",34 if wide else 30)}</div></div>'
        tl=grid2(tile(th('calendar','Date')+big_date()),tile(th('clock','Time')+bars()),f'<a href="PhSpace.dc.html" style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; color: {t["ink"]}; text-decoration: none; display: block">{fb("place",96)}<div style="padding: 11px 14px 13px; display: flex; align-items: center; gap: 6px"><div style="flex: 1; min-width: 0">{tx("xHain Hack &amp; Makespace",15,600,"inherit",EL)}{tx("See the space",13,400,t["mu"])}</div>{ic("chevron-right",20,t["ac"])}</div></a>',f'<button style="border: 0; padding: 0; text-align: left; font-family: inherit; color: {t["ink"]}; background: {t["sf"]}; border-radius: 24px; overflow: hidden">{minimap(96,"2.1 km")}<div style="padding: 11px 14px 13px; display: flex; align-items: center; gap: 6px"><div style="flex: 1; min-width: 0">{tx("Navigate",15,600)}{tx("Grünberger Straße 16",13,400,t["mu"],EL)}</div>{ic("navigation",19,t["ac"])}</div></button>')
        return hero+wrap(tl+cardl(f'<div style="padding: 14px; display: flex; flex-direction: column; gap: 14px">{going_}</div>')+sec(body(ABOUT),tags(('scissors','Crafts'),('users','Community'),('ear-off','Quiet corner')))+sec(more),22,14)
    hole=lambda sd: f'<span aria-hidden="true" style="position: absolute; {sd}: -14px; top: -14px; width: 28px; height: 28px; border-radius: 50%; background: {bg}"></span>'
    col=lambda a,b: f'<div style="flex: 1; min-width: 0">{tx(a,13,400,t["mu"])}{tx(b,17,600,"inherit","white-space: nowrap")}</div>'
    tick=f'<div style="border-radius: 32px; overflow: hidden; background: {t["sf"]}">{epic("sq",280 if wide else 220)}<div style="padding: 18px 20px 20px">{title("left",26)}</div><div style="position: relative; border-top: 3px dashed {t["ln"]}; margin: 0 0">{hole("left")}{hole("right")}</div><div style="padding: 20px; display: flex; gap: 12px">{col("Day","Fri, Oct 23")}{col("Starts","18:00")}{col("Ends","21:00")}</div><a href="PhSpace.dc.html" style="margin: 0 8px 8px; padding: 8px 12px 8px 8px; border-radius: 24px; background: {t["st"]}; color: {t["ink"]}; text-decoration: none; display: flex; align-items: center; gap: 12px"><span style="width: 56px; height: 56px; border-radius: 18px; overflow: hidden; flex: none">{fb("place",56)}</span><span style="flex: 1; min-width: 0"><span style="display: block; font-size: 15px; font-weight: 600">xHain Hack &amp; Makespace</span><span style="display: block; font-size: 13px; color: {t["mu"]}">Grünberger Straße 16</span></span>{ic("chevron-right",22,t["ac"])}</a></div>'
    return wrap(tick+qrow(qact('navigation','Navigate'),qact('calendar-plus','Calendar'),qact('share-2','Share'),qact('message-circle','Ask'))+sec(going_)+sec(h3('sparkles','What it’s like'),body(ABOUT),tags(('scissors','Crafts'),('users','Community'),('ear-off','Quiet corner')))+sec(more),26,76)
def spdetail(v,w,wide,bg):
    side=(w-min(w-32,640))//2 if wide else 16
    wrap=lambda x,g=24,pt_=0: f'<main style="position: relative; padding: {pt_}px {side}px 130px; display: flex; flex-direction: column; gap: {g}px">{x}</main>'
    sec=lambda *a: f'<section style="display: flex; flex-direction: column; gap: 14px">{"".join(a)}</section>'
    ttl=lambda al,sz=28: f'<div style="text-align: {al}"><h1 style="margin: 0; font-size: {sz}px; line-height: {sz+8}px; font-weight: 600">xHain Hack &amp; Makespace</h1><div style="display: flex; justify-content: {"center" if al=="center" else "flex-start"}; align-items: center; gap: 6px; margin-top: 6px; font-size: 16px">{ic("star",18,t["ac"],fill=t["ac"])}<b style="font-weight: 600">4.9</b><span style="color: {t["mu"]}">· Makerspace · 2.1 km</span></div></div>'
    nxt=h3('calendar','Coming up here')+(f'<div style="display: flex; gap: 12px"><div style="flex: 1; min-width: 0">{mini_ev(1,130)}</div><div style="flex: 1; min-width: 0">{mini_ev(4,130)}</div></div>' if wide else mini_ev(1,140)+mini_ev(4,140))
    met=h3('users','You know them from here')+ppl(['Christopher','Marco','Lena'],150 if wide else 118)
    im=lambda k,h,ex='': f'<div style="overflow: hidden; {ex}">{fb(k,h)}</div>'
    tg=tags(('hammer','Making'),('cpu','Tech'),('wrench','Repair'))
    opn=lambda: f'<div style="display: flex; align-items: center; gap: 12px; background: {t["sf"]}; border-radius: 24px; padding: 14px"><span style="width: 46px; height: 46px; border-radius: 50%; background: {t["as_"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic("door-open",22)}</span><div style="flex: 1; min-width: 0">{tx("Opens Monday at 19:00",16,600)}{tx("Open evening, until 22:00",14,400,t["mu"])}</div></div>'
    if v=='A':
        h=300 if wide else 250
        glow=f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 700px; background: linear-gradient(to bottom, #3d6c8c, #2c4a60 40%, {bg})"></div>'
        return glow+f'<div style="position: relative">{fb("place",h)}<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 90px; background: linear-gradient(to bottom, rgba(44,74,96,0), rgba(48,84,110,1))"></div></div>'+wrap(ttl('center')+qrow(qact('navigation','Navigate'),qact('bookmark','Save',True),qact('share-2','Share'),qact('camera','Add photo'))+opn()+sec(nxt)+sec(met)+sec(h3('image','Pictures'),f'<div style="display: grid; grid-template-columns: 2fr 1fr; gap: 6px; border-radius: 24px; overflow: hidden">{im("Tech",216,"grid-row: span 2")}{im("Crafts",105)}{im("Community",105)}</div>')+sec(body(SABOUT),tg,cardl(minimap(140))),28,8)
    if v=='B':
        hh=330 if wide else 300
        hero=f'<div style="position: relative; display: grid; grid-template-columns: 2fr 1fr; gap: 4px">{im("place",hh,"grid-row: span 2")}{im("Tech",hh//2-2)}{im("Crafts",hh//2-2)}<div style="position: absolute; inset: 0; background: linear-gradient(to bottom, rgba(0,0,0,0) 40%, {bg} 100%)"></div><div style="position: absolute; left: {side}px; right: {side}px; bottom: 0">{ttl("left",30)}</div></div>'
        tl=grid2(tile(th('clock','Open')+WK7+tx('Mon 19:00',15,600)),f'<button style="border: 0; padding: 0; text-align: left; font-family: inherit; color: {t["ink"]}; background: {t["sf"]}; border-radius: 24px; overflow: hidden">{minimap(110,"2.1 km")}<div style="padding: 11px 14px 13px; display: flex; align-items: center; gap: 6px"><div style="flex: 1; min-width: 0">{tx("Navigate",15,600)}{tx("Grünberger Straße 16",13,400,t["mu"],EL)}</div>{ic("navigation",19,t["ac"])}</div></button>')
        return hero+wrap(tl+sec(nxt)+cardl(f'<div style="padding: 14px; display: flex; flex-direction: column; gap: 14px">{met}</div>')+sec(body(SABOUT),tg),22,18)
    day=lambda d,n,i,ti,tm: f'<div style="display: flex; gap: 14px; align-items: stretch"><div style="width: 46px; text-align: center">{tx(d,13,500,t["mu"])}{tx(n,22,600,t["ac"])}</div><a href="PhEvent.dc.html" style="flex: 1; min-width: 0; background: {t["sf"]}; border-radius: 22px; overflow: hidden; color: {t["ink"]}; text-decoration: none; display: flex; align-items: center"><span style="width: 92px; height: 84px; flex: none; overflow: hidden">{i}</span><span style="flex: 1; min-width: 0; padding: 0 14px"><span style="display: block; font-size: 15px; line-height: 20px; font-weight: 600">{ti}</span><span style="display: block; font-size: 13px; color: {t["mu"]}">{tm}</span></span></a></div>'
    mp=minimap(300 if wide else 260)
    cardv=f'<div style="background: {t["sf"]}; border-radius: 32px; overflow: hidden; box-shadow: 0 10px 34px rgba(0,0,0,.4)">{fb("place",180 if wide else 150)}<div style="padding: 16px 18px 18px; display: flex; flex-direction: column; gap: 16px">{ttl("left",24)}{qrow(qact("navigation","Navigate"),qact("bookmark","Save",True),qact("share-2","Share"),qact("camera","Add photo"))}</div></div>'
    return mp+wrap(f'<div style="margin-top: -90px">{cardv}</div>'+sec(h3('calendar','What’s on'),day('Fri','23',art('wide',84) if 0 else f'<span style="display: block; height: 84px; overflow: hidden">{art("sq",92)}</span>','Neurodivergent Crafting Night','18:00'),day('Mon','26',fb('Community',84),'Open evening','19:00'),day('Sat','31',fb('Crafts',84),'Repair Café','11:00'))+sec(met)+sec(h3('sparkles','What it’s like'),body(SABOUT),tg),26,0)
def topx(bg): return f'<div style="position: absolute; left: 16px; top: 16px; z-index: 4">{bg}</div><div style="position: absolute; right: 16px; top: 16px; z-index: 4">{rnd(t,"ellipsis","More",44,t["sf"])}</div>'
EF=rnd(t,"star","Interested",56)+pill(t,"Join event",None,"primary",56,True,None,16); SF_=pill(t,"Message the space","message-circle","primary",56,True,None,16)
def footb(x,w,bg): m=max(16,(w-560)//2); return f'<div style="position: absolute; left: 0; right: 0; bottom: 0; padding: 26px {m}px 20px; background: linear-gradient(to bottom, {bg}00, {bg} 35%); display: flex; gap: 12px; z-index: 4">{x}</div>'
PHH={'EvA':1660,'EvB':1580,'EvC':1700,'SpA':2130,'SpB':1720,'SpC':1500}
EVL={}; 
def leftof(kind,lw):
    cap={}
    global split; op=split
    def sp(t_,n,ti,W,H,l,tab,tools,plus,left,right,foot=''): cap['l']=left
    split=sp; (open_event if kind=='Ev' else open_space)(t,'x','x',*((820,1180) if lw==340 else (1440,900)),lw); split=op; return cap['l']
for kind,fn,tab,foot in(('Ev',evdetail,'Events',EF),('Sp',spdetail,'Spaces',SF_)):
    for v in 'ABC':
        nm=('Event' if kind=='Ev' else 'Space')+' page, version '+v
        page('Ph'+kind+v,'iPhone, '+nm,t,fn(v,390,False,t['bg'])+topx(rnd(t,"chevron-left","Back",44,t["sf"])),h=PHH[kind+v],over=footb(foot,390,t['bg']))
        for k,(W,H,lw) in SZ.items():
            rw_=W-lw-16
            right=f'<div tabindex="0" style="position: absolute; inset: 0; overflow-y: auto; scrollbar-width: none"><div style="position: relative">{fn(v,rw_,True,BG2)}</div></div>{topx(XB)}'
            split(t,k+kind+v,('iPad, ' if k=='Pad' else 'Laptop, ')+nm,W,H,lw,tab,T3,'New '+tab.lower()[:-1],leftof(kind,lw),right,footb(foot,rw_,BG2))
for f in('PhEvent','PhSpace','PadEventOpen','PadSpaceOpen','MacEventOpen','MacSpaceOpen'): os.remove(OUT+f+'.dc.html')
for f in os.listdir(OUT):
    if f.endswith('.html'):
        h=open(OUT+f).read(); n=h.replace('PhEvent.dc.html','PhEvA.dc.html').replace('PhSpace.dc.html','PhSpA.dc.html').replace('"Profile.dc.html"','"PhPerson.dc.html"').replace('"Event.dc.html"','"PhEvA.dc.html"')
        if n!=h: open(OUT+f,'w').write(n)
