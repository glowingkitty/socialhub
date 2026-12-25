t=T2
XB=rnd(t,"x","Close",44,t["sf"])
def bbtn(t,l): return f'<div style="position: absolute; left: 16px; top: 16px">{XB}</div><div style="position: absolute; right: 16px; top: 16px">{rnd(t,"ellipsis","More",44,t["sf"])}</div>'
def rperson(rw_,ww):
    pb,_=capture(profile,t)
    pb=pb.replace('left: -105px; top: -400px; width: 600px; height: 600px',f'left: {rw_//2-700}px; top: -1130px; width: 1400px; height: 1400px').replace('width: 600px; height: 600px','width: 1400px; height: 1400px')
    pb=pb.replace('padding: 128px 16px 0',f'padding: 190px {(rw_-min(720,rw_-56))//2}px 0').replace('repeat(2, minmax(0, 1fr))','repeat(3, minmax(0, 1fr))')
    return re.sub(r'<a href="Main.dc.html" aria-label="Back to People".*?</a>',lambda m:XB,pb,count=1,flags=re.S)
def rchat():
    cb,co=capture(chat,t); cb=re.sub(r'<a href="Chats.dc.html".*?</a>',lambda m:XB,cb,count=1,flags=re.S).replace('padding: 0 16px 0 8px','padding: 0 16px')
    return cb.replace('max-width: 286px','max-width: 420px').replace("padding: 0 16px; display: flex; flex-direction: column; gap: 8px","padding: 0 32px; display: flex; flex-direction: column; gap: 8px"),co
def rechat(f):
    global panes
    h=open(OUT+f).read(); h=re.sub(r'<a href="Chats.dc.html" aria-label="Back to Chats".*?</a>',lambda m:XB,h,count=1,flags=re.S).replace('padding: 0 16px 0 8px','padding: 0 16px',1); open(OUT+f,'w').write(h)
for f in('PadChats.dc.html','MacChats.dc.html'): rechat(f)
SZ={'Pad':(820,1180,340),'Mac':(1440,900,400)}
for k,(W,H,lw) in SZ.items():
    nm={'Pad':'iPad','Mac':'Laptop'}[k]
    open_event(t,k+'EventOpen',nm+', event open',W,H,lw); open_space(t,k+'SpaceOpen',nm+', space open',W,H,lw); open_person(t,k+'PersonOpen',nm+', person open',W,H,lw)
    f=OUT+k+'PersonOpen.dc.html'; h=open(f).read(); h=re.sub(r'<a href="Main.dc.html" aria-label="Back to People".*?</a>',lambda m:XB,h,count=1,flags=re.S)
    if k=='Pad': h=h.replace('font-size: 21px; line-height: 26px; font-weight: 600">Wants to message you','font-size: 18px; line-height: 24px; font-weight: 600; white-space: nowrap">Wants to message you').replace('width: 200px; height: 224px','width: 172px; height: 224px')
    open(f,'w').write(h)
    # another section on the left, something else stays open on the right
    pl=postsbody(t,compB).replace('white-space: nowrap">What’s on','white-space: nowrap; overflow: hidden">What’s on')
    split(t,k+'PostsPerson',nm+', Posts with a profile open',W,H,lw,'Posts',TOOLS,'New post',f'<div style="padding-top: 14px">{lhead(t)}{pl}</div>',rperson(W-lw-16,W))
    left=f'{wmap(t,lw,220,["Drawing","Crafting","Garden"])}<div style="position: relative; padding-top: 14px">{lhead(t)}<main style="padding: 128px 16px 0; display: flex; flex-direction: column; gap: 22px">{sect(hd(t,"","You’re going","calendar-check"),evE(t,0,130))}{sect(hd(t,"Events nearby","Berlin","map-pin"),evE(t,1,130)+evE(t,2,130)+evE(t,3,130))}</main></div>'
    a,b=rchat(); split(t,k+'EventsChat',nm+', Events with a chat open',W,H,lw,'Events',T3,'New event',left,a,b)
# ---------- phone: opened event and space
def phone_open(name,title,pic,back,h1,sub,rows,foot):
    page(name,title,t,f'{pic}{bbtn(t,back).replace(XB,rnd(t,"chevron-left","Back to "+back,44,t["sf"]))}<main style="padding: 20px 16px 0; display: flex; flex-direction: column; gap: 20px"><div><h1 style="margin: 0; font-size: 26px; line-height: 33px; font-weight: 600">{h1}</h1>{sub}</div><div style="display: flex; flex-direction: column; gap: 10px">{rows[0]}</div>{rows[1]}</main>',over=f'<div style="position: absolute; left: 0; right: 0; bottom: 0; padding: 12px 16px 24px; background: {t["bg"]}; display: flex; gap: 12px">{foot}</div>')
phone_open('PhEvent','iPhone, event open',epic('sq',250),'Events','Neurodivergent Crafting Night','',(info(t,"calendar","Friday, October 23","18:00 to 21:00")+info(t,"map-pin","xHain Hack &amp; Makespace","Grünberger Straße 16, Berlin",rnd(t,"navigation","Navigate"))+info(t,"users","Christopher, Mira and Lena","are going · Amina is interested",faces(["Christopher","Mira","Lena"],{"sf":t["bg"]},30)),'<div style="font-size: 16px; line-height: 1.55">A relaxed evening of making things together. Bring a project, start something new, or finish something old.</div>'),rnd(t,"star","Interested",56)+pill(t,"Join event",None,"primary",56,True,None,16))
tabs3=f'<div style="display: flex; height: 48px; padding: 4px; box-sizing: border-box; border-radius: 24px; background: {t["sf"]}">'+''.join(f'<button style="flex: 1; border: 0; padding: 0; border-radius: 20px; background: {t["as_"] if i==0 else "transparent"}; color: {t["ac"] if i==0 else t["mu"]}; font-family: inherit; font-size: 14px; font-weight: {600 if i==0 else 500}">{n}</button>' for i,n in enumerate(['About','Events','People']))+'</div>'
phone_open('PhSpace','iPhone, space open',cover("dots","#a63c68","height: 230px"),'Spaces','xHain Hack &amp; Makespace',f'<div style="display: flex; align-items: center; gap: 6px; margin-top: 6px; font-size: 15px">{ic("star",18,t["ac"],fill=t["ac"])}<b style="font-weight: 600">4.9</b><span style="color: {t["mu"]}">· Makerspace · 2.1 km</span></div>',(info(t,"map-pin","Grünberger Straße 16","Berlin",rnd(t,"navigation","Navigate"))+info(t,"clock","Open evening","Monday, 19:00 to 22:00")+info(t,"users","Christopher and 2 others","were here",faces(["Christopher","Marco","Lena"],{"sf":t["bg"]},30)),tabs3+'<div style="font-size: 16px; line-height: 1.55">A space for curious people to build, repair, learn, and meet.</div>'),pill(t,"Save","bookmark","primary",56,True,None,16)+rnd(t,"share-2","Share",56))
profile(t,name='PhPerson',title='iPhone, person open'); chat_b,chat_o=capture(chat,t); page('PhChat','iPhone, chat open',t,chat_b,over=chat_o)
# ---------- opened post
def side_btn(i,n,l,c=None,fill='none'): return f'<button aria-label="{l}" style="width: 56px; height: 56px; border: 0; padding: 0; border-radius: 50%; background: rgba(28,20,16,.82); color: {c or "#ffffff"}; font-family: inherit; font-size: 12px; font-weight: 600; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 1px">{ic(i,23,fill=fill)}{n}</button>'
def cinput(): return f'<div style="display: flex; align-items: center; gap: 8px"><div style="flex: 1; min-width: 0; height: 48px; border-radius: 24px; background: {t["st"]}; display: flex; align-items: center; padding: 0 4px 0 16px"><span style="flex: 1; color: {t["mu"]}">Add a comment</span>{rnd(t,"sticker","Emoji and stickers",44,"transparent",t["mu"])}</div>{rnd(t,"mic","Record audio",48,t["ac"],t["on"])}</div>'
def com(n,x,w): return f'<div style="display: flex; gap: 12px">{av(n,40)}<div style="flex: 1; min-width: 0"><div style="display: flex; gap: 8px; align-items: baseline"><b style="font-weight: 600; font-size: 15px">{n}</b><span style="font-size: 13px; color: {t["mu"]}">{w}</span></div><div style="font-size: 15px; line-height: 1.45">{x}</div></div>{rnd(t,"heart","Like comment",40,"transparent",t["mu"])}</div>'
COMS=com('Lena','Already looking forward to the next one!','2 h')+com('Christopher','I still have your scissors, by the way.','1 h')
def cpanel(ex,rad): return f'<div role="dialog" aria-label="Comments" style="position: absolute; {ex}; box-sizing: border-box; background: {t["sf"]}; border-radius: {rad}; padding: 16px 16px 24px; display: flex; flex-direction: column; gap: 18px"><div style="display: flex; align-items: center; justify-content: space-between">{hd(t,"","Comments","message-circle")}{rnd(t,"x","Close comments",44)}</div>{COMS}<div style="margin-top: auto">{cinput()}</div></div>'
def postopen(name,title,W,H,comm):
    vw=W-436 if (comm and W>1000) else W
    ph={390:300,820:560,1440:H}[W]; ph=min(ph,H)
    if comm and W<1000: top_=90 if W==390 else 120
    else: top_=(H-ph)//2-(30 if W<1000 else 0)
    pw=vw if W<1000 else min(vw,1180); x=(vw-pw)//2
    bg='#0c2e30'
    capw=min(720,vw-(100 if W<1000 else 180)); cx=16 if W==390 else 32 if W==820 else (vw-capw)//2
    ab=lambda x_: f'<div style="position: absolute; {x_}'
    b=f'<div style="position: absolute; left: 0; top: 0; width: {vw}px; height: {H}px; background: linear-gradient(to bottom, #0a1a1b, {bg} 35%, {bg} 60%, #0a1213)"></div>'+ab(f'left: {x}px; top: {top_}px; width: {pw}px">')+cover('stripes','#177a80',f'height: {ph}px')+'</div>'
    b+=ab('left: 16px; top: 16px">')+rnd(t,"x","Close post",52,'rgba(28,20,16,.82)','#ffffff')+'</div>'+ab(f'left: {vw-68}px; top: 16px">')+rnd(t,"ellipsis","More about this post",52,'rgba(28,20,16,.82)','#ffffff')+'</div>'
    acts=side_btn('heart',4,'Like',t['ac'],'currentColor')+side_btn('message-circle',2,'Comments')+side_btn('share-2','','Share')
    if W>1000: acts=rnd(t,"chevron-up","Previous post",48,'rgba(28,20,16,.82)','#ffffff')+acts+rnd(t,"chevron-down","Next post",48,'rgba(28,20,16,.82)','#ffffff')
    if not(comm and W<1000):
        b+=ab(f'left: 0; bottom: 0; width: {vw}px; height: 260px; background: linear-gradient(to bottom, rgba(6,10,10,0), rgba(6,10,10,.92))"></div>')
        b+=ab(f'left: {cx}px; bottom: 28px; width: {capw}px; display: flex; flex-direction: column; gap: 14px; color: #ffffff">')+f'<div style="font-size: {16 if W==390 else 18}px; line-height: 1.5">A table full of half-finished ideas and really good company.</div><div style="display: flex; align-items: center; gap: 12px">{av("Marco",48)}<div>{tx("Marco",16,600)}<div style="display: flex; align-items: center; gap: 6px; font-size: 13px; color: #d9d3cd">{ic("users",14)}Oct 23 · xHain Hack &amp; Makespace</div></div></div></div>'
        b+=ab(f'left: {vw-72}px; {"bottom: 28px" if W<1000 else f"top: {(H-352)//2}px"}; width: 56px; display: flex; flex-direction: column; align-items: center; gap: 12px">')+acts+'</div>'
    if comm: b+=cpanel('right: 16px; top: 16px; bottom: 16px; width: 404px','32px') if W>1000 else cpanel(f'left: 0; right: 0; bottom: 0; height: {430 if W==390 else 460}px','32px 32px 0 0')
    page(name,title,t,b,h=H,w=W)
for k,W,H,nm in(('Ph',390,844,'iPhone'),('Pad',820,1180,'iPad'),('Mac',1440,900,'Laptop')):
    postopen(k+'Post',nm+', post open',W,H,0); postopen(k+'Comments',nm+', comments',W,H,1)
# ---------- emoji and stickers behind one button
EMO='😀 😂 🥰 😎 🤗 🤔 😴 🥳 👍 👋 🙏 💪 🎉 ❤️ 🔥 ✨ ☕ 🌱 🎨 🎸 🚲 🍕 🐈 🌞'.split()
def seg2(on,h=48,fs=16,bg=None): return f'<div role="tablist" style="display: flex; padding: 4px; border-radius: {h//2+4}px; background: {bg or t["bg"]}">'+''.join(f'<button role="tab" aria-selected="{str(n==on).lower()}" style="flex: 1; height: {h-8}px; border: 0; padding: 0; border-radius: {h//2}px; background: {t["as_"] if n==on else "transparent"}; color: {t["ac"] if n==on else t["mu"]}; font-family: inherit; font-size: {fs}px; font-weight: {600 if n==on else 500}; display: flex; align-items: center; justify-content: center; gap: 8px">{ic(i,fs+3) if fs>14 else ""}{n}</button>' for n,i in(('Emoji','smile'),('Stickers','sticker')))+'</div>'
def pane2(on,sz,cols,ecols):
    tabs,grid,_=spanel(t,sz,cols)
    if on=='Emoji':
        cat=lambda i,l,o: f'<button aria-label="{l}" aria-pressed="{str(o).lower()}" style="width: 44px; height: 44px; border: 0; padding: 0; border-radius: 16px; background: {t["as_"] if o else "transparent"}; color: {t["ac"] if o else t["mu"]}; display: flex; align-items: center; justify-content: center">{ic(i,22)}</button>'
        tabs='<div style="display: flex; justify-content: space-between; align-items: center">'+cat('history','Used often',1)+cat('smile','Smileys',0)+cat('leaf','Nature',0)+cat('pizza','Food',0)+cat('bike','Activities',0)+cat('lightbulb','Objects',0)+cat('search','Search emoji',0)+'</div>'
        n=ecols*4 if ecols<8 else ecols*3
        grid=f'<div>{tx("Used often",14,500,t["mu"],"margin-bottom: 6px")}<div style="display: grid; grid-template-columns: repeat({ecols}, minmax(0, 1fr))">'+''.join(f'<button style="height: 46px; border: 0; padding: 0; background: transparent; font-size: 30px; line-height: 46px">{e}</button>' for e in EMO[:n])+'</div></div>'
    return seg2(on)+tabs+grid
cht=chat_b[:chat_b.index('<main')]+'</div>'
msgs=lambda bt: f'<div style="position: absolute; left: 16px; right: 16px; top: 76px; bottom: {bt}px; overflow: hidden; display: flex; flex-direction: column; justify-content: flex-end; gap: 8px"><div style="align-self: flex-start; background: {t["sf"]}; border-radius: 20px 20px 20px 6px; padding: 10px 14px">Yes please. Saturday at the garden?</div><div style="align-self: flex-end; background: {t["as_"]}; border-radius: 20px 20px 6px 20px; padding: 10px 14px">Saturday works. I’ll bring tea.</div><div style="align-self: flex-start">{stk("sun",110)}</div></div>'
def addto(name,src,title,extra):
    h=open(OUT+src+'.dc.html').read(); h=re.sub(r'<title>.*?</title>',f'<title>{title}</title>',h); i=h.index('</div>\n</x-dc>'); open(OUT+name+'.dc.html','w').write(h[:i]+extra+h[i:])
for on,s in(('Emoji','Emoji'),('Stickers','Stickers')):
    bar=chat_o.replace('bottom: 28px','bottom: 392px').replace(ic('sticker',20),ic('keyboard',21,t['ac']))
    page('R2'+s,'iPhone, '+s.lower(),t,cht,over=msgs(456)+bar+f'<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 380px; box-sizing: border-box; background: {t["sf"]}; border-radius: 28px 28px 0 0; padding: 14px 16px 20px; display: flex; flex-direction: column; gap: 14px">{pane2(on,68,4,6)}</div>')
    for k,r_ in(('Pad',84),('Mac',84)):
        addto(k+s,k+'Chats',('iPad, ' if k=='Pad' else 'Laptop, ')+s.lower(),f'<div role="dialog" aria-label="{s}" style="position: absolute; right: {r_}px; bottom: 104px; width: {380 if k=="Pad" else 440}px; box-sizing: border-box; background: {t["st"]}; border-radius: 28px; padding: 14px 16px 16px; display: flex; flex-direction: column; gap: 16px; box-shadow: 0 10px 40px rgba(0,0,0,.5)">{pane2(on,82 if k=="Mac" else 72,4,8 if k=="Mac" else 7)}</div>')
    g=f'<div style="padding: 6px 8px 0; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); row-gap: 6px">{"".join(sbtn(k,"100%",56) for k in ["hi","heart","yay","sun","coffee","sprout","thanks","robot"])}</div>' if on=='Stickers' else f'<div style="padding: 6px 8px 0; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr))">'+''.join(f'<button style="height: 48px; border: 0; padding: 0; background: transparent; font-size: 32px; line-height: 48px">{e}</button>' for e in EMO[:16])+'</div>'
    wpage('Watch7b' if on=='Stickers' else 'Watch7e','Watch, '+s.lower(),wtop(wback('Amina'))+f'<div style="padding: 0 8px">{seg2(on,44,14,WK["sf"])}</div>'+g,h=300)
# ---------- recording with the words appearing live
WH=[14,26,40,22,52,34,60,28,46,18,38,56,24,42,16,30]
def wave(n,mx,w=4,g=4,c=None): return f'<div aria-hidden="true" style="height: {mx}px; display: flex; align-items: center; gap: {g}px">'+''.join(f'<span style="width: {w}px; height: {max(5,WH[i%16]*mx//60)}px; border-radius: 3px; background: {c or t["ac"]}"></span>' for i in range(n))+'</div>'
LIVE=lambda fs: f'<div style="font-size: {fs}px; line-height: 1.4; font-weight: 500">Saturday works. I’ll bring the tea and <span style="color: {t["ac"]}">maybe some cake</span><span aria-hidden="true" style="display: inline-block; width: 2px; height: {fs}px; margin-left: 3px; vertical-align: -2px; background: {t["ac"]}"></span></div>'
def recbar(n): return f'<div style="position: absolute; left: 12px; right: 12px; bottom: 28px; background: {t["sf"]}; border-radius: 32px; padding: 18px 12px 12px; display: flex; flex-direction: column; gap: 14px"><div style="padding: 0 8px">{LIVE(18)}</div><div style="display: flex; align-items: center; gap: 12px">{rnd(t,"x","Discard recording",56,t["st"])}<div style="flex: 1; min-width: 0; display: flex; align-items: center; justify-content: center; gap: 14px">{wave(n,36)}<b style="font-size: 17px; font-weight: 600">0:07</b></div>{rnd(t,"send","Send",56,t["ac"],t["on"])}</div></div>'
page('PhRec','iPhone, recording',t,chat_b,over=recbar(16))
for k,nm in(('Pad','iPad'),('Mac','Laptop')):
    h=open(OUT+k+'Chats.dc.html').read(); assert chat_o in h; open(OUT+k+'Rec.dc.html','w').write(re.sub(r'<title>.*?</title>',f'<title>{nm}, recording</title>',h.replace(chat_o,recbar(28 if k=='Pad' else 48))))
wpage('Watch7a','Watch, recording',f'<div style="padding: 38px 14px 0; display: flex; align-items: center; gap: 10px"><b style="font-size: 18px; font-weight: 600">0:07</b>{wave(15,26,5,4)}</div><div style="padding: 8px 14px 0">{LIVE(17)}</div><div style="position: absolute; left: 14px; right: 14px; bottom: 12px; display: flex; gap: 8px; align-items: center">{rnd(WK,"x","Discard",50,WK["st"],WK["ink"])}<button aria-label="Send" style="flex: 1; height: 54px; border: 0; padding: 0; border-radius: 27px; background: {WK["ac"]}; color: {WK["on"]}; display: flex; align-items: center; justify-content: center">{ic("send",27)}</button></div>')
# ---------- watch: the missing screens
def wb(i,x): return f'<div style="display: flex; align-items: center; gap: 8px; font-size: 15px">{ic(i,18,WK["ac"])}<span style="min-width: 0">{x}</span></div>'
wpage('WatchPerson','Watch, person open',wtop(wback('People'))+f'<div style="padding: 6px 10px 0; display: flex; flex-direction: column; align-items: center; gap: 8px; text-align: center">{av("Lena",92)}{tx("Lena",20,600)}{tx("Hamburg",15,400,WK["mu"])}</div><div style="padding: 10px 10px 0; display: flex; flex-direction: column; gap: 10px">{wb("map-pin","Met at Neighbourhood Garden")}<div style="display: flex; gap: 8px">{pill(WK,"Message","message-circle","primary",50,True,None,16)}{rnd(WK,"phone","Call",50,WK["st"],WK["ink"])}</div></div>',h=350)
def wsp(i):
    n,m,rt,w,ns,k,b,sv=SPC[i]
    return f'<div style="background: {WK["sf"]}; border-radius: 22px; overflow: hidden">{cover(k,b,"height: 84px")}<div style="padding: 9px 12px 11px">{tx(n,16,600,"inherit","line-height: 1.25")}<div style="display: flex; align-items: center; gap: 5px; font-size: 14px; color: {WK["mu"]}; margin-top: 3px">{ic("star",15,WK["ac"],fill=WK["ac"])}<b style="font-weight: 600; color: {WK["ink"]}">{rt}</b>· {m.split("· ")[1]}</div></div></div>'
wpage('WatchSpaces','Watch, Spaces',wtop(wpill('Spaces'))+wstack(whd('bookmark','','Saved')+wsp(0)+whd('map-pin','Spaces nearby','Berlin')+wsp(1)+wsp(2)+wsp(3)),h=820)
scr='<div style="position: absolute; left: 0; right: 0; top: 0; height: 64px; background: linear-gradient(to bottom, rgba(0,0,0,.8), rgba(0,0,0,0))"></div>'
wbk=f'<div style="position: absolute; left: 10px; top: 5px"><button aria-label="Back" style="width: 34px; height: 34px; border: 0; padding: 0; border-radius: 50%; background: rgba(0,0,0,.65); color: #ffffff; display: flex; align-items: center; justify-content: center">{ic("chevron-left",21,w=2.6)}</button></div>'
wpage('WatchSpace','Watch, space open',cover("dots","#a63c68","height: 118px")+scr+wbk+f'<div style="padding: 10px 10px 0; display: flex; flex-direction: column; gap: 9px">{tx("xHain Hack &amp; Makespace",17,600,"inherit","line-height: 1.25")}{wb("star","4.9 · 2.1 km")}{wb("clock","Monday, 19:00")}<div style="display: flex; gap: 8px">{pill(WK,"Navigate","navigation","primary",50,True,None,16)}{rnd(WK,"bookmark","Save",50,WK["st"],WK["ink"])}</div></div>',h=310)
wc=lambda n,x: f'<div style="display: flex; gap: 8px">{av(n,30)}<div style="flex: 1; min-width: 0">{tx(n,14,600,WK["mu"])}{tx(x,15,400)}</div></div>'
wpage('WatchPost','Watch, post open',cover("stripes","#177a80","height: 160px")+scr+wbk+f'<div style="padding: 10px 10px 0; display: flex; flex-direction: column; gap: 12px"><div style="display: flex; align-items: center; gap: 8px">{av("Marco",32)}<div>{tx("Marco",16,600,"inherit","line-height: 1.2")}{tx("Oct 23",13,400,WK["mu"],"line-height: 1.2")}</div></div>{tx("A table full of half-finished ideas and really good company.",16)}<div style="display: flex; justify-content: space-between">{pill(WK,"4","heart","state",46,False,None,16,"currentColor")}{pill(WK,"2","message-circle","quiet",46,False,None,16)}{rnd(WK,"share-2","Share",46,WK["st"],WK["ink"])}</div>{whd("message-circle","","Comments")}{wc("Lena","Already looking forward to the next one!")}{wc("Christopher","I still have your scissors, by the way.")}<div style="display: flex; gap: 8px; align-items: center">{rnd(WK,"keyboard","Type a comment",44,WK["st"],WK["ink"])}{rnd(WK,"sticker","Emoji and stickers",44,WK["st"],WK["ink"])}<button aria-label="Record a comment" style="flex: 1; height: 54px; border: 0; padding: 0; border-radius: 27px; background: {WK["ac"]}; color: {WK["on"]}; display: flex; align-items: center; justify-content: center">{ic("mic",27)}</button></div></div>',h=640)
f=OUT+'Watch5.dc.html'; h=open(f).read(); i=h.index('<div style="position: absolute; left: 10px; top: 8px">'); open(f,'w').write(h[:i]+scr+h[i:])
# ---------- share my profile, large
for k,(W,H,lw) in SZ.items():
    n,qr=realqr(560 if k=='Pad' else 600)
    page(k+'Connect',('iPad' if k=='Pad' else 'Laptop')+', share my profile',t,f'<div aria-hidden="true" style="position: absolute; left: {W//2-1000}px; top: {-1300 if k=="Pad" else -1420}px; width: 2000px; height: 2000px; border-radius: 50%; background: {t["as_"]}"></div><div style="position: absolute; left: 24px; top: 24px">{rnd(t,"x","Close",56,t["st"])}</div><div style="position: absolute; left: 0; right: 0; top: {170 if k=="Pad" else 36}px; display: flex; flex-direction: column; align-items: center; gap: 24px">'+(f'{av("Alex",120)}{tx("Alex",30,600)}' if k=='Pad' else f'<div style="display: flex; align-items: center; gap: 16px">{av("Alex",72)}{tx("Alex",28,600)}</div>')+f'<div style="background: #ffffff; padding: 14px; border-radius: 28px">{qr}</div>{pill(t,"Share invite link","share-2","primary",56,False,None,16)}</div>',h=H,w=W)
# ---------- swipe a request left or right
def swipe(name,src,start,title=None):
    h=open(OUT+src+'.dc.html').read()
    if title: h=re.sub(r'<title>.*?</title>',f'<title>{title}</title>',h)
    a='<div style="position: absolute; left: 0; right: 0; bottom: 0; display: flex">'; i=h.index(a); pre,post=h[:i],h[i+len(a):]
    post=re.sub(r'^<a href="Profile.dc.html"(.*?)</a>',lambda m:'<div'+m[1]+'</div>',post,count=1,flags=re.S)
    for x,y in(('aria-label="Mira"','aria-label="{{nm}}"'),('>M</span>','>{{ini}}</span>'),('background: #a3495f','background: {{bg}}'),('>Mira</span>','>{{nm}}</span>'),('>Met at Common Ground Café</span>','>{{met}}</span>'),('Hi! Our Sunday canal loop passes your street. Want to join us this week?','{{msg}}')):
        assert x in post,x; post=post.replace(x,y,1)
    bdg=lambda v,i,l,sd,c,o: f'<div aria-hidden="true" style="position: absolute; {sd}: 14px; top: 14px; opacity: {{{{{v}}}}}; height: 40px; padding: 0 14px 0 10px; border-radius: 20px; background: {c}; color: {o}; font-size: 15px; font-weight: 600; white-space: nowrap; display: flex; align-items: center; gap: 6px; z-index: 2">{ic(i,19)}{l}</div>'
    a2='<div class="{{mv}}" onPointerDown="{{down}}" onPointerMove="{{move}}" onPointerUp="{{up}}" onPointerCancel="{{up}}" style="position: absolute; left: 0; right: 0; bottom: 0; display: flex; transform: {{tf}}; opacity: {{op}}; touch-action: pan-y; user-select: none; cursor: grab; z-index: 3">'+bdg('re','reply','Reply','left',t['ac'],t['on'])+bdg('no','x','Not now','right',t['st'],t['ink'])
    pre=pre.replace('1 of 4','{{cnt}}',1); h=pre+a2+post
    h=h.replace('<button aria-label="Not now"','<button onClick="{{goNo}}" aria-label="Not now"',1).replace('<button aria-label="Reply"','<button onClick="{{goRe}}" aria-label="Reply"',1)
    h=h.replace('</style>\n</helmet>','.mv{transition:transform .32s cubic-bezier(.22,1,.36,1),opacity .28s}\n.dr{transition:none}\n@media (prefers-reduced-motion: reduce){.mv{transition:none}}\n</style>\n</helmet>')
    js="""class Component extends DCLogic {
constructor(props) { super(props); this.state = { i: 0, x: %s, m: 'mv', o: 1 }; this.x0 = null; }
renderVals() {
const P = [['Mira','#a3495f','Met at Common Ground Café','Hi! Our Sunday canal loop passes your street. Want to join us this week?'],['Sofia','#7a4f8f','Met at A Table for Everyone','I found the recipe you asked about!'],['Jonas','#40619a','Met at the climbing hall','Are you coming on Tuesday?'],['Amina','#4f7a48','Met at the Repair Café','Your lamp works again. Want to pick it up?']];
const s = this.state, p = P[s.i], x = s.x;
const fly = (d) => { this.setState({ x: d * 420, m: 'mv', o: 0 }); setTimeout(() => { this.setState({ i: (this.state.i + 1) %% 4, x: 0, m: 'dr', o: 1 }); }, 300); };
return {
nm: p[0], ini: p[0][0], bg: p[1], met: p[2], msg: p[3], cnt: (s.i + 1) + ' of 4', mv: s.m, op: String(s.o),
tf: 'translateX(' + Math.round(x) + 'px) rotate(' + (x / 16).toFixed(1) + 'deg)',
re: String(Math.max(0, Math.min(1, x / 60))), no: String(Math.max(0, Math.min(1, -x / 60))),
goNo: () => fly(-1), goRe: () => fly(1),
down: (e) => { this.x0 = e.clientX - this.state.x; try { e.currentTarget.setPointerCapture(e.pointerId); } catch (_) {} },
move: (e) => { if (this.x0 === null) return; this.setState({ x: e.clientX - this.x0, m: 'dr' }); },
up: () => { if (this.x0 === null) return; this.x0 = null; const v = this.state.x; if (v > 80) fly(1); else if (v < -80) fly(-1); else this.setState({ x: 0, m: 'mv' }); }
};
}
}"""%start
    assert re.search(r'class Component extends DCLogic \{.*?\n\}\n(?=</script>)',h,flags=re.S)
    h=re.sub(r'class Component extends DCLogic \{.*?\n\}\n(?=</script>)',lambda m:js+'\n',h,flags=re.S); open(OUT+name+'.dc.html','w').write(h)
for k,s in(('R2','R2People'),('Pad','PadPeople'),('Mac','MacPeople')): swipe(k+'Swipe',s,'74','Swiping a request')
for s in('R2People','PadPeople','MacPeople','PadPersonOpen','MacPersonOpen'): swipe(s,s,'0')
