import os
HERE=os.environ['DS_HERE']; REPO=os.environ['DS_REPO']; LUCIDE=os.environ['DS_LUCIDE']; SIMPLE=os.environ['DS_SIMPLE']; WORK=os.environ['DS_WORK']
import re,json,segno,io,os
F=HERE+'/icons/figma/'
L=LUCIDE+'/'
OUT=WORK+'/out/project/'
D=dict(id='d',bg='#15100d',sf='#241b17',st='#35271f',ink='#fff1e7',mu='#d4bfb0',ln='#4a3a31',ac='#f6b18e',as_='#4a2c20',on='#2a1710',map='#1d2325',road='#303a3d',shade='rgba(0,0,0,.45)',ok='#9fd8a8')
Li=dict(id='l',bg='#fbf5ee',sf='#fffdf8',st='#efe6da',ink='#253b32',mu='#5f665b',ln='#e2d7c6',ac='#a94b30',as_='#f4dfd2',on='#ffffff',map='#e9e6df',road='#ffffff',shade='rgba(60,40,25,.18)',ok='#2f6b45')
CUSTOM={'sticker':'<path d="M21 12a9 9 0 1 0-9 9c.5 0 1-.2 1.4-.6l7-7c.4-.4.6-.9.6-1.4Z"></path><path d="M12.7 20.8c-.5-3.4.1-5.3 1.4-6.6s3.200-1.900 6.700-1.500"></path><path d="M8.600 9.600h.010M14.400 9.600h.010"></path><path d="M8.200 13.600c.700.800 1.500 1.200 2.500 1.300"></path>'}
def ic(n,s=20,c='currentColor',w=2,fill='none'):
    t='<svg>'+CUSTOM[n]+'</svg>' if n in CUSTOM else open(L+n+'.svg').read(); b=re.sub(r'\s+',' ',re.search(r'<svg[^>]*>(.*)</svg>',t,re.S).group(1)).strip()
    return f'<svg aria-hidden="true" width="{s}" height="{s}" viewBox="0 0 24 24" fill="{fill}" stroke="{c}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" style="flex: none; display: block">{b}</svg>'
NAV={'People':'chats-list-fluent-people-community16filled','Posts':'chats-list-famicons-globe-outline','Events':'chats-list-boxicons-calendar-event-filled','Spaces':'chats-list-el-map-marker','Chats':'chats-list-bi-chat-dots-fill'}
def nic(n,s,c):
    t=open(F+NAV[n]+'.svg').read(); b=re.search(r'<g[^>]*>(.*)</g>',t,re.S).group(1)
    b=re.sub(r' id="[^"]*"','',b).replace('#323232',c); b=re.sub(r'\s+',' ',b).strip()
    b=re.sub(r'stroke-width="1.70732"','stroke-width="2.6"',b)
    v=33 if n=='Spaces' else 35
    return f'<svg aria-hidden="true" width="{s}" height="{s}" viewBox="0 0 {v} {v}" fill="none" style="flex: none; display: block">{b}</svg>'
PN=[0]
def cover(kind,base,style):
    PN[0]+=1; i=f'p{PN[0]}'
    m={'dots':('<circle cx="10" cy="10" r="2.4" fill="#fff" fill-opacity=".28"></circle>',20,''),
       'stripes':('<rect width="7" height="20" fill="#fff" fill-opacity=".22"></rect>',20,' patternTransform="rotate(45)"'),
       'grid':('<path d="M20 0H0V20" fill="none" stroke="#fff" stroke-opacity=".3" stroke-width="1.4"></path>',20,''),
       'waves':('<path d="M0 10Q5 4 10 10T20 10" fill="none" stroke="#fff" stroke-opacity=".3" stroke-width="2"></path>',20,'')}[kind]
    return f'<div style="background: {base}; overflow: hidden; {style}"><svg aria-hidden="true" width="100%" height="100%" style="display: block"><defs><pattern id="{i}" width="{m[1]}" height="{m[1]}" patternUnits="userSpaceOnUse"{m[2]}>{m[0]}</pattern></defs><rect width="100%" height="100%" fill="url(#{i})"></rect></svg></div>'
FC={'Alex':'#a8622f','Lena':'#4f7a48','Christopher':'#8a5468','Amina':'#4d5f9c','Sofia':'#7a4f8f','Marco':'#40619a','Friday Makers':'#3f7274','Jonas':'#8b6a2f','Mira':'#a3495f'}
def av(n,s,ring=None,extra=''):
    r=f'box-shadow: 0 0 0 {max(2,s//28)}px {ring}; ' if ring else ''
    ini=''.join(w[0] for w in n.split())
    return f'<div aria-hidden="true" style="width: {s}px; height: {s}px; border-radius: 50%; flex: none; background: {FC[n]}; color: #ffffff; display: flex; align-items: center; justify-content: center; font-size: {round(s*.4)}px; font-weight: 600; {r}{extra}">{ini}</div>'
def faces(ns,t,s=24):
    return '<div style="display: flex">'+''.join(av(n,s,t['sf'],'margin-left: -6px; ' if i else '') for i,n in enumerate(ns))+'</div>'
def rnd(t,icon,label,s=44,bg=None,c=None,href=None,fill='none'):
    st=f"width: {s}px; height: {s}px; border-radius: 50%; border: 0; padding: 0; background: {bg or t['st']}; color: {c or t['ink']}; display: flex; align-items: center; justify-content: center; flex: none; font: inherit; cursor: pointer; text-decoration: none"
    i=ic(icon,round(s*.46),fill=fill)
    return f'<a href="{href}" aria-label="{label}" style="{st}">{i}</a>' if href else f'<button aria-label="{label}" style="{st}">{i}</button>'
def pill(t,label,icon=None,kind='primary',h=44,grow=False,href=None,fs=15,fill='none'):
    bg,c={'primary':(t['ac'],t['on']),'soft':(t['as_'],t['ink']),'quiet':(t['st'],t['ink']),'state':(t['as_'],t['ac'])}[kind]
    st=f"height: {h}px; padding: 0 {18 if h>40 else 14}px; border-radius: {h//2}px; border: 0; background: {bg}; color: {c}; display: flex; align-items: center; justify-content: center; gap: 8px; font-family: inherit; font-size: {fs}px; font-weight: 600; white-space: nowrap; cursor: pointer; text-decoration: none; box-sizing: border-box; {'flex: 1; min-width: 0' if grow else 'flex: none'}"
    i=ic(icon,18,fill=fill) if icon else ''
    return f'<a href="{href}" style="{st}">{i}{label}</a>' if href else f'<button style="{st}">{i}{label}</button>'
def tx(s,size=15,w=400,c='inherit',ex=''): return f'<div style="font-size: {size}px; line-height: {1.25 if size>=18 else 1.4}; font-weight: {w}; color: {c}; {ex}">{s}</div>'
EL='white-space: nowrap; overflow: hidden; text-overflow: ellipsis; '
SUF=lambda t:'' if t['id']=='d' else 'Light'
HAVE={'d':{'People','Posts','Events','Spaces','Chats'},'l':{'People','Events'}}
def fn(n): return 'Main' if n=='People' else n
def nav(t,on):
    o=''
    for n in NAV:
        sel=n==on; c=t['ac'] if sel else t['mu']
        tag=f'a href="{fn(n)+SUF(t)}.dc.html"' if n in HAVE[t['id']] else 'button'
        o+=f'<{tag} style="flex: 1; height: 56px; border: 0; padding: 0; border-radius: 28px; background: {t["as_"] if sel else "transparent"}; color: {c}; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px; font-family: inherit; font-size: 12px; font-weight: {600 if sel else 500}; text-decoration: none; cursor: pointer">{nic(n,22,c)}{n}</{tag.split()[0]}>'
    return f'<nav aria-label="Main" style="position: absolute; left: 16px; right: 16px; bottom: 16px; height: 64px; box-sizing: border-box; padding: 4px; border-radius: 32px; background: {t["sf"]}; box-shadow: 0 4px 20px {t["shade"]}; display: flex">{o}</nav>'
def fade(t,h=176): return f'<div aria-hidden="true" style="position: absolute; left: 0; right: 0; bottom: 0; height: {h}px; background: linear-gradient(to bottom, {t["bg"]}00, {t["bg"]} 72%); pointer-events: none"></div>'
def floats(t,tools,plus,href=None):
    b=''.join(f'<button aria-label="{l}" style="width: 48px; height: 48px; border: 0; border-radius: 24px; background: transparent; color: {t["ink"]}; display: flex; align-items: center; justify-content: center; cursor: pointer">{ic(i,21)}</button>' for i,l in tools)
    p=rnd(t,'plus',plus,56,t['ac'],t['on'],href)
    return f'<div style="position: absolute; left: 16px; right: 16px; bottom: 92px; display: flex; justify-content: space-between; align-items: center"><div style="display: flex; padding: 0 2px; border-radius: 24px; background: {t["st"]}; box-shadow: 0 4px 16px {t["shade"]}">{b}</div><div style="border-radius: 50%; box-shadow: 0 4px 16px {t["shade"]}">{p}</div></div>'
def head(t,name,sub=None):
    me='Profile.dc.html'
    s=f'<button style="border: 0; background: transparent; padding: 0; height: 28px; font-family: inherit; font-size: 14px; color: {t["mu"]}; display: flex; align-items: center; gap: 4px; cursor: pointer">{sub}{ic("chevron-down",16)}</button>' if sub else ''
    return f'<header style="display: flex; align-items: center; gap: 12px; padding: 0 16px"><div style="flex: 1; min-width: 0"><h1 style="margin: 0; font-size: 28px; line-height: 36px; font-weight: 600; display: flex; align-items: center; gap: 10px">{nic(name,26,t["ac"])}{name}</h1>{s}</div>{rnd(t,"ellipsis","More")}<button aria-label="Your profile" style="border: 0; padding: 0; background: transparent; cursor: pointer">{av("Alex",44)}</button></header>'
def sec(t,s,right=''): return f'<div style="display: flex; align-items: baseline; justify-content: space-between; gap: 12px"><h2 style="margin: 0; font-size: 20px; line-height: 26px; font-weight: 600">{s}</h2>{tx(right,14,500,t["ac"],"white-space: nowrap") if right else ""}</div>'
def card(t,inner,ex=''): return f'<div style="background: {t["sf"]}; border-radius: 24px; padding: 12px; box-sizing: border-box; {ex}">{inner}</div>'
def page(name,title,t,body,h=844,w=390,over=''):
    root=f'<div style="position: relative; width: {w}px; height: {h}px; box-sizing: border-box; overflow: hidden; background: {t["bg"]}; color: {t["ink"]}; font-family: Lexend, Verdana, sans-serif; font-size: 15px; line-height: 1.4">{body}{over}</div>'
    html=f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Lexend:wght@400;500;600&amp;display=swap">
<style>
body{{margin:0}}
a{{color:{t["ac"]}}}a:hover{{color:{t["ac"]}}}
input::placeholder{{color:{t["mu"]};opacity:1}}
button:focus-visible,a:focus-visible{{outline:3px solid {t["ac"]};outline-offset:2px}}
</style>
</helmet>
{root}
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{w},"height":{h}}}}}'>
class Component extends DCLogic {{
renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>'''
    open(OUT+name+'.dc.html','w').write(html)
def col(inner,gap=24,top=20): return f'<main style="padding-top: {top}px; display: flex; flex-direction: column; gap: {gap}px">{inner}</main>'
def pad(inner,gap=12): return f'<section style="padding: 0 16px; display: flex; flex-direction: column; gap: {gap}px">{inner}</section>'

def people(t):
    req=card(t,f'''<div style="display: flex; gap: 12px; align-items: center">{av("Mira",52)}<div style="flex: 1; min-width: 0">{tx("Mira",16,600)}{tx("Met at Common Ground Café",13,400,t["mu"])}</div>{tx("1 of 4",13,400,t["mu"])}</div>
<div style="font-size: 15px; line-height: 1.45; padding: 0 4px">Hi! Our Sunday canal loop passes your street. Want to join us this week?</div>
<div style="display: flex; gap: 8px">{pill(t,"Not now",None,"quiet")}{pill(t,"Reply","reply","primary",grow=True)}</div>''','display: flex; flex-direction: column; gap: 12px')
    def pc(n,k,b,m): return f'<a href="Profile{SUF(t)}.dc.html" style="flex: 1; min-width: 0; text-decoration: none; color: {t["ink"]}; background: {t["sf"]}; border-radius: 24px; overflow: hidden; display: block">{cover(k,b,"height: 88px")}<div style="padding: 0 12px 14px; margin-top: -30px; position: relative">{av(n,60,t["sf"])}<div style="margin-top: 8px">{tx(n,16,600)}{tx(m,13,400,t["mu"],EL)}</div></div></a>'
    town=f'<div style="display: flex; gap: 12px">{pc("Lena","dots","#7d6434","Hamburg · until Sunday")}{pc("Amina","waves","#4d5f9c","Lisbon · until Friday")}</div>'
    row=f'<div style="display: flex; align-items: center; gap: 12px; padding: 0 4px">{av("Christopher",52)}<div style="flex: 1; min-width: 0">{tx("Christopher",16,600)}{tx("xHain Hack & Makespace · Friday",13,400,t["mu"],EL)}</div>{rnd(t,"message-circle","Message Christopher")}</div><div style="display: flex; align-items: center; gap: 12px; padding: 0 4px">{av("Sofia",52)}<div style="flex: 1; min-width: 0">{tx("Sofia",16,600)}{tx("Supper at Neighbourhood Garden · October",13,400,t["mu"],EL)}</div>{rnd(t,"message-circle","Message Sofia")}</div>'
    page('Main'+SUF(t),'People',t,col(head(t,'People','Around Berlin')+pad(sec(t,'Wants to message you')+req)+pad(sec(t,'In town now')+town)+pad(sec(t,'Recently met','See all')+row)),over=fade(t)+floats(t,[('map','Show map'),('funnel','Filter')],'Add someone','Connect.dc.html' if t['id']=='d' else None)+nav(t,'People'))

def posts(t):
    comp=f'<div style="background: {t["sf"]}; border-radius: 24px; padding: 8px; display: flex; align-items: center; gap: 8px"><a href="NewPost.dc.html" style="flex: 1; height: 44px; display: flex; align-items: center; padding-left: 12px; color: {t["mu"]}; text-decoration: none; font-size: 15px">What’s on your mind?</a>{rnd(t,"camera","Add a photo")}{rnd(t,"mic","Record audio")}</div>'
    def post(n,when,txt,k,b,h,likes,com):
        return card(t,f'<div style="display: flex; align-items: center; gap: 12px">{av(n,44)}<div style="flex: 1; min-width: 0">{tx(n,16,600)}<div style="display: flex; align-items: center; gap: 6px; font-size: 13px; color: {t["mu"]}">{ic("users",14)}<span style="{EL}">{when}</span></div></div>{rnd(t,"ellipsis","More about this post",44,"transparent")}</div><div style="font-size: 15px; line-height: 1.5; padding: 0 4px">{txt}</div>{cover(k,b,f"height: {h}px; border-radius: 16px")}<div style="display: flex; align-items: center; gap: 4px"><button style="height: 44px; padding: 0 12px; border: 0; border-radius: 22px; background: transparent; color: {t["ac"]}; font: inherit; font-weight: 600; display: flex; align-items: center; gap: 8px">{ic("heart",22,fill="currentColor")}{likes}</button><button style="height: 44px; padding: 0 12px; border: 0; border-radius: 22px; background: transparent; color: {t["ink"]}; font: inherit; font-weight: 500; display: flex; align-items: center; gap: 8px">{ic("message-circle",22)}{com}</button></div>','display: flex; flex-direction: column; gap: 12px; padding-bottom: 6px')
    p=post('Marco','Oct 23 · xHain Hack &amp; Makespace','A table full of half-finished ideas and really good company. Thanks to everyone who came to crafting night. Who’s joining us again on Friday?','stripes','#177a80',208,4,2)
    p2=post('Lena','Oct 22 · Neighbourhood Garden','The last tomatoes of the year.','grid','#4f7a48',180,7,1)
    page('Posts',"Posts",t,col(head(t,'Posts','Close friends nearby')+pad(comp+p+p2,16),20),over=fade(t)+floats(t,[('layout-grid','Show as grid'),('map','Show map'),('funnel','Filter')],'New post','NewPost.dc.html')+nav(t,'Posts'))

def datebox(t,m,d,s=56): return f'<div style="width: {s}px; height: {s}px; border-radius: 16px; background: {t["sf"]}; color: {t["ink"]}; display: flex; flex-direction: column; align-items: center; justify-content: center; flex: none"><span style="font-size: 12px; line-height: 14px; font-weight: 500; color: {t["ac"]}">{m}</span><span style="font-size: 22px; line-height: 26px; font-weight: 600">{d}</span></div>'
def ev(t,title,m,d,when,ns,who,k,b,act,href=None):
    ti=f'<a href="{href}" style="color: {t["ink"]}; text-decoration: none">{title}</a>' if href else title
    return card(t,f'<div style="position: relative; width: 96px; height: 116px; flex: none">{cover(k,b,"width: 96px; height: 116px; border-radius: 16px")}<div style="position: absolute; left: 8px; top: 8px">{datebox(t,m,d,48)}</div></div><div style="flex: 1; min-width: 0; display: flex; flex-direction: column; justify-content: space-between"><div>{tx(ti,16,600,"inherit","line-height: 1.3; text-wrap: pretty")}{tx(when,13,400,t["mu"],EL+"margin-top: 2px")}</div><div style="display: flex; align-items: center; gap: 8px"><div style="display: flex; align-items: center; gap: 8px; flex: 1; min-width: 0">{faces(ns,t)}{tx(who,13,400,t["mu"],EL)}</div>{act}</div></div>','display: flex; gap: 12px')
def events(t):
    s=SUF(t)
    mp=f'<div style="position: relative; height: 128px; border-radius: 24px; overflow: hidden; background: {t["map"]}"><svg aria-hidden="true" width="358" height="128" style="display: block"><g stroke="{t["road"]}" fill="none"><path d="M-10 92C80 70 120 110 200 74S320 40 370 52" stroke-width="10"></path><path d="M60 -10C80 40 70 90 96 140M170 -10L214 140M290 -10C270 40 300 90 284 140" stroke-width="6"></path><path d="M-10 34H370" stroke-width="4"></path></g></svg>'
    for x,y,c in((78,20,'1'),(200,42,'2'),(286,14,'1')): mp+=f'<div style="position: absolute; left: {x}px; top: {y}px; width: 32px; height: 32px; border-radius: 50%; background: {t["ac"]}; color: {t["on"]}; display: flex; align-items: center; justify-content: center; font-size: 14px; font-weight: 600">{c}</div>'
    mp+=f'<div style="position: absolute; left: 12px; bottom: 12px; height: 32px; padding: 0 12px; border-radius: 16px; background: {t["sf"]}; display: flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 500">{ic("map",16,t["ac"])}4 events near you</div></div>'
    going=pill(t,'Going','check','state',36,fs=14); join=pill(t,'Join',None,'primary',36,fs=14)
    page('Events'+s,'Events',t,col(head(t,'Events','Around Berlin')+pad(mp)+pad(sec(t,'You’re going')+ev(t,'Sunday Drawing Circle','Oct','25','Sun 15:00 · The Open Studio',['Lena','Christopher'],'Lena +1','dots','#2f5f94',going))+pad(sec(t,'Near you')+ev(t,'Neurodivergent Crafting Night','Oct','23','Fri 18:00 · xHain',['Christopher','Mira','Lena'],'3 going','stripes','#a63c68',join,f'Event{s}.dc.html')+ev(t,'An Afternoon in the Garden','Oct','24','Sat 14:00 · Neighbourhood Garden',['Amina'],'Amina','dots','#a3522f',join))),over=fade(t)+floats(t,[('map','Show map'),('funnel','Filter')],'New event')+nav(t,'Events'))

def info(t,icon,a,b=None,right='',href=None):
    r=f'<div style="width: 44px; height: 44px; border-radius: 50%; background: {t["as_"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic(icon,20)}</div><div style="flex: 1; min-width: 0">{tx(a,15,500)}{tx(b,13,400,t["mu"]) if b else ""}</div>{right}'
    st=f'display: flex; align-items: center; gap: 12px; min-height: 48px; color: {t["ink"]}; text-decoration: none'
    return f'<a href="{href}" style="{st}">{r}</a>' if href else f'<div style="{st}">{r}</div>'
def topbar(t,back,href,over=False,right=''):
    b=f'<a href="{href}" aria-label="Back to {back}" style="height: 44px; padding: 0 16px 0 10px; border-radius: 22px; background: {t["sf"]}; color: {t["ink"]}; display: flex; align-items: center; gap: 4px; font-size: 15px; font-weight: 500; text-decoration: none">{ic("chevron-left",20)}{back}</a>'
    pos='position: absolute; left: 0; right: 0; top: 16px; ' if over else ''
    return f'<div style="{pos}display: flex; justify-content: space-between; align-items: center; padding: 0 16px; box-sizing: border-box">{b}<div style="display: flex; gap: 8px">{right}{rnd(t,"ellipsis","More",44,t["sf"])}</div></div>'
def bar(t,inner): return f'<div style="position: absolute; left: 0; right: 0; bottom: 0; padding: 12px 16px 28px; background: {t["bg"]}; display: flex; gap: 12px">{inner}</div>'
def event(t,over=False):
    s=SUF(t)
    chip=f'<div style="align-self: flex-start; height: 28px; padding: 0 12px; border-radius: 14px; background: {t["st"]}; color: {t["mu"]}; display: flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 500">{ic("history",15)}This event is over</div>' if over else ''
    if over: chip=chip
    who=info(t,'users','Christopher, Mira and Lena','were there' if over else 'are going · Amina is interested',faces(['Christopher','Mira','Lena'],{'sf':t['bg']},28))
    b=f'''{cover("stripes","#a63c68","height: 248px; border-radius: 0 0 32px 32px"+("; opacity: .55" if over else ""))}{topbar(t,"Events",f"Events{s}.dc.html",True)}
<main style="padding: 20px 16px 0; display: flex; flex-direction: column; gap: 20px">{chip}<h1 style="margin: 0; font-size: 28px; line-height: 34px; font-weight: 600">Neurodivergent Crafting Night</h1>
<div style="display: flex; flex-direction: column; gap: 12px">{info(t,"calendar","Friday, October 23","18:00 to 21:00")}{info(t,"map-pin","xHain Hack &amp; Makespace","Grünberger Straße 16, Berlin",rnd(t,"navigation","Navigate"))}{who}</div>
<div style="font-size: 15px; line-height: 1.55; color: {t["ink"]}">A relaxed evening of making things together. Bring a project, start something new, or finish something old. Quiet corner available, all skill levels welcome.</div></main>'''
    act=pill(t,'I was there','check','primary',56,True,fs=16) if over else rnd(t,'star','Interested',56)+pill(t,'Join event',None,'primary',56,True,fs=16)
    page('EventOver' if over else 'Event'+s,'Event that is over' if over else 'Event',t,b,over=bar(t,act))

def spaces(t):
    def sp(n,m,r,who,ns,k,b,saved):
        bk=rnd(t,'bookmark','Saved' if saved else 'Save',44,'transparent',t['ac'] if saved else t['mu'],fill='currentColor' if saved else 'none')
        return card(t,f'{cover(k,b,"width: 96px; height: 96px; border-radius: 16px; flex: none")}<div style="flex: 1; min-width: 0; display: flex; flex-direction: column; justify-content: space-between"><div style="display: flex; gap: 4px"><div style="flex: 1; min-width: 0">{tx(n,16,600,"inherit","line-height: 1.3")}{tx(m,13,400,t["mu"],"margin-top: 2px; "+EL)}</div><div style="margin: -10px -4px 0 0">{bk}</div></div><div style="display: flex; align-items: center; gap: 8px">{faces(ns,t)}<div style="flex: 1; min-width: 0">{tx(who,13,400,t["mu"],EL)}</div><span style="display: flex; align-items: center; gap: 4px; font-size: 13px; font-weight: 600">{ic("star",14,t["ac"],fill=t["ac"])}{r}</span></div></div>','display: flex; gap: 12px')
    srch=f'<div style="height: 48px; border-radius: 24px; background: {t["sf"]}; color: {t["mu"]}; display: flex; align-items: center; gap: 10px; padding: 0 16px">{ic("search",20)}<label for="q" style="position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%)">Search spaces</label><input id="q" placeholder="Café, makerspace, garden" style="flex: 1; min-width: 0; border: 0; background: transparent; color: {t["ink"]}; font: inherit; outline: 0"></div>'
    body=sec(t,'Saved')+sp('The Open Studio','Studio · 1.8 km','4.7','Lena was here',['Lena'],'grid','#3f7a4c',True)
    b2=sec(t,'Near you')+sp('Common Ground Café','Café · 650 m','4.8','Mira was here',['Mira'],'dots','#6b56a0',False)+sp('Neighbourhood Garden','Garden · 1.2 km','4.9','Amina and Sofia',['Amina','Sofia'],'grid','#5a5f9c',False)+sp('xHain Hack &amp; Makespace','Makerspace · 2.1 km','4.9','Christopher +2',['Christopher'],'dots','#a63c68',False)
    page('Spaces','Spaces',t,col(head(t,'Spaces','Around Berlin')+pad(srch)+pad(body)+pad(b2)),over=fade(t)+floats(t,[('map','Show map'),('funnel','Filter')],'New space')+nav(t,'Spaces'))

def chats(t):
    def r(n,m,w,un=0,turn=False,href=None):
        bd=f'<span style="min-width: 22px; height: 22px; box-sizing: border-box; padding: 0 6px; border-radius: 11px; background: {t["ac"]}; color: {t["on"]}; font-size: 13px; font-weight: 600; display: flex; align-items: center; justify-content: center">{un}</span>' if un else (f'<span style="color: {t["ac"]}">{ic("reply",18)}</span>' if turn else '<span style="height: 22px"></span>')
        i=f'{av(n,56)}<div style="flex: 1; min-width: 0">{tx(n,16,600)}{tx(m,15,500 if un else 400,t["ink"] if un else t["mu"],EL)}</div><div style="display: flex; flex-direction: column; align-items: flex-end; gap: 4px">{tx(w,13,400,t["ac"] if un else t["mu"])}{bd}</div>'
        st=f'display: flex; align-items: center; gap: 12px; padding: 8px 4px; color: {t["ink"]}; text-decoration: none'
        return f'<a href="{href}" style="{st}">{i}</a>' if href else f'<div style="{st}">{i}</div>'
    nud=card(t,f'<div style="display: flex; align-items: center; gap: 12px">{av("Sofia",52)}<div style="flex: 1; min-width: 0">{tx("Sofia",16,600)}{tx("Last message three weeks ago",13,400,t["mu"])}</div>{pill(t,"Say hi","hand","soft",44)}</div>')
    page('Chats','Chats',t,col(head(t,'Chats')+pad(sec(t,'This week')+r('Christopher','Perfect. I’ll save you a seat.','10:28',2)+r('Friday Makers','I’ll bring an extension cord as well.','09:42',3)+r('Amina','Are you still up for Saturday?','Yesterday',0,True)+r('Lena','Such a lovely afternoon!','Yesterday',0,False,'Chat.dc.html'),4)+pad(sec(t,'Time to catch up?')+nud)),over=fade(t)+floats(t,[('search','Search'),('funnel','Filter')],'New chat')+nav(t,'Chats'))

def chat(t):
    def bub(s,mine,time): return f'<div style="align-self: {"flex-end" if mine else "flex-start"}; max-width: 286px; background: {t["as_"] if mine else t["sf"]}; border-radius: {"20px 20px 6px 20px" if mine else "20px 20px 20px 6px"}; padding: 10px 14px; font-size: 15px; line-height: 1.45">{s}<div style="font-size: 12px; color: {t["mu"]}; text-align: right; margin-top: 2px">{time}</div></div>'
    h=f'<header style="display: flex; align-items: center; gap: 8px; padding: 0 16px 0 8px"><a href="Chats.dc.html" aria-label="Back to Chats" style="width: 44px; height: 44px; color: {t["ink"]}; display: flex; align-items: center; justify-content: center">{ic("chevron-left",24)}</a><a href="Profile.dc.html" style="flex: 1; min-width: 0; display: flex; align-items: center; gap: 10px; color: {t["ink"]}; text-decoration: none">{av("Lena",44)}<div>{tx("Lena",17,600)}{tx("Active this week",13,400,t["mu"])}</div></a>{rnd(t,"phone","Call Lena")}{rnd(t,"ellipsis","More")}</header>'
    start=f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px; padding: 8px 0 12px; text-align: center">{av("Lena",96)}{tx("Lena",20,600)}<div style="display: flex; align-items: center; gap: 6px; font-size: 14px; color: {t["ac"]}">{ic("map-pin",16)}Met at Neighbourhood Garden · June 2025</div><div style="display: flex; align-items: center; gap: 6px; font-size: 13px; color: {t["mu"]}">{ic("lock",14)}End-to-end encrypted</div></div>'
    day=tx('Yesterday',13,500,t['mu'],'text-align: center; padding: 4px 0')
    c=start+day+bub('Thanks for sharing those photos! The colours turned out beautifully.',False,'16:02')+bub('Such a lovely afternoon. Let’s do it again soon!',True,'16:10')+bub('Yes please. Saturday at the garden?',False,'16:12')+bub('Saturday works. I’ll bring tea.',True,'16:15')
    inp=f'<div style="position: absolute; left: 12px; right: 12px; bottom: 28px; display: flex; align-items: center; gap: 8px">{rnd(t,"plus","Add photo, file or place",48,t["st"])}<div style="flex: 1; min-width: 0; height: 48px; border-radius: 24px; background: {t["sf"]}; display: flex; align-items: center; padding: 0 4px 0 16px"><label for="m" style="position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%)">Message</label><input id="m" placeholder="Message Lena" style="flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: {t["ink"]}; font: inherit">{rnd(t,"sticker","Stickers",44,"transparent",t["mu"])}</div>{rnd(t,"mic","Record audio",48,t["ac"],t["on"])}</div>'
    page('Chat','Chat',t,f'<div style="padding-top: 16px; display: flex; flex-direction: column; gap: 12px">{h}<main style="padding: 0 16px; display: flex; flex-direction: column; gap: 8px">{c}</main></div>',over=inp)

def profile(t,extra='',name='Profile',title='Profile'):
    s=SUF(t)
    act=f'<div style="display: flex; gap: 8px">{pill(t,"Message","message-circle","primary",52,True,"Chat.dc.html" if t["id"]=="d" else None,16)}{rnd(t,"phone","Call",52,t["as_"])}{rnd(t,"star","Close friend",52,t["as_"],t["ac"],fill="currentColor")}</div>'
    met=f'<a href="WhereMet.dc.html" aria-label="Change where you met" style="min-height: 44px; display: inline-flex; align-items: center; gap: 6px; color: {t["ac"]}; font-size: 14px; font-weight: 500; text-decoration: none">{ic("map-pin",16)}Met at Neighbourhood Garden · June 2025{ic("pencil",15)}</a>'
    tabs=f'<div style="display: flex; height: 48px; padding: 4px; box-sizing: border-box; border-radius: 24px; background: {t["sf"]}">'+''.join(f'<button style="flex: 1; border: 0; border-radius: 20px; background: {t["as_"] if i==0 else "transparent"}; color: {t["ac"] if i==0 else t["mu"]}; font-family: inherit; font-size: 14px; font-weight: {600 if i==0 else 500}">{n}</button>' for i,n in enumerate(['Posts','About','In common']))+'</div>'
    grid='<div style="display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px">'+cover('grid','#a63c68','height: 172px; border-radius: 20px')+cover('stripes','#6b56a0','height: 172px; border-radius: 20px')+cover('waves','#177a80','height: 172px; border-radius: 20px')+cover('dots','#a3522f','height: 172px; border-radius: 20px')+'</div>'
    curve=f'<div style="position: absolute; left: -105px; top: -400px; width: 600px; height: 600px; border-radius: 50%; overflow: hidden">{cover("dots","#7d6434","width: 600px; height: 600px")}</div>'
    b=f'''{curve}{topbar(t,"People",f"Main{s}.dc.html",True)}<main style="position: relative; padding: 128px 16px 0; display: flex; flex-direction: column; gap: 20px"><div style="display: flex; flex-direction: column; align-items: center; text-align: center">{av("Lena",128,t["bg"])}<h1 style="margin: 12px 0 0; font-size: 28px; line-height: 34px; font-weight: 600">Lena</h1>{tx("A little more art in everyday life.",15,400,"inherit","margin-top: 4px")}{tx("Hamburg · active this week",14,400,t["mu"],"margin-top: 4px")}{met}</div>{act}{tabs}{grid}</main>'''
    page(name+s,title,t,b,over=extra)

def sheet(t,title,icon,inner,h):
    return f'<div style="position: absolute; inset: 0; background: rgba(8,5,3,.62)"></div><div role="dialog" aria-label="{title}" style="position: absolute; left: 0; right: 0; bottom: 0; height: {h}px; box-sizing: border-box; background: {t["sf"]}; border-radius: 32px 32px 0 0; padding: 12px 16px 28px; display: flex; flex-direction: column; gap: 16px"><div aria-hidden="true" style="width: 40px; height: 4px; border-radius: 2px; background: {t["mu"]}; opacity: .5; align-self: center"></div><h2 style="margin: 0; font-size: 22px; line-height: 28px; font-weight: 600; display: flex; align-items: center; gap: 10px">{ic(icon,24,t["ac"])}{title}</h2>{inner}</div>'
def wheremet(t):
    def r(icon,a,b,sel=False): return f'<button aria-pressed="{str(sel).lower()}" style="width: 100%; min-height: 64px; padding: 8px 12px; border: 0; border-radius: 20px; background: {t["as_"] if sel else "transparent"}; color: {t["ink"]}; font: inherit; text-align: left; display: flex; align-items: center; gap: 12px"><span style="width: 44px; height: 44px; border-radius: 50%; background: {t["st"]}; color: {t["ac"]}; display: flex; align-items: center; justify-content: center; flex: none">{ic(icon,20)}</span><span style="flex: 1; min-width: 0"><span style="display: block; font-size: 15px; font-weight: 500">{a}</span><span style="display: block; font-size: 13px; color: {t["mu"]}">{b}</span></span>{ic("check",20,t["ac"]) if sel else ""}</button>'
    srch=f'<div style="height: 48px; flex: none; border-radius: 24px; background: {t["bg"]}; color: {t["mu"]}; display: flex; align-items: center; gap: 10px; padding: 0 16px">{ic("search",20)}<label for="w" style="position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%)">Search a place</label><input id="w" placeholder="Search a place" style="flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: {t["ink"]}; font: inherit"></div>'
    inner=srch+f'<div style="display: flex; flex-direction: column; gap: 4px">{r("map-pin","Neighbourhood Garden","Berlin",True)}{r("house","xHain Hack &amp; Makespace","Space you saved")}{r("coffee","Common Ground Café","Used before")}{r("map-pin-off","No place","Keep only the date")}</div>'+f'<div style="border-top: 1px solid {t["ln"]}; padding-top: 12px">{info(t,"calendar","June 14, 2025",None,ic("chevron-right",20,t["mu"]))}</div>'+f'<div style="margin-top: auto; display: flex; flex-direction: column; gap: 12px"><div style="display: flex; align-items: center; justify-content: center; gap: 6px; font-size: 13px; color: {t["mu"]}">{ic("lock",14)}Lena sees the change too</div><div style="display: flex; gap: 12px">{rnd(t,"x","Close",56,href="Profile.dc.html")}{pill(t,"Save",None,"primary",56,True,"Profile.dc.html",16)}</div></div>'
    profile(t,sheet(t,'Where did you meet?','map-pin',inner,668),'WhereMet','Where did you meet')
def newpost(t):
    def r(icon,a,b): return f'<button style="width: 100%; border: 0; padding: 6px 0; background: transparent; color: {t["ink"]}; font: inherit; text-align: left">{info(t,icon,a,b,ic("chevron-right",20,t["mu"]))}</button>'
    m=f'<div style="display: flex; gap: 8px">{cover("stripes","#177a80","width: 104px; height: 104px; border-radius: 16px; flex: none")}<button aria-label="Add another photo" style="width: 104px; height: 104px; border: 0; border-radius: 16px; background: {t["st"]}; color: {t["ink"]}; display: flex; align-items: center; justify-content: center">{ic("plus",26)}</button></div>'
    inner=f'<div style="display: flex; gap: 12px">{av("Alex",44)}<div style="font-size: 17px; line-height: 1.5; min-height: 104px; padding-top: 8px">The big table at xHain is finally finished. Come by on Friday and try it.</div></div>{m}<div style="display: flex; flex-direction: column; gap: 4px; border-top: 1px solid {t["ln"]}; padding-top: 12px">{r("users","People I’ve met","Encrypted, only they can see it")}{r("map-pin","xHain Hack &amp; Makespace","Shown at the end of the post")}{r("clock","Post now","Or pick a day and time")}{r("share-2","Also share elsewhere","Off")}</div><div style="margin-top: auto; display: flex; gap: 12px">{rnd(t,"x","Close",56,href="Posts.dc.html")}{pill(t,"Post","send","primary",56,True,"Posts.dc.html",16)}</div>'
    page('NewPost','New post',t,col(head(t,'Posts','Close friends nearby')),over=sheet(t,'New post','pencil',inner,740))
def connect(t):
    q=segno.make('https://socialhub.glowingkitty.com',error='m'); bf=io.BytesIO(); q.save(bf,kind='svg',xmldecl=False,svgns=False,border=0,dark='#15100d',omitsize=True); qr=bf.getvalue().decode().replace('<svg','<svg role="img" aria-label="Example QR code" width="208" height="208" style="display: block"').strip()
    qr=re.sub(r'<path([^>]*)/>',r'<path\1></path>',qr)
    curve=f'<div aria-hidden="true" style="position: absolute; left: -155px; top: -168px; width: 700px; height: 700px; border-radius: 50%; background: {t["as_"]}"></div>'
    seg=f'<div style="display: flex; height: 52px; padding: 4px; box-sizing: border-box; border-radius: 26px; background: {t["sf"]}; width: 260px; align-self: center"><button aria-pressed="true" style="flex: 1; border: 0; border-radius: 22px; background: {t["ac"]}; color: {t["on"]}; font-family: inherit; font-size: 15px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 8px">{ic("qr-code",18)}My code</button><button aria-pressed="false" style="flex: 1; border: 0; background: transparent; color: {t["ink"]}; font-family: inherit; font-size: 15px; font-weight: 500; display: flex; align-items: center; justify-content: center; gap: 8px">{ic("scan-line",18)}Scan</button></div>'
    b=f'''{curve}<div style="position: relative">{f'<div style="padding: 16px 16px 0; display: flex; justify-content: space-between; align-items: center"><h1 style="margin: 0; font-size: 28px; line-height: 36px; font-weight: 600">You just met?</h1>{rnd(t,"x","Close",44,t["sf"],href="Main.dc.html")}</div>'}
<main style="padding: 24px 16px 0; display: flex; flex-direction: column; gap: 24px">{seg}<div style="align-self: center; background: #ffffff; border-radius: 32px; padding: 24px">{qr}</div><div style="display: flex; flex-direction: column; align-items: center; gap: 4px; margin-top: -4px">{tx("Alex",22,600)}{tx("Let them scan this with any camera",14,400,t["mu"])}</div>
<div style="display: flex; flex-direction: column; gap: 12px; margin-top: 24px">{info(t,"map-pin","xHain Hack &amp; Makespace","Suggested as where you met",ic("chevron-right",20,t["mu"]))}{info(t,"search","Find by username",None,ic("chevron-right",20,t["mu"]))}{info(t,"import","Import contacts",None,ic("chevron-right",20,t["mu"]))}{info(t,"pencil","Enter someone by hand",None,ic("chevron-right",20,t["mu"]))}</div></main></div>'''
    page('Connect','Connect',t,b)
def blocks():
    def half(t):
        sw=''.join(f'<div style="display: flex; flex-direction: column; gap: 6px; width: 64px"><div style="height: 56px; border-radius: 16px; background: {t[k]}; box-shadow: inset 0 0 0 1px {t["ln"]}"></div>{tx(n,13,500)}</div>' for k,n in(('bg','Page'),('sf','Card'),('st','Control'),('as_','Selected'),('ac','Action')))
        ty=''.join(f'<div style="display: flex; align-items: baseline; justify-content: space-between; gap: 16px">{tx(a,s,w)}{tx(b,13,400,t["mu"])}</div>' for a,s,w,b in(('Page title',28,600,'28'),('Section',20,600,'20'),('Name or item',16,600,'16'),('Reading text',15,400,'15'),('Detail',13,400,'13')))
        bt=f'<div style="display: flex; gap: 12px; align-items: center">{pill(t,"Join event")}{pill(t,"Going","check","state")}{pill(t,"Not now",None,"quiet")}</div><div style="display: flex; gap: 12px; align-items: center">{rnd(t,"star","Interested")}{rnd(t,"navigation","Navigate")}{rnd(t,"ellipsis","More")}{rnd(t,"plus","Add",56,t["ac"],t["on"])}</div>'
        rows=card(t,info(t,'map-pin','xHain Hack &amp; Makespace','Grünberger Straße 16, Berlin',rnd(t,'navigation','Navigate')))+ev(t,'Sunday Drawing Circle','Oct','25','Sun 15:00 · The Open Studio',['Lena'],'Lena','dots','#2f5f94',pill(t,'Going','check','state',36,fs=14))
        def g(h,i): return f'<div style="display: flex; flex-direction: column; gap: 16px"><h2 style="margin: 0; font-size: 15px; font-weight: 500; color: {t["mu"]}">{h}</h2>{i}</div>'
        return f'<div style="width: 460px; box-sizing: border-box; padding: 40px; background: {t["bg"]}; color: {t["ink"]}; display: flex; flex-direction: column; gap: 32px">{g("Five colours, one job each",f"""<div style="display: flex; justify-content: space-between">{sw}</div>""")}{g("Five text sizes",ty)}{g("One button per meaning",bt)}{g("One card, one row",rows)}</div>'
    page('Blocks','Building blocks',D,f'<div style="display: flex; height: 1010px">{half(D)}{half(Li)}</div>',1010,920)
for f in os.listdir(OUT):
    if f.endswith('.dc.html'): os.remove(OUT+f)
people(D);posts(D);events(D);spaces(D);chats(D);event(D);event(D,True);profile(D);wheremet(D);chat(D);connect(D);newpost(D);blocks()
people(Li);events(Li);event(Li);profile(Li)
# local preview
os.makedirs(WORK+'/prev',exist_ok=True)
for f in sorted(os.listdir(OUT)):
    if not f.endswith('.dc.html'): continue
    h=open(OUT+f).read(); st=re.search(r'<helmet>(.*?)</helmet>',h,re.S).group(1); b=re.search(r'</helmet>(.*)</x-dc>',h,re.S).group(1)
    st=re.sub(r'<link[^>]*>','',st)
    fontcss=''.join(f"@font-face{{font-family:Lexend;font-weight:{w};src:url(file://{REPO}/frontend/node_modules/@fontsource/lexend-deca/files/lexend-deca-latin-{w}-normal.woff2)}}" for w in(400,500,600))
    open(WORK+'/prev/'+f.replace('.dc.html','.html'),'w').write('<!doctype html><meta charset=utf-8><style>'+fontcss+'</style>'+st+b)
