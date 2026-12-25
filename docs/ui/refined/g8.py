# ---------- pop-ups: four ways, always the same two examples
def tilepick(big=True):
    def o(icn,a,b,s): return f'<button aria-pressed="{str(s).lower()}" style="flex: 1; min-width: 0; border: 0; padding: 20px 10px 18px; border-radius: 26px; background: {t["ac"] if s else t["st"]}; color: {t["on"] if s else t["ink"]}; font-family: inherit; display: flex; flex-direction: column; align-items: center; gap: 10px">{icn}<span style="font-size: 17px; font-weight: 600">{a}</span></button>'
    return f'<div style="display: flex; gap: 12px">{o(ic("heart",40,fill="currentColor"),"Close friend","",1)}{o(nic("People",42,t["ac"]),"Met","",0)}</div>'
def small2(): return f'<div style="display: flex; justify-content: center; gap: 26px"><button style="height: 44px; border: 0; background: transparent; color: {t["mu"]}; font-family: inherit; font-size: 15px; font-weight: 500; display: flex; align-items: center; gap: 7px">{ic("user-minus",18)}Remove</button><button style="height: 44px; border: 0; background: transparent; color: {t["mu"]}; font-family: inherit; font-size: 15px; font-weight: 500; display: flex; align-items: center; gap: 7px">{ic("flag",18)}Report</button></div>'
def pbtn(l,i): return f'<button style="align-self: center; width: 200px; height: 56px; border: 0; padding: 0; border-radius: 28px; background: {t["ac"]}; color: {t["on"]}; font-family: inherit; font-size: 17px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 9px">{ic(i,20)}{l}</button>'
def sfield(bg): return f'<div style="height: 52px; border-radius: 26px; background: {bg}; color: {t["mu"]}; display: flex; align-items: center; gap: 12px; padding: 0 18px; font-size: 16px">{ic("search",20)}Search a place or event</div>'
def picks(n=3,bg=None,h=84):
    d=[("Outdoors","Garden",1),("Crafts","Repair Café",0),("place","xHain",0)][:n]
    return '<div style="display: flex; gap: 10px">'+''.join(f'<button aria-pressed="{str(bool(s)).lower()}" style="flex: 1; min-width: 0; border: 0; padding: 0; background: transparent; color: {t["ink"]}; font-family: inherit"><span style="display: block; border-radius: 22px; overflow: hidden; box-shadow: {"0 0 0 3px "+t["ac"] if s else "none"}">{fb(k,h)}</span><span style="display: block; padding-top: 8px; font-size: 14px; font-weight: {600 if s else 500}; color: {t["ac"] if s else t["ink"]}">{a}</span></button>' for k,a,s in d)+'</div>'
def when(bg): return f'<button style="align-self: center; height: 44px; padding: 0 16px 0 13px; border: 0; border-radius: 22px; background: {bg}; color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("calendar",19,t["ac"])}June 2025{ic("chevron-down",15)}</button>'
def ptitle(s,al='center'): return f'<h2 style="margin: 0; text-align: {al}; font-size: 22px; line-height: 28px; font-weight: 600">{s}</h2>'
def grab(): return f'<div aria-hidden="true" style="width: 40px; height: 4px; border-radius: 2px; background: {t["mu"]}; opacity: .5; align-self: center"></div>'
dim=lambda a: f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,{a}); z-index: 5"></div>'
def closeb(): return f'<div style="position: absolute; right: 14px; top: 14px">{rnd(t,"x","Close",44)}</div>'
# idea 2: a card that floats above the tabs
def pop2(kind,wide):
    inner=(ptitle('How do you know Lena?')+tilepick()+small2()) if kind=='Rel' else (ptitle('Where did you meet?')+picks()+sfield(t['bg'])+when(t['st'])+pbtn('Save','check'))
    pos='left: 50%; transform: translate(-50%, -50%); top: 50%; width: 440px' if wide else 'left: 16px; right: 16px; bottom: 92px'
    return dim('.5')+f'<div role="dialog" aria-label="Pop-up" style="position: absolute; z-index: 6; {pos}; box-sizing: border-box; background: {t["sf"]}; border-radius: 36px; padding: 24px 18px 18px; display: flex; flex-direction: column; gap: 18px; box-shadow: 0 18px 60px rgba(0,0,0,.6)">{inner}</div>'
# idea 3: opens out of the thing you tapped
def pop3(kind,w,wide):
    if kind=='Rel':
        rx=(w//2-172) if wide else 23
        if wide: rx=w//2-100-12-60
        def o(icn,a,s): return f'<button aria-pressed="{str(bool(s)).lower()}" style="height: 56px; border: 0; padding: 0 18px 0 14px; border-radius: 24px; background: {t["as_"] if s else "transparent"}; color: {t["ink"]}; font-family: inherit; font-size: 16px; font-weight: {600 if s else 500}; display: flex; align-items: center; gap: 13px; white-space: nowrap"><span style="color: {t["ac"]}; display: flex">{icn}</span><span style="flex: 1; text-align: left">{a}</span>{ic("check",20,t["ac"],3) if s else ""}</button>'
        y=568 if wide else 526
        return dim('.32')+f'<div style="position: absolute; z-index: 6; right: {rx}px; top: {(482 if wide else 454)}px">{relbtn()}</div><div role="menu" style="position: absolute; z-index: 6; right: {rx}px; top: {(482 if wide else 454)+70}px; width: 250px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px 10px 32px 32px; padding: 8px; display: flex; flex-direction: column; gap: 2px; box-shadow: 0 16px 50px rgba(0,0,0,.6)">{o(ic("heart",24,fill="currentColor"),"Close friend",1)}{o(nic("People",25,t["ac"]),"Met",0)}<div style="height: 1px; margin: 6px 12px; background: {t["ln"]}"></div>{o(ic("user-minus",22),"Remove",0)}{o(ic("flag",22),"Report",0)}</div>'
    x_=(w-440)//2 if wide else 16; top_=396 if wide else 360
    return dim('.32')+f'<div role="dialog" aria-label="Where did you meet?" style="position: absolute; z-index: 6; left: {x_}px; right: {x_}px; top: {top_}px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px; padding: 6px 6px 16px; display: flex; flex-direction: column; gap: 16px; box-shadow: 0 16px 50px rgba(0,0,0,.6)">{placepill("Outdoors","You met here in June 2025","Neighbourhood Garden").replace("align-self: center; max-width: 100%","width: 100%").replace(ic("chevron-right",18),ic("chevron-up",20)).replace(chr(60)+"span style="+chr(34)+"min-width: 0",chr(60)+"span style="+chr(34)+"flex: 1; min-width: 0")}<div style="padding: 0 10px; display: flex; flex-direction: column; gap: 14px">{picks(3,None,72)}{sfield(t["bg"])}<div style="display: flex; align-items: center; justify-content: space-between">{when(t["st"])}{pill(t,"Save","check","primary",48,False,None,16)}</div></div></div>'
# idea 4: slides up, with the picture on top and its colour flowing down
def pop4(kind,wide):
    pos='left: 50%; transform: translateX(-50%); width: 480px; bottom: 24px; border-radius: 36px' if wide else 'left: 0; right: 0; bottom: 0; border-radius: 36px 36px 0 0'
    if kind=='Rel':
        return dim('.5')+f'<div role="dialog" aria-label="How do you know Lena?" style="position: absolute; z-index: 6; {pos}; box-sizing: border-box; background: linear-gradient(to bottom, #3b5a37, #26301f 45%, {t["sf"]}); padding: 0 18px 26px; display: flex; flex-direction: column; gap: 18px"><div style="display: flex; justify-content: center; margin-top: -52px">{av("Lena",104,"#3b5a37")}</div>{closeb()}{ptitle("How do you know Lena?")}{tilepick()}{small2()}</div>'
    return dim('.5')+f'<div role="dialog" aria-label="Where did you meet?" style="position: absolute; z-index: 6; {pos}; box-sizing: border-box; overflow: hidden; background: linear-gradient(to bottom, #256b4d 160px, #1f3a30 60%, {t["sf"]})"><div style="position: relative">{fb("Outdoors",190)}<div aria-hidden="true" style="position: absolute; left: 0; right: 0; bottom: 0; height: 90px; background: linear-gradient(to bottom, rgba(37,107,77,0), #256b4d)"></div></div>{closeb()}<div style="position: relative; margin-top: -14px; padding: 0 18px 26px; display: flex; flex-direction: column; gap: 18px"><div>{ptitle("Neighbourhood Garden")}<div style="text-align: center; font-size: 15px; margin-top: 2px; color: #dfe9e2">Where you met Lena</div></div>{when("rgba(16,14,14,.45)")}{picks(3,None,72)}{sfield("rgba(16,14,14,.45)")}{pbtn("Save","check")}</div></div>'
for n_ in '234':
    for kind in('Rel','Met'):
        ti='how you know each other' if kind=='Rel' else 'where you met'
        f_=lambda w,wide: pop2(kind,wide) if n_=='2' else pop3(kind,w,wide) if n_=='3' else pop4(kind,wide)
        x,js=person(390,False,t['bg']); page(f'PopPh{kind}{n_}','iPhone, '+ti,t,x+topb('People'),over=f_(390,False).join(['','']) if 0 else (f_(390,False)+navb('People',False).replace('z-index: 0','') if n_=='2' else navb('People',False)+f_(390,False))); setjs(f'PopPh{kind}{n_}',js)
        x,js=person(1024,True,BG2); split(t,f'PopMac{kind}{n_}','Laptop, '+ti,1440,900,400,'People',T3,'Add someone',lperson(400),widepane(x,f_(1024,True))); setjs(f'PopMac{kind}{n_}',js)
f=OUT+'PopPhRel2.dc.html'
for k_ in('Rel','Met'):
    f=OUT+f'PopPh{k_}2.dc.html'; h=open(f).read(); h=h.replace('<nav aria-label="Main" style="position: absolute;','<nav aria-label="Main" style="z-index: 7; position: absolute;',1); open(f,'w').write(h)

for f_ in os.listdir(OUT):
    if f_.startswith('Land'): os.remove(OUT+f_)
