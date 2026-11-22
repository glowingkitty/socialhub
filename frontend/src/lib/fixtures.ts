import type { Person, Post, EventItem, SpaceItem, Conversation, SharePreset, Project, HomeAddress, Visit } from './types';
export const people: Person[] = [
 { id:'marco',name:'Marco Weber',handle:'marco',location:'Berlin',tagline:'Making things. Meeting people.',about:'Designer, weekend maker, and a firm believer in doing things together. Usually at xHain, trying a new craft, or finding a good spot by the water.',avatar:'/images/marco.jpg',cover:'/images/workshop.jpg',connected:true,following:true,mutual:8,interests:['Making','Design','Community'] },
 { id:'lena',name:'Lena Fischer',handle:'lena',location:'Berlin',tagline:'A little more art in everyday life.',about:'Illustrator and enthusiastic beginner at everything else. I host a small drawing circle and love meeting people over a shared project.',avatar:'/images/lena.jpg',cover:'/images/art.jpg',connected:true,following:true,mutual:5,interests:['Art','Drawing','Coffee'] },
 { id:'christopher',name:'Christopher Lang',handle:'christopher',location:'Berlin',tagline:'Code, crafts & good company.',about:'Software developer by day, curious maker by evening. Come say hello at our next crafting night — no experience needed.',avatar:'/images/christopher.jpg',cover:'/images/craft.jpg',connected:true,following:true,mutual:12,interests:['Technology','Crafting','Cycling'] },
 { id:'amina',name:'Amina Hassan',handle:'amina',location:'Berlin',tagline:'Growing things, together.',about:'Community gardener, photographer, and collector of nice conversations. Working on a greener neighbourhood, one planter at a time.',avatar:'/images/amina.jpg',cover:'/images/garden.jpg',connected:false,following:false,mutual:3,interests:['Gardening','Photography','Food'] },
 { id:'jonas',name:'Jonas Richter',handle:'jonas',location:'Berlin',tagline:'Always up for a bike ride.',about:'Exploring the city on two wheels. I like slow Sundays, repair cafés, and taking the scenic route home.',avatar:'/images/jonas.jpg',cover:'/images/cycling.jpg',connected:false,following:true,mutual:4,interests:['Cycling','Repair','Outdoors'] },
 { id:'sofia',name:'Sofia Martins',handle:'sofia',location:'Porto',tagline:'Food is better when shared.',about:'Home cook and ceramics learner. Building a little supper club for new and old friends in Berlin.',avatar:'/images/sofia.jpg',cover:'/images/dinner.jpg',connected:false,following:false,mutual:2,interests:['Cooking','Ceramics','Music'] },
 { id:'noah',name:'Noah Becker',handle:'noah',location:'Hamburg',tagline:'A new idea every day.',about:'Music, creative coding, and open community spaces. Visiting Berlin soon and looking forward to catching up.',avatar:'/images/noah.jpg',cover:'/images/city.jpg',connected:true,following:true,mutual:6,interests:['Music','Code','Travel'] },
 { id:'ellie',name:'Ellie Nguyen',handle:'ellie',location:'Hannover',tagline:'Let’s make something useful.',about:'Product tinkerer, occasional woodworker, and very enthusiastic tea drinker. Happy to help with your next idea.',avatar:'/images/ellie.jpg',cover:'/images/makerspace.jpg',connected:false,following:false,mutual:1,interests:['Woodwork','Design','Tea'] }
];
export const me: Person = { ...people[0],id:'me',name:'Alex Morgan',handle:'alex',avatar:'/images/alex.jpg',tagline:'Here for the people and the possibilities.',about:'New connections, small adventures, and making things with good people. Based in Berlin. Say hello!',connected:true,mutual:0,interests:['Community','Design','Outdoors'] };
export const posts: Post[] = [
 {id:'craft-night',authorId:'marco',text:'A table full of half-finished ideas and really good company. Thanks to everyone who came to crafting night at xHain! Who’s joining us again on Friday?',time:'2 min ago',audience:'met',image:'/images/craft.jpg',imageAlt:'A welcoming workshop table with creative materials',liked:false,likes:12,comments:[{id:'c1',author:'Lena',text:'Already looking forward to the next one!'}]},
 {id:'drawing',authorId:'lena',text:'A small reminder to make something just for the joy of making it. This afternoon’s colour experiments — still finding my way, and that’s the fun part.',time:'24 min ago',audience:'public',image:'/images/art.jpg',imageAlt:'Colourful art and painting materials',mediaLayout:'portrait',liked:true,likes:24,comments:[]},
 {id:'garden',authorId:'amina',text:'We have two spots left for Saturday’s community garden afternoon. No green thumb required. Bring yourself; we’ll bring the tea and the spare gloves. 🌱',time:'1 hour ago',audience:'public',image:'/images/garden.jpg',imageAlt:'Green plants in a community garden',liked:false,likes:8,comments:[]},
 {id:'studio-motion',authorId:'lena',text:'Eight seconds of colour. A small illustrative motion study, with a soft generated tone — best enjoyed slowly.',time:'90 min ago',audience:'public',image:'/images/art.jpg',video:'/media/studio-moment.mp4',mediaLayout:'portrait',imageAlt:'Illustrative colour study made from the demo art photograph',liked:false,likes:7,comments:[]},
 {id:'repair',authorId:'christopher',text:'Fixed my favourite lamp instead of replacing it. A tiny win for the week. If you have something that needs a second life, bring it to the repair café on Sunday.',time:'2 hours ago',audience:'met',liked:false,likes:6,comments:[]},
 {id:'canal-loop',authorId:'jonas',text:'Took the long way home along the canal before the rain. There’s a new bench by the footbridge — good spot for a flask of coffee. Anyone up for a gentle Sunday loop?',time:'3 hours ago',audience:'met',image:'/images/cycling.jpg',imageAlt:'Bicycles ready for an easy ride around the neighbourhood',liked:false,likes:9,comments:[{id:'loop-c1',author:'Marco',text:'Count me in. Slow pace and a coffee stop sounds perfect.'},{id:'loop-c2',author:'Sofia',text:'I can join for the first half!'}]},
 {id:'supper-leftovers',authorId:'sofia',text:'The best part of cooking for friends: lunch is already sorted for tomorrow. This lentil stew freezes well, too. Happy to send the recipe if you’d like it.',time:'4 hours ago',audience:'met',image:'/images/dinner.jpg',imageAlt:'A table set for a shared meal with friends',liked:true,likes:16,comments:[{id:'supper-c1',author:'Lena',text:'Yes please — especially the bit about those crispy onions.'}]},
 {id:'woodwork-question',authorId:'ellie',text:'A question for the woodworkers here: what finish would you use on a little kitchen shelf? I’m using reclaimed pine and would rather keep the texture than make it glossy.',time:'5 hours ago',audience:'met',liked:false,likes:4,comments:[{id:'wood-c1',author:'Marco',text:'Hard-wax oil worked well on ours. I have a spare sample you can try.'}]},
 {id:'garden-notes',authorId:'amina',text:'We counted six kinds of bee in the garden this morning. The late flowers are still earning their keep. Leaving a few stems standing over winter makes a real difference.',time:'6 hours ago',audience:'public',image:'/images/garden.jpg',imageAlt:'Late-season greenery and flowers in the community garden',liked:false,likes:21,comments:[{id:'garden-c1',author:'Sofia',text:'The little sign with the bee drawings is lovely.'},{id:'garden-c2',author:'Ellie',text:'Borrowing this idea for our courtyard.'}]},
 {id:'quiet-sunday',authorId:'lena',text:'A page from today’s sketchbook. Some days it’s enough to draw the same cup three times and notice something different each time. No finished project to show, just a good hour.',time:'Yesterday, 16:20',audience:'met',image:'/images/art.jpg',imageAlt:'Paints and sketchbook materials spread out for a quiet afternoon',liked:false,likes:13,comments:[]},
 {id:'hamburg-visit',authorId:'noah',text:'Train booked: I’ll be in Berlin next weekend. Would love to see a few familiar faces, catch something small and live, and find out which bakery I’ve missed this year.',time:'Yesterday, 14:05',audience:'met',image:'/images/city.jpg',imageAlt:'An everyday city street ready to explore on foot',liked:false,likes:11,comments:[{id:'visit-c1',author:'Christopher',text:'Friday at xHain? There’s usually tea and someone making a strange instrument.'}]},
 {id:'repair-cafe-update',authorId:'christopher',text:'Sunday repair café update: we’ll have someone who knows sewing machines as well as the usual electronics table. Bring the cable or power supply with your item — it saves a lot of guessing.',time:'Yesterday, 11:40',audience:'public',image:'/images/workshop.jpg',imageAlt:'A shared workshop with space for practical repairs',liked:false,likes:18,comments:[{id:'repair-c1',author:'Jonas',text:'I’ll bring my bike light and its charger this time.'}]},
 {id:'small-workshop-win',authorId:'marco',text:'The wobbly stool is finally a non-wobbly stool. Thank you, Ellie, for the extra pair of hands and for asking whether we had checked the floor first. We had not.',time:'Yesterday, 09:10',audience:'met',liked:false,likes:14,comments:[{id:'stool-c1',author:'Ellie',text:'A very important part of the scientific method.'},{id:'stool-c2',author:'Lena',text:'I love this progress report.'}]},
 {id:'open-workbench',authorId:'ellie',text:'We’re clearing a shared workbench on Thursday evening. If you have a small project that has been waiting for “when there’s space”, this might be your moment. Beginners very welcome.',time:'Monday, 18:30',audience:'public',image:'/images/makerspace.jpg',imageAlt:'An open makerspace with a communal workbench',liked:false,likes:12,comments:[{id:'bench-c1',author:'Amina',text:'Could I bring the broken handle from our watering can?'}]},
 {id:'friends-playlist',authorId:'sofia',text:'Added everyone’s supper-club song suggestions to one playlist. It goes from quiet piano to very enthusiastic disco in about twelve minutes, which feels about right for this group.',time:'Monday, 12:15',audience:'met',liked:false,likes:10,comments:[{id:'music-c1',author:'Noah',text:'The unexpected disco was my contribution. You’re welcome.'}]}
];
export const spaces: SpaceItem[] = [
 {id:'xhain',title:'xHain Hack & Makespace',distance:'800 m away',rating:'4.8 · 213 ratings',image:'/images/workshop.jpg',description:'A space for curious people to build, repair, learn, and meet. From electronics to textiles, bring an idea or just your curiosity. Everyone is welcome at open evenings.',category:'Hack & makespace',visitors:['christopher','marco','lena'],saved:false,address:'Grünberger Straße 16, Berlin',hours:'Open community evening · Mon, 19:00–22:00',x:64,y:48,latitude:52.5132,longitude:13.4537},
 {id:'garden',title:'Neighbourhood Garden',distance:'1.2 km away',rating:'4.9 · 86 ratings',image:'/images/garden.jpg',description:'A shared green corner of the city. Grow something, lend a hand, or sit down for a conversation. Our Saturday afternoons are open to everyone.',category:'Community garden',visitors:['amina','sofia'],saved:false,address:'Community allotment, Kreuzberg, Berlin',hours:'Open Saturday · 14:00–18:00',x:34,y:69,latitude:52.4964,longitude:13.4304},
 {id:'studio',title:'The Open Studio',distance:'1.8 km away',rating:'4.7 · 124 ratings',image:'/images/art.jpg',description:'A friendly studio for drawing, painting, and working alongside other creative people. Drop in for an open table or join one of our weekly sessions.',category:'Art community',visitors:['lena','ellie'],saved:true,address:'Studio courtyard, Neukölln, Berlin',hours:'Open today · 12:00–20:00',x:76,y:76,latitude:52.4838,longitude:13.4317},
 {id:'cafe',title:'Common Ground Café',distance:'650 m away',rating:'4.8 · 172 ratings',image:'/images/dinner.jpg',description:'Good coffee and room to meet. A neighbourhood living room with shared tables, board games, and a regular community supper.',category:'Community café',visitors:['jonas','marco'],saved:false,address:'Neighbourhood square, Friedrichshain, Berlin',hours:'Open today · 09:00–21:00',x:47,y:32,latitude:52.5262,longitude:13.4362},
 {id:'werkhaus-potsdam',title:'Werkhaus by the Lake',distance:'31 km away',rating:'4.6 · 58 ratings',image:'/images/makerspace.jpg',description:'A small shared workshop near the water in Potsdam: wood, bikes and a sunny bench outside. Open evenings for anyone who wants to fix or build something.',category:'Makerspace',visitors:['noah','ellie'],saved:false,address:'Am Kanal 4, Potsdam',hours:'Open today · 16:00–22:00',x:10,y:90,latitude:52.3989,longitude:13.0657},
 {id:'loft-leipzig',title:'Westwerk Community Loft',distance:'148 km away',rating:'4.7 · 91 ratings',image:'/images/city.jpg',description:'A bright former factory floor in Leipzig with long tables, a print corner and regular open evenings for new people in town.',category:'Community space',visitors:['sofia'],saved:false,address:'Karl-Heine-Straße 85, Leipzig',hours:'Open today · 10:00–20:00',x:90,y:95,latitude:51.3329,longitude:12.3381}
];
export const events: EventItem[] = [
 {id:'crafting',title:'Neurodivergent Crafting Night',venue:'xHain Hack & Makespace',spaceId:'xhain',date:'Fri, Oct 23',time:'18:00–21:00',image:'/images/craft.jpg',description:'A relaxed evening of making things together. Bring a project, try something new, or just enjoy the company. There is no pressure to finish anything. Quiet corner available; all skill levels welcome.',category:'Crafting',attendees:['christopher','marco','lena'],going:false,address:'Grünberger Straße 16, Berlin',x:64,y:48,latitude:52.5132,longitude:13.4537},
 {id:'garden-afternoon',title:'An Afternoon in the Garden',venue:'Neighbourhood Garden',spaceId:'garden',date:'Sat, Oct 24',time:'14:00–17:00',image:'/images/garden.jpg',description:'Help us plant the next season, swap a few stories, and enjoy some tea in the garden. Tools and spare gloves provided. Come for ten minutes or stay all afternoon.',category:'Outdoors',attendees:['amina','sofia'],going:false,address:'Community allotment, Kreuzberg, Berlin',x:34,y:69,latitude:52.4964,longitude:13.4304},
 {id:'drawing-circle',title:'Sunday Drawing Circle',venue:'The Open Studio',spaceId:'studio',date:'Sun, Oct 25',time:'15:00–17:30',image:'/images/art.jpg',description:'A welcoming drawing circle for beginners and experienced doodlers alike. We will share a few prompts, draw together, and see where the afternoon takes us.',category:'Art',attendees:['lena','ellie'],going:true,address:'Studio courtyard, Neukölln, Berlin',x:76,y:76,latitude:52.4838,longitude:13.4317},
 {id:'community-supper',title:'A Table for Everyone',venue:'Common Ground Café',spaceId:'cafe',date:'Thu, Oct 29',time:'19:00–22:00',image:'/images/dinner.jpg',description:'Our monthly community supper. Bring a small dish or just bring yourself. A chance to slow down, share food, and meet someone new.',category:'Food',attendees:['sofia','jonas','marco'],going:false,address:'Neighbourhood square, Friedrichshain, Berlin',x:47,y:32,latitude:52.5262,longitude:13.4362},
 {id:'lake-walk',title:'Slow Walk Around the Lake',venue:'Werkhaus by the Lake',spaceId:'werkhaus-potsdam',date:'Sat, Oct 24',time:'11:00–13:00',image:'/images/garden.jpg',description:'An easy walk around the lake at a chatting pace, followed by tea at the workshop. Newcomers to Potsdam are very welcome.',category:'Outdoors',attendees:['noah'],going:false,address:'Am Kanal 4, Potsdam',x:12,y:88,latitude:52.3995,longitude:13.0671},
 {id:'bike-repair-potsdam',title:'Evening Bike Repair',venue:'Werkhaus by the Lake',spaceId:'werkhaus-potsdam',date:'Tue, Oct 27',time:'18:00–20:30',image:'/images/cycling.jpg',description:'Bring a bike that needs some love. Tools, spare parts and patient helpers are there; you do the fixing, we help.',category:'Repair',attendees:['jonas','ellie'],going:false,address:'Am Kanal 4, Potsdam',x:11,y:91,latitude:52.3986,longitude:13.0662},
 {id:'zine-fair',title:'Small Zine Fair',venue:'Westwerk Community Loft',spaceId:'loft-leipzig',date:'Sun, Nov 8',time:'12:00–18:00',image:'/images/art.jpg',description:'Tables of self-made zines, comics and prints, and a corner to make your first one. Free entry.',category:'Art',attendees:['lena','sofia'],going:false,address:'Karl-Heine-Straße 85, Leipzig',x:91,y:94,latitude:51.3332,longitude:12.3388}
];
export const conversations: Conversation[] = [
 {id:'christopher',personIds:['christopher'],title:'Christopher Lang',unread:2,messages:[{id:'m1',authorId:'christopher',text:'Hey Alex! Are you coming to crafting night on Friday?',time:'10:24'},{id:'m2',authorId:'me',text:'Absolutely! I’ll bring the little lamp I’ve been working on.',time:'10:26'},{id:'m3',authorId:'christopher',text:'Perfect. I’ll save you a seat. See you at xHain around 6?',time:'10:28'}]},
 {id:'lena',personIds:['lena'],title:'Lena Fischer',unread:0,messages:[{id:'m4',authorId:'lena',text:'Thanks for sharing those photos! The colours turned out beautifully.',time:'Yesterday'},{id:'m5',authorId:'me',text:'Such a lovely afternoon. Let’s do it again soon!',time:'Yesterday'}]},
 {id:'makers',personIds:['marco','christopher','ellie'],title:'Friday Makers',unread:3,messages:[{id:'m6',authorId:'marco',text:'Who’s bringing snacks this week? I can bring tea.',time:'09:12'},{id:'m7',authorId:'ellie',text:'I’m on cake duty 🍰',time:'09:15'}]},
 {id:'sofia',personIds:['sofia'],title:'Sofia Martins',unread:0,messages:[{id:'m8',authorId:'sofia',text:'Lovely to meet you at the supper! Here’s to more shared tables.',time:'Monday'}]}
];

export const sharePresets: SharePreset[] = [
 {id:'default',name:'Default',displayName:'Alex',channels:['Public profile','Phone','Signal','Instagram'],color:'#ae5136'},
 {id:'community',name:'SubCommunityX',displayName:'Alex Makes',channels:['Public profile','Signal','Instagram'],color:'#167b80'},
 {id:'public',name:'Public profile',displayName:'Alex',channels:['Public profile'],color:'#d27b32'}
];
export const projects: Project[] = [
 {id:'repair-library',title:'The repair library',description:'A shared collection of repair notes, useful tools and small fixes. Bring a broken thing and learn alongside someone who has tried it before.',image:'/images/workshop.jpg',memberIds:['marco','christopher','ellie'],spaceId:'xhain'},
 {id:'green-corners',title:'Greener corners',description:'Turning overlooked corners into places to grow, sit and get to know the neighbours. Our next step is a shared herb planter.',image:'/images/garden.jpg',memberIds:['amina','sofia'],spaceId:'garden'},
 {id:'open-sketchbook',title:'An open sketchbook',description:'Small drawing prompts and an open table. A community collection of drawings made together, one Sunday at a time.',image:'/images/art.jpg',memberIds:['lena','noah','me'],spaceId:'studio'}
];

people.push(
 {...people[6],id:'ava',name:'Ava Koch',handle:'ava',tagline:'Small stages, big ideas.',avatar:'/images/lena.jpg',cover:'/images/art.jpg'},
 {...people[6],id:'ben',name:'Ben Hansen',handle:'ben',tagline:'Repairing things together.',avatar:'/images/jonas.jpg',cover:'/images/workshop.jpg'},
 {...people[6],id:'mira',name:'Mira Wolf',handle:'mira',tagline:'A sketchbook for every journey.',avatar:'/images/sofia.jpg',cover:'/images/city.jpg'}
);

// Current city is explicitly shared presence. Home city/country describe origin
// and are never used to imply that a followed person is currently there.
const circleMetadata:Record<string,Pick<Person,'currentCity'|'homeCity'|'country'|'closeFriend'>>={
 marco:{currentCity:'Berlin',homeCity:'Berlin',country:'Germany',closeFriend:true},
 lena:{currentCity:'Berlin',homeCity:'Hamburg',country:'Germany',closeFriend:true},
 christopher:{currentCity:'Berlin',homeCity:'Berlin',country:'Germany',closeFriend:false},
 amina:{currentCity:null,homeCity:'Berlin',country:'Germany',closeFriend:false},
 jonas:{currentCity:null,homeCity:'Berlin',country:'Germany',closeFriend:false},
 sofia:{currentCity:null,homeCity:'Porto',country:'Portugal',closeFriend:false},
 noah:{currentCity:'Hamburg',homeCity:'Hamburg',country:'Germany',closeFriend:false},
 ellie:{currentCity:null,homeCity:'Hannover',country:'Germany',closeFriend:false},
 ava:{currentCity:'Potsdam',homeCity:'Hamburg',country:'Germany',closeFriend:true},
 ben:{currentCity:'Potsdam',homeCity:'Berlin',country:'Germany',closeFriend:false},
 mira:{currentCity:'Leipzig',homeCity:'Leipzig',country:'Germany',closeFriend:true},
};
for(const person of people)Object.assign(person,circleMetadata[person.id]);
/**
 * "Visiting <city>" (city centre only, never a position; ends at `until`). Berlin gets
 * four visible visitors (met or close friends, each audience respected) plus two that
 * must stay hidden: Rowan shares with close friends only and isn't yours, Inês is only
 * followed. Elsewhere: Christopher in Leipzig, Lena in Potsdam, Ben in Hamburg; Marco's
 * Hamburg visit is paused (hidden).
 */
const CITY_CENTRES:Record<string,{city:string;country:string;latitude:number;longitude:number}>={
 berlin:{city:'Berlin',country:'Germany',latitude:52.52,longitude:13.405},
 hamburg:{city:'Hamburg',country:'Germany',latitude:53.5511,longitude:9.9937},
 leipzig:{city:'Leipzig',country:'Germany',latitude:51.3397,longitude:12.3731},
 potsdam:{city:'Potsdam',country:'Germany',latitude:52.3906,longitude:13.0645},
};
const daysFromNow=(days:number)=>{const end=new Date();end.setDate(end.getDate()+days);end.setHours(20,0,0,0);return end.toISOString();};
export const fixtureVisits:Record<string,Visit>={
 noah:{...CITY_CENTRES.berlin,until:daysFromNow(3),audience:'met'},
 ava:{...CITY_CENTRES.berlin,until:daysFromNow(2),audience:'met'},
 mira:{...CITY_CENTRES.berlin,until:daysFromNow(5),audience:'met'},
 christopher:{...CITY_CENTRES.leipzig,until:daysFromNow(4),audience:'met'},
 lena:{...CITY_CENTRES.potsdam,until:daysFromNow(1),audience:'met'},
 ben:{...CITY_CENTRES.hamburg,until:daysFromNow(6),audience:'met'},
 marco:{...CITY_CENTRES.hamburg,until:daysFromNow(2),audience:'met',paused:true},
};
for(const person of people)if(fixtureVisits[person.id])person.visiting=fixtureVisits[person.id];
Object.assign(me,{currentCity:'Berlin',homeCity:'Berlin',country:'Germany',closeFriend:false});

people.push(
 {...people[0],id:'ravi',name:'Ravi Mehta',handle:'ravi',location:'Hamburg',currentCity:'Hamburg',homeCity:'Bremen',country:'Germany',closeFriend:true,homeAddress:{label:'Weserhang 21, 28199 Bremen, Germany',street:'Weserhang',housenumber:'21',postcode:'28199',city:'Bremen',country:'Germany',latitude:53.0712,longitude:8.8121,source:'search'},tagline:'A workshop and a pot of tea.',about:'I build small furniture and help at an open workshop in Hamburg. Always happy to trade notes about a stubborn repair.',avatar:'/images/christopher.jpg',cover:'/images/workshop.jpg',interests:['Woodwork','Repair','Tea']},
 {...people[2],id:'rowan',name:'Rowan Keller',handle:'rowan',location:'Leipzig',currentCity:'Leipzig',homeCity:'Leipzig',country:'Germany',closeFriend:false,tagline:'A little music after work.',about:'We met at the community repair weekend. I’m sharing a few small concerts and neighbourhood projects in Leipzig.',avatar:'/images/ellie.jpg',cover:'/images/city.jpg',interests:['Music','Repair','Walking']},
 {...people[4],id:'karla',name:'Karla Hoffmann',handle:'karla',location:'Cologne',currentCity:null,homeCity:'Cologne',country:'Germany',closeFriend:false,homeAddress:{label:'Domhofgasse 3, 50667 Cologne, Germany',street:'Domhofgasse',housenumber:'3',postcode:'50667',city:'Cologne',country:'Germany',latitude:50.9391,longitude:6.9581,source:'search'},tagline:'Looking for the small good things.',about:'Originally from Cologne, currently spending a season in Paris. I share public notes about local food and everyday design.',avatar:'/images/sofia.jpg',cover:'/images/dinner.jpg',interests:['Food','Design','Travel']},
 {...people[4],id:'emil',name:'Emil Wagner',handle:'emil',location:'Munich',currentCity:null,homeCity:'Munich',country:'Germany',closeFriend:false,tagline:'Better streets, one conversation at a time.',about:'From Munich and spending this month in Berlin. Following along does not mean we have met; my updates here are public.',avatar:'/images/marco.jpg',cover:'/images/cycling.jpg',interests:['Cycling','Cities','Community']},
 {...people[4],id:'ines',name:'Inês Almeida',handle:'ines',location:'Porto',currentCity:null,homeCity:'Porto',country:'Portugal',closeFriend:false,tagline:'Drawing the places between places.',about:'From Porto, visiting Berlin for a short illustration project. Sharing public sketches and small observations.',avatar:'/images/lena.jpg',cover:'/images/art.jpg',interests:['Art','Illustration','Travel']},
 {...people[4],id:'lucas',name:'Lucas Silva',handle:'lucas',location:'Lisbon',currentCity:null,homeCity:'Lisbon',country:'Portugal',closeFriend:false,tagline:'Good coffee and open tables.',about:'Lisbon is home. I share public invitations from a community kitchen and a few recipes that work for a crowd.',avatar:'/images/jonas.jpg',cover:'/images/dinner.jpg',interests:['Cooking','Coffee','Community']},
 {...people[4],id:'freja',name:'Freja Nielsen',handle:'freja',location:'Aarhus',currentCity:null,homeCity:'Aarhus',country:'Denmark',closeFriend:false,tagline:'Mending, making, passing it on.',about:'From Aarhus, currently working in Copenhagen. Public notes from a little textiles circle and our shared tool cupboard.',avatar:'/images/amina.jpg',cover:'/images/craft.jpg',interests:['Textiles','Repair','Design']},
 {...people[4],id:'mads',name:'Mads Jensen',handle:'mads',location:'Copenhagen',currentCity:null,homeCity:'Copenhagen',country:'Denmark',closeFriend:false,tagline:'A slow route through the city.',about:'Originally from Copenhagen, now on a project in Stockholm. Sharing public cycling routes and neighbourhood finds.',avatar:'/images/christopher.jpg',cover:'/images/cycling.jpg',interests:['Cycling','Travel','Photography']},
 {...people[4],id:'nora',name:'Nora Stein',handle:'nora',location:'Berlin',currentCity:null,homeCity:'Berlin',country:'Germany',closeFriend:false,tagline:'A Berlin notebook, carried elsewhere.',about:'From Berlin and currently in Vienna. My public notes follow community gardens and the people who keep them growing.',avatar:'/images/sofia.jpg',cover:'/images/garden.jpg',interests:['Gardening','Photography','Travel']},
);
// Visitors pushed above: Ravi (close friend, close-friends audience) is shown; Rowan
// (close-friends audience, not your close friend) and Inês (only followed) stay hidden.
Object.assign(fixtureVisits,{
 ravi:{...CITY_CENTRES.berlin,until:daysFromNow(4),audience:'close-friends'},
 rowan:{...CITY_CENTRES.berlin,until:daysFromNow(3),audience:'close-friends'},
 ines:{...CITY_CENTRES.berlin,until:daysFromNow(5),audience:'met'},
} satisfies Record<string,Visit>);
for(const id of ['ravi','rowan','ines']){const person=people.find((item)=>item.id===id);if(person)person.visiting=fixtureVisits[id];}
posts.push(
 {id:'potsdam-table',authorId:'ava',text:'We found a sunny table for the drawing circle in Potsdam. Bring a pencil; there is always spare paper.',time:'Yesterday, 08:45',audience:'met',image:'/images/art.jpg',imageAlt:'Art materials ready for a relaxed drawing circle',liked:false,likes:7,comments:[]},
 {id:'leipzig-colours',authorId:'mira',text:'The Leipzig sketchbook walk is back this weekend. A familiar corner looks different when you stop for ten minutes.',time:'Yesterday, 08:20',audience:'met',liked:false,likes:5,comments:[]},
 {id:'hamburg-workshop',authorId:'ravi',text:'A small Hamburg workshop update: the shared cupboard finally has labels. Finding the right clamp is much easier now.',time:'Yesterday, 08:00',audience:'met',image:'/images/workshop.jpg',imageAlt:'Tools and tables in a shared workshop',liked:false,likes:8,comments:[]},
 {id:'potsdam-repair',authorId:'ben',text:'The open repair table in Potsdam has room for one more lamp or radio on Sunday. Happy to help you work out where to start.',time:'Tuesday, 18:40',audience:'met',liked:false,likes:6,comments:[]},
 {id:'leipzig-listening',authorId:'rowan',text:'A quiet concert in Leipzig after a busy week. The room is small, the tea is good, and everyone is welcome.',time:'Tuesday, 17:30',audience:'public',liked:false,likes:9,comments:[]},
 {id:'jonas-public-notebook',authorId:'jonas',text:'A public note from Lisbon: a courtyard repair café reminded me of home in Berlin. Same patient conversations, different tiles.',time:'Tuesday, 16:45',audience:'public',image:'/images/cycling.jpg',imageAlt:'A bicycle beside a neighbourhood meeting place',liked:false,likes:10,comments:[]},
 {id:'nora-public-garden',authorId:'nora',text:'Originally from Berlin, currently in Vienna: today’s public garden walk ended with a very useful conversation about rainwater.',time:'Tuesday, 16:20',audience:'public',liked:false,likes:4,comments:[]},
 {id:'karla-public-table',authorId:'karla',text:'From Cologne, with a public postcard from Paris. We cooked for twelve people with four pans and a surprisingly calm kitchen.',time:'Tuesday, 15:30',audience:'public',image:'/images/dinner.jpg',imageAlt:'A table set for a shared meal',liked:false,likes:13,comments:[]},
 {id:'emil-public-cycling',authorId:'emil',text:'From Munich and visiting Berlin this month. Sharing a public invitation to a slow neighbourhood ride on Saturday.',time:'Tuesday, 15:00',audience:'public',liked:false,likes:6,comments:[]},
 {id:'ines-public-sketch',authorId:'ines',text:'Porto is home; Berlin is where this week’s sketches are happening. A few public pages from my travel notebook.',time:'Tuesday, 14:30',audience:'public',image:'/images/art.jpg',imageAlt:'Sketching materials in soft afternoon light',liked:false,likes:11,comments:[]},
 {id:'lucas-public-kitchen',authorId:'lucas',text:'A public invitation from Lisbon: our community kitchen has an extra table this Sunday. Bring a story, or just yourself.',time:'Tuesday, 14:00',audience:'public',liked:false,likes:9,comments:[]},
 {id:'freja-public-mending',authorId:'freja',text:'From Aarhus, now in Copenhagen. Sharing a public reminder that a visible mend can be the nicest part of an old jacket.',time:'Tuesday, 13:30',audience:'public',image:'/images/craft.jpg',imageAlt:'Colourful materials for repairing and making',liked:false,likes:8,comments:[]},
 {id:'mads-public-route',authorId:'mads',text:'Copenhagen is home, Stockholm is today’s route. A public map note: take the slow street beside the water.',time:'Tuesday, 13:00',audience:'public',liked:false,likes:5,comments:[]},
 {id:'my-community-note',authorId:'me',text:'A small thank you to everyone who made space at the workbench this week. I’m looking forward to the next shared afternoon.',time:'Monday, 10:00',audience:'met',liked:false,likes:3,comments:[]},
);

// Profile home addresses (synthetic streets), set after all people exist so no copy inherits one. Visible only to close friends: Marco, Lena and
// Ava are close friends and appear on the People map; Christopher has an address but is
// not a close friend, so it stays hidden; everyone else has none.
const profileAddresses:Record<string,HomeAddress>={
 marco:{label:'Lindenhofweg 4, 10999 Berlin, Germany',street:'Lindenhofweg',housenumber:'4',postcode:'10999',city:'Berlin',country:'Germany',latitude:52.4979,longitude:13.4189,source:'search'},
 lena:{label:'Elbblick 12, 22767 Hamburg, Germany',street:'Elbblick',housenumber:'12',postcode:'22767',city:'Hamburg',country:'Germany',latitude:53.5497,longitude:9.9442,source:'search'},
 ava:{label:'Am Kanalufer 7, 22085 Hamburg, Germany',street:'Am Kanalufer',housenumber:'7',postcode:'22085',city:'Hamburg',country:'Germany',latitude:53.5712,longitude:10.0251,source:'search'},
 christopher:{label:'Werkhofstraße 9, 10405 Berlin, Germany',street:'Werkhofstraße',housenumber:'9',postcode:'10405',city:'Berlin',country:'Germany',latitude:52.5341,longitude:13.4236,source:'search'},
};
for(const person of people)if(profileAddresses[person.id])person.homeAddress=profileAddresses[person.id];

// Post locations with mixed precisions: exact spots, city and country centres, and none.
const berlin={latitude:52.52,longitude:13.405},hamburg={latitude:53.5511,longitude:9.9937},leipzig={latitude:51.3397,longitude:12.3731},potsdam={latitude:52.3906,longitude:13.0645},germany={latitude:51.1657,longitude:10.4515},portugal={latitude:39.3999,longitude:-8.2245};
const postLocations:Record<string,Post['location']>={
 'craft-night':{precision:'exact',label:'Exact spot',latitude:52.5132,longitude:13.4537},
 drawing:{precision:'city',label:'Berlin',...berlin},
 garden:{precision:'exact',label:'Exact spot',latitude:52.4964,longitude:13.4304},
 repair:{precision:'city',label:'Berlin',...berlin},
 'canal-loop':{precision:'country',label:'Germany',...germany},
 'supper-leftovers':{precision:'country',label:'Portugal',...portugal},
 'hamburg-visit':{precision:'city',label:'Hamburg',...hamburg},
 'small-workshop-win':{precision:'city',label:'Berlin',...berlin},
 'potsdam-table':{precision:'city',label:'Potsdam',...potsdam},
 'leipzig-colours':{precision:'city',label:'Leipzig',...leipzig},
 'hamburg-workshop':{precision:'exact',label:'Exact spot',latitude:53.5503,longitude:9.9661},
};
for(const post of posts)if(postLocations[post.id])post.location=postLocations[post.id];

// Where you met the people you're connected with (shown as "You met at …" on profiles).
const metAtXhain={name:'xHain Hack & Makespace',address:'Grünberger Straße 16',city:'Berlin',country:'Germany',latitude:52.5132,longitude:13.4537,source:'nearby' as const};
const metAtGarden={name:'Neighbourhood Garden',address:'Community allotment, Kreuzberg',city:'Berlin',country:'Germany',latitude:52.4964,longitude:13.4304,source:'nearby' as const};
for(const [id,place] of [['marco',metAtXhain],['lena',metAtGarden],['christopher',metAtXhain]] as const){const person=people.find(item=>item.id===id);if(person)person.meetingPlace={...place};}
