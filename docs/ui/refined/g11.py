# ---------- laptop and iPad for everything that only had an iPhone version, and the Watch where it makes sense
def ins(src,name,title,extra):
    h=open(OUT+src+'.dc.html').read(); h=re.sub(r'<title>.*?</title>',f'<title>{title}</title>',h); i=h.index('</div>\n</x-dc>'); open(OUT+name+'.dc.html','w').write(h[:i]+extra+h[i:])
def macpane(name,title,tab,left,x,js,ov='',shift=0):
    x2=f'<div style="margin-top: -{shift}px">{x}</div>' if shift else x
    split(t,name,title,1440,900,400,tab,TOOLS if tab=='Posts' else T3,'Add',left,widepane(x2,ov))
    if js: setjs(name,js)
MP=person(1024,True,BG2) if not CW.__setitem__(0,1024) else None
EV4=leftof('Ev',400); SP4=leftof('Sp',400)
def macunder(k):
    hp=host_page(k)
    return hp
def s4mac(k,ti,fn):
    hp=host_page(k); n='S4Mac'+k
    if hp=='person': x,js=person(1024,True,BG2); macpane(n,ti,'People',lperson(400),x,js,fn(True))
    elif hp=='event': x,js=evpage('A',1024,True,BG2); macpane(n,ti,'Events',EV4,x,js,fn(True))
    elif hp=='space': x,js=sppage('A',1024,True,BG2); macpane(n,ti,'Spaces',SP4,x,js,fn(True))
    elif hp=='chat': split(t,n,ti,1440,900,400,'Chats',[("search","Search"),("funnel","Filter")],'New chat',chatlist(),chatfull(1024,'Chats',BG2,XB)+fn(True))
    else: ins({'posts':'MacPosts','people':'MacPeople'}[hp],n,ti,fn(True))
for k,ti,fn in USES: s4mac(k,ti,fn)
x,js=person(1024,True,BG2); macpane('S4MacProf','Met at a place without a photo','People',lperson(400),x.replace(fb('Outdoors',52),pmap('cafe',52,30),1).replace('>Neighbourhood Garden<','>Café Lume<',1),js)
def osmev(w,bg):
    x,js=evpage('M',w,True,bg); a=x.index('aria-label="Oderberger Straße 12'); i=x.index('<span style="position: relative; display: block; height: 104px',a); j=x.index('<span style="display: flex; align-items: center; justify-content: space-between; padding: 11px',i)
    return x[:i]+pmap('food',120,60).replace('<div role','<span role').replace('height: 120px; overflow','display: block; height: 120px; overflow')[:-6]+'</span>'+x[j:],js
x,js=osmev(1024,BG2); macpane('S4MacEvent','Event at a place without a photo','Events',EV4,x,js)
for kind in('Rel','Met'):
    x,js=person(820,True,t['bg']); page(f'PopPad{kind}4','iPad',t,x+topb('People'),h=1180,w=820,over=navb('People',True)+pop4(kind,True)); setjs(f'PopPad{kind}4',js)
for key,fn,tab,lf,sf_ in(('P',lambda:person(1024,True,BG2),'People',lperson(400),330),('E',lambda:evpage('A',1024,True,BG2),'Events',EV4,450),('S',lambda:sppage('A',1024,True,BG2),'Spaces',SP4,330)):
    for i_ in range(1,6 if key=='S' else 5): ST[0]=str(i_); x,js=fn(); macpane(f'SecMac{key}{i_}','Laptop, section',tab,lf,x,js,'',sf_)
ST[0]='0'
for f_ in('P0','E0','S0'):
    for d_ in('Ph','Pad'): os.remove(OUT+f'Sec{d_}{f_}.dc.html')
# ---------- writing a post: the box opens where it is, no pop-up
def kbd(w,h):
    rows=['qwertyuiop','asdfghjkl','zxcvbnm']; u=(w-12)/10; kh=(h-62)/4-8
    kk=lambda c,wd,b='#4a3a31': f'<span style="width: {wd:.1f}px; height: {kh:.1f}px; border-radius: {8 if w<500 else 12}px; background: {b}; display: flex; align-items: center; justify-content: center; font-size: {21 if w<500 else 24}px">{c}</span>'
    r=lambda x: f'<div style="display: flex; justify-content: center; gap: 6px">{x}</div>'
    k3=kk(ic("arrow-big-up",20),u*1.3-6,"#33271f")+''.join(kk(c,u-6) for c in rows[2])+kk(ic("delete",20),u*1.3-6,"#33271f")
    return f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; bottom: 0; height: {h}px; box-sizing: border-box; padding: 9px 6px 0; background: #1f1712; display: flex; flex-direction: column; gap: 9px; color: {t["ink"]}">{r("".join(kk(c,u-6) for c in rows[0]))}{r("".join(kk(c,u-6) for c in rows[1]))}{r(k3)}{r(kk("123",u*2.2,"#33271f").replace("font-size: 21px","font-size: 16px")+kk("",u*5)+kk(ic("corner-down-left",20),u*2.2,"#33271f"))}</div>'
WV=[3]
PUB=[False]
PNET=[('mastodon','Mastodon','@glowingkitty'),('bluesky','Bluesky','@glowingkitty.bsky.social'),('instagram','Instagram','@glowingkitty')]
def audp(): # the same switch, alive
    c=lambda i,icn,l: f'<button onClick="{{{{a{i}}}}}" aria-label="{l}" style="width: 34px; height: 34px; border: 0; padding: 0; border-radius: 17px; background: {{{{ab{i}}}}}; color: {{{{ac{i}}}}}; display: flex; align-items: center; justify-content: center">{icn}</button>'
    return f'<div role="group" aria-label="Who can see it" style="display: flex; flex: none; padding: 3px; border-radius: 20px; background: {t["st"]}">{c(0,ic("heart",18,fill="currentColor"),"Close friends")}{c(1,nic("People",20,"currentColor"),"People I’ve met")}{c(2,ic("globe",18),"Everyone")}</div>'
def pnets():
    b=''.join(f'<button onClick="{{{{n{i}}}}}" aria-label="Also post to {n}, {u}" style="width: 44px; height: 44px; flex: none; border: 0; padding: 0; border-radius: 50%; background: {{{{nb{i}}}}}; display: flex; align-items: center; justify-content: center"><span style="display: {{{{no{i}}}}}">{brand(k,21,t["on"])}</span><span style="display: {{{{nf{i}}}}}">{brand(k,21,t["mu"])}</span></button>' for i,(k,n,u) in enumerate(PNET))
    u_=''.join(f'<a href="#" aria-label="Open {n} profile {u}" style="display: {{{{u{i}}}}}; min-width: 0; align-items: center; gap: 7px; color: {t["ink"]}; font-size: 14px; font-weight: 500; text-decoration: none"><span style="{EL}">{u}</span>{ic("external-link",16,t["ac"])}</a>' for i,(k,n,u) in enumerate(PNET))
    return f'<div style="display: {{{{nd}}}}; align-items: center; gap: 8px; padding: 0 2px">{b}<span style="flex: 1; min-width: 0; display: flex; justify-content: flex-end; padding-left: 6px">{u_}</span></div>'
PUBJS="""class Component extends DCLogic {
constructor(props) { super(props); this.state = { a: 2, n: [true, true, false], u: -1 }; }
renderVals() {
const s = this.state, o = { nd: s.a === 2 ? 'flex' : 'none' };
for (let i = 0; i < 3; i++) {
o['a' + i] = () => this.setState({ a: i, u: -1 }); o['ab' + i] = s.a === i ? '%s' : 'transparent'; o['ac' + i] = s.a === i ? '%s' : '%s';
o['n' + i] = () => this.setState({ n: s.n.map((v, k) => k === i ? !v : v), u: i }); o['nb' + i] = s.n[i] ? '%s' : '%s'; o['no' + i] = s.n[i] ? 'block' : 'none'; o['nf' + i] = s.n[i] ? 'none' : 'block'; o['u' + i] = s.u === i ? 'flex' : 'none';
}
return o;
}
}"""%(t['ac'],t['on'],t['mu'],t['ac'],t['st'])
def writecard(t_,x_=False,pre=''):
    v=WV[0]; pic=fb("place",40)
    ph_=lambda k: f'<span style="position: relative; width: 84px; height: 84px; border-radius: 18px; overflow: hidden; flex: none">{fb(k,84)}<button aria-label="Remove picture" style="position: absolute; right: 5px; top: 5px; width: 26px; height: 26px; border: 0; padding: 0; border-radius: 50%; background: rgba(0,0,0,.65); color: #ffffff; display: flex; align-items: center; justify-content: center">{ic("x",15,w=3)}</button></span>'
    nets=''
    fc=f'<button aria-label="Seen by people I’ve met. Change" style="border: 0; padding: 0; background: transparent; display: flex">{faces(["Lena","Mira","Christopher"],{"sf":t["sf"]},40)}</button>'
    post=f'<button style="height: 44px; flex: none; border: 0; padding: 0 20px; border-radius: 22px; background: {t["ac"]}; color: {t["on"]}; font-family: inherit; font-size: 16px; font-weight: 600; display: flex; align-items: center; gap: 9px">{nic("People",21,t["on"]) if v==2 else ""}Post</button>'
    mid={1:fc+plb(t,40,pic),2:'',3:(audp() if PUB[0] else aud(t,34,40))+plb(t,40,pic)}[v]
    line=f'<div style="display: flex; align-items: center; gap: 7px; padding: 0 4px; font-size: 14px; font-weight: 600; color: {t["ac"]}">{ic("map-pin",17)}<span style="flex: 1; color: {t["ink"]}">xHain</span>{nets}</div>' if v!=2 else f'<div style="display: flex; align-items: center; gap: 10px"><button aria-pressed="true" aria-label="Place: xHain. Change" style="flex: 1; min-width: 0; height: 52px; border: 0; padding: 0 14px 0 0; border-radius: 18px; overflow: hidden; background: {t["st"]}; color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600; text-align: left; display: flex; align-items: center; gap: 12px"><span style="width: 74px; height: 52px; flex: none; overflow: hidden">{fb("place",52)}</span><span style="flex: 1">xHain</span>{ic("check",19,t["ac"],3)}</button>{nets}</div>'
    cls=f'<div style="position: absolute; right: 10px; top: 10px">{rnd(t,"x","Close, keep as draft",36,t["st"],t["mu"]).replace("<button",chr(60)+"button "+pre,1)}</div>' if x_ else ''
    return f'<div style="position: relative; background: {t["sf"]}; border-radius: 28px; padding: 16px 12px 12px; display: flex; flex-direction: column; gap: 14px"><div style="font-size: 18px; line-height: 1.45; padding: 0 {46 if x_ else 6}px 0 6px">The big table at xHain is finally finished. Come by on Friday and try it out!<span aria-hidden="true" style="display: inline-block; width: 2px; height: 20px; margin-left: 2px; vertical-align: -3px; background: {t["ac"]}"></span></div><div style="display: flex; gap: 8px; padding: 0 4px">{ph_("Crafts")}{ph_("Community")}</div>{line}{pnets() if PUB[0] else ""}<div style="display: flex; align-items: center; gap: 6px">{icb(t,"plus","Add something",40)}{icb(t,"mic","Speak",40)}{mid}<span style="flex: 1"></span>{post}</div>{cls}</div>'
_cb=compB; compB=writecard
for v_ in(3,):
    WV[0]=v_; n_={1:'Aud1',2:'Aud2',3:'Write'}[v_]
    b,_o=capture(wide_posts,t,'x','x',820,1180); page('Pad'+n_,'iPad, writing a post',t,b,h=1180,w=820,over=kbd(820,330))
    b,o=capture(wide_posts,t,'x','x',1440,900); page('Mac'+n_,'Laptop, writing a post',t,b,h=900,w=1440,over=o)
    page('Ph'+n_,'iPhone, writing a post',t,top(t,postsbody(t,writecard)),over=kbd(390,276))
WV[0]=3; PUB[0]=True
b,_o=capture(wide_posts,t,'x','x',820,1180); page('PadPub','iPad, public post',t,b,h=1180,w=820,over=kbd(820,330)); setjs('PadPub',PUBJS)
b,o=capture(wide_posts,t,'x','x',1440,900); page('MacPub','Laptop, public post',t,b,h=900,w=1440,over=o); setjs('MacPub',PUBJS)
page('PhPub','iPhone, public post',t,top(t,postsbody(t,writecard)),over=kbd(390,276)); setjs('PhPub',PUBJS)
PUB[0]=False; compB=_cb
PLUS=lambda w: S4(w,'<div style="height: 60px; background: #6b3a26"></div>','#6b3a26','#3a241a','Add to your post','','<div style="display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 8px">'+''.join(f'<button style="border: 0; padding: 16px 2px 13px; border-radius: 24px; background: {gl()}; color: {t["ink"]}; font-family: inherit; font-size: 14px; font-weight: 600; display: flex; flex-direction: column; align-items: center; gap: 8px"><span style="color: {t["ac"]}; display: flex">{ic(i,27)}</span>{l}</button>' for i,l in(('camera','Camera'),('image','Photo'),('file-text','File'),('folder-kanban','Project'),('calendar','Event'),('chart-column','Poll'),('pen-tool','Sketch'),('clock','Later')))+'</div>')
for d_ in('Ph','Pad','Mac'): ins(d_+'Write',d_+'Plus','Add to your post',PLUS(d_!='Ph'))
compB=_cb
# tap on an account icon
def acct(w): return S4(w,f'<div style="height: 180px; background: #6364ff; display: flex; align-items: center; justify-content: center"><span style="width: 104px; height: 104px; border-radius: 50%; background: rgba(255,255,255,.16); display: flex; align-items: center; justify-content: center">{brand("mastodon",56)}</span></div>','#6364ff','#34356f','@glowingkitty','Mastodon',tiles3((ic('external-link',28),'Open profile',0),(ic('check',28,w=3),'Posting here',1)))
# ---------- where are you: the full map
def wheremap(name,title,W,H):
    r_=min(W,H)*.24; cy=round(H*.4)
    page(name,title,t,f'<div style="position: absolute; inset: 0; background: {t["map"]}"><svg aria-hidden="true" viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display: block"><g stroke="{t["road"]}" fill="none"><path d="M-20 {cy+90}C{W*.2:.0f} {cy-20} {W*.35:.0f} {cy+150} {W*.58:.0f} {cy+20}S{W*.85:.0f} {cy-110} {W+20} {cy-60}" stroke-width="22"></path><path d="M{W*.14:.0f} -10C{W*.22:.0f} {H*.3:.0f} {W*.16:.0f} {H*.6:.0f} {W*.26:.0f} {H+10}M{W*.5:.0f} -10L{W*.6:.0f} {H+10}M{W*.84:.0f} -10C{W*.76:.0f} {H*.4:.0f} {W*.86:.0f} {H*.7:.0f} {W*.8:.0f} {H+10}" stroke-width="11"></path><path d="M-10 {cy-160}H{W+10}M-10 {cy+230}H{W+10}" stroke-width="7"></path></g><circle cx="{W/2:.0f}" cy="{cy}" r="{r_:.0f}" fill="{t["ac"]}" fill-opacity=".2" stroke="{t["ac"]}" stroke-width="3"></circle></svg></div><div style="position: absolute; left: 0; right: 0; top: {cy-26}px; display: flex; justify-content: center"><span style="height: 52px; padding: 0 22px 0 15px; border-radius: 26px; background: {t["ac"]}; color: {t["on"]}; font-size: 20px; font-weight: 600; display: flex; align-items: center; gap: 9px">{ic("map-pin",23)}Berlin</span></div><div style="position: absolute; left: 50%; transform: translateX(-50%); top: 24px; width: 520px; display: flex; gap: 10px">{rnd(t,"x","Close",52,t["sf"])}<div style="flex: 1">{lsearch(t,t["sf"],"lw")}</div>{rnd(t,"navigation","Use my location",52,t["sf"],t["ac"])}</div><div style="position: absolute; left: 50%; transform: translateX(-50%); bottom: 32px; width: 440px; box-sizing: border-box; background: {t["sf"]}; border-radius: 36px; padding: 22px 20px 20px; display: flex; flex-direction: column; gap: 16px; box-shadow: 0 10px 40px {t["shade"]}"><div style="text-align: center">{tx("People you’ve met see you in",15,400,t["mu"])}{tx("Berlin",30,600)}</div><div style="display: flex; gap: 8px; justify-content: center">{chip(t,"house","Home")}{chip(t,"history","Hamburg")}</div>{lrow(t,"plane","Update when I travel","",False,swt(t,True))}{pbtn("Show me here","check")}</div>',h=H,w=W)
wheremap('PadWhere','iPad, where are you',820,1180); wheremap('MacWhere','Laptop, where are you',1440,900)
# ---------- search
def searchw(name,W,H,m,h_):
    g=lambda *a: '<div style="display: flex; gap: 14px">'+''.join(big(t,n,b_,s_,h_) for n,b_,s_ in a)+'</div>'
    fld=f'<div style="display: flex; gap: 10px; align-items: center">{rnd(t,"x","Close search",56,t["st"])}<div style="flex: 1; min-width: 0; height: 56px; box-sizing: border-box; border-radius: 28px; background: {t["sf"]}; border: 1.5px solid {t["ac"]}; display: flex; align-items: center; gap: 10px; padding: 0 18px; font-size: 18px"><span style="color: {t["ac"]}; display: flex">{ic("search",21)}</span>Le<span aria-hidden="true" style="width: 2px; height: 22px; background: {t["ac"]}; margin-left: -8px"></span></div>{rnd(t,"funnel","Filter",56,t["st"],t["ac"])}</div>'
    b_=f'<div style="padding-top: 14px">{headw(t)}<main style="padding: 18px {m}px 0; display: flex; flex-direction: column; gap: 16px">{hd(t,"Results for","“Le”","search")}{g(("Lena","#4f7a48","Hamburg"),("Leonie","#7a4f8f",""),("Leo","#40619a",""))}</main></div>'
    ov=f'<div style="position: absolute; left: 24px; right: 24px; bottom: 346px">{fld}</div>'+kbd(820,330) if W<1000 else navw(t,'People')+f'<div style="position: absolute; left: 24px; width: 440px; bottom: 24px">{fld}</div>'
    page(name,'Search',t,b_,h=H,w=W,over=ov)
searchw('PadSearch',820,1180,24,248); searchw('MacSearch',1440,900,80,416)
f=OUT+'R2Search.dc.html'; h=open(f).read(); i=h.index('<div style="height: 290px; color'); j=h.index('</div>',i)+6; open(f,'w').write(h[:i]+f'<div style="position: relative; height: 290px">{kbd(390,290)}</div>'+h[j:])
# ---------- filter, two more ideas
def fstrip(W):
    it=lambda i,l,on=0,cn='': f'<button aria-pressed="{str(bool(on)).lower()}" aria-label="{l}" style="height: 48px; flex: none; {"padding: 0 18px 0 14px" if on else "width: 48px; padding: 0"}; border: 0; border-radius: 24px; background: {t["ac"] if on else "transparent"}; color: {t["on"] if on else t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 8px">{ic(i,21) if i!="People" else nic("People",22,t["ink"])}{l if on else ""}</button>'
    dv=f'<span aria-hidden="true" style="width: 1px; height: 26px; background: {t["ln"]}; flex: none; margin: 0 3px"></span>'
    pos='left: 16px; right: 16px; bottom: 92px' if W<500 else 'left: 50%; transform: translateX(-50%); bottom: 100px'
    return f'<div role="toolbar" aria-label="Filter" style="position: absolute; {pos}; height: 60px; box-sizing: border-box; padding: 6px; border-radius: 30px; background: {t["st"]}; box-shadow: 0 8px 30px rgba(0,0,0,.5); display: flex; align-items: center; overflow: hidden; z-index: 5">{it("x","Close filter")}{it("map-pin","Nearby",1)}{it("heart","Close friends")}{it("People","Met")}{it("sparkles","New people")}{dv}{it("mountain","Climbing")}{it("palette","Art")}{it("croissant","Baking")}{it("dices","Games")}{it("music","Music")}</div>'
def fsent(w):
    wd=lambda x: f'<button style="border: 0; padding: 0 2px; background: transparent; color: {t["ac"]}; font: inherit; border-bottom: 3px solid {t["ac"]}">{x}</button>'
    return S4(w,facesart(150),'#6a5590','#3d3350','24 people','',f'<div style="padding: 2px 6px 4px; text-align: center; font-size: 25px; line-height: 46px; font-weight: 600">Show {wd("everyone")} I met<br>near {wd("Berlin")} who<br>likes {wd("climbing")}</div>'+pbtn('Show','check'))
for d_,s_,W in(('Ph','R2People',390),('Pad','PadPeople',820),('Mac','MacPeople',1440)):
    ins(s_,d_+'Strip','Filter, one line',fstrip(W)); ins(s_,d_+'Sentence','Filter as a sentence',fsent(W>500))
f=OUT+'PhStrip.dc.html'; h=open(f).read(); h=h.replace('<div style="position: absolute; left: 16px; right: 16px; bottom: 92px; display: flex; justify-content: space-between; align-items: center">','<div style="display: none">',1); open(f,'w').write(h)
# ---------- settings
sb,_=capture(settings,t,'x',1180); pv,_=capture(privacy,t)
page('PadSettings','iPad, settings',t,f'<div style="width: 560px; margin: 0 auto">{sb}</div>',h=1220,w=820)
page('PadPrivacy','iPad, privacy',t,f'<div style="width: 560px; margin: 0 auto">{pv}</div>',h=1180,w=820)
page('MacSettings','Laptop, settings',t,f'<div style="position: absolute; left: 0; top: 0; bottom: 0; width: 400px; overflow-y: auto; scrollbar-width: none">{sb}</div>{fade(t,120).replace("right: 0","width: 400px")}<div style="position: absolute; left: 400px; right: 16px; top: 16px; bottom: 16px; border-radius: 32px; overflow: hidden; background: {BG2}"><div style="width: 600px; margin: 0 auto">{pv}</div></div>',h=900,w=1440,over=nav2(t,'',False).replace('left: 16px; right: 16px; bottom: 16px;','left: 12px; width: 376px; bottom: 16px;'))
# ---------- Watch
def wrow(i,a,b='',on=False,pic=None): return f'<button style="width: 100%; min-height: 50px; border: 0; padding: 7px 11px; border-radius: 20px; background: {WK["as_"] if on else WK["sf"]}; color: {WK["ink"]}; font-family: inherit; text-align: left; display: flex; align-items: center; gap: 10px">{pic or f"<span style={chr(34)}color: {WK[chr(97)+chr(99)]}; display: flex{chr(34)}>"+ic(i,21)+"</span>"}<span style="flex: 1; min-width: 0"><span style="display: block; font-size: 15px; line-height: 19px; font-weight: 600">{a}</span>{f"<span style={chr(34)}display: block; font-size: 13px; line-height: 16px; color: {WK[chr(109)+chr(117)]}{chr(34)}>{b}</span>" if b else ""}</span>{ic("check",18,WK["ac"],3) if on else ""}</button>'
thw=lambda p: f'<span style="width: 38px; height: 38px; border-radius: 13px; overflow: hidden; flex: none">{p}</span>'
wpage('WWrite','Watch, writing a post',wtop(wback('Posts'))+f'<div style="padding: 4px 12px 0; font-size: 17px; line-height: 1.35; font-weight: 500">The big table at xHain is finished!</div><div style="padding: 9px 12px 0; display: flex; gap: 8px"><span role="img" aria-label="Seen by people I’ve met" style="width: 40px; height: 40px; border-radius: 50%; background: {WK["sf"]}; display: flex; align-items: center; justify-content: center">{nic("People",20,WK["ac"])}</span><span role="img" aria-label="Place: xHain" style="width: 40px; height: 40px; border-radius: 50%; background: {WK["sf"]}; color: {WK["ac"]}; display: flex; align-items: center; justify-content: center">{ic("map-pin",19)}</span></div><div style="position: absolute; left: 12px; right: 12px; bottom: 12px; display: flex; gap: 7px; align-items: center">{wround("keyboard","Type")}{wround("mic","Speak")}<button style="flex: 1; height: 52px; border: 0; padding: 0; border-radius: 26px; background: {WK["ac"]}; color: {WK["on"]}; font-family: inherit; font-size: 16px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 6px">{ic("send",19)}Post</button></div>')
wpage('WWho','Watch, who can see it',wtop(wback('Post'))+wstack(whd('users','','Who sees it?')+wrow('heart','Close friends')+wrow('users','Met','',True)+wrow('globe','Everyone')),h=260)
wpage('WWhere','Watch, where are you',f'<svg aria-hidden="true" width="208" height="248" viewBox="0 0 208 248" style="display: block"><rect width="208" height="248" fill="{t["map"]}"></rect><g stroke="{t["road"]}" fill="none"><path d="M-10 120C60 80 90 150 140 100S190 70 220 80" stroke-width="11"></path><path d="M50 -10C70 80 50 160 80 260M140 -10L170 260M-10 50H220" stroke-width="5"></path></g><circle cx="104" cy="98" r="50" fill="{t["ac"]}" fill-opacity=".22" stroke="{t["ac"]}" stroke-width="2.500"></circle></svg>{scr}{wbk}<div style="position: absolute; left: 0; right: 0; top: 80px; display: flex; justify-content: center"><span style="height: 36px; padding: 0 14px 0 10px; border-radius: 18px; background: {t["ac"]}; color: {t["on"]}; font-size: 16px; font-weight: 600; display: flex; align-items: center; gap: 6px">{ic("map-pin",18)}Berlin</span></div><div style="position: absolute; left: 10px; right: 10px; bottom: 12px; display: flex; gap: 8px">{wround("navigation","Use my location","currentColor",50)}{pill(WK,"Show me here",None,"primary",50,True,None,15)}</div>')
wpage('WSearch','Watch, search',wtop(wback('People'))+f'<div style="padding: 2px 8px 6px; display: flex; gap: 6px"><span style="flex: 1; height: 44px; border-radius: 22px; background: {WK["sf"]}; display: flex; align-items: center; gap: 8px; padding: 0 12px; font-size: 16px; font-weight: 600">{ic("search",18,WK["ac"])}Le</span>{wround("mic","Speak")}</div>'+wstack(''.join(wrow('',n,s_,False,thw(f'<span style="height: 38px; display: flex; align-items: center; justify-content: center; background: {b_}; color: #ffffff; font-size: 18px; font-weight: 600">L</span>')) for n,s_,b_ in(('Lena','Hamburg','#4f7a48'),('Leonie','','#7a4f8f'),('Leo','','#40619a')))),h=270)
wpage('WFilter','Watch, filter',wtop(wback('People'))+wstack(whd('funnel','','Filter')+wrow('map-pin','Nearby','',True)+wrow('heart','Close friends')+wrow('users','Met')+wrow('user-check','Following')+wrow('sparkles','New people')),h=390)
wpage('WSettings','Watch, settings',wtop(wback('Settings'))+wstack(wrow('','Alex','@alex',False,av('Alex',38))+wrow('bell','Notifications','On')+wrow('mic','Transcription','German, English')+wrow('lock','Privacy')+wrow('smartphone','On your iPhone','All settings')),h=350)
wpage('WRel','Watch, how you know each other',wtop(wback('Lena'))+wstack(whd('heart','','You and Lena')+wrow('heart','Close friend','',True)+wrow('users','Met')+wrow('user-minus','Remove')+wrow('flag','Report')),h=325)
wpage('WMet','Watch, where you met',wtop(wback('Lena'))+wstack(whd('map-pin','','Where you met')+wrow('','Café Lume','June 2025',True,thw(pmap('cafe',38,22)))+wrow('','Garden','1.2 km',False,thw(fb('Outdoors',38)))+wrow('','Görlitzer Park','Park',False,thw(pmap('park',38,22,2)))),h=265)
wpage('WCheckin','Watch, check in',f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 200px; background: linear-gradient(to bottom, #35607d, #000000)"></div><div style="position: relative">{fb("place",104)}<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 40px; background: linear-gradient(to bottom, rgba(53,96,125,0), #30566f)"></div></div>{scr}{wbk}<div style="position: relative; padding: 4px 10px 0; display: flex; flex-direction: column; gap: 10px"><div style="text-align: center">{tx("Are you at xHain?",18,600)}{tx("2 friends are here",14,400,"#d3cfca")}</div>{wbtn("Check in","map-pin")}</div>',h=248)
wpage('WNav','Watch, the way',f'<div style="height: 128px">{way(128)}</div>{scr}{wbk}<div style="padding: 10px 10px 0; display: flex; flex-direction: column; gap: 10px"><div style="text-align: center">{tx("2.1 km to xHain",18,600)}{tx("Grünberger Straße 16",14,400,WK["mu"])}</div>{wbtn("Navigate","navigation")}</div>',h=255)

for f_ in os.listdir(OUT):
    if f_.startswith('Color') and f_!='ColorBerryLight.dc.html': os.remove(OUT+f_)

# ---------- the plus button: at the top it opens the box, further down the box comes in from the top
def plusplay(name,title,W,H,mode='',shift=0,play=False):
    wide=W>500; cw=min(720,W-48) if wide else W-32
    P=[('Marco','Oct 23 · xHain','A table full of half-finished ideas and really good company.','stripes','#177a80',240,4,2),('Lena','Oct 22 · Garden','The last tomatoes of the year.','grid','#4f7a48',240,7,1),('Amina','Oct 21 · The Open Studio','Second attempt at a clay bowl.','dots','#a3522f',240,9,3),('Christopher','Oct 20 · xHain','The laser cutter works again!','waves','#40619a',240,12,5),('Sofia','Oct 19 · Common Ground','Rainy day reading club.','stripes','#7a4f8f',240,3,0)]
    feed=''.join(post2(t,*a) for a in P)
    closed=compB(t).replace('<a href="PhTop.dc.html"','<div onClick="{{open}}"',1); closed=closed.replace('What’s on your mind?</a>','What’s on your mind?</div>',1); closed=re.sub(r'<a href="[^"]*"','<span',closed).replace('</a>','</span>')
    card=re.sub(r'<a href="[^"]*"','<span',writecard(t,True,'onClick="{{close}}"')).replace('</a>','</span>')
    hd_=headw(t) if wide else head2(t,False)
    inner=f'<div style="width: {cw}px; margin: {-shift+14}px auto 0; padding-bottom: 160px; display: flex; flex-direction: column; gap: 24px"><div style="display: {{{{dc}}}}">{closed}</div><div style="display: {{{{di}}}}">{card}</div>{latest(t)}<div style="display: flex; flex-direction: column; gap: 14px">{hd(t,"Posts from people you’ve met","Around the world")}{feed}</div></div>'
    kb=f'<div class="mv" style="position: absolute; left: 0; right: 0; bottom: 0; height: 0; transform: {{{{kt}}}}; z-index: 8">{kbd(W,330 if wide else 276)}</div>' if W<1000 else ''
    body_=f'<div onScroll="{{{{sc}}}}" tabindex="0" aria-label="Posts" style="position: absolute; inset: 0; overflow-y: auto; scrollbar-width: none"><div style="padding-top: 12px">{hd_}{inner}</div></div>'
    tools=(barw(t,TOOLS,'New post','Posts','50%' if W>1000 else '446px') if wide else floats(t,TOOLS,'New post')+nav2(t,'Posts',False)).replace('<button aria-label="New post"','<button onClick="{{plus}}" aria-label="New post"',1)
    ov=f'<div onClick="{{{{close}}}}" class="mo" style="position: absolute; inset: 0; background: rgba(8,5,3,.6); opacity: {{{{oo}}}}; pointer-events: {{{{oe}}}}; z-index: 6"></div><div class="mv" style="position: absolute; left: 50%; margin-left: -{cw//2}px; width: {cw}px; top: 16px; transform: {{{{ot}}}}; z-index: 7; border-radius: 28px; box-shadow: 0 20px 60px rgba(0,0,0,.6)">{card}</div>'
    page(name,title,t,body_,h=H,w=W,over=fade(t,150)+tools+ov+kb)
    f=OUT+name+'.dc.html'; h=open(f).read()
    h=h.replace('</style>\n</helmet>','.mv{transition:transform .42s cubic-bezier(.22,1,.36,1)}\n.mo{transition:opacity .3s}\n@media (prefers-reduced-motion: reduce){.mv,.mo{transition:none}}\n</style>\n</helmet>')
    js="""class Component extends DCLogic {
constructor(props) { super(props); this.state = { m: '%s' }; this.y = %d; }
renderVals() {
const m = this.state.m;
return { dc: m === 'in' ? 'none' : 'block', di: m === 'in' ? 'block' : 'none', oo: m === 'over' ? '1' : '0', oe: m === 'over' ? 'auto' : 'none', ot: m === 'over' ? 'translateY(0px)' : 'translateY(-620px)', kt: m ? 'translateY(0px)' : 'translateY(360px)',
sc: (e) => { this.y = %d + e.currentTarget.scrollTop; if (this.state.m === 'in' && this.y > 260) this.setState({ m: '' }); },
open: () => this.setState({ m: 'in' }), close: () => this.setState({ m: '' }), plus: () => this.setState({ m: this.y < 90 ? 'in' : 'over' }) };
}
}"""%(mode,shift,shift)
    n=re.sub(r'class Component extends DCLogic \{.*?\n\}\n(?=</script>)',lambda m_:js+'\n',h,flags=re.S); assert n!=h; open(f,'w').write(n)
for d_,W,H in(('Ph',390,844),('Pad',820,1180),('Mac',1440,900)):
    plusplay(d_+'Play','Play: scroll, then press plus',W,H); plusplay(d_+'Top','Plus at the top: the box opens',W,H,'in'); plusplay(d_+'Over','Plus further down: the box comes from the top',W,H,'over',560)
