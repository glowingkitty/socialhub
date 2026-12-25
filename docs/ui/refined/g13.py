def vnote(d,x=False): return f'<div style="margin-top: 8px; width: fit-content; display: flex; align-items: center; gap: 11px; padding: 5px 15px 5px 5px; border-radius: 24px; background: {t["st"]}"><button aria-label="Play the voice message" style="width: 38px; height: 38px; border: 0; padding: 0; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center">{ic("play",18,fill="currentColor")}</button>{wave(15,22,3,3)}<span style="font-size: 13px; color: {t["mu"]}">{d}</span>'+(f'<button aria-label="Remove the audio, keep the text" style="width: 38px; height: 38px; margin-right: -10px; border: 0; padding: 0; border-radius: 50%; background: transparent; color: {t["ac"]}; display: flex; align-items: center; justify-content: center">{ic("x",20,w=2.6)}</button>' if x else '')+'</div>'
VC=[0]
def cwrite(audio): return f'<div style="background: {t["st"]}; border-radius: 26px; padding: 14px 8px 8px 18px; display: flex; flex-direction: column; gap: 6px"><div style="font-size: 16px; line-height: 1.45; padding-right: 10px">I love the cup page. Can I bring my own prompts on Sunday?</div><div style="display: flex; align-items: center; gap: 8px"><div style="flex: 1; margin-left: -8px">'+(vnote('0:06',True).replace('margin-top: 8px; ','').replace(f'background: {t["st"]}',f'background: {t["bg"]}') if audio else '')+f'</div>{rnd(t,"mic","Say more",44,"transparent",t["ac"])}{rnd(t,"send","Send comment",48,t["ac"],t["on"])}</div></div>'
def hsec(h_,i,x): return f'<div style="display: flex; flex-direction: column; gap: 12px; padding-bottom: 10px">{hd(t,"",h_,i)}{x}</div>'
FC['inkandtea']='#7a4f8f'
# ---------- projects
def sketchart(h): return f'<svg role="img" aria-label="Project picture: a sketchbook" viewBox="0 0 640 320" preserveAspectRatio="xMidYMid slice" width="100%" height="{h}" style="display: block"><rect width="640" height="320" fill="#6d56a8"></rect><path d="M0 250C140 210 260 280 400 240S580 220 640 240V320H0Z" fill="#574291"></path><g transform="rotate(-6 300 170)"><rect x="180" y="52" width="230" height="226" rx="16" fill="#fff3e4"></rect><path d="M240 116H342V176C342 206 322 222 291 222S240 206 240 176ZM342 132H360C384 132 384 176 360 176H342" fill="none" stroke="#574291" stroke-width="9" stroke-linejoin="round"></path><path d="M268 98Q258 84 268 70M302 98Q292 84 302 70" fill="none" stroke="#f08a6b" stroke-width="7" stroke-linecap="round"></path><path d="M226 246H366" stroke="#f2c14e" stroke-width="8" stroke-linecap="round"></path></g><g transform="rotate(32 470 160)"><rect x="452" y="50" width="34" height="170" fill="#f2c14e"></rect><path d="M452 220H486L469 262Z" fill="#ffe3c2"></path><path d="M462 244H476L469 262Z" fill="#2b1b4d"></path><rect x="452" y="34" width="34" height="24" rx="8" fill="#ff8fa3"></rect></g></svg>'
def heartn(n,on=False): return f'<span style="display: flex; align-items: center; gap: 6px; font-size: 15px; font-weight: 600; color: {t["ac"] if on else t["ink"]}">{ic("heart",20,fill="currentColor" if on else "none")}{n}</span>'
def prcard(art_,title,meta,ns,wh,l,c,h=150): return f'<a href="PhProj.dc.html" style="display: block; background: {t["sf"]}; border-radius: 24px; overflow: hidden; color: {t["ink"]}; text-decoration: none">{art_(h)}<div style="padding: 14px 16px 14px; display: flex; flex-direction: column; gap: 12px"><div>{tx(title,17,600)}{tx(meta,14,400,t["mu"])}</div><div style="display: flex; align-items: center; gap: 18px; height: 28px">{who(t,ns,wh)}{heartn(l,l==12)}<span style="display: flex; align-items: center; gap: 6px; font-size: 15px; font-weight: 600">{ic("message-circle",20)}{c}</span></div></div></a>'
PRS=lambda wide: two(wide,prcard(sketchart,'An open sketchbook','8 posts',['Lena','Marco','Amina'],'Lena +2',12,4),prcard(lambda h: fb('Outdoors',h),'Balcony seed library','5 posts',['Lena'],'Lena',7,2))
def prpost(n,when,x,art_,l,c,h=190):
    global cover
    o_=cover; cover=lambda *a,**k: f'<div style="height: {h+30}px; overflow: hidden">{art_(h+30)}</div>'
    try: return post2(t,n,when,x,'grid','#6b56a0',h,l,c)
    finally: cover=o_
def project(w,wide,bg,own=False):
    CW[0]=w; pw=min(w-32,440); ph_=pw//2
    dtp=f'<div style="align-self: center; padding: 5px 6px 5px 5px; border-radius: 28px; background: rgba(16,14,14,.45); display: flex; align-items: center; gap: 11px"><a href="PhPerson.dc.html" style="display: flex; align-items: center; gap: 11px; color: {t["ink"]}; white-space: nowrap; text-decoration: none">{faces(["Lena","Marco","Amina"],{"sf":"#4a3a72"},42)}<span style="font-size: 15px; font-weight: 600">Lena +2</span></a><button aria-pressed="false" style="height: 42px; padding: 0 16px 0 12px; border: 0; border-radius: 21px; background: {t["as_"]}; color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 7px"><span style="color: {t["ac"]}; display: flex">{ic("bell",18)}</span>Follow</button></div>'
    hdr=f'<div style="display: flex; justify-content: center"><div style="width: {pw}px; height: {ph_}px; border-radius: 32px; overflow: hidden; box-shadow: 0 18px 50px rgba(0,0,0,.45)">{sketchart(ph_)}</div></div><h1 style="margin: 0; font-size: 28px; line-height: 36px; font-weight: 600; text-align: center">An open sketchbook</h1>{dtp}'+trio(ttile('heart','Like'),'Comment','message-circle',ttile('share-2','Share','currentColor'),'currentColor')
    if own: hdr=hdr[:hdr.index(trio(ttile('heart','Like'),'Comment','message-circle',ttile('share-2','Share','currentColor'),'currentColor'))]+trio(ttile('pencil','Edit project'),'Post','plus',ttile('share-2','Share','currentColor')); hdr=re.sub(r'<button aria-pressed="false" style="height: 42px.*?Follow</button>',lambda m: f'<span aria-label="24 followers" style="height: 42px; padding: 0 14px 0 10px; border-radius: 21px; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 7px"><span style="color: {t["ac"]}; display: flex">{ic("bell",18)}</span>24</span>',hdr)
    posts=prpost('Lena','Oct 22','A page from today’s sketchbook. Some days it’s enough to draw the same cup three times.',sketchart,9,2)+prpost('Marco','Oct 18','My first try with coloured pencils.',lambda h: fb('Learning',h),6,1)
    if wide and w>700: posts=f'<div style="width: 100%; max-width: 560px; align-self: center; display: flex; flex-direction: column; gap: 16px">{posts}</div>'
    lk_=lambda i,a,b: f'<a href="#" style="background: {t["sf"]}; border-radius: 22px; padding: 10px 16px 10px 10px; display: flex; align-items: center; gap: 13px; color: {t["ink"]}; text-decoration: none"><span style="width: 44px; height: 44px; border-radius: 50%; background: {t["as_"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center">{ic(i,21)}</span><span style="flex: 1"><span style="display: block; font-size: 15px; font-weight: 600">{a}</span><span style="display: block; font-size: 13px; color: {t["mu"]}">{b}</span></span>{ic("external-link",18,t["ac"])}</a>'
    about=aboutsec('Small drawing prompts and an open table. A community collection of drawings made together, one Sunday at a time.',('palette','Art'),('users','Community'))+hsec('Links','link',lk_('link','Prompts of the month','sketchbook.example').replace(ic('link',21),ic('globe',21)))+hsec('Made here','map-pin',spcard('Learning','The Open Studio','1.8 km').replace('max-width: 420px','max-width: none').replace('rgba(16,14,14,.5)',t['sf']))
    coms=com('Christopher','I’ve seen your project, looks really cool! Can I bring my own prompts?','2 h')+com('Lena','Please do, the more the better.'+vnote('0:06'),'1 h')+com('inkandtea','The cup page is my favourite.','1 h').replace('>inkandtea</b>','>@inkandtea</b>')
    s,js=sections(['Posts','About','Comments','Contributors','Events'],[posts,about,f'<div style="display: flex; flex-direction: column; gap: 20px">{cwrite(VC[0]==1) if VC[0] else cinput()}{coms}</div>',sq(wide,('Lena','Started it'),('Marco',''),('Amina','Invited' if own else '')),two(wide,evE(t,0,140))],w,wide)
    return f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 620px; background: linear-gradient(to bottom, #6d56a8, #4a3a72 32%, {bg})"></div>'+hwrap(hdr,w,wide,78)+s,js
for i_,n_ in enumerate(('','About','Comments','People','Events')):
    ST[0]=str(i_); H_={0:1330,1:1240,2:1010,3:1090,4:950}[i_]
    x,js=project(390,False,t['bg']); page('PhProj'+n_,'iPhone, project',t,x+topb('Lena'),h=H_,over=navb('People',False)); setjs('PhProj'+n_,js)
    x,js=project(820,True,t['bg']); page('PadProj'+n_,'iPad, project',t,x+topb('Lena'),h=1180,w=820,over=navb('People',True)); setjs('PadProj'+n_,js)
    x,js=project(1024,True,BG2); macpane('MacProj'+n_,'Laptop, project','People',lperson(400),x,js,'',0 if i_==0 else 300)
ST[0]='0'
# mention a project in a chat
def refcard(): return f'<div style="align-self: flex-end; width: 270px; border-radius: 22px 22px 6px 22px; overflow: hidden; background: {t["as_"]}"><a href="PhProj.dc.html" style="display: block; color: {t["ink"]}; text-decoration: none">{sketchart(92)}<span style="display: flex; align-items: center; gap: 8px; padding: 10px 14px 0; font-size: 15px; font-weight: 600"><span style="color: {t["ac"]}; display: flex">{ic("folder-kanban",18)}</span>An open sketchbook</span></a><div style="padding: 6px 14px 10px; font-size: 15px; line-height: 1.45">I’ve seen your project, looks really cool!<div style="font-size: 12px; color: {t["mu"]}; text-align: right; margin-top: 2px">16:20</div></div></div>'
for d_ in('Ph','Pad','Mac'):
    h=open(OUT+d_+('Chat' if d_=='Ph' else 'Chats')+'.dc.html').read(); k=h.rindex('Saturday works. I’ll bring tea.'); i=h.rindex('<div style="align-self: flex-end',0,k); j=h.index('</div></div>',k)+12
    h=h[:i]+refcard()+h[j:]
    h=re.sub(r'<title>.*?</title>','<title>Mention a project</title>',h); open(OUT+d_+'ProjChat.dc.html','w').write(h)
# start a project
def cface(n): return f'<span style="position: relative; display: flex">{av(n,48)}<span aria-hidden="true" style="position: absolute; right: -3px; bottom: -3px; width: 20px; height: 20px; border-radius: 50%; background: #2b1f48; color: #ffffff; display: flex; align-items: center; justify-content: center">{ic("x",13,w=3)}</span></span>'
def newproj(w,edit=False):
    fld=lambda ph_,h_,fs,f_: f'<div style="min-height: {h_}px; box-sizing: border-box; border-radius: 24px; background: {gl()}; padding: 14px 18px; font-size: {fs}px; line-height: 1.45; font-weight: {600 if fs>16 else 400}; color: {t["ink"] if f_ else "#d3cfca"}">{ph_}</div>'
    pic=f'<div style="position: relative">{sketchart(150)}<button aria-label="Change the pictures" style="position: absolute; left: 14px; top: 14px; height: 44px; padding: 0 16px 0 13px; border: 0; border-radius: 22px; background: rgba(16,14,14,.6); color: #ffffff; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("camera",20,t["ac"])}3</button></div>'
    con=f'<div style="display: flex; align-items: center; gap: 12px; border-radius: 28px; background: {gl()}; padding: 8px 8px 8px 16px">{ic("users",21,t["ac"])}<span style="flex: 1; font-size: 15px; font-weight: 600">Contributors</span><span style="display: flex; gap: 8px">{cface("Lena")}{cface("Marco")}</span>{icb(t,"plus","Add contributors",48,"PhProjCon.dc.html")}</div>'
    bar=f'<div style="display: flex; align-items: center; justify-content: space-between"><div style="display: flex; gap: 10px">{icb(t,"link","Add a link",44)}{icb(t,"tag","Tags",44)}{plb(t,44,fb("Learning",44)).replace("S4PhSearch","PhProjSpace").replace("Place: xHain","Made here: The Open Studio")}</div>{aud(t,38,44)}</div>'
    end=pbtn('Create','check') if not edit else f'<div style="display: flex; justify-content: center; gap: 12px">{rnd(t,"trash-2","Delete project",56,gl(),t["ac"])}{pbtn("Save","check")}<span style="width: 56px"></span></div>'
    return S4(w,pic,'#6d56a8','#40336a','Edit project' if edit else 'New project','',fld('An open sketchbook',52,18,True)+fld('Small drawing prompts and an open table.' if edit else 'What is it about?',84,16,edit)+con+bar+end)
def ptile(n,sub,on): return f'<button aria-pressed="{str(on).lower()}" style="min-width: 0; border: 0; padding: 12px 4px 10px; border-radius: 24px; background: {t["as_"] if on else gl()}; color: {t["ink"]}; font-family: inherit; display: flex; flex-direction: column; align-items: center; gap: 7px"><span style="position: relative; display: flex">{av(n,64)}'+(f'<span style="position: absolute; right: -4px; bottom: -4px; width: 26px; height: 26px; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center">{ic("check",16,w=3.4)}</span>' if on else '')+f'</span><span style="font-size: 15px; font-weight: 600; max-width: 100%; {EL}">{n}</span></button>'
def pickcon(w):
    fld=f'<div style="height: 52px; border-radius: 26px; background: {gl()}; display: flex; align-items: center; gap: 11px; padding: 0 18px; font-size: 16px; color: #d3cfca">{ic("search",20,t["ac"])}People you’ve met</div>'
    g=f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px">'+''.join(ptile(*a) for a in(('Lena','',True),('Marco','',True),('Amina','',False),('Christopher','',False),('Mira','',False),('Sofia','',False)))+'</div>'
    return S4(w,sketchart(120),'#6d56a8','#40336a','Contributors','They’re asked first',fld+g+pbtn('Ask 2','send'))
def askcon(w):
    who_=f'<div style="display: flex; justify-content: center"><span style="display: flex; align-items: center; gap: 11px; padding: 6px 18px 6px 6px; border-radius: 30px; background: {gl()}; font-size: 15px; font-weight: 600">{av("Lena",44)}Lena started it</span></div>'
    b=f'<div style="display: flex; justify-content: center; gap: 12px">{rnd(t,"x","No thanks",56,gl(),t["ac"])}{pbtn("Yes, I am","check")}<span style="width: 56px"></span></div>'
    return S4(w,sketchart(190),'#6d56a8','#40336a','Are you a contributor?','An open sketchbook',who_+b)
SHEETS=(('ProjNew','New project',lambda w: newproj(w)),('ProjEdit','Edit project',lambda w: newproj(w,True)),('ProjCon','Choose contributors',pickcon),('ProjAsk','Asked to be a contributor',askcon))
for sfx,ti_,fn_ in SHEETS:
    own_=sfx=='ProjEdit'
    for d_ in('Ph','Pad','Mac'):
        nm=d_+sfx
        if own_:
            if d_=='Ph': x,js=project(390,False,t['bg'],True); page(nm,ti_,t,x+topb('Profile'),over=navb('People',False)+fn_(False)); setjs(nm,js)
            elif d_=='Pad': x,js=project(820,True,t['bg'],True); page(nm,ti_,t,x+topb('Profile'),h=1180,w=820,over=navb('People',True)+fn_(True)); setjs(nm,js)
            else: x,js=project(1024,True,BG2,True); macpane(nm,ti_,'People',lperson(400),x,js,fn_(True))
        elif d_=='Ph': x,js=person(390,False,t['bg']); page(nm,ti_,t,x+topb('People'),over=navb('People',False)+fn_(False)); setjs(nm,js)
        else: ins('PadPersonOpen' if d_=='Pad' else 'MacPersonOpen',nm,ti_,fn_(True))
x,js=project(390,False,t['bg'],True); page('PhProjOwn','iPhone, your own project',t,x+topb('Profile'),h=1330,over=navb('People',False)); setjs('PhProjOwn',js)
x,js=project(820,True,t['bg'],True); page('PadProjOwn','iPad, your own project',t,x+topb('Profile'),h=1180,w=820,over=navb('People',True)); setjs('PadProjOwn',js)
x,js=project(1024,True,BG2,True); macpane('MacProjOwn','Laptop, your own project','People',lperson(400),x,js)
def pickspace(w):
    ok=f'<span style="color: {t["ac"]}; display: flex">{ic("check",22,w=3)}</span>'
    fld=f'<div style="height: 52px; border-radius: 26px; background: {gl()}; display: flex; align-items: center; gap: 11px; padding: 0 18px; font-size: 16px; color: #d3cfca">{ic("search",20,t["ac"])}Search spaces</div>'
    return S4(w,fb('Learning',150),'#8a6a1c','#4b3a16','Made here','',fld+col_(trow(fb('Learning',56),'The Open Studio','1.8 km',ok,True)+trow(fb('place',56),'xHain Hack &amp; Makespace','2.1 km')+trow(fb('Outdoors',56),'Neighbourhood Garden','3.4 km')+trow(fb('Tech',56),'Common Ground','4.0 km'))+pbtn('Save','check'))
for d_,s_ in(('Ph','PhPerson'),('Pad','PadPersonOpen'),('Mac','MacPersonOpen')):
    if d_=='Ph': x,js=person(390,False,t['bg']); page('PhProjSpace','Made here',t,x+topb('People'),over=navb('People',False)+pickspace(False)); setjs('PhProjSpace',js)
    else: ins(s_,d_+'ProjSpace','Made here',pickspace(True))

wpage('WProj','Watch, project',f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 260px; background: linear-gradient(to bottom, #6d56a8, #40336a 45%, #000000)"></div><div style="position: relative">{sketchart(112)}<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 40px; background: linear-gradient(to bottom, rgba(90,70,146,0), #58458f)"></div></div>{scr}{wbk}<div style="position: relative; padding: 4px 10px 0; display: flex; flex-direction: column; gap: 10px"><div style="text-align: center">{tx("An open sketchbook",18,600,"inherit","line-height: 1.25")}{tx("Lena and 2 others",14,400,"#d3cfca")}</div>{wtrio(wround("heart","Like"),"Comment","mic",wround("share-2","Share","currentColor")).replace("font-size: 14px","font-size: 13px").replace("gap: 4px","gap: 2px")}{wsec("Posts","About")}</div>',h=330)
ST[0]='1'; MORE[0]=True
x,js=person(390,False,t['bg']); page('SecPhMore','iPhone, more ways to reach her',t,x+topb('People'),h=1400,over=navb('People',False)); setjs('SecPhMore',js)
ST[0]='0'; MORE[0]=False

ST[0]='2'
for v_,sf_,ti_ in((1,'ProjVoice','voice comment'),(2,'ProjVoice2','audio removed')):
    VC[0]=v_
    x,js=project(390,False,t['bg']); page('Ph'+sf_,'iPhone, '+ti_,t,x+topb('Lena'),h=1120,over=navb('People',False)); setjs('Ph'+sf_,js)
    x,js=project(820,True,t['bg']); page('Pad'+sf_,'iPad, '+ti_,t,x+topb('Lena'),h=1180,w=820,over=navb('People',True)); setjs('Pad'+sf_,js)
    x,js=project(1024,True,BG2); macpane('Mac'+sf_,'Laptop, '+ti_,'People',lperson(400),x,js,'',300)
VC[0]=0; ST[0]='0'
# the start of every chat: the same card for where you met, then the encryption line as in the app
oldst=re.compile(r'<div style="display: (?:none|flex; flex-direction: column; align-items: center; gap: 8px; padding: 8px 0 12px; text-align: center)">(?:(?!End-to-end encrypted).)*?End-to-end encrypted</div></div>',re.S)
newst=f'<div style="display: flex; flex-direction: column; align-items: center; gap: 12px; padding: 8px 0 12px">{placepill("Outdoors","You met here in June 2025","Neighbourhood Garden",True)}<div style="display: flex; align-items: center; gap: 6px; font-size: 13px; color: {t["mu"]}">{ic("lock",14)}Post-quantum end-to-end encrypted</div></div>'
for f_ in sorted(os.listdir(OUT)):
    if f_.endswith('.html'):
        h=open(OUT+f_).read()
        if 'End-to-end encrypted' in h:
            n,c_=oldst.subn(lambda m:newst,h); open(OUT+f_,'w').write(n)
            if 'End-to-end encrypted' in n: print('left',f_,c_)
