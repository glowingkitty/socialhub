import os
HERE=os.environ['DS_HERE']; REPO=os.environ['DS_REPO']; LUCIDE=os.environ['DS_LUCIDE']; SIMPLE=os.environ['DS_SIMPLE']; WORK=os.environ['DS_WORK']
import json,re,os
src=open(HERE+'/gen.py').read().split("for f in os.listdir(OUT):")[0]
exec(src)
OUT=WORK+'/out2/project/'; os.makedirs(OUT,exist_ok=True)
for f in os.listdir(OUT): os.remove(OUT+f)
def P(i,**k): return dict(id=i,shade='rgba(0,0,0,.45)',**k)
PAL={
'Midnight':(P('d',bg='#0e1320',sf='#182033',st='#26314b',ink='#eef2fc',mu='#b3bdd3',ln='#34405e',ac='#ffb84d',as_='#40331f',on='#241703',map='#18202c',road='#2b3648'),P('l',bg='#f3f5fb',sf='#ffffff',st='#e2e7f3',ink='#1a2236',mu='#565f75',ln='#d3daea',ac='#945600',as_='#ffe8c4',on='#ffffff',map='#e6e9f0',road='#fff')),
'Forest':(P('d',bg='#0d1512',sf='#16231d',st='#23372d',ink='#eefaf2',mu='#a9c2b4',ln='#31493d',ac='#b7e36a',as_='#2c3f1d',on='#14200a',map='#17231f',road='#2a3b34'),P('l',bg='#f3f8f0',sf='#ffffff',st='#dfeada',ink='#1b2e22',mu='#546356',ln='#cfddc9',ac='#3d6b12',as_='#dcefc2',on='#ffffff',map='#e4ebe0',road='#fff')),
'Berry':(P('d',bg='#170f1a',sf='#251a2a',st='#39293f',ink='#fcf1fb',mu='#cdb6cf',ln='#4b3852',ac='#ff93b3',as_='#4f2138',on='#33091b',map='#221b28',road='#3a3042'),P('l',bg='#fdf5f8',sf='#ffffff',st='#f3e2e9',ink='#3a1f2e',mu='#73576a',ln='#e9d2dc',ac='#ae2154',as_='#fbdbe6',on='#ffffff',map='#f0e6ea',road='#fff')),
'Graphite':(P('d',bg='#101112',sf='#1c1e20',st='#2c2f32',ink='#f5f7f8',mu='#b6bcc1',ln='#3b4045',ac='#86d3ff',as_='#17394d',on='#04202f',map='#1b1f22',road='#30363b'),P('l',bg='#f4f5f6',sf='#ffffff',st='#e4e7e9',ink='#1a1d1f',mu='#586066',ln='#d5dadd',ac='#005f96',as_='#d3ebfa',on='#ffffff',map='#e7eaec',road='#fff'))}
R2={'People':'R2People','Posts':'R2Posts','Events':'R2Events','Spaces':'R2Spaces','Chats':'R2Chats'}
def nav2(t,on,links=True,cls='',ex=''):
    o=''
    for n in NAV:
        sel=n==on; c=t['ac'] if sel else t['mu']
        tag=f'a href="{R2[n]}.dc.html"' if links else 'button'
        o+=f'<{tag} style="flex: 1; height: 56px; border: 0; padding: 0; border-radius: 28px; background: {t["as_"] if sel else "transparent"}; color: {c}; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px; font-family: inherit; font-size: 12px; font-weight: {600 if sel else 500}; text-decoration: none; cursor: pointer">{nic(n,22,c)}{n}</{tag.split()[0]}>'
    return f'<nav aria-label="Main"{cls} style="position: absolute; left: 16px; right: 16px; bottom: 16px; height: 64px; box-sizing: border-box; padding: 4px; border-radius: 32px; background: {t["sf"]}; box-shadow: 0 4px 20px {t["shade"]}; display: flex{ex}">{o}</nav>'
def head2(t,links=True):
    a=lambda href,l,st,i: f'<a href="{href}" aria-label="{l}" style="{st}; text-decoration: none">{i}</a>' if links else f'<button aria-label="{l}" style="border: 0; padding: 0; font: inherit; {st}">{i}</button>'
    m=a('R2Settings.dc.html','Settings',f'width: 48px; height: 48px; border-radius: 50%; background: {t["st"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center',ic('ellipsis',26,w=3))
    s=a('R2Connect.dc.html','Share my profile',f'width: 72px; height: 44px; box-sizing: border-box; padding-left: 18px; margin-right: -14px; border-radius: 22px 0 0 22px; background: {t["st"]}; color: {t["ac"]}; display: flex; align-items: center',ic('share-2',21,w=2.2))
    p=f'<button aria-label="My profile" style="border: 0; padding: 0; background: transparent; position: relative">{av("Alex",60,t["bg"])}</button>'
    return f'<header style="height: 64px; padding: 0 12px 0 16px; display: flex; align-items: center; justify-content: space-between">{m}<div style="display: flex; align-items: center">{s}{p}</div></header>'
HI={'Wants to message you':'mail','In town now':'plane-landing','Berlin':'map-pin','Around the world':'globe'}
def hd(t,k,s,icon=None): return f'<div style="display: flex; align-items: center; gap: 12px"><span style="width: 44px; height: 44px; border-radius: 50%; background: {t["as_"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic(icon or HI[s],22)}</span><div style="min-width: 0">{tx(k,13,500,t["mu"]) if k else ""}<h2 style="margin: 0; font-size: 21px; line-height: 26px; font-weight: 600">{s}</h2></div></div>'
def cl(inner,gap=24): return f'<main style="padding-top: 12px; display: flex; flex-direction: column; gap: {gap}px">{inner}</main>'
def fl(t,tools,plus,href=None): return floats(t,tools,plus,href)
def fix(h):
    for k,v in {'Main.dc.html':'R2People.dc.html','Posts.dc.html':'R2Posts.dc.html','Events.dc.html':'R2Events.dc.html','Chats.dc.html':'R2Chats.dc.html'}.items(): h=re.sub(r'href="'+k.replace('.','\\.')+'"',f'href="{v}"',h)
    return h
T3=[('search','Search'),('map','Show map'),('funnel','Filter')]
TOOLS=[('search','Search'),('layout-grid','Show as grid'),('map','Show map'),('funnel','Filter')]
# composers
def fieldbtn(t,h,fs,ex=''): return f'<a href="NewPost.dc.html" style="flex: 1; min-width: 0; box-sizing: border-box; min-height: {h}px; padding: 0 16px; border-radius: 18px; background: {t["st"]}; border: 1.5px solid {t["mu"]}; color: {t["ink"]}; font-size: {fs}px; display: flex; align-items: center; text-decoration: none; {ex}">What’s on your mind?</a>'
def lab(t,i,l,hot=False): return f'<button style="flex: 1; border: 0; padding: 0; background: transparent; color: {t["ink"]}; font-family: inherit; font-size: 13px; font-weight: 500; display: flex; flex-direction: column; align-items: center; gap: 6px"><span style="width: 48px; height: 48px; border-radius: 50%; background: {t["ac"] if hot else t["as_"]}; color: {t["on"] if hot else t["ac"]}; display: flex; align-items: center; justify-content: center">{ic(i,22)}</span>{l}</button>'
def chip(t,i,l): return f'<button style="height: 44px; padding: 0 14px 0 12px; border: 0; border-radius: 22px; background: {t["st"]}; color: {t["ink"]}; font-family: inherit; font-size: 14px; font-weight: 500; display: flex; align-items: center; gap: 8px; white-space: nowrap">{ic(i,18,t["ac"])}{l}</button>'
def buf(t): return f'<div style="display: flex; align-items: center; gap: 8px; font-size: 13px; color: {t["mu"]}">{ic("share-2",15,t["ac"])}Also posting to Bluesky and Mastodon</div>'
def bubble(t,inner,ex=''): return f'<div style="flex: 1; min-width: 0; min-height: 52px; box-sizing: border-box; border-radius: 26px; background: {t["sf"]}; border: 1.5px solid {t["mu"]}; display: flex; align-items: center; padding: 0 4px 0 18px; {ex}">{inner}</div>'
def ghost(t,i,l,s=44): return rnd(t,i,l,s,'transparent',t['mu'])
def ask(t,fs=16): return f'<a href="R2PostsWrite.dc.html" style="flex: 1; min-width: 0; height: 48px; display: flex; align-items: center; color: {t["ink"]}; font-size: {fs}px; text-decoration: none; white-space: nowrap">What’s on your mind?</a>'
def bbar(t,right=None): return f'<div style="display: flex; align-items: flex-end; gap: 8px">{rnd(t,"plus","Add photo, file or project",52,t["st"],t["ac"])}{bubble(t,ask(t)+ghost(t,"camera","Camera"))}{right or rnd(t,"mic","Record audio",52,t["st"],t["ac"])}</div>'
ACC=[('B','#2b6fd6','glowingkitty.bsky.social','Bluesky'),('M','#5a4fc4','@glowingkitty','Mastodon')]
def accs(t,bare=False):
    rows=''.join(f'<button aria-pressed="true" aria-label="{p}, {n}" style="min-height: 48px; border: 0; padding: 0; background: transparent; color: {t["ink"]}; font-family: inherit; text-align: left; display: flex; align-items: center; gap: 12px"><span aria-hidden="true" style="width: 34px; height: 34px; border-radius: 50%; background: {c}; color: #ffffff; font-size: 16px; font-weight: 600; display: flex; align-items: center; justify-content: center; flex: none">{l}</span><span style="flex: 1; min-width: 0; font-size: 15px; font-weight: 500">{n}</span><span style="width: 26px; height: 26px; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center">{ic("check",16,w=3)}</span></button>' for l,c,n,p in ACC)
    return f'<div style="display: flex; flex-direction: column"><div style="font-size: 14px; color: {t["mu"]}; margin-bottom: 2px">Also posting via Buffer:</div>{rows}</div>'
def chips(t,clock=True): return f'<div style="display: flex; gap: 8px">{chip(t,"users","People I’ve met")}{chip(t,"map-pin","Place")}{rnd(t,"clock","Pick a day and time",44,t["st"],t["ac"]) if clock else ""}</div>'
def compA(t): return f'<div style="display: flex; flex-direction: column; gap: 12px">{bbar(t)}{chips(t)}<div style="padding: 0 4px">{accs(t)}</div></div>'
CP=HERE+'/icons/crosspost/'
NET=[('mastodon','Mastodon','#6364ff','@glowingkitty'),('bluesky','Bluesky','#1185fe','@glowingkitty.bsky.social')]
def brand(k,s_,c='#ffffff'):
    x=open(CP+k+'.svg').read(); x=x[x.index('<svg'):]; vb=re.search(r'viewBox="([^"]+)"',x)[1]; b=x[x.index('>')+1:x.rindex('</svg>')]; b=re.sub(r'<title>.*?</title>','',b); b=re.sub(r'fill="(?!none)[^"]*"',f'fill="{c}"',b)
    return f'<svg aria-hidden="true" viewBox="{vb}" width="{s_}" height="{s_}" fill="{c}" style="display: block">{b}</svg>'
def netb(t,s_=44): return ''.join(f'<a href="S4PhAccount.dc.html" aria-label="Also posting to {n}. Show the account" style="width: {s_}px; height: {s_}px; border-radius: 50%; background: {t["as_"]}; display: flex; align-items: center; justify-content: center; flex: none">{brand(k,round(s_*.5),t["ac"])}</a>' for k,n,c,u in NET)
def icb(t,i,l,s_=44,href=None): return rnd(t,i,l,s_,t['st'],t['ac'],href)
def mmap(t,s_): return f'<svg aria-hidden="true" viewBox="0 0 48 48" width="{s_}" height="{s_}" style="display: block"><rect width="48" height="48" fill="#24707a"></rect><g stroke="#4a9aa4" fill="none"><path d="M-4 34C12 24 20 34 32 24S44 12 54 14" stroke-width="5"></path><path d="M12 -4L18 52M-4 12H52M36 -4L38 52" stroke-width="2.500"></path></g><path d="M24 9c-6 0-10.500 4.500-10.500 10.300C13.500 27 24 36.500 24 36.500S34.500 27 34.500 19.300C34.500 13.500 30 9 24 9Z" fill="#f6b18e"></path><circle cx="24" cy="19.500" r="4" fill="#3a1606"></circle></svg>'
def plb(t,s_,pic=None): return f'<a href="S4PhSearch.dc.html" aria-label="Place: {"xHain" if pic else "Berlin"}. Change" style="width: {s_}px; height: {s_}px; border-radius: 50%; overflow: hidden; flex: none; display: block">{pic or mmap(t,s_)}</a>'
def aud(t,w_=38,h_=42): # who can see it: one tap, no pop-up
    c=lambda icn,l,on: f'<button aria-pressed="{str(bool(on)).lower()}" aria-label="{l}" style="width: {w_}px; height: {h_-6}px; border: 0; padding: 0; border-radius: {h_//2-3}px; background: {t["ac"] if on else "transparent"}; display: flex; align-items: center; justify-content: center; color: {t["on"] if on else t["mu"]}">{icn}</button>'
    return f'<div role="group" aria-label="Who can see it" style="display: flex; flex: none; padding: 3px; border-radius: {h_//2}px; background: {t["st"]}">{c(ic("heart",18,fill="currentColor"),"Close friends",0)}{c(nic("People",20,t["on"]),"People I’ve met",1)}{c(ic("globe",18),"Everyone",0)}</div>'
def compB(t):
    return f'<div style="background: {t["sf"]}; border-radius: 28px; padding: 6px 8px 8px"><a href="PhTop.dc.html" style="display: flex; align-items: center; height: 50px; padding: 0 12px; color: {t["ink"]}; font-size: 17px; text-decoration: none">What’s on your mind?</a><div style="display: flex; align-items: center; justify-content: space-between"><div style="display: flex; gap: 8px">{icb(t,"plus","Add something",42,"PhPlus.dc.html")}{icb(t,"mic","Speak",42)}</div><div style="display: flex; gap: 8px">{aud(t)}{plb(t,42)}</div></div></div>'
def compB2(t): # one line, everything else after the tap
    return f'<div style="display: flex; align-items: center; gap: 8px">{rnd(t,"plus","Add photo, file or project",48,t["st"],t["ac"])}<a href="PhWrite.dc.html" style="flex: 1; min-width: 0; height: 48px; box-sizing: border-box; padding: 0 6px 0 16px; border-radius: 26px; background: {t["sf"]}; color: {t["ink"]}; font-size: 16px; display: flex; align-items: center; text-decoration: none"><span style="flex: 1; white-space: nowrap; overflow: hidden">What’s on your mind?</span></a>{rnd(t,"camera","Camera",48,t["st"],t["ac"])}{rnd(t,"mic","Speak",48,t["ac"],t["on"])}</div>'
def compB3(t): # bar plus a row that fills the width
    c=lambda x,l,b: f'<button aria-label="{l}" style="flex: 1; height: 44px; border: 0; padding: 0; border-radius: 22px; background: {b}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center">{x}</button>'
    return f'<div style="display: flex; flex-direction: column; gap: 8px"><div style="display: flex; align-items: center; gap: 8px">{rnd(t,"plus","Add photo, file or project",52,t["st"],t["ac"])}<a href="PhWrite.dc.html" style="flex: 1; min-width: 0; height: 52px; box-sizing: border-box; padding: 0 4px 0 18px; border-radius: 26px; background: {t["sf"]}; color: {t["ink"]}; font-size: 16px; display: flex; align-items: center; justify-content: space-between; text-decoration: none; white-space: nowrap; overflow: hidden">What’s on your mind?<span style="color: {t["mu"]}; padding: 0 12px">{ic("camera",20)}</span></a>{rnd(t,"mic","Speak",52,t["ac"],t["on"])}</div><div style="display: flex; gap: 8px">{c(nic("People",22,t["ac"]),"Seen by people I’ve met",t["st"])}{c(ic("map-pin",21),"Place: Berlin",t["st"])}{"".join(c(brand(k,21),"Also posting to "+n,b) for k,n,b,u in NET)}</div></div>'
def compC(t): return ''
def act(t,i,l,n='',c=None,fill='none'): return f'<button aria-label="{l}" style="min-width: 48px; height: 48px; padding: 0 12px; border: 0; border-radius: 24px; background: transparent; color: {c or t["ink"]}; font: inherit; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic(i,23,fill=fill)}{n}</button>'
def post2(t,n,when,txt,k,b,h,l,c):
    return f'<article style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; display: flex; flex-direction: column; gap: 12px"><div style="display: flex; align-items: center; gap: 12px; padding: 12px 8px 0 14px">{av(n,48)}<div style="flex: 1; min-width: 0">{tx(n,16,600)}<div style="display: flex; align-items: center; gap: 6px; font-size: 13px; color: {t["mu"]}">{ic("users",14)}<span style="{EL}">{when}</span></div></div>{rnd(t,"ellipsis","More about this post",44,"transparent")}</div><div style="font-size: 16px; line-height: 1.5; padding: 0 16px">{txt}</div>{cover(k,b,f"height: {h+30}px")}<div style="display: flex; align-items: center; padding: 0 6px 6px; margin-top: -6px"><div style="flex: 0 0 64px">{act(t,"heart","Like",l,t["ac"],"currentColor")}</div><div style="flex: 1; display: flex; justify-content: center">{act(t,"message-circle","Comment",c)}</div><div style="flex: 0 0 64px; display: flex; justify-content: flex-end">{act(t,"share-2","Share")}</div></div></article>'
def latest(t): return f'<div style="display: flex; flex-direction: column; gap: 12px">{hd(t,"Yesterday, 20:19","Your latest post","pencil")}<a href="PhPost.dc.html" style="background: {t["sf"]}; border-radius: 22px; overflow: hidden; display: flex; align-items: center; height: 64px; color: {t["ink"]}; text-decoration: none"><div style="flex: 1; min-width: 0; padding: 0 16px"><div style="font-size: 15px; line-height: 20px; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden">I labelled the spare tools and left them on the shared workbench for the next project</div></div>{cover("grid","#6b56a0","width: 64px; height: 64px; flex: none")}</a></div>'
def postsbody(t,comp): return cl((pad(comp(t)) if comp(t) else "")+pad(latest(t),12)+pad(hd(t,'Posts from people you’ve met','Around the world')+post2(t,'Marco','Oct 23 · xHain Hack &amp; Makespace','A table full of half-finished ideas and really good company.','stripes','#177a80',210,4,2)+post2(t,'Lena','Oct 22 · Neighbourhood Garden','The last tomatoes of the year.','grid','#4f7a48',200,7,1),14))
def top(t,inner,links=True): return f'<div style="padding-top: 12px">{head2(t,links)}{inner}</div>'
def posts2(t,name,comp,title,links=True): page(name,title,t,top(t,postsbody(t,comp),links),over=(fade(t,250)+f'<div style="position: absolute; left: 16px; bottom: 156px">{floats(t,TOOLS,"x").split("<div style=",2)[2].join(["<div style=",""]).split("</div>")[0]}</div></div>'+f'<div style="position: absolute; left: 12px; right: 12px; bottom: 92px">{bbar(t)}</div>'+nav2(t,'Posts',links)) if comp is compC else fade(t)+fl(t,TOOLS,'New post','NewPost.dc.html' if links else None)+nav2(t,'Posts',links))
for n,c in(('R2Posts',compA),('R2PostsB',compB),('R2PostsC',compC)): posts2(D,n,c,'Posts')
for n,(d,l) in PAL.items(): posts2(d,'Color'+n,compA,n,False); posts2(l,'Color'+n+'Light',compA,n+' light',False)
def wsheet(t,name,title,buffer_block,top_y):
    txt='The big table at xHain is finally finished. Come by on Friday and try it out!'
    aud=f'<a href="R2PostsWho.dc.html" style="height: 44px; padding: 0 12px; border-radius: 22px; background: {t["st"]}; color: {t["ink"]}; font-size: 14px; font-weight: 500; display: flex; align-items: center; gap: 8px; white-space: nowrap; text-decoration: none">{ic("users",18,t["ac"])}People I’ve met{ic("chevron-down",15,t["mu"])}</a>'
    th=lambda k,b: f'<div style="position: relative; width: 76px; height: 76px">{cover(k,b,"width: 76px; height: 76px; border-radius: 14px")}<button aria-label="Remove picture" style="position: absolute; right: 4px; top: 4px; width: 26px; height: 26px; border: 0; padding: 0; border-radius: 50%; background: rgba(0,0,0,.65); color: #ffffff; display: flex; align-items: center; justify-content: center">{ic("x",15,w=3)}</button></div>'
    head=f'<div style="display: flex; align-items: center; gap: 8px">{rnd(t,"x","Close without posting",44,href="R2PostsB.dc.html")}{aud}<div style="flex: 1"></div>{pill(t,"Post",None,"primary",44,False,"R2PostsB.dc.html",16)}</div>'
    place=f'<div style="display: flex; align-items: center; gap: 6px; font-size: 14px; font-weight: 500; color: {t["ac"]}">{ic("map-pin",17)}xHain Hack &amp; Makespace</div>'
    tl=''.join(rnd(t,i,l,48,'transparent',t['ac']) for i,l in (('plus','Add file, project or event'),('image','Photo'),('camera','Camera'),('mic','Record audio'),('map-pin','Place'),('clock','Post later')))
    sh=f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,.66)"></div><div role="dialog" aria-label="Write a post" style="position: absolute; left: 0; right: 0; top: {top_y}px; bottom: 0; background: {t["sf"]}; border-radius: 32px 32px 0 0; overflow: hidden; display: flex; flex-direction: column"><div style="padding: 16px 16px 14px; display: flex; flex-direction: column; gap: 14px">{head}<div style="font-size: 18px; line-height: 1.45; padding: 0 4px">{txt}</div><div style="display: flex; gap: 8px; padding: 0 4px">{th("stripes","#177a80")}{th("grid","#a3522f")}</div><div style="padding: 0 4px">{place}</div></div><div style="flex: 1"></div><div style="padding: 0 20px 6px">{buffer_block}</div><div style="border-top: 1px solid {t["ln"]}; padding: 4px 12px; display: flex; justify-content: space-between">{tl}</div><div style="height: 290px; flex: none; background: {t["bg"]}; color: {t["mu"]}; font-size: 13px; display: flex; align-items: center; justify-content: center">Space for the keyboard</div></div>'
    page(name,title,t,top(t,postsbody(t,compB)),over=sh)
def writing(t):
    wsheet(t,'R2PostsWrite','Writing a post, version A',accs(t).replace('min-height: 48px','min-height: 42px'),34)
    ics=''.join(f'<span aria-hidden="true" style="width: 30px; height: 30px; border-radius: 50%; background: {c}; color: #ffffff; font-size: 14px; font-weight: 600; display: flex; align-items: center; justify-content: center">{l}</span>' for l,c,n,p in ACC)
    wsheet(t,'R2PostsWriteB','Writing a post, version B',f'<a href="R2PostsWrite.dc.html" style="min-height: 44px; color: {t["mu"]}; text-decoration: none; font-size: 14px; display: flex; align-items: center; gap: 8px">Also posting via Buffer:{ics}<span style="flex: 1"></span>{ic("chevron-down",20)}</a>',108)
writing(D)
def psheet(t,name,title,h2,icon,rows,h):
    sh=f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,.62)"></div><div role="dialog" aria-label="{h2}" style="position: absolute; left: 0; right: 0; bottom: 0; height: {h}px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px 32px 0 0; padding: 12px 16px 28px; display: flex; flex-direction: column; gap: 14px"><div aria-hidden="true" style="width: 40px; height: 4px; border-radius: 2px; background: {t["mu"]}; opacity: .5; align-self: center"></div>{hd(t,"",h2,icon)}<div style="display: flex; flex-direction: column; gap: 4px">{rows}</div><div style="margin-top: auto">{rnd(t,"x","Close",56,href="R2PostsB.dc.html")}</div></div>'
    page(name,title,t,top(t,postsbody(t,compB)),over=sh)
def late(t):
    e=ic("chevron-right",20,t["mu"])
    psheet(t,'R2PostsPlus','Plus: what can I post','Add to your post','plus',lrow(t,'image','Photo or video','',False,e)+lrow(t,'file-text','File','',False,e)+lrow(t,'folder-kanban','Project','',False,e)+lrow(t,'calendar','Event','',False,e)+lrow(t,'clock','Post later','Pick a day and time',False,e),520)
    psheet(t,'R2PostsWho','Who can see it','Who can see it?','users',lrow(t,'star','Close friends')+lrow(t,'users','People I’ve met','',True)+lrow(t,'globe','Everyone','Public, also outside SocialHub'),400)
def bigmap(t,h,cy,rad,city,ex=''):
    return f'<div style="position: relative; height: {h}px; overflow: hidden; background: {t["map"]}; {ex}"><svg aria-hidden="true" width="390" height="{h}" viewBox="0 0 390 {h}" preserveAspectRatio="xMidYMid slice" style="display: block"><g stroke="{t["road"]}" fill="none"><path d="M-10 {cy+50}C80 {cy+10} 130 {cy+80} 220 {cy+10}S340 {cy-60} 400 {cy-30}" stroke-width="14"></path><path d="M60 -10C95 {h//3} 70 {h//2} 110 {h+10}M196 -10L240 {h+10}M330 -10C296 {h//3} 335 {h//2} 312 {h+10}" stroke-width="7"></path><path d="M-10 {cy-70}H400M-10 {cy+100}H400" stroke-width="4"></path></g><circle cx="195" cy="{cy}" r="{rad}" fill="{t["ac"]}" fill-opacity=".2" stroke="{t["ac"]}" stroke-width="3"></circle></svg><div style="position: absolute; left: 0; right: 0; top: {cy-22}px; display: flex; justify-content: center"><span style="height: 44px; padding: 0 18px 0 12px; border-radius: 22px; background: {t["ac"]}; color: {t["on"]}; font-size: 17px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("map-pin",20)}{city}</span></div></div>'
def swt(t,on): return f'<span aria-hidden="true" style="width: 52px; height: 32px; border-radius: 16px; background: {t["ac"] if on else t["st"]}; display: flex; align-items: center; justify-content: {"flex-end" if on else "flex-start"}; padding: 0 4px; box-sizing: border-box; flex: none"><span style="width: 24px; height: 24px; border-radius: 50%; background: {t["on"] if on else t["mu"]}"></span></span>'
def lrow(t,i,a,b='',sel=False,end=''): return f'<button aria-pressed="{str(sel).lower()}" style="width: 100%; min-height: 60px; padding: 6px 12px; border: 0; border-radius: 20px; background: {t["as_"] if sel else "transparent"}; color: {t["ink"]}; font-family: inherit; text-align: left; display: flex; align-items: center; gap: 14px"><span style="width: 44px; height: 44px; border-radius: 50%; background: {t["st"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic(i,21)}</span><span style="flex: 1; min-width: 0"><span style="display: block; font-size: 16px; font-weight: 500">{a}</span>{f"<span style={chr(34)}display: block; font-size: 13px; color: {t[chr(109)+chr(117)]}{chr(34)}>{b}</span>" if b else ""}</span>{end or (ic("check",22,t["ac"],3) if sel else "")}</button>'
def lsearch(t,bg,i): return f'<div style="height: 52px; flex: none; border-radius: 26px; background: {bg}; color: {t["mu"]}; display: flex; align-items: center; gap: 12px; padding: 0 18px">{ic("search",20)}<label for="{i}" style="position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%)">Search a city</label><input id="{i}" placeholder="Search a city" style="flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: {t["ink"]}; font: inherit; font-size: 16px"></div>'
def lock(t,x): return f'<div style="display: flex; align-items: center; justify-content: center; gap: 8px; font-size: 13px; color: {t["mu"]}">{ic("lock",15,t["ac"])}{x}</div>'
def locA(t):
    sh=f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,.62)"></div><div role="dialog" aria-label="Where are you?" style="position: absolute; left: 0; right: 0; bottom: 0; height: 760px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px 32px 0 0; overflow: hidden; display: flex; flex-direction: column">{bigmap(t,232,120,74,"Berlin","flex: none")}<div style="flex: 1; padding: 18px 16px 28px; display: flex; flex-direction: column; gap: 14px"><h2 style="margin: 0; font-size: 22px; line-height: 28px; font-weight: 600">Where are you?</h2>{lsearch(t,t["bg"],"l1")}<div style="display: flex; flex-direction: column; gap: 2px">{lrow(t,"navigation","Use my location")}{lrow(t,"house","Berlin","Home",True)}{lrow(t,"history","Hamburg","Last week")}{lrow(t,"plane","Update when I travel","",False,swt(t,True))}</div><div style="margin-top: auto; display: flex; flex-direction: column; gap: 14px">{lock(t,"People you’ve met see the city, never the exact place")}<div style="display: flex; gap: 12px">{rnd(t,"x","Close",56,href="R2People.dc.html")}{pill(t,"Show me in Berlin",None,"primary",56,True,"R2People.dc.html",16)}</div></div></div></div>'
    page('R2WhereA','Where are you, version A',t,top(t,cl(pad(hd(t,'','Wants to message you')))),over=sh)
def locB(t):
    b=bigmap(t,844,300,120,'Berlin')+f'<div style="position: absolute; left: 16px; right: 16px; top: 16px; display: flex; gap: 10px">{rnd(t,"x","Close",52,t["sf"],href="R2People.dc.html")}<div style="flex: 1; min-width: 0">{lsearch(t,t["sf"],"l2")}</div></div>'
    b+=f'<div style="position: absolute; right: 16px; bottom: 312px">{rnd(t,"navigation","Use my location",56,t["sf"],t["ac"])}</div>'
    b+=f'<div style="position: absolute; left: 16px; right: 16px; bottom: 24px; background: {t["sf"]}; border-radius: 32px; padding: 18px 16px 16px; display: flex; flex-direction: column; gap: 14px; box-shadow: 0 6px 24px {t["shade"]}"><div style="text-align: center">{tx("People you’ve met see you in",14,400,t["mu"])}{tx("Berlin",28,600)}</div><div style="display: flex; gap: 8px; justify-content: center">{chip(t,"house","Home")}{chip(t,"history","Hamburg")}</div>{lrow(t,"plane","Update when I travel","",False,swt(t,True))}{pill(t,"Show me here","check","primary",56,False,"R2People.dc.html",16)}</div>'
    page('R2WhereB','Where are you, version B',t,b)
locB(D); late(D)
# people
def photo(t,n,b,sub,h=172,big=False):
    return f'<a href="Profile.dc.html" aria-label="{n}" style="position: relative; flex: 1; min-width: 0; height: {h}px; border-radius: 24px; overflow: hidden; background: {b}; display: block; color: #ffffff; text-decoration: none"><span aria-hidden="true" style="position: absolute; left: 0; right: 0; top: {34 if not big else 44}px; text-align: center; font-size: {64 if not big else 88}px; line-height: 1; font-weight: 600; color: rgba(255,255,255,.88)">{n[0]}</span><span style="position: absolute; left: 0; right: 0; bottom: 0; padding: 28px 14px 12px; background: linear-gradient(to bottom, rgba(0,0,0,0), rgba(0,0,0,.62))"><span style="display: block; font-size: {17 if not big else 20}px; font-weight: 600">{n}</span><span style="display: block; font-size: 13px">{sub}</span></span></a>'
def people2(t):
    loc=f'<a href="R2WhereB.dc.html" style="align-self: center; text-decoration: none; height: 44px; padding: 0 14px; border: 0; border-radius: 22px; background: {t["sf"]}; color: {t["ink"]}; font-family: inherit; font-size: 14px; font-weight: 500; display: flex; align-items: center; gap: 8px">{ic("map-pin",18,t["ac"])}Shown around Berlin{ic("chevron-down",16)}</a>'
    side=lambda i,l,b,c: f'<div style="width: 64px; display: flex; flex-direction: column; align-items: center; gap: 6px; font-size: 13px; font-weight: 500">{rnd(t,i,l,56,b,c)}{l}</div>'
    stack=f'<div style="display: flex; align-items: center; justify-content: space-between">{side("x","Not now",t["st"],t["ink"])}<div style="position: relative; width: 206px; height: 230px"><div style="position: absolute; left: 28px; right: 28px; top: 0; height: 60px; border-radius: 20px; background: #40619a; opacity: .55"></div><div style="position: absolute; left: 14px; right: 14px; top: 11px; height: 60px; border-radius: 22px; background: #7a4f8f; opacity: .8"></div><div style="position: absolute; left: 0; right: 0; bottom: 0; display: flex">{photo(t,"Mira","#a3495f","Met at Common Ground Café",206,True)}</div></div>{side("reply","Reply",t["ac"],t["on"])}</div>'
    msg=f'<div style="background: {t["sf"]}; border-radius: 20px; padding: 12px 16px; font-size: 15px; line-height: 1.45">Hi! Our Sunday canal loop passes your street. Want to join us this week?</div>'
    r=lambda *a: f'<div style="display: flex; gap: 12px">{"".join(a)}</div>'
    b=pad(loc+f'<div style="display: flex; justify-content: space-between; align-items: center">{hd(t,"","Wants to message you")}{tx("1 of 4",14,400,t["mu"])}</div>'+stack+msg,12)+pad(hd(t,'Visiting Berlin','In town now')+r(photo(t,'Lena','#4f7a48','Hamburg'),photo(t,'Amina','#4d5f9c','Lisbon')),12)+pad(hd(t,'New people nearby','Berlin')+r(photo(t,'Jonas','#8b6a2f',''),photo(t,'Sofia','#7a4f8f',''))+r(photo(t,'Christopher','#8a5468',''),photo(t,'Marco','#40619a','')),12)
    page('R2People','People',t,top(t,cl(b)),over=fade(t)+fl(t,T3,'Add someone','R2Connect.dc.html')+nav2(t,'People'))
    page('R2PeopleLong','People, whole page',t,top(t,cl(b)),h=1330)
people2(D)
def searchopen(t):
    pb=f'<div style="padding: 0 16px; display: flex; flex-direction: column; gap: 12px">{hd(t,"Results for","“Le”","search")}<div style="display: flex; gap: 12px">{photo(t,"Lena","#4f7a48","Hamburg")}{photo(t,"Leonie","#7a4f8f","")}</div><div style="display: flex; gap: 12px">{photo(t,"Leo","#40619a","")}<span style="flex: 1"></span></div></div>'
    bar=f'<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 366px; background: {t["bg"]}"><div style="padding: 12px 16px; display: flex; gap: 8px">{rnd(t,"x","Close search",52,t["st"],href="R2People.dc.html")}<div style="flex: 1; min-width: 0; height: 52px; box-sizing: border-box; border-radius: 26px; background: {t["sf"]}; border: 1.5px solid {t["ac"]}; display: flex; align-items: center; gap: 10px; padding: 0 16px; font-size: 17px"><span style="color: {t["ac"]}">{ic("search",20)}</span>Le</div>{rnd(t,"funnel","Filter",52,t["st"],t["ac"],"R2Filter.dc.html")}</div><div style="height: 290px; color: {t["mu"]}; background: {t["sf"]}; font-size: 13px; display: flex; align-items: center; justify-content: center">Space for the keyboard</div></div>'
    page('R2Search','Search is open',t,top(t,cl(pb)),over=bar)
def filtersheet(t):
    cp=lambda i,l,on=False: f'<button aria-pressed="{str(on).lower()}" style="height: 44px; padding: 0 16px 0 {14 if i else 16}px; border: 0; border-radius: 22px; background: {t["ac"] if on else t["st"]}; color: {t["on"] if on else t["ink"]}; font-family: inherit; font-size: 15px; font-weight: {600 if on else 500}; display: flex; align-items: center; gap: 8px">{ic(i,18,t["on"] if on else t["ac"]) if i else ""}{l}</button>'
    sc=lambda h,i,x: f'<section style="display: flex; flex-direction: column; gap: 10px"><h3 style="margin: 0; font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic(i,18,t["ac"])}{h}</h3>{x}</section>'
    wrap=lambda x: f'<div style="display: flex; flex-wrap: wrap; gap: 8px">{x}</div>'
    who_=wrap(cp('map-pin','Nearby',True)+cp('star','Close friends')+cp('users','People I’ve met')+cp('user-check','Following')+cp('sparkles','New people'))
    intr=wrap(''.join(cp('',x,x=='Climbing') for x in('Climbing','Community','Design','Outdoors','Baking','Art','Board games','Ceramics')))
    srt=lrow(t,'arrow-up-down','Nearby first','',False,ic('chevron-right',20,t['mu'])).replace('padding: 6px 12px','padding: 6px 0')
    sh=f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,.62)"></div><div role="dialog" aria-label="Filter" style="position: absolute; left: 0; right: 0; bottom: 0; height: 700px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px 32px 0 0; padding: 12px 16px 28px; display: flex; flex-direction: column; gap: 22px"><div aria-hidden="true" style="width: 40px; height: 4px; border-radius: 2px; background: {t["mu"]}; opacity: .5; align-self: center"></div>{hd(t,"","Filter","funnel")}{sc("Show","users",who_)}{sc("Interests","heart",intr)}{sc("Sort","arrow-up-down",srt)}<div style="margin-top: auto; display: flex; gap: 12px">{rnd(t,"x","Close",56,href="R2People.dc.html")}{pill(t,"Reset",None,"quiet",56,False,None,16)}{pill(t,"Show 24 people",None,"primary",56,True,"R2People.dc.html",16)}</div></div>'
    page('R2Filter','Filter with sorting',t,top(t,cl(pad(hd(t,'','Wants to message you')))),over=sh)
searchopen(D); filtersheet(D)
# events spaces chats: same content, today's header
def swap(fn_,name,tab):
    cap={}
    global page,head,nav
    op,oh,on=page,head,nav
    def pg(n,title,t,body,h=844,w=390,over=''): cap['x']=(title,t,body,over)
    page=pg; head=lambda t,n,s=None: head2(t); nav=lambda t,o: nav2(t,o)
    fn_(D); page,head,nav=op,oh,on
    title,t,body,over=cap['x']; page(name,title,t,body.replace('padding-top: 20px; display: flex','padding-top: 12px; display: flex',1),over=over)

def fullmap(t,h,pins):
    m=f'<div style="position: absolute; left: 0; right: 0; top: 0; height: {h}px; overflow: hidden; background: {t["map"]}"><svg aria-hidden="true" width="390" height="{h}" viewBox="0 0 390 250" preserveAspectRatio="xMidYMid slice" style="display: block"><g stroke="{t["road"]}" fill="none"><path d="M-10 190C80 150 130 210 220 150S340 90 400 110" stroke-width="13"></path><path d="M70 -10C95 70 80 170 110 260M190 -10L236 260M320 -10C296 80 330 170 312 260" stroke-width="7"></path><path d="M-10 96H400M-10 232H400" stroke-width="4"></path></g></svg>'
    for x,y,c in pins: m+=f'<button aria-label="{c}" style="position: absolute; left: {x}px; top: {y}px; height: 36px; padding: 0 12px 0 8px; border: 0; border-radius: 18px; background: {t["ac"]}; color: {t["on"]}; font-family: inherit; font-size: 13px; font-weight: 600; display: flex; align-items: center; gap: 6px; white-space: nowrap; box-shadow: 0 3px 10px {t["shade"]}">{ic("map-pin",17)}{c}</button>'
    return m+f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; bottom: 0; height: 40px; background: linear-gradient(to bottom, {t["bg"]}00, {t["bg"]})"></div></div>'
def dtile(t,m,d): return f'<div style="width: 60px; height: 64px; border-radius: 18px; background: {t["as_"]}; display: flex; flex-direction: column; align-items: center; justify-content: center; flex: none"><span style="font-size: 13px; line-height: 16px; font-weight: 600; color: {t["ac"]}">{m}</span><span style="font-size: 26px; line-height: 30px; font-weight: 600">{d}</span></div>'
def going(t,g): return pill(t,'Going','check','state',40,fs=14) if g else pill(t,'Join','calendar-plus','primary',40,fs=14)
EV=[('Sunday Drawing Circle','Oct','25','15:00 · The Open Studio',['Lena','Christopher'],'Lena +1','dots','#2f5f94',1),('Neurodivergent Crafting Night','Oct','23','18:00 · xHain',['Christopher','Mira','Lena'],'3 going','stripes','#a63c68',0),('An Afternoon in the Garden','Oct','24','14:00 · Neighbourhood Garden',['Amina'],'Amina','dots','#a3522f',0)]
def lk(t,x): return f'<a href="Event.dc.html" style="color: {t["ink"]}; text-decoration: none">{x}</a>'
def who(t,ns,w): return f'<div style="display: flex; align-items: center; gap: 8px; flex: 1; min-width: 0">{faces(ns,t,26)}{tx(w,13,400,t["mu"],EL)}</div>'
def evA(t,e): n,m,d,w,ns,wh,k,b,g=e; return f'<article style="background: {t["sf"]}; border-radius: 24px; overflow: hidden">{cover(k,b,"height: 132px")}<div style="padding: 12px; display: flex; gap: 12px; align-items: flex-start">{dtile(t,m,d)}<div style="flex: 1; min-width: 0">{tx(lk(t,n),17,600,"inherit","line-height: 1.3")}{tx(w,14,400,t["mu"],"margin-top: 2px")}</div></div><div style="padding: 0 12px 12px; display: flex; align-items: center; gap: 8px">{who(t,ns,wh)}{going(t,g)}</div></article>'
def evB(t,e): n,m,d,w,ns,wh,k,b,g=e; return f'<article style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; display: flex; min-height: 156px"><div style="flex: 1; min-width: 0; padding: 12px; display: flex; flex-direction: column; justify-content: space-between; gap: 10px"><div style="display: flex; gap: 12px">{dtile(t,m,d)}<div style="flex: 1; min-width: 0">{tx(lk(t,n),16,600,"inherit","line-height: 1.3")}</div></div>{tx(w,13,400,t["mu"])}<div style="display: flex; align-items: center; gap: 8px">{who(t,ns,wh)}{going(t,g)}</div></div>{cover(k,b,"width: 104px; flex: none")}</article>'
def evC(t,e): n,m,d,w,ns,wh,k,b,g=e; return f'<article style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; display: flex; min-height: 140px">{cover(k,b,"width: 140px; flex: none")}<div style="flex: 1; min-width: 0; padding: 12px; display: flex; flex-direction: column; justify-content: space-between; gap: 8px"><div>{tx(lk(t,n),16,600,"inherit","line-height: 1.3")}{tx(w,13,400,t["mu"],"margin-top: 2px")}</div><div style="display: flex; align-items: center; gap: 8px">{who(t,ns[:2],"")}{going(t,g)}</div></div></article>'
PINS=[(28,92,'Drawing'),(150,150,'Crafting'),(250,96,'Garden')]
def events3(t,name,title,f,h=844,bars=True):
    body=pad(hd(t,'','You’re going','calendar-check')+f(t,EV[0]),12)+pad(hd(t,'Events nearby','Berlin','map-pin')+f(t,EV[1])+f(t,EV[2]),12)
    if f is evC:
        def day(m,d,x): return f'<div style="display: flex; align-items: center; gap: 12px">{dtile(t,m,d)}<h2 style="margin: 0; font-size: 21px; font-weight: 600">{x}</h2></div>'
        body=pad(day('Oct','23','Friday')+evC(t,EV[1]),12)+pad(day('Oct','24','Saturday')+evC(t,EV[2]),12)+pad(day('Oct','25','Sunday')+evC(t,EV[0]),12)
    page(name,title,t,f'{fullmap(t,250,PINS)}<div style="position: relative; padding-top: 12px">{head2(t)}<main style="padding-top: 156px; display: flex; flex-direction: column; gap: 24px">{body}</main></div>',h=h,over=(fade(t)+fl(t,T3,'New event')+nav2(t,'Events')) if bars else '')
events3(D,'R2Events','Events, version A',evA,1230,False); events3(D,'R2EventsB','Events, version B',evB,1000,False); events3(D,'R2EventsC','Events, version C',evC,1000,False)
def spaces3(t):
    def sp(n,m,rt,w,ns,k,b,sv): return f'<article style="background: {t["sf"]}; border-radius: 24px; overflow: hidden; display: flex; min-height: 148px">{cover(k,b,"width: 148px; flex: none")}<div style="flex: 1; min-width: 0; padding: 12px 8px 6px 14px; display: flex; flex-direction: column; justify-content: space-between"><div>{tx(n,16,600,"inherit","line-height: 1.3")}{tx(m,13,400,t["mu"],"margin-top: 2px")}<div style="display: flex; align-items: center; gap: 5px; font-size: 14px; font-weight: 600; margin-top: 4px">{ic("star",16,t["ac"],fill=t["ac"])}{rt}</div></div><div style="display: flex; align-items: center">{who(t,ns,w)}{rnd(t,"bookmark","Saved" if sv else "Save",44,"transparent",t["ac"] if sv else t["mu"],fill="currentColor" if sv else "none")}</div></div></article>'
    b=pad(hd(t,'','Saved','bookmark')+sp('The Open Studio','Studio · 1.8 km','4.7','Lena',['Lena'],'grid','#3f7a4c',1),12)+pad(hd(t,'Spaces nearby','Berlin','map-pin')+sp('Common Ground Café','Café · 650 m','4.8','Mira',['Mira'],'dots','#6b56a0',0)+sp('Neighbourhood Garden','Garden · 1.2 km','4.9','Amina +1',['Amina','Sofia'],'grid','#5a5f9c',0)+sp('xHain Hack &amp; Makespace','Makerspace · 2.1 km','4.9','Christopher',['Christopher'],'dots','#a63c68',0),12)
    page('R2Spaces','Spaces',t,f'{fullmap(t,250,[(26,92,"Open Studio"),(140,152,"Common Ground"),(226,96,"xHain")])}<div style="position: relative; padding-top: 12px">{head2(t)}<main style="padding-top: 156px; display: flex; flex-direction: column; gap: 24px">{b}</main></div>',h=1130)
spaces3(D)
def chats3(t,name,title,v):
    def row(n,m,w,un=0,turn=False,href=None):
        hot=un or turn
        bd=f'<span style="min-width: 24px; height: 24px; box-sizing: border-box; padding: 0 7px; border-radius: 12px; background: {t["ac"]}; color: {t["on"]}; font-size: 13px; font-weight: 600; display: flex; align-items: center; justify-content: center">{un}</span>' if un else '<span style="height: 24px"></span>'
        yt=f'<div style="display: flex; align-items: center; gap: 6px; margin-top: 4px; font-size: 13px; font-weight: 600; color: {t["ac"]}">{ic("reply",16)}Your turn</div>'
        a=av(n,56,t['ac'] if (v=='A' and un) else None)
        extra=yt if (v=='B' and turn) else ''
        if v=='A' and turn: bd=f'<span style="color: {t["ac"]}; height: 24px; display: flex; align-items: center">{ic("reply",20)}</span>'
        i=f'{a}<div style="flex: 1; min-width: 0">{tx(n,16,600)}{tx(m,15,500 if hot else 400,t["ink"] if hot else t["mu"],EL)}{extra}</div><div style="display: flex; flex-direction: column; align-items: flex-end; gap: 4px; align-self: flex-start; padding-top: 4px">{tx(w,13,500 if un else 400,t["ac"] if un else t["mu"])}{bd}</div>'
        if v=='C' and turn: i=f'{a}<div style="flex: 1; min-width: 0">{tx(n,16,600)}{tx(m,15,500,t["ink"],"line-height: 1.35")}</div>{rnd(t,"reply","Reply to "+n,48,t["ac"],t["on"])}'
        bx=f'background: {t["as_"] if un else t["sf"]}; border-radius: 22px; padding: 12px' if (v=='B' and hot) or (v=='C' and turn) else 'padding: 8px 4px'
        st=f'display: flex; align-items: center; gap: 12px; {bx}; color: {t["ink"]}; text-decoration: none'
        return f'<a href="Chat.dc.html" style="{st}">{i}</a>'
    cat=card(t,f'<div style="display: flex; align-items: center; gap: 12px">{av("Sofia",52)}<div style="flex: 1; min-width: 0">{tx("Sofia",16,600)}{tx("Three weeks ago",13,400,t["mu"])}</div>{pill(t,"Say hi","hand","soft",44)}</div>')
    up=pad(hd(t,'','Time to catch up?','hand')+cat,10)
    c=row('Christopher','Perfect. I’ll save you a seat.','10:28',2); f=row('Friday Makers','I’ll bring an extension cord as well.','09:42',3); a=row('Amina','Are you still up for Saturday?','Yesterday',0,True); l=row('Lena','Such a lovely afternoon!','Yesterday'); j=row('Jonas','See you on Tuesday.','Wednesday')
    if v=='C': b=up+pad(hd(t,'','Your turn','reply')+a+row('Mira','Did you find the book in the end?','Tuesday',0,True),10)+pad(hd(t,'','This week','message-circle')+c+f+l,6)
    else: b=up+pad(hd(t,'','This week','message-circle')+c+f+a+l+j,8 if v=='B' else 4)
    page(name,title,t,top(t,cl(b)),over=fade(t)+fl(t,[('search','Search'),('funnel','Filter')],'New chat')+nav2(t,'Chats'))
for n,v in(('R2Chats','A'),('R2ChatsB','B'),('R2ChatsC','C')): chats3(D,n,'Chats, version '+v,v)

# settings
HUE={'you':'#8a5a2b','safe':'#2f6d72','app':'#6b4f96','help':'#4d6a35'}
def srow(t,i,l,v='',hue='you',href=None,last=False,sw=None):
    r=f'<span style="width: 40px; height: 40px; border-radius: 13px; background: {HUE[hue]}; color: #ffffff; display: flex; align-items: center; justify-content: center; flex: none">{ic(i,21)}</span><span style="flex: 1; min-width: 0; font-size: 16px; font-weight: 500">{l}</span>'
    if sw is None: r+=f'<span style="font-size: 14px; color: {t["mu"]}; white-space: nowrap">{v}</span>{ic("chevron-right",20,t["mu"])}'
    st=f'min-height: 60px; padding: 0 14px 0 12px; display: flex; align-items: center; gap: 14px; color: {t["ink"]}; text-decoration: none; width: 100%; box-sizing: border-box; border: 0; background: transparent; font-family: inherit; text-align: left'
    return f'<a href="{href}" style="{st}">{r}</a>' if href else f'<button style="{st}">{r}</button>'
def grp(t,h,rows): return f'<section style="display: flex; flex-direction: column; gap: 8px"><h2 style="margin: 0 4px; font-size: 14px; font-weight: 500; color: {t["mu"]}">{h}</h2><div style="background: {t["sf"]}; border-radius: 24px; padding: 4px 0">{rows}</div></section>'
def settings(t,name,h):
    L='Light' if t['id']=='l' else ''
    me=f'<a href="Profile{L}.dc.html" style="background: {t["as_"]}; border-radius: 28px; padding: 16px; display: flex; align-items: center; gap: 16px; color: {t["ink"]}; text-decoration: none">{av("Alex",72)}<div style="flex: 1; min-width: 0">{tx("Alex",22,600)}{tx("@alex",14,400,t["mu"])}<div style="margin-top: 6px; display: inline-flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 600; color: {t["ac"]}">{ic("credit-card",15)}Free plan</div></div>{ic("chevron-right",22,t["mu"])}</a>'
    b=f'''<div style="padding: 16px 16px 0; display: flex; flex-direction: column; gap: 22px"><div style="display: flex; align-items: center; justify-content: space-between"><h1 style="margin: 0 4px; font-size: 28px; line-height: 36px; font-weight: 600">Settings</h1>{rnd(t,"x","Close",48,href="R2Posts.dc.html" if not L else None)}</div>{me}
{grp(t,"You",srow(t,"user-round","Account")+srow(t,"credit-card","Plan and billing","Free")+srow(t,"share-2","Cross-posting",f'<span role="img" aria-label="Mastodon and Bluesky" style="display: flex; gap: 6px">{netb(t,26).replace("<a href=","<span data-x=").replace("</a>","</span>")}</span>'))}
{grp(t,"Your safety",srow(t,"lock","Privacy","","safe","R2Privacy.dc.html" if not L else None)+srow(t,"shield-check","Security","","safe")+srow(t,"bell","Notifications","On","safe"))}
{grp(t,"This app",srow(t,"palette","Appearance","Dark" if not L else "Light","app")+srow(t,"sparkles","AI","","app")+srow(t,"hard-drive","Storage and data","1.2 GB","app")+srow(t,"archive-restore","Backups","Today","app"))}
{grp(t,"Help",srow(t,"life-buoy","Report a problem","","help")+srow(t,"scale","Legal","","help"))}</div>'''
    page(name,'Settings'+(' light' if L else ''),t,b,h=h)
settings(D,'R2Settings',1180); settings(Li,'R2SettingsLight',1180)
def privacy(t):
    def sw(on): return f'<span aria-hidden="true" style="width: 52px; height: 32px; border-radius: 16px; background: {t["ac"] if on else t["st"]}; display: flex; align-items: center; justify-content: {"flex-end" if on else "flex-start"}; padding: 0 4px; box-sizing: border-box; flex: none"><span style="width: 24px; height: 24px; border-radius: 50%; background: {t["on"] if on else t["mu"]}"></span></span>'
    def r(i,l,s,on=None,v=''):
        e=sw(on) if on is not None else f'<span style="font-size: 14px; color: {t["mu"]}">{v}</span>{ic("chevron-right",20,t["mu"])}'
        return f'<button {"aria-pressed=" + chr(34)+str(on).lower()+chr(34) if on is not None else ""} style="min-height: 68px; padding: 8px 14px 8px 12px; display: flex; align-items: center; gap: 14px; color: {t["ink"]}; width: 100%; box-sizing: border-box; border: 0; background: transparent; font-family: inherit; text-align: left"><span style="width: 40px; height: 40px; border-radius: 13px; background: {HUE["safe"]}; color: #ffffff; display: flex; align-items: center; justify-content: center; flex: none">{ic(i,21)}</span><span style="flex: 1; min-width: 0"><span style="display: block; font-size: 16px; font-weight: 500">{l}</span>{f"<span style={chr(34)}display: block; font-size: 13px; color: {t[chr(109)+chr(117)]}{chr(34)}>{s}</span>" if s else ""}</span>{e}</button>'
    bk=f'<div style="display: flex; align-items: center; gap: 12px"><a href="R2Settings.dc.html" aria-label="Back to Settings" style="width: 48px; height: 48px; border-radius: 50%; background: {t["st"]}; color: {t["ink"]}; display: flex; align-items: center; justify-content: center">{ic("chevron-left",24)}</a><h1 style="margin: 0; font-size: 28px; line-height: 36px; font-weight: 600">Privacy</h1></div>'
    page('R2Privacy','Privacy',t,f'<div style="padding: 16px 16px 0; display: flex; flex-direction: column; gap: 22px">{bk}{grp(t,"When you film your screen",r("video","Recording mode","Hides other people’s faces and names",True))}{grp(t,"Who can reach you",r("mail","Message requests","",None,"People nearby")+r("phone","Calls","",None,"People I’ve met")+r("ban","Blocked people","",None,"2"))}{grp(t,"What others see",r("clock","Last active","Only the week, never the time",True)+r("check-check","Read receipts","",True)+r("map-pin","Where you are shown","",None,"Berlin"))}</div>')
privacy(D)
# collapsing controls
def scroll(t,name,title,start):
    global page
    feed=postsbody(t,compB).replace('NewPost.dc.html','NewPost.dc.html')
    more=''.join(post2(t,*a) for a in(('Amina','Oct 21 · The Open Studio','Second attempt at a clay bowl.','dots','#a3522f',220,9,3),('Christopher','Oct 20 · xHain Hack &amp; Makespace','The laser cutter works again!','waves','#40619a',220,12,5),('Sofia','Oct 19 · Common Ground Café','Rainy day reading club.','stripes','#7a4f8f',220,3,0)))
    b1=''.join(f'<button aria-label="{l}" onClick="{{{{keep}}}}" style="width: 48px; height: 48px; border: 0; border-radius: 24px; background: transparent; color: {t["ink"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic(i,21)}</button>' for i,l in TOOLS)
    tools=f'<div class="mv" style="position: absolute; left: {{{{tl}}}}; bottom: {{{{tb}}}}; width: {{{{tw}}}}; height: 48px; border-radius: {{{{tr}}}}; background: {t["st"]}; box-shadow: 0 4px 16px {t["shade"]}; overflow: hidden"><div class="mv" style="position: absolute; left: 2px; top: 0; display: flex; opacity: {{{{oo}}}}; transform: {{{{ot}}}}; pointer-events: {{{{oe}}}}">{b1}</div><button aria-label="Show view buttons" class="mv" onClick="{{{{open}}}}" style="position: absolute; left: 0; top: 0; width: 44px; height: 48px; border: 0; padding: 0; background: transparent; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; opacity: {{{{co}}}}; pointer-events: {{{{ce}}}}">{ic("sliders-horizontal",20)}</button></div>'
    plus=f'<a href="NewPost.dc.html" aria-label="New post" class="mv" style="position: absolute; right: 16px; bottom: {{{{pb}}}}; width: 56px; height: 56px; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center; box-shadow: 0 4px 16px {t["shade"]}">{ic("plus",26)}</a>'
    n=nav2(t,'Posts',True,' class="mv"','; transform: {{nt}}')
    hdx=f'<div class="mv" style="position: absolute; left: 0; right: 0; top: 12px; transform: {{{{ht}}}}">{head2(t)}</div>'
    body=f'<div onScroll="{{{{scrolled}}}}" tabindex="0" aria-label="Posts" style="position: absolute; inset: 0; overflow-y: auto; scrollbar-width: none"><div style="padding: 76px 0 140px{"; margin-top: -330px" if start else ""}">{feed}<div style="padding: 14px 16px 0; display: flex; flex-direction: column; gap: 14px">{more}</div></div></div>{fade(t,120)}{hdx}{tools}{plus}{n}'
    page(name,title,t,body)
    h=open(OUT+name+'.dc.html').read()
    h=h.replace('</style>\n</helmet>','.mv{transition:all .38s cubic-bezier(.3,.9,.3,1)}\n@media (prefers-reduced-motion: reduce){.mv{transition:none}}\n</style>\n</helmet>')
    js="""class Component extends DCLogic {
constructor(props) { super(props); this.state = { small: %s }; this.last = 0; }
renderVals() {
const s = this.state.small;
return {
tl: s ? '0px' : '16px', tb: s ? '24px' : '96px', tw: s ? '44px' : '196px', tr: s ? '0 24px 24px 0' : '24px',
oo: s ? '0' : '1', ot: s ? 'translateX(-40px)' : 'translateX(0px)', oe: s ? 'none' : 'auto', co: s ? '1' : '0', ce: s ? 'auto' : 'none',
pb: s ? '24px' : '92px', nt: s ? 'translateY(110px)' : 'translateY(0px)', ht: s ? 'translateY(-96px)' : 'translateY(0px)',
open: () => this.setState({ small: false }), keep: () => {},
scrolled: (e) => { const y = e.currentTarget.scrollTop, d = y - this.last; if (Math.abs(d) < 6) return; this.last = y; const small = d > 0 && y > 40; if (small !== this.state.small) this.setState({ small }); }
};
}
}"""%('true' if start else 'false')
    h=re.sub(r'class Component extends DCLogic \{.*?\n\}\n(?=</script>)',lambda m:js+'\n',h,flags=re.S)
    open(OUT+name+'.dc.html','w').write(h)
scroll(D,'R2Scroll','Scrolling, buttons open',False); scroll(D,'R2ScrollSmall','Scrolling, buttons collapsed',True)
for f in os.listdir(OUT):
    h=open(OUT+f).read(); open(OUT+f,'w').write(fix(h))
os.makedirs(WORK+'/prev2',exist_ok=True)
for f in os.listdir(WORK+'/prev2'): os.remove(WORK+'/prev2/'+f)
V={True:dict(tl='0px',tb='24px',tw='44px',tr='0 24px 24px 0',oo='0',ot='none',oe='none',co='1',ce='auto',pb='24px',nt='translateY(110px)',ht='translateY(-96px)'),False:dict(tl='16px',tb='96px',tw='148px',tr='24px',oo='1',ot='none',oe='auto',co='0',ce='none',pb='92px',nt='none',ht='none')}
for f in sorted(os.listdir(OUT)):
    h=open(OUT+f).read(); st=re.search(r'<helmet>(.*?)</helmet>',h,re.S).group(1); b=re.search(r'</helmet>(.*)</x-dc>',h,re.S).group(1)
    x_=74 if 'Swipe' in f else 0
    for k,v in dict(SWV=0,nm='Mira',ini='M',bg='#a3495f',met='Met at Common Ground Café',msg='Hi! Our Sunday canal loop passes your street. Want to join us this week?',cnt='1 of 4',mv='',tf=f'translateX({x_}px) rotate({x_/16}deg)',op='1',re='1' if x_ else '0',no='0').items(): b=b.replace('{{'+k+'}}',str(v))
    for k,v in V['Small' in f].items(): b=b.replace('{{'+k+'}}',v)
    st=re.sub(r'<link[^>]*>','',st)
    fc=''.join(f"@font-face{{font-family:Lexend;font-weight:{w};src:url(file://{REPO}/frontend/node_modules/@fontsource/lexend-deca/files/lexend-deca-latin-{w}-normal.woff2)}}" for w in(400,500,600))
    m=re.search(r'"height":(\d+)',h).group(1)
    open(WORK+'/prev2/'+f.replace('.dc.html','.html'),'w').write(f'<!doctype html><meta charset=utf-8><meta name=h content={m}><style>'+fc+'</style>'+st+b)
