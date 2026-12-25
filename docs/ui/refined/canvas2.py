import os
HERE=os.environ['DS_HERE']; REPO=os.environ['DS_REPO']; LUCIDE=os.environ['DS_LUCIDE']; SIMPLE=os.environ['DS_SIMPLE']; WORK=os.environ['DS_WORK']
import json,re,os,shutil
c={'v':3,'createdOnFiles':{'v':1},'title':'SocialHub refined design','boards':{},'order':[],'notes':{},'designSystems':[]}
c['pages']=[{'id':'dev','name':'All screens'},{'id':'r1','name':'Earlier ideas'}]; c['launch']={'view':'canvas','page':'dev'}
for b in c['boards'].values(): b['page']='r1'
for n in c['notes'].values(): n['page']='r1'
order=[]
def size(n):
    m=re.search(r'"width":(\d+),"height":(\d+)',open(f'out2/project/{n}.dc.html').read()); return int(m[1]),int(m[2])
Y=0
def put(n,t,x,y,page,inter=False):
    w,h=size(n); c['boards'][n+'.dc.html']={'x':x,'y':y,'w':w,'h':h,'title':t,'page':page,**({'radius':44} if n.startswith('Watch') else {}),**({'is_interactive':True} if inter else {})}; order.append(n+'.dc.html'); return w,h
X=(0,290,760,None,1660); DV=('Apple Watch','iPhone','iPad','','Laptop'); k_=0
STAT={'R2PeopleLong','R2Fallback','PlaceKinds','MacPeopleLong'}
def R(title,*ns):
    global Y,k_
    mh=0
    for x,d,n in zip((0,290,760,1660),('Apple Watch','iPhone','iPad','Laptop'),ns):
        if n: mh=max(mh,put(n,d,x,Y,'dev',n[0]!='W')[1])
    c['notes'][f'd{k_}']={'x':0,'y':Y-230,'text':title,'kind':'title1','maxW':3000,'page':'dev'}; k_+=1; Y+=mh+430
def D(title,w,s): R(title,w,'Ph'+s,'Pad'+s,'Mac'+s)
def S(title,w,s): R(title,w,'S4Ph'+s,'S4Pad'+s,'S4Mac'+s)
R('People','Watch2','R2People','PadPeople','MacPeople')
R('Swipe left or right: play and drag the card',None,'R2Swipe','PadSwipe','MacSwipe')
R('Where are you','WWhere','R2WhereB','PadWhere','MacWhere')
R('Where are you: play and pull down on the iPhone',None,'R2Pull',None,None)
R('Search: results appear while you type','WSearch','R2Search','PadSearch','MacSearch')
D('Filter. Play, then tap interests','WFilter','FiltPeople')
D('Filter: art added, the other interests follow',None,'FiltPeople2')
D('Filter: all interests. Play, then tap',None,'FiltInterests')
R('Person open. Play, then swipe or tap the sections','WatchPerson','PhPerson','PadPersonOpen','MacPersonOpen')
R('Person: About me, after tapping the number',None,'SecPhMore',None,None)
for i,n in enumerate(('About me','Both met','Events','Projects')): R('Person: '+n,None,f'SecPhP{i+1}',f'SecPadP{i+1}',f'SecMacP{i+1}')
D('Your projects: plus creates a new one',None,'MyProj')
D('Create a project',None,'ProjNew')
D('Create a project: contributors',None,'ProjCon')
D('Create a project: made here',None,'ProjSpace')
D('Edit a project',None,'ProjEdit')
D('Project open. Play, then swipe or tap the sections','WProj','Proj')
for n in('About','Comments','People','Events'): D('Project: '+n.replace('People','Contributors'),None,'Proj'+n)
D('Voice comment: x removes the audio, the text stays',None,'ProjVoice')
D('After removing the audio',None,'ProjVoice2')
D('Your own project',None,'ProjOwn')
D('Mention a project in a chat',None,'ProjChat')
D('Being asked to be a contributor',None,'ProjAsk')
R('How you know each other','WRel','PopPhRel4','PopPadRel4','PopMacRel4')
R('Where you met','WMet','PopPhMet4','PopPadMet4','PopMacMet4')
S('Where you met: a place without a photo',None,'Place')
S('The same place on the profile',None,'Prof')
S('Searching for a place: events, spaces and OpenStreetMap',None,'Search')
R('Events','Watch4','R2EventsD','PadEvents','MacEvents')
D('Filter for events',None,'FiltEvents')
D('Create an event',None,'EvNew')
D('Create an event: when',None,'EvWhen')
D('Create an event: where',None,'EvWhere')
D('Create an event: sign-up',None,'EvSign')
D('Edit an event',None,'EvEdit')
D('Event open. Play, then swipe or tap the sections','Watch5','EvA')
for i,n in enumerate(('People','Place','Pictures','More events')): R('Event: '+n,None,f'SecPhE{i+1}',f'SecPadE{i+1}',f'SecMacE{i+1}')
D('Event open, with a wide picture',None,'EvW')
S('Event at a place without a photo',None,'Event')
S('Check in','WCheckin','Checkin')
R('Spaces','WatchSpaces','R2Spaces','PadSpaces','MacSpaces')
D('Filter for spaces',None,'FiltSpaces')
D('Create a space',None,'SpNew')
D('Create a space: opening hours',None,'SpHours')
D('Edit a space',None,'SpEdit')
D('Space open. Play, then swipe or tap the sections','WatchSpace','SpA')
for i,n in enumerate(('About','Projects','People','Pictures','Communities')): R('Space: '+n,None,f'SecPhS{i+1}',f'SecPadS{i+1}',f'SecMacS{i+1}')
S('Navigate','WNav','Navigate')
R('Posts','Watch3','R2PostsB','PadPosts','MacPosts')
D('Plus button: play, press plus at the top, then scroll and press it again',None,'Play')
D('Plus at the top: the box opens in place','WWrite','Top')
D('Plus further down: the box comes in from the top, your place stays',None,'Over')
D('Writing a post: who can see it with one tap, place as a picture',None,'Write')
D('Public post: play, tap your profiles on or off, and switch who can see it',None,'Pub')
D('Writing a post: tap on plus',None,'Plus')
S('Who can see it','WWho','Audience')
S('Post later',None,'Later')
S('Poll',None,'Poll')
D('Post open','WatchPost','Post')
D('Post open, with comments',None,'Comments')
R('Chats','Watch6','R2ChatsC','PadChatsList','MacChatsList')
R('Chat open','Watch7','PhChat','PadChats','MacChats')
R('Emoji','Watch7e','R2Emoji','PadEmoji','MacEmoji')
R('Stickers','Watch7b','R2Stickers','PadStickers','MacStickers')
R('Recording: the words appear while you speak','Watch7a','PhRec','PadRec','MacRec')
S('Invite people',None,'Invite')
R('Share my profile','Watch8','R2Connect','PadConnect','MacConnect')
D('Share my profile: scan',None,'Scan')
D('Share my profile: add someone without scanning',None,'AddNo')
R('Settings','WSettings','R2Settings','PadSettings','MacSettings')
R('Privacy with recording mode',None,'R2Privacy','PadPrivacy',None)
S('Gift for the first 100',None,'Gift')
R('Buttons get smaller while you scroll: play and scroll',None,'R2Scroll',None,None)
R('Apple Watch: the buttons behind the tab button','Watch1',None,None,None)
R('Laptop: change the section while something stays open',None,None,None,'MacPostsPerson')
R('Laptop: Events with a chat open',None,None,None,'MacEventsChat')
x=0; mh=0
for n,t in(('R2Fallback','Events without a picture'),('PlaceKinds','Places without a photo')): w,h=put(n,t,x,Y,'dev'); x+=w+80; mh=max(mh,h)
c['notes']['dmore']={'x':0,'y':Y-230,'text':'Pictures when there is none','kind':'title1','maxW':3000,'page':'dev'}
y2=0
def row(names,title,key):
    global y2
    x=mh=0
    for n,t in names: w,h=put(n,t,x,y2,'r1',False); x+=w+80; mh=max(mh,h)
    c['notes'][key]={'x':0,'y':y2-230,'text':title,'kind':'title1','maxW':1800,'page':'r1'}; y2+=mh+430
row([('ColorBerryLight','Berry, light'),('R2SettingsLight','Settings, light')],'Light colours','r2e')
row([('PhRelation','Slide-up, idea 1'),('PhMet','Idea 1'),('PopPhRel2','Idea 2'),('PopPhMet2','Idea 2'),('PopPhRel3','Idea 3'),('PopPhMet3','Idea 3'),('PadRelation','iPad, idea 1'),('PadMet','iPad, idea 1')],'Pop-ups not chosen','r2g')
row([('MacRelation','Laptop, idea 1'),('MacMet','Idea 1'),('PopMacRel2','Idea 2'),('PopMacMet2','Idea 2'),('PopMacRel3','Idea 3'),('PopMacMet3','Idea 3'),('MacPeopleLong','People, whole page')],'Pop-ups not chosen, laptop','r2h')
row([('R2PostsWrite','Writing A'),('R2PostsWriteB','Writing B'),('R2PostsPlus','Plus'),('R2PostsWho','Audience'),('R2Filter','Filter'),('R2PullMid','Half way'),('R2PullOpen','Open'),('R2ScrollSmall','Buttons collapsed'),('PhPersonMid','Between two sections')],'Earlier versions','r2f')
row([('R2Posts','Post box A'),('R2PostsC','Post box C'),('R2Events','Events A'),('R2EventsB','Events B'),('R2EventsC','Events C'),('R2Chats','Chats A'),('R2ChatsB','Chats B'),('R2PeopleLong','People'),('PhEvM','Event at an address'),('PadEvM','iPad'),('MacEvM','Laptop')],'Earlier versions','r2i')
c['order']=c['order']+order
old={k for k,b in c['boards'].items() if b['page']=='r1'}
LK={'R2Chats':'R2ChatsC','R2Events':'R2EventsD','R2Posts':'R2PostsB','R2Filter':'PhFiltPeople','Profile':'PhPerson','Event':'PhEvA','Chat':'PhChat','NewPost':'PhTop','Connect':'R2Connect','Main':'R2People','Posts':'R2PostsB','Events':'R2EventsD','Chats':'R2ChatsC','Spaces':'R2Spaces'}
TWIN={'PhPerson':('PadPersonOpen','MacPersonOpen'),'PhEvA':('PadEvA','MacEvA'),'PhChat':('PadChats','MacChats'),'PhTop':('PadTop','MacTop'),'R2Connect':('PadConnect','MacConnect'),'R2ChatsC':('PadChatsList','MacChatsList'),'R2EventsD':('PadEvents','MacEvents'),'R2PostsB':('PadPosts','MacPosts'),'R2People':('PadPeople','MacPeople'),'R2Spaces':('PadSpaces','MacSpaces'),'PhSpA':('PadSpA','MacSpA'),'PhProj':('PadProj','MacProj'),'PhFiltPeople':('PadFiltPeople','MacFiltPeople'),'PhProjSpace':('PadProjSpace','MacProjSpace'),'PhProjCon':('PadProjCon','MacProjCon'),'PhPlus':('PadPlus','MacPlus')}
chg=[]
for k in c['boards']:
    if k in old: continue
    w=1 if c['boards'][k]['w']==820 else 2 if c['boards'][k]['w']==1440 else 0; h=open('out2/project/'+k).read()
    def f(m): n=LK.get(m[1],m[1]); n=TWIN[n][w-1] if w and n in TWIN else n; return f'href="{n}.dc.html"'
    x=re.sub(r'href="([A-Za-z0-9]+)\.dc\.html"',f,h)
    if x!=h: open('out2/project/'+k,'w').write(x); chg.append(k)
json.dump(chg,open('chg.json','w'))
c['boards']={k:b for k,b in c['boards'].items() if k not in old}; c['order']=[k for k in c['order'] if k not in old]; order=[k for k in order if k not in old]
c['notes']={k:n for k,n in c['notes'].items() if n['page']!='r1'}; c['pages']=c['pages'][:1]
json.dump(c,open('out2/project/canvas.json','w'),indent=1); json.dump(sorted(old),open('old.json','w'))
have={f for f in os.listdir('out2/project') if f.endswith('.dc.html')}; assert not set(order)-have,set(order)-have
