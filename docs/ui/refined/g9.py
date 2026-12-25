# ---------- every section, one board each
SECN={}
for key,fn,tab in(('P',lambda w,wd,bg: person(w,wd,bg),'People'),('E',lambda w,wd,bg: evpage('A',w,wd,bg),'Events'),('S',lambda w,wd,bg: sppage('A',w,wd,bg),'Spaces')):
    for i_ in range(6 if key=='S' else 5):
        ST[0]=str(i_)
        x,js=fn(390,False,t['bg']); page(f'SecPh{key}{i_}','iPhone, section',t,x+topb(tab),h=1400,over=navb(tab,False)); setjs(f'SecPh{key}{i_}',js)
        x,js=fn(820,True,t['bg']); page(f'SecPad{key}{i_}','iPad, section',t,x+topb(tab),h=1180,w=820,over=navb(tab,True)); setjs(f'SecPad{key}{i_}',js)
ST[0]='0'
