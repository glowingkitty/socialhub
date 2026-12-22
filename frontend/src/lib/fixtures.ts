// i18n-ignore-file: demo fixture content (people, posts, places) stands for what people write
import { postCreatedAt } from "./post-time";
import type { Person, Post, EventItem, SpaceItem, Conversation, SharePreset, Project, HomeAddress } from './types';
import { demoPhoto, demoVideo } from './media';
import { expandedDemoPosts } from './demo-posts';
export const people: Person[] = [
 { id:'marco',lastSeen:'today',filterProfile:{city:"Berlin",languages:["German","English"]},privateFilterProfile:{birthYear:1994,gender:{kind:"man"}},name:'Marco',handle:'marco',location:'Berlin',tagline:'Making things. Meeting people.',about:'Designer, weekend maker, and a firm believer in doing things together. Usually at xHain, trying a new craft, or finding a good spot by the water.',avatar:demoPhoto('marco'),cover:demoPhoto('workshop'),connected:true,following:true,mutual:8,interests:['making','design','community_building'] },
 { id:'lena',lastSeen:'week',filterProfile:{city:"Berlin",languages:["German"]},privateFilterProfile:{birthYear:1997,gender:{kind:"woman"},languages:["English"]},name:'Lena',handle:'lena',location:'Berlin',tagline:'A little more art in everyday life.',about:'Illustrator and enthusiastic beginner at everything else. I host a small drawing circle and love meeting people over a shared project.',avatar:demoPhoto('lena'),cover:demoPhoto('art'),connected:true,following:true,mutual:5,interests:['art','drawing','coffee'],privateInterests:['climbing'] },
 { id:'christopher',lastSeen:'today',filterProfile:{city:"Berlin",gender:{kind:"nonBinary"},languages:["English"]},name:'Christopher',handle:'christopher',location:'Berlin',tagline:'Code, crafts & good company.',about:'Software developer by day, curious maker by evening. Come say hello at our next crafting night — no experience needed.',avatar:demoPhoto('christopher'),cover:demoPhoto('craft'),connected:true,following:true,mutual:12,interests:['technology','crafts','cycling'],privateInterests:['board_games','custom:sourdough baking'] },
 { id:'amina',filterProfile:{city:"Berlin",languages:["German","Arabic"]},privateFilterProfile:{birthYear:1996},name:'Amina',handle:'amina',location:'Berlin',tagline:'Growing things, together.',about:'Community gardener, photographer, and collector of nice conversations. Working on a greener neighbourhood, one planter at a time.',avatar:demoPhoto('amina'),cover:demoPhoto('garden'),connected:false,following:false,mutual:3,interests:['gardening','photography','food'],privateInterests:['yoga'] },
 { id:'jonas',filterProfile:{city:"Berlin",languages:["German"]},meetingKind:"online",name:'spokeandsteel.cc',handle:'spokeandsteel.cc',location:'Berlin',tagline:'Berlin’s slow-ride cycling club.',about:'A public cycling club for people who like the scenic route: Sunday canal loops, a monthly repair stop and coffee at the halfway point. Everyone welcome, no lycra required.',avatar:demoPhoto('cycling'),cover:demoPhoto('city'),connected:false,following:true,mutual:4,interests:['cycling','repair','outdoors'] },
 { id:'sofia',filterProfile:{city:"Porto",gender:{kind:"woman"},languages:["Portuguese","English"]},name:'Sofia',handle:'sofia',location:'Porto',tagline:'Food is better when shared.',about:'Home cook and ceramics learner. Building a little supper club for new and old friends in Berlin.',avatar:demoPhoto('sofia'),cover:demoPhoto('dinner'),connected:false,following:false,mutual:2,interests:['cooking','ceramics','music'] },
 { id:'noah',lastSeen:'older',privateFilterProfile:{city:"Hamburg",birthYear:1991},name:'Noah',handle:'noah',location:'Hamburg',tagline:'A new idea every day.',about:'Music, creative coding, and open community spaces. Visiting Berlin soon and looking forward to catching up.',avatar:demoPhoto('noah'),cover:demoPhoto('city'),connected:true,following:true,mutual:6,interests:['music','programming','travel'],privateInterests:['hiking'] },
 { id:'ellie',filterProfile:{city:"Hannover",languages:["German","Vietnamese"]},name:'Ellie',handle:'ellie',location:'Hannover',tagline:'Let’s make something useful.',about:'Product tinkerer, occasional woodworker, and very enthusiastic tea drinker. Happy to help with your next idea.',avatar:demoPhoto('ellie'),cover:demoPhoto('makerspace'),connected:false,following:false,mutual:1,interests:['woodworking','design','tea'] }
];
export const me: Person = { ...people[0],lastSeen:undefined,filterProfile:undefined,privateFilterProfile:undefined,id:'me',name:'Alex',handle:'alex',avatar:demoPhoto('alex'),tagline:'Here for the people and the possibilities.',about:'New connections, small adventures, and making things with good people. Based in Berlin. Say hello!',connected:true,mutual:0,interests:['community_building','design','outdoors'],privateInterests:['climbing','custom:Sourdough baking'] };
export const posts: Post[] = [
 {id:'craft-night',authorId:'marco',text:'A table full of half-finished ideas and really good company. Thanks to everyone who came to crafting night at xHain! Who’s joining us again on Friday?',time:'2 min ago',audience:'met',image:demoPhoto('craft'),imageAlt:'A welcoming workshop table with creative materials',liked:false,likes:12,comments:[{id:'c1',author:'Lena',text:'Already looking forward to the next one!'}]},
 {id:'drawing',authorId:'lena',text:'A small reminder to make something just for the joy of making it. This afternoon’s colour experiments — still finding my way, and that’s the fun part.',time:'24 min ago',audience:'public',image:demoPhoto('art'),imageAlt:'Colourful art and painting materials',mediaLayout:'portrait',liked:true,likes:24,comments:[]},
 {id:'garden',authorId:'amina',text:'We have two spots left for Saturday’s community garden afternoon. No green thumb required. Bring yourself; we’ll bring the tea and the spare gloves. 🌱',time:'1 hour ago',audience:'public',image:demoPhoto('garden'),imageAlt:'Green plants in a community garden',liked:false,likes:8,comments:[]},
 {id:'studio-motion',authorId:'lena',text:'Eight seconds of colour. A small illustrative motion study, with a soft generated tone — best enjoyed slowly.',time:'90 min ago',audience:'public',ai:true,image:demoPhoto('art'),video:demoVideo('studio-moment'),mediaLayout:'portrait',imageAlt:'Illustrative colour study made from the demo art photograph',liked:false,likes:7,comments:[]},
 {id:'repair',authorId:'christopher',text:'Fixed my favourite lamp instead of replacing it. A tiny win for the week. If you have something that needs a second life, bring it to the repair café on Sunday.',time:'2 hours ago',audience:'met',liked:false,likes:6,comments:[]},
 {id:'canal-loop',authorId:'jonas',text:'Sunday loop report: we took the long way along the canal before the rain, and there’s a new bench by the footbridge. Next ride: Sunday 10:00, coffee at the halfway point.',time:'3 hours ago',audience:'met',image:demoPhoto('cycling'),imageAlt:'Bicycles ready for an easy ride around the neighbourhood',liked:false,likes:9,comments:[{id:'loop-c1',author:'Marco',text:'Count me in. Slow pace and a coffee stop sounds perfect.'},{id:'loop-c2',author:'Sofia',text:'I can join for the first half!'}]},
 {id:'supper-leftovers',authorId:'sofia',text:'The best part of cooking for friends: lunch is already sorted for tomorrow. This lentil stew freezes well, too. Happy to send the recipe if you’d like it.',time:'4 hours ago',audience:'met',image:demoPhoto('dinner'),imageAlt:'A table set for a shared meal with friends',liked:true,likes:16,comments:[{id:'supper-c1',author:'Lena',text:'Yes please — especially the bit about those crispy onions.'}]},
 {id:'woodwork-question',authorId:'ellie',text:'A question for the woodworkers here: what finish would you use on a little kitchen shelf? I’m using reclaimed pine and would rather keep the texture than make it glossy.',time:'5 hours ago',audience:'met',liked:false,likes:4,comments:[{id:'wood-c1',author:'Marco',text:'Hard-wax oil worked well on ours. I have a spare sample you can try.'}]},
 {id:'garden-notes',authorId:'amina',text:'We counted six kinds of bee in the garden this morning. The late flowers are still earning their keep. Leaving a few stems standing over winter makes a real difference.',time:'6 hours ago',audience:'public',image:demoPhoto('garden'),imageAlt:'Late-season greenery and flowers in the community garden',liked:false,likes:21,comments:[{id:'garden-c1',author:'Sofia',text:'The little sign with the bee drawings is lovely.'},{id:'garden-c2',author:'Ellie',text:'Borrowing this idea for our courtyard.'}]},
 {id:'quiet-sunday',authorId:'lena',text:'A page from today’s sketchbook. Some days it’s enough to draw the same cup three times and notice something different each time. No finished project to show, just a good hour.',time:'Yesterday, 16:20',audience:'met',image:demoPhoto('art'),imageAlt:'Paints and sketchbook materials spread out for a quiet afternoon',liked:false,likes:13,comments:[]},
 {id:'hamburg-visit',authorId:'noah',text:'Train booked: I’ll be in Berlin next weekend. Would love to see a few familiar faces, catch something small and live, and find out which bakery I’ve missed this year.',time:'Yesterday, 14:05',audience:'met',image:demoPhoto('city'),imageAlt:'An everyday city street ready to explore on foot',liked:false,likes:11,comments:[{id:'visit-c1',author:'Christopher',text:'Friday at xHain? There’s usually tea and someone making a strange instrument.'}]},
 {id:'repair-cafe-update',authorId:'christopher',text:'Sunday repair café update: we’ll have someone who knows sewing machines as well as the usual electronics table. Bring the cable or power supply with your item — it saves a lot of guessing.',time:'Yesterday, 11:40',audience:'public',image:demoPhoto('workshop'),imageAlt:'A shared workshop with space for practical repairs',liked:false,likes:18,comments:[{id:'repair-c1',author:'Jonas',text:'I’ll bring my bike light and its charger this time.'}]},
 {id:'small-workshop-win',authorId:'marco',text:'The wobbly stool is finally a non-wobbly stool. Thank you, Ellie, for the extra pair of hands and for asking whether we had checked the floor first. We had not.',time:'Yesterday, 09:10',audience:'met',liked:false,likes:14,comments:[{id:'stool-c1',author:'Ellie',text:'A very important part of the scientific method.'},{id:'stool-c2',author:'Lena',text:'I love this progress report.'}]},
 {id:'open-workbench',authorId:'ellie',text:'We’re clearing a shared workbench on Thursday evening. If you have a small project that has been waiting for “when there’s space”, this might be your moment. Beginners very welcome.',time:'Monday, 18:30',audience:'public',image:demoPhoto('makerspace'),imageAlt:'An open makerspace with a communal workbench',liked:false,likes:12,comments:[{id:'bench-c1',author:'Amina',text:'Could I bring the broken handle from our watering can?'}]},
 {id:'friends-playlist',authorId:'sofia',text:'Added everyone’s supper-club song suggestions to one playlist. It goes from quiet piano to very enthusiastic disco in about twelve minutes, which feels about right for this group.',time:'Monday, 12:15',audience:'met',liked:false,likes:10,comments:[{id:'music-c1',author:'Noah',text:'The unexpected disco was my contribution. You’re welcome.'}]}
];
export const spaces: SpaceItem[] = [
 {id:'xhain',host:'xHain Workshop Team',title:'xHain Hack & Makespace',distance:'800 m away',rating:'4.8 · 213 ratings',image:demoPhoto('workshop'),description:'A space for curious people to build, repair, learn, and meet. From electronics to textiles, bring an idea or just your curiosity. Everyone is welcome at open evenings.',category:'Hack & makespace',visitors:['christopher','marco','lena'],saved:false,address:'Grünberger Straße 16, Berlin',hours:'Open community evening · Mon, 19:00–22:00',interests:['making','technology','repair'],x:64,y:48,latitude:52.5132,longitude:13.4537},
 {id:'garden',title:'Neighbourhood Garden',distance:'1.2 km away',rating:'4.9 · 86 ratings',image:demoPhoto('garden'),description:'A shared green corner of the city. Grow something, lend a hand, or sit down for a conversation. Our Saturday afternoons are open to everyone.',category:'Community garden',visitors:['amina','sofia'],saved:false,address:'Community allotment, Kreuzberg, Berlin',hours:'Open Saturday · 14:00–18:00',interests:['gardening','community_building'],x:34,y:69,latitude:52.4964,longitude:13.4304},
 {id:'studio',title:'The Open Studio',distance:'1.8 km away',rating:'4.7 · 124 ratings',image:demoPhoto('art'),description:'A friendly studio for drawing, painting, and working alongside other creative people. Drop in for an open table or join one of our weekly sessions.',category:'Art community',visitors:['lena','ellie'],saved:true,address:'Studio courtyard, Neukölln, Berlin',hours:'Open today · 12:00–20:00',interests:['art','drawing'],x:76,y:76,latitude:52.4838,longitude:13.4317},
 {id:'cafe',title:'Common Ground Café',distance:'650 m away',rating:'4.8 · 172 ratings',image:demoPhoto('dinner'),description:'Good coffee and room to meet. A neighbourhood living room with shared tables, board games, and a regular community supper.',category:'Community café',visitors:['jonas','marco'],saved:false,address:'Neighbourhood square, Friedrichshain, Berlin',hours:'Open today · 09:00–21:00',interests:['coffee','board_games','food'],x:47,y:32,latitude:52.5262,longitude:13.4362},
 {id:'werkhaus-potsdam',title:'Werkhaus by the Lake',distance:'31 km away',rating:'4.6 · 58 ratings',image:demoPhoto('makerspace'),description:'A small shared workshop near the water in Potsdam: wood, bikes and a sunny bench outside. Open evenings for anyone who wants to fix or build something.',category:'Makerspace',visitors:['noah','ellie'],saved:false,address:'Am Kanal 4, Potsdam',hours:'Open today · 16:00–22:00',interests:['woodworking','cycling','repair'],x:10,y:90,latitude:52.3989,longitude:13.0657},
 {id:'loft-leipzig',title:'Westwerk Community Loft',distance:'148 km away',rating:'4.7 · 91 ratings',image:demoPhoto('city'),description:'A bright former factory floor in Leipzig with long tables, a print corner and regular open evenings for new people in town.',category:'Community space',visitors:['sofia'],saved:false,address:'Karl-Heine-Straße 85, Leipzig',hours:'Open today · 10:00–20:00',interests:['community_building','art'],x:90,y:95,latitude:51.3329,longitude:12.3381}
];
export const events: EventItem[] = [
 {id:'crafting',host:'Quiet Craft Collective',title:'Neurodivergent Crafting Night',venue:'xHain Hack & Makespace',spaceId:'xhain',date:'Fri, Oct 23',time:'18:00–21:00',image:demoPhoto('craft'),description:'A relaxed evening of making things together. Bring a project, try something new, or just enjoy the company. There is no pressure to finish anything. Quiet corner available; all skill levels welcome.',category:'Crafting',attendees:['christopher','marco','lena'],going:false,address:'Grünberger Straße 16, Berlin',interests:['crafts','community_building'],x:64,y:48,latitude:52.5132,longitude:13.4537},
 {id:'garden-afternoon',title:'An Afternoon in the Garden',venue:'Neighbourhood Garden',spaceId:'garden',date:'Sat, Oct 24',time:'14:00–17:00',image:demoPhoto('garden'),description:'Help us plant the next season, swap a few stories, and enjoy some tea in the garden. Tools and spare gloves provided. Come for ten minutes or stay all afternoon.',category:'Outdoors',attendees:['amina','sofia'],going:false,address:'Community allotment, Kreuzberg, Berlin',interests:['gardening','outdoors'],x:34,y:69,latitude:52.4964,longitude:13.4304},
 {id:'drawing-circle',title:'Sunday Drawing Circle',venue:'The Open Studio',spaceId:'studio',date:'Sun, Oct 25',time:'15:00–17:30',image:demoPhoto('art'),description:'A welcoming drawing circle for beginners and experienced doodlers alike. We will share a few prompts, draw together, and see where the afternoon takes us.',category:'Art',attendees:['lena','ellie'],going:true,address:'Studio courtyard, Neukölln, Berlin',interests:['drawing','art'],x:76,y:76,latitude:52.4838,longitude:13.4317},
 {id:'community-supper',title:'A Table for Everyone',venue:'Common Ground Café',spaceId:'cafe',date:'Thu, Oct 29',time:'19:00–22:00',image:demoPhoto('dinner'),description:'Our monthly community supper. Bring a small dish or just bring yourself. A chance to slow down, share food, and meet someone new.',category:'Food',attendees:['sofia','jonas','marco'],going:false,address:'Neighbourhood square, Friedrichshain, Berlin',interests:['food','cooking','community_building'],x:47,y:32,latitude:52.5262,longitude:13.4362},
 {id:'lake-walk',title:'Slow Walk Around the Lake',venue:'Werkhaus by the Lake',spaceId:'werkhaus-potsdam',date:'Sat, Oct 24',time:'11:00–13:00',image:demoPhoto('garden'),description:'An easy walk around the lake at a chatting pace, followed by tea at the workshop. Newcomers to Potsdam are very welcome.',category:'Outdoors',attendees:['noah'],going:false,address:'Am Kanal 4, Potsdam',interests:['walking','outdoors'],x:12,y:88,latitude:52.3995,longitude:13.0671},
 {id:'bike-repair-potsdam',title:'Evening Bike Repair',venue:'Werkhaus by the Lake',spaceId:'werkhaus-potsdam',date:'Tue, Oct 27',time:'18:00–20:30',image:demoPhoto('cycling'),description:'Bring a bike that needs some love. Tools, spare parts and patient helpers are there; you do the fixing, we help.',category:'Repair',attendees:['jonas','ellie'],going:false,address:'Am Kanal 4, Potsdam',interests:['cycling','repair'],x:11,y:91,latitude:52.3986,longitude:13.0662},
 {id:'zine-fair',title:'Small Zine Fair',venue:'Westwerk Community Loft',spaceId:'loft-leipzig',date:'Sun, Nov 8',time:'12:00–18:00',image:demoPhoto('art'),description:'Tables of self-made zines, comics and prints, and a corner to make your first one. Free entry.',category:'Art',attendees:['lena','sofia'],going:false,address:'Karl-Heine-Straße 85, Leipzig',interests:['art','illustration'],x:91,y:94,latitude:51.3332,longitude:12.3388}
];
/** Events that are over, for "Past" (event-history.ts): the demo's history on this device. */
export const pastEvents: EventItem[] = [
 {id:'repair-cafe-sep',title:'Repair Café: Lamps and Radios',venue:'xHain Hack & Makespace',spaceId:'xhain',date:'Sat, Oct 10',time:'14:00–17:00',startsAt:'2026-10-10T12:00:00Z',endsAt:'2026-10-10T15:00:00Z',image:demoPhoto('craft'),description:'Bring a lamp, radio or anything with a plug that stopped working. We open it up together and see what can be saved.',category:'Repair',attendees:['christopher','marco'],going:true,address:'Grünberger Straße 16, Berlin',interests:['repair','crafts'],x:64,y:48,latitude:52.5132,longitude:13.4537},
 {id:'harvest-day',title:'Harvest Day in the Garden',venue:'Neighbourhood Garden',spaceId:'garden',date:'Sun, Oct 4',time:'11:00–15:00',startsAt:'2026-10-04T09:00:00Z',endsAt:'2026-10-04T13:00:00Z',image:demoPhoto('garden'),description:'Picking the last tomatoes and pumpkins, then soup for everyone who helped.',category:'Outdoors',attendees:['amina','sofia','lena'],going:true,address:'Community allotment, Kreuzberg, Berlin',interests:['gardening','outdoors'],x:34,y:69,latitude:52.4964,longitude:13.4304},
 {id:'canal-sketching',title:'Sketching Walk Along the Canal',venue:'The Open Studio',spaceId:'studio',date:'Sat, Oct 17',time:'10:00–12:30',startsAt:'2026-10-17T08:00:00Z',endsAt:'2026-10-17T10:30:00Z',image:demoPhoto('art'),description:'A slow walk with sketchbooks, stopping wherever something catches an eye.',category:'Art',attendees:['lena','ellie'],going:false,interested:true,address:'Studio courtyard, Neukölln, Berlin',interests:['drawing','art'],x:76,y:76,latitude:52.4838,longitude:13.4317},
 {id:'september-supper',title:'A Table for Everyone · September',venue:'Common Ground Café',spaceId:'cafe',date:'Thu, Sep 24',time:'19:00–22:00',startsAt:'2026-09-24T17:00:00Z',endsAt:'2026-09-24T20:00:00Z',image:demoPhoto('dinner'),description:'Last month’s community supper.',category:'Food',attendees:['sofia','jonas'],going:false,address:'Neighbourhood square, Friedrichshain, Berlin',interests:['food','community_building'],x:47,y:32,latitude:52.5262,longitude:13.4362}
];
export const conversations: Conversation[] = [
 {id:'christopher',personIds:['christopher'],title:'Christopher',unread:2,messages:[{id:'m1',authorId:'christopher',text:'Hey Alex! Are you coming to crafting night on Friday?',time:'10:24'},{id:'m2',authorId:'me',text:'Absolutely! I’ll bring the little lamp I’ve been working on.',time:'10:26'},{id:'m3',authorId:'christopher',text:'Perfect. I’ll save you a seat. See you at xHain around 6?',time:'10:28'}]},
 {id:'lena',personIds:['lena'],title:'Lena',unread:0,messages:[{id:'m4',authorId:'lena',text:'Thanks for sharing those photos! The colours turned out beautifully.',time:'Yesterday'},{id:'m5',authorId:'me',text:'Such a lovely afternoon. Let’s do it again soon!',time:'Yesterday'}]},
 {id:'makers',personIds:['marco','christopher','ellie'],title:'Friday Makers',group:{name:'Friday Makers',admins:['marco','me'],creatorId:'marco'},unread:3,messages:[
  {id:'makers-door',authorId:'christopher',text:'Use the courtyard entrance on Friday. I’ll put a sign by the door.',time:'08:54',pinnedAt:1},
  {id:'m6',authorId:'marco',text:'Who’s bringing snacks this week? I can bring tea.',time:'09:12'},
  {id:'m7',authorId:'ellie',text:'I’m on cake duty 🍰',time:'09:15'},
  {id:'makers-power',authorId:'marco',text:'I’ll set up the bench by the outlets. If your repair needs a power adapter, bring it along.',time:'09:17'},
  {id:'makers-tools',authorId:'christopher',text:'If you’re bringing something to repair, a photo and the model number will help us find the right tools before Friday. We have spare screwdrivers, soldering irons, and a multimeter at the workshop.',time:'09:20'},
  {id:'makers-supplies',authorId:'ellie',text:'We also have masking tape and markers. Label anything you’ll leave on the shared table.',time:'09:21'},
  {id:'makers-start',authorId:'marco',text:'The workshop opens at six. We’ll start the repair demos at half past.',time:'09:25',pinnedAt:2},
  {id:'makers-guide',authorId:'christopher',text:'The guide at https://example.com/repair-guide has a checklist. Bring any loose parts in a bag so they don’t get lost on the way.',time:'09:27'},
  {id:'makers-map-link',authorId:'christopher',text:'https://example.com/workshop-map',time:'09:28',
   linkPreview:{title:'Workshop and courtyard map'}},
  {id:'makers-table',authorId:'ellie',text:'I’ve saved a table for anyone who wants help with a first repair.',time:'09:30',
   sentAt:'2026-10-23T09:30:00Z',edited:true,editedAt:Date.parse('2026-10-23T09:38:00Z'),
   reactions:[{emoji:'❤️',people:[{id:'marco',name:'Marco'},{id:'christopher',name:'Christopher'}],mine:false}]},
  {id:'makers-see-you',authorId:'marco',text:'See you Friday! I’ll bring an extension cord as well.',time:'09:42'},
 ]},
 {id:'sofia',personIds:['sofia'],title:'Sofia',unread:0,messages:[{id:'m8',authorId:'sofia',text:'Lovely to meet you at the supper! Here’s to more shared tables.',time:'Monday'}]}
];

export const sharePresets: SharePreset[] = [
 {id:'default',name:'Default',displayName:'Alex',channels:['Public profile','Phone','Signal','Instagram'],color:'#ae5136'},
 {id:'community',name:'SubCommunityX',displayName:'Alex Makes',channels:['Public profile','Signal','Instagram'],color:'#167b80'},
 {id:'public',name:'Public profile',displayName:'Alex',channels:['Public profile'],color:'#d27b32'}
];
export const projects: Project[] = [
 {id:'repair-library',title:'The repair library',description:'A shared collection of repair notes, useful tools and small fixes. Bring a broken thing and learn alongside someone who has tried it before.',image:demoPhoto('workshop'),memberIds:['marco','christopher','ellie'],spaceId:'xhain',postIds:['repair-cafe-update','repair','small-workshop-win'],eventIds:['crafting','bike-repair-potsdam']},
 {id:'green-corners',title:'Greener corners',description:'Turning overlooked corners into places to grow, sit and get to know the neighbours. Our next step is a shared herb planter.',image:demoPhoto('garden'),memberIds:['amina','sofia'],spaceId:'garden',postIds:['garden-notes'],eventIds:['garden-afternoon']},
 {id:'open-sketchbook',title:'An open sketchbook',description:'Small drawing prompts and an open table. A community collection of drawings made together, one Sunday at a time.',image:demoPhoto('art'),memberIds:['lena','noah','me'],spaceId:'studio',postIds:['studio-motion','quiet-sunday'],eventIds:['drawing-circle']}
];

people.push(
 {...people[6],id:'ava',name:'Ava',handle:'ava',tagline:'Small stages, big ideas.',avatar:demoPhoto('lena'),cover:demoPhoto('art')},
 {...people[6],id:'ben',name:'Ben',handle:'ben',tagline:'Repairing things together.',avatar:demoPhoto('jonas'),cover:demoPhoto('workshop')},
 {...people[6],id:'mira',name:'Mira',handle:'mira',tagline:'A sketchbook for every journey.',avatar:demoPhoto('sofia'),cover:demoPhoto('city')}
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
 * Who the fixture people have met among themselves (both sides, so each pair is one entry).
 * Mutual connections ("You've both met") come only from these pairs intersected with your own
 * real connections, never from demo filler (lib/mutual.ts).
 */
export const fixtureConnections:[string,string][]=[
 ['marco','lena'],['marco','christopher'],['marco','ellie'],['marco','ava'],
 ['lena','christopher'],['lena','noah'],['lena','amina'],['lena','sofia'],
 ['christopher','noah'],['noah','ravi'],['ava','ben'],['mira','rowan'],
];
Object.assign(me,{currentCity:'Berlin',homeCity:'Berlin',country:'Germany',closeFriend:false});

people.push(
 {...people[0],id:'ravi',name:'Ravi',handle:'ravi',location:'Hamburg',currentCity:'Hamburg',homeCity:'Bremen',country:'Germany',closeFriend:true,homeAddress:{label:'Weserhang 21, 28199 Bremen, Germany',street:'Weserhang',housenumber:'21',postcode:'28199',city:'Bremen',country:'Germany',latitude:53.0712,longitude:8.8121,source:'search'},tagline:'A workshop and a pot of tea.',about:'I build small furniture and help at an open workshop in Hamburg. Always happy to trade notes about a stubborn repair.',avatar:demoPhoto('christopher'),cover:demoPhoto('workshop'),interests:['woodworking','repair','tea'],privateInterests:['climbing']},
 {...people[2],id:'rowan',name:'Rowan',handle:'rowan',location:'Leipzig',currentCity:'Leipzig',homeCity:'Leipzig',country:'Germany',closeFriend:false,tagline:'A little music after work.',about:'We met at the community repair weekend. I’m sharing a few small concerts and neighbourhood projects in Leipzig.',avatar:demoPhoto('ellie'),cover:demoPhoto('city'),interests:['music','repair','walking'],privateInterests:['custom:Choir singing']},
 {...people[4],id:'karla',name:'streetframes',handle:'streetframes',location:'Cologne',currentCity:null,homeCity:'Cologne',country:'Germany',closeFriend:false,homeAddress:{label:'Domhofgasse 3, 50667 Cologne, Germany',street:'Domhofgasse',housenumber:'3',postcode:'50667',city:'Cologne',country:'Germany',latitude:50.9391,longitude:6.9581,source:'search'},tagline:'Street photography from Cologne and wherever the light is.',about:'Public photo notes from a Cologne street photographer: market mornings, tram windows and the small moments between them. Prints at local zine fairs.',avatar:demoPhoto('city'),cover:demoPhoto('dinner'),interests:['photography','design','travel']},
 {...people[4],id:'emil',name:'dj.nachtbus',handle:'dj.nachtbus',location:'Munich',currentCity:null,homeCity:'Munich',country:'Germany',closeFriend:false,tagline:'Records for late buses and early mornings.',about:'Munich DJ playing slow house and old soul in small rooms. Public set dates, playlists and the occasional open-decks night for beginners.',avatar:demoPhoto('makerspace'),cover:demoPhoto('city'),interests:['music','community_building','cities']},
 {...people[4],id:'ines',name:'linhas.porto',handle:'linhas.porto',location:'Porto',currentCity:null,homeCity:'Porto',country:'Portugal',closeFriend:false,tagline:'Illustrating the places between places.',about:'A Porto illustrator’s public sketchbook: tiles, stairways, café corners. Currently drawing in Berlin for a short project.',avatar:demoPhoto('art'),cover:demoPhoto('art'),interests:['art','illustration','travel']},
 {...people[4],id:'lucas',name:'cafe.mesa',handle:'cafe.mesa',location:'Lisbon',currentCity:null,homeCity:'Lisbon',country:'Portugal',closeFriend:false,tagline:'A neighbourhood café with one long table.',about:'Café Mesa in Lisbon: good coffee, a community kitchen on Sundays and an extra seat for whoever walks in. Public invitations and recipes for a crowd.',avatar:demoPhoto('dinner'),cover:demoPhoto('dinner'),interests:['cooking','coffee','community_building']},
 {...people[4],id:'freja',name:'mend.and.make',handle:'mend.and.make',location:'Aarhus',currentCity:null,homeCity:'Aarhus',country:'Denmark',closeFriend:false,tagline:'Visible mending, passed on.',about:'A small textile studio from Aarhus sharing public mending guides, tool-library hours and pictures of patched jackets with stories.',avatar:demoPhoto('workshop'),cover:demoPhoto('craft'),interests:['textiles','repair','design']},
 {...people[4],id:'mads',name:'kiln.and.clay',handle:'kiln.and.clay',location:'Copenhagen',currentCity:null,homeCity:'Copenhagen',country:'Denmark',closeFriend:false,tagline:'Hand-thrown ceramics, slightly wonky on purpose.',about:'Copenhagen ceramics artist. Public studio notes, kiln days and the odd open workshop where you can throw your first bowl.',avatar:demoPhoto('craft'),cover:demoPhoto('workshop'),interests:['ceramics','design','crafts']},
 {...people[4],id:'nora',name:'kiezgarten.berlin',handle:'kiezgarten.berlin',location:'Berlin',currentCity:null,homeCity:'Berlin',country:'Germany',closeFriend:false,tagline:'A community garden in the middle of the city.',about:'Public updates from a Berlin neighbourhood garden: planting days, seed swaps and who brought the good tea. Drop by on Saturdays.',avatar:demoPhoto('garden'),cover:demoPhoto('garden'),interests:['gardening','photography','community_building']},
);
posts.push(
 {id:'potsdam-table',authorId:'ava',text:'We found a sunny table for the drawing circle in Potsdam. Bring a pencil; there is always spare paper.',time:'Yesterday, 08:45',audience:'met',image:demoPhoto('art'),imageAlt:'Art materials ready for a relaxed drawing circle',liked:false,likes:7,comments:[]},
 {id:'leipzig-colours',authorId:'mira',text:'The Leipzig sketchbook walk is back this weekend. A familiar corner looks different when you stop for ten minutes.',time:'Yesterday, 08:20',audience:'met',liked:false,likes:5,comments:[]},
 {id:'hamburg-workshop',authorId:'ravi',text:'A small Hamburg workshop update: the shared cupboard finally has labels. Finding the right clamp is much easier now.',time:'Yesterday, 08:00',audience:'met',image:demoPhoto('workshop'),imageAlt:'Tools and tables in a shared workshop',liked:false,likes:8,comments:[]},
 {id:'potsdam-repair',authorId:'ben',text:'The open repair table in Potsdam has room for one more lamp or radio on Sunday. Happy to help you work out where to start.',time:'Tuesday, 18:40',audience:'met',liked:false,likes:6,comments:[]},
 {id:'leipzig-listening',authorId:'rowan',text:'A quiet concert in Leipzig after a busy week. The room is small, the tea is good, and everyone is welcome.',time:'Tuesday, 17:30',audience:'public',liked:false,likes:9,comments:[]},
 {id:'jonas-public-notebook',authorId:'jonas',text:'Club trip notes from Lisbon: a courtyard repair café fixed three of our chains and two squeaky brakes. Same patient conversations as at home, different tiles.',time:'Tuesday, 16:45',audience:'public',image:demoPhoto('cycling'),imageAlt:'A bicycle beside a neighbourhood meeting place',liked:false,likes:10,comments:[]},
 {id:'nora-public-garden',authorId:'nora',text:'Saturday in the garden: rainwater barrels connected, seed swap table set up, and somebody brought the good tea. Drop by from 11:00.',time:'Tuesday, 16:20',audience:'public',liked:false,likes:4,comments:[]},
 {id:'karla-public-table',authorId:'karla',text:'Market morning in Cologne: first light on the stalls, steam from the coffee van, one perfectly timed bicycle. New prints at the zine fair next month.',time:'Tuesday, 15:30',audience:'public',image:demoPhoto('dinner'),imageAlt:'A table set for a shared meal',liked:false,likes:13,comments:[]},
 {id:'emil-public-cycling',authorId:'emil',text:'Open-decks night this Thursday in Munich: bring three records, play three records. Beginners first, the good speakers stay on until the last bus.',time:'Tuesday, 15:00',audience:'public',liked:false,likes:6,comments:[]},
 {id:'ines-public-sketch',authorId:'ines',text:'Porto is home; Berlin is where this week’s sketches are happening. A few pages of courtyards, stairwells and one very patient cat.',time:'Tuesday, 14:30',audience:'public',image:demoPhoto('art'),imageAlt:'Sketching materials in soft afternoon light',liked:false,likes:11,comments:[]},
 {id:'lucas-public-kitchen',authorId:'lucas',text:'Sunday at Café Mesa: the long table has twelve free seats and the soup pot is the big one. Bring a story, or just yourself.',time:'Tuesday, 14:00',audience:'public',liked:false,likes:9,comments:[]},
 {id:'freja-public-mending',authorId:'freja',text:'Mending tip of the week: a visible patch can be the nicest part of an old jacket. Tool library open Tuesdays, needles and thread provided.',time:'Tuesday, 13:30',audience:'public',image:demoPhoto('craft'),imageAlt:'Colourful materials for repairing and making',liked:false,likes:8,comments:[]},
 {id:'mads-public-route',authorId:'mads',text:'Kiln day: twenty-four bowls in, twenty-two out in one piece. The two cracked ones become plant pots. Open throwing workshop next Saturday.',time:'Tuesday, 13:00',audience:'public',liked:false,likes:5,comments:[]},
 {id:'my-workbench-update',authorId:'me',text:'I labelled the spare tools and left them on the shared workbench for the next repair meetup.',time:'Yesterday, 17:30',audience:'met',liked:false,likes:2,comments:[{id:'workbench-lena',author:'Lena',text:'Thanks for setting those aside. I’ll bring my lamp to the next meetup.'}]},
 {id:'my-community-note',authorId:'me',text:'A small thank you to everyone who made space at the workbench this week. I’m looking forward to the next shared afternoon.',time:'Monday, 10:00',audience:'met',liked:false,likes:3,comments:[]},
);

posts.push(...expandedDemoPosts);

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
// Noah (met, not a close friend) shares his address with everyone he's met, so it shows for you.
const metVisibleAddress:HomeAddress={label:'Kastanienallee 18, 20359 Hamburg, Germany',street:'Kastanienallee',housenumber:'18',postcode:'20359',city:'Hamburg',country:'Germany',latitude:53.5503,longitude:9.9601,source:'search'};
for(const person of people)if(person.id==='noah'){person.homeAddress=metVisibleAddress;person.homeAddressVisibility='met';}
for(const person of people)if(profileAddresses[person.id]&&!person.homeAddressVisibility)person.homeAddressVisibility='close_friends';

// Post locations with mixed precisions: exact spots, city and country centres, and none.
const berlin={latitude:52.52,longitude:13.405},hamburg={latitude:53.5511,longitude:9.9937},leipzig={latitude:51.3397,longitude:12.3731},potsdam={latitude:52.3906,longitude:13.0645},germany={latitude:51.1657,longitude:10.4515},portugal={latitude:39.3999,longitude:-8.2245},denmark={latitude:56.2639,longitude:9.5018},lisbon={latitude:38.7223,longitude:-9.1393},porto={latitude:41.1579,longitude:-8.6291},cologne={latitude:50.9375,longitude:6.9603},munich={latitude:48.1351,longitude:11.582},copenhagen={latitude:55.6761,longitude:12.5683},hannover={latitude:52.3759,longitude:9.732};
// "Exact" posts name the place they were shared from (a venue, a garden, a café).
const postLocations:Record<string,Post['location']>={
 'craft-night':{precision:'exact',label:'xHain Hack & Makespace',latitude:52.5132,longitude:13.4537},
 drawing:{precision:'city',label:'Berlin',...berlin},
 garden:{precision:'exact',label:'Neighbourhood Garden',latitude:52.4964,longitude:13.4304},
 repair:{precision:'city',label:'Berlin',...berlin},
 'canal-loop':{precision:'exact',label:'Landwehr Canal footbridge',latitude:52.4968,longitude:13.4262},
 'supper-leftovers':{precision:'country',label:'Portugal',...portugal},
 'woodwork-question':{precision:'city',label:'Hannover',...hannover},
 'garden-notes':{precision:'exact',label:'Neighbourhood Garden',latitude:52.4964,longitude:13.4304},
 'quiet-sunday':{precision:'city',label:'Berlin',...berlin},
 'hamburg-visit':{precision:'city',label:'Hamburg',...hamburg},
 'repair-cafe-update':{precision:'exact',label:'Common Ground Café',latitude:52.5262,longitude:13.4362},
 'small-workshop-win':{precision:'city',label:'Berlin',...berlin},
 'open-workbench':{precision:'country',label:'Germany',...germany},
 'friends-playlist':{precision:'city',label:'Porto',...porto},
 'potsdam-table':{precision:'city',label:'Potsdam',...potsdam},
 'leipzig-colours':{precision:'city',label:'Leipzig',...leipzig},
 'hamburg-workshop':{precision:'exact',label:'Workshop in Altona, Hamburg',latitude:53.5503,longitude:9.9661},
 'potsdam-repair':{precision:'exact',label:'Werkhaus by the Lake',latitude:52.3989,longitude:13.0657},
 'leipzig-listening':{precision:'exact',label:'Westwerk Community Loft',latitude:51.3329,longitude:12.3381},
 'jonas-public-notebook':{precision:'city',label:'Lisbon',...lisbon},
 'nora-public-garden':{precision:'exact',label:'Kiezgarten, Kreuzberg',latitude:52.4989,longitude:13.4183},
 'karla-public-table':{precision:'city',label:'Cologne',...cologne},
 'emil-public-cycling':{precision:'city',label:'Munich',...munich},
 'ines-public-sketch':{precision:'country',label:'Germany',...germany},
 'lucas-public-kitchen':{precision:'exact',label:'Café Mesa, Lisbon',latitude:38.7139,longitude:-9.1334},
 'freja-public-mending':{precision:'country',label:'Denmark',...denmark},
 'mads-public-route':{precision:'city',label:'Copenhagen',...copenhagen},
};
postLocations['my-workbench-update'] = { precision: 'exact', label: 'Shared workbench', latitude: 52.5303, longitude: 13.4072 };
for (const post of posts) {
  const created = postCreatedAt(post);
  if (created !== undefined) post.createdAt = new Date(created).toISOString();
  if (postLocations[post.id]) post.location = postLocations[post.id];
}

// Where you met the people you're connected with (shown as "You met at …" on profiles).
const metAtXhain={name:'xHain Hack & Makespace',address:'Grünberger Straße 16',city:'Berlin',country:'Germany',latitude:52.5132,longitude:13.4537,source:'nearby' as const};
const metAtGarden={date:'2025-06-14T16:30:00+02:00',name:'Neighbourhood Garden',address:'Community allotment, Kreuzberg',city:'Berlin',country:'Germany',latitude:52.4964,longitude:13.4304,source:'nearby' as const};
for(const [id,place] of [['marco',metAtXhain],['lena',metAtGarden],['christopher',metAtXhain]] as const){const person=people.find(item=>item.id===id);if(person)person.meetingPlace={...place};}
