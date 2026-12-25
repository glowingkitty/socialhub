# ---------- iPad upright: one thing at a time. Side by side only for iPad sideways and laptop.
for f_ in('PadPostsPerson','PadEventsChat'): os.remove(OUT+f_+'.dc.html')
LW,LH,LL=1180,820,340; RW=LW-LL-16
def chatfull(rw_,kind,bg,btn,up=0):
    cw=min(640,rw_-32); sd=(rw_-cw)//2; cb,co=capture(chat,t)
    hdr=cb[:cb.index('<main')]+'</div>'; hdr=re.sub(r'<a href="Chats.dc.html".*?</a>',lambda m:btn,hdr,count=1,flags=re.S).replace('padding: 0 16px 0 8px','padding: 0 16px')
    main=re.search(r'<main style="[^"]*">(.*?)</main>',cb,re.S)[1].replace('max-width: 286px','max-width: 420px')
    if kind=='Rec': co=recbar(28)
    bar=co.replace('left: 12px; right: 12px; bottom: 28px',f'left: {sd}px; right: {sd}px; bottom: {16+up}px')
    pop=''
    if kind in('Emoji','Stickers'): pop=f'<div role="dialog" aria-label="{kind}" style="position: absolute; right: {sd+56}px; bottom: {80+up}px; width: 420px; box-sizing: border-box; background: {t["st"]}; border-radius: 28px; padding: 14px 16px 16px; display: flex; flex-direction: column; gap: 16px; box-shadow: 0 10px 40px rgba(0,0,0,.5)">{pane2(kind,78,4,8)}</div>'
    return f'{hdr}<div style="position: absolute; left: {sd}px; right: {sd}px; bottom: {(150 if kind=="Rec" else 80)+up}px; display: flex; flex-direction: column; gap: 8px">{main}</div>{bar}{pop}'
CBK=f'<button style="height: 44px; padding: 0 16px 0 8px; border: 0; border-radius: 22px; background: {t["sf"]}; color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 4px"><span style="color: {t["ac"]}; display: flex">{ic("chevron-left",22,w=2.6)}</span>Chats</button>'
def chatlist():
    lb,_=capture(chats3,t,'x','x','C'); return re.sub(r'<header.*?</header>',lambda m:lhead(t),lb,count=1,flags=re.S)
for kind,n in(('Chats','chat open'),('Emoji','emoji'),('Stickers','stickers'),('Rec','recording')):
    page('Pad'+kind,'iPad, '+n,t,chatfull(820,kind,t['bg'],CBK,80),h=1180,w=820,over=navw(t,'Chats'))
    split(t,'Land'+kind,'iPad sideways, '+n,LW,LH,LL,'Chats',[("search","Search"),("funnel","Filter")],'New chat',chatlist(),chatfull(RW,kind,BG2,XB))
x,js=person(820,True,t['bg'])
for n,ti,ov in(('PadPersonOpen','person open',''),('PadRelation','how you know each other',REL(True)),('PadMet','edit where you met',metsheet(True))):
    page(n,'iPad, '+ti,t,x+topb('People'),h=1180,w=820,over=navb('People',True)+ov); setjs(n,js)
x,js=person(RW,True,BG2)
evl=leftof('Ev',340); spl=leftof('Sp',340)
for n,ti,tab,tl,lf,ex in(('LandPersonOpen','person open','People',T3,lperson(LL),''),('LandRelation','how you know each other','People',T3,lperson(LL),REL(True)),('LandMet','edit where you met','People',T3,lperson(LL),metsheet(True)),('LandPostsPerson','Posts with a profile open','Posts',TOOLS,f'<div style="padding-top: 14px">{lhead(t)}{pl}</div>','')):
    split(t,n,'iPad sideways, '+ti,LW,LH,LL,tab,tl,'New post' if tab=='Posts' else 'Add someone',lf,widepane(x,ex)); setjs(n,js)
split(t,'LandEventsChat','iPad sideways, Events with a chat open',LW,LH,LL,'Events',T3,'New event',evl,chatfull(RW,'Chats',BG2,XB))
for key,fn,v,tab,lf,ti in(('EvA',evpage,'A','Events',evl,'event open'),('EvW',evpage,'W','Events',evl,'event with a wide picture'),('EvM',evpage,'M','Events',evl,'event at a plain address'),('SpA',sppage,'A','Spaces',spl,'space open')):
    x,js=fn(v,820,True,t['bg']); page('Pad'+key,'iPad, '+ti,t,x+topb(tab),h=1180,w=820,over=navb(tab,True)); setjs('Pad'+key,js)
    x,js=fn(v,RW,True,BG2); split(t,'Land'+key,'iPad sideways, '+ti,LW,LH,LL,tab,T3,'New '+tab.lower()[:-1],lf,widepane(x)); setjs('Land'+key,js)

# phone chat: tabs stay visible
f=OUT+'PhChat.dc.html'; h=open(f).read(); h=h.replace('right: 16px; bottom: 88px','right: 16px; bottom: 164px').replace('left: 12px; right: 12px; bottom: 16px','left: 12px; right: 12px; bottom: 92px'); i=h.index('</div>\n</x-dc>'); open(f,'w').write(h[:i]+nav2(t,'Chats',False)+h[i:])
f=OUT+'PhRec.dc.html'; h=open(f).read(); h=h.replace('right: 16px; bottom: 184px','right: 16px; bottom: 260px').replace('left: 12px; right: 12px; bottom: 16px','left: 12px; right: 12px; bottom: 92px'); i=h.index('</div>\n</x-dc>'); open(f,'w').write(h[:i]+nav2(t,'Chats',False)+h[i:])
# sections with icons, two ways
SV[0]='top'
# watch: same page, same order
K=WK
def wround(i,l,fill='none',s=44): return rnd(K,i,l,s,K['st'],K['ac'],fill=fill)
def wtrio(a,label,icon,b,fill='none'): return f'<div style="display: flex; gap: 6px; align-items: center">{a}<button style="flex: 1; min-width: 0; height: 48px; border: 0; padding: 0; border-radius: 24px; background: {K["ac"]}; color: {K["on"]}; font-family: inherit; font-size: 14px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 4px">{ic(icon,15,fill=fill)}{label}</button>{b}</div>'
def wsec(a,b): return f'<div style="position: relative; height: 38px; overflow: hidden; font-size: 16px; font-weight: 600; white-space: nowrap"><div style="position: absolute; left: 0; right: 0; top: 6px; text-align: center; color: {K["ac"]}">{a}</div><div style="position: absolute; left: 152px; top: 6px">{b}</div><div style="position: absolute; left: 0; right: 0; bottom: 0; display: flex; justify-content: center"><span style="width: 44px; height: 3px; border-radius: 2px; background: {K["ac"]}"></span></div><div aria-hidden="true" style="position: absolute; right: 0; top: 0; bottom: 0; width: 34px; background: linear-gradient(to right, rgba(0,0,0,0), #000000)"></div></div>'
wpl=lambda k,a,b: f'<div style="background: {K["sf"]}; border-radius: 22px; padding: 6px; display: flex; align-items: center; gap: 9px"><span style="width: 44px; height: 44px; border-radius: 17px; overflow: hidden; flex: none">{fb(k,44)}</span><div style="min-width: 0">{tx(a,12,400,K["mu"],"line-height: 1.25")}{tx(b,14,600,"inherit","line-height: 1.2")}</div></div>'
cv=f'<div aria-hidden="true" style="position: absolute; left: -146px; top: -412px; width: 500px; height: 500px; border-radius: 50%; overflow: hidden">{cover("dots","#7d6434","width: 500px; height: 500px")}</div>'
gr='<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 6px">'+''.join(cover(a,b,'height: 91px; border-radius: 18px') for a,b in(('grid','#a63c68'),('stripes','#6b56a0'),('waves','#177a80'),('dots','#a3522f')))+'</div>'
wpage('WatchPerson','Watch, person open',cv+scr+wbk+f'<div style="position: relative; padding: 40px 10px 0; display: flex; flex-direction: column; gap: 10px"><div style="display: flex; flex-direction: column; align-items: center">{av("Lena",92,"#000000")}<div style="font-size: 22px; line-height: 28px; font-weight: 600; margin-top: 4px">Lena</div><div style="font-size: 15px; display: flex; align-items: center; gap: 5px"><span style="color: {K["ac"]}; display: flex">{ic("house",16,w=2.4)}</span>Hamburg</div></div>{wpl("Outdoors","Met June 2025","Neighbourhood Garden")}{wtrio(wround("phone","Call","currentColor"),"Message","message-circle",wround("heart","Close friend","currentColor"),"currentColor")}{wsec("Posts","About me")}{gr}</div>',h=590)
wpage('WatchSpace','Watch, space open',f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; top: 0; height: 270px; background: linear-gradient(to bottom, #3d6c8c, #2c4a60 50%, #000000)"></div><div style="position: relative">{fb("place",116)}<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 44px; background: linear-gradient(to bottom, rgba(50,88,114,0), #35607d)"></div></div>'+scr+wbk+f'<div style="position: relative; padding: 4px 10px 0; display: flex; flex-direction: column; gap: 10px"><div style="text-align: center">{tx("xHain Hack &amp; Makespace",18,600,"inherit","line-height: 1.25")}<div style="display: flex; justify-content: center; align-items: center; gap: 5px; font-size: 14px; margin-top: 3px">{ic("star",15,K["ac"],fill=K["ac"])}<b style="font-weight: 600">4.9</b> · 2.1 km</div></div><div style="background: rgba(16,14,14,.5); border-radius: 20px; padding: 8px 14px; text-align: center">{tx("Opens Monday",15,600)}{tx("19:00 – 22:00",14,400,"#d3cfca")}</div>{wtrio(wround("navigation","Navigate","currentColor"),"Save","bookmark",wround("share-2","Share","currentColor"))}{wsec("Events","About")}</div>',h=390)
