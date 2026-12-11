// i18n-ignore-file: fictional posts, comments and media descriptions stand in for user content.
import { demoPhoto, demoVideo } from './media';
import type { Comment, Post, PostLocation } from './types';

const city = (label: string, latitude: number, longitude: number): PostLocation =>
  ({ precision: 'city', label, latitude, longitude });
const country = (label: string, latitude: number, longitude: number): PostLocation =>
  ({ precision: 'country', label, latitude, longitude });
const exact = (label: string, latitude: number, longitude: number): PostLocation =>
  ({ precision: 'exact', label, latitude, longitude });

const locations = {
  berlin: city('Berlin', 52.52, 13.405),
  potsdam: city('Potsdam', 52.3906, 13.0645),
  leipzig: city('Leipzig', 51.3397, 12.3731),
  hamburg: city('Hamburg', 53.5511, 9.9937),
  cologne: city('Cologne', 50.9375, 6.9603),
  munich: city('Munich', 48.1351, 11.582),
  porto: city('Porto', 41.1579, -8.6291),
  lisbon: city('Lisbon', 38.7223, -9.1393),
  aarhus: city('Aarhus', 56.1629, 10.2039),
  copenhagen: city('Copenhagen', 55.6761, 12.5683),
  prague: city('Prague', 50.0755, 14.4378),
  netherlands: country('Netherlands', 52.1326, 5.2913),
  poland: country('Poland', 51.9194, 19.1451),
  portugal: country('Portugal', 39.3999, -8.2245),
  denmark: country('Denmark', 56.2639, 9.5018),
  xhain: exact('xHain Hack & Makespace', 52.5132, 13.4537),
  tempelhof: exact('Tempelhofer Feld', 52.4746, 13.4032),
  lake: exact('Werkhaus by the Lake', 52.3989, 13.0657),
  loft: exact('Westwerk Community Loft', 51.3329, 12.3381),
  garden: exact('Kiezgarten, Kreuzberg', 52.4989, 13.4183),
};

type Media = { alt: string; clip?: true; portrait?: true };
type Entry = [
  id: string, authorId: string, audience: Post['audience'],
  location: keyof typeof locations | null, text: string, media?: Media,
  /** `met: false`: the commenter hasn't met the post's author (their links show as plain text). */
  replies?: [author: string, text: string, met?: false][],
];

const entries: Entry[] = [
  ['folded-light', 'marco', 'close', 'xhain', 'Keeping this first lamp prototype in the circle for now. The shade finally stands up by itself.', { alt: 'A lamp shade resting on a counter', portrait: true }, [['Lena', 'That little diagonal seam makes it.']]],
  ['ink-in-motion', 'lena', 'public', 'berlin', 'I filmed a few seconds at the printing table. The slightly crooked letters turned out to be my favourites.', { alt: 'A hand pressing inked letter stamps onto paper', clip: true }],
  ['balcony-morning', 'me', 'met', 'berlin', 'The light through the balcony seedlings made the kitchen look like a tiny greenhouse.', { alt: 'Green seedlings growing in small pots', portrait: true }],
  ['sunday-waterline', 'ava', 'close', 'lake', 'Quiet lap before everyone arrived. I took the long way around the lake so I could stop here.', { alt: 'A still lake bordered by trees', portrait: true }, [['Marco', 'Let’s go back when the trees turn.']]],
  ['elba-evening', 'ravi', 'public', 'hamburg', 'The Elbe on the way home. The wind had finally dropped by the time I reached the river.', { alt: 'Ships and buildings on the riverfront in Hamburg' }, [["Noah","The same spot at low tide looks like another city."]]],
  ['paper-moons', 'mira', 'met', 'loft', 'I kept the offcuts from print night. Here’s a few seconds of figuring out what to do with them.', { alt: 'Hands cutting paper with scissors', clip: true }],
  ['mercury-switch', 'christopher', 'met', 'xhain', 'The mystery lamp has a perfectly ordinary problem: a loose switch. I’ll leave the spare parts in the labelled drawer.', undefined, [["Marco","I can pick up spare switches on my way over."],["Ravi","Check the old box first. I left two there."]]],
  ['canal-before-coffee', 'jonas', 'public', 'berlin', 'No pace target, no route record. Just the canal, then coffee.', { alt: 'A bicycle stopped on a bridge over the water', portrait: true }],
  ['trams-on-paper', 'karla', 'public', 'cologne', 'The street was almost empty this morning. I’ll take this picture back to the print table to see what I can do with it.', { alt: 'A street in Cologne lined with historic buildings', portrait: true }],
  ['clay-dust', 'mads', 'public', 'copenhagen', 'I set the last round of bowls out before glazing. The rim on the smallest bowl came out exactly as I’d hoped.', { alt: 'Handmade ceramic tableware spread out in a workshop', portrait: true }],
  ['cafe-window', 'lucas', 'public', 'lisbon', 'Caught this on the walk to open the café. The street has about ten quiet minutes before the deliveries start.', { alt: 'A pedestrian street in Lisbon', clip: true, portrait: true }],
  ['north-on-paper', 'noah', 'met', 'hamburg', 'I kept the ticket stub from this trip. One day I’ll pin these little trips on a wall.', { alt: 'Buildings in Hamburg photographed after dark', portrait: true }],
  ['tools-for-saturday', 'ben', 'met', 'potsdam', 'Saturday repair table has an extra socket and two soldering mats. If your radio already works, come teach me why.', undefined, [["Ava","I’ll take one of the mats for an old desk radio."]]],
  ['new-bed', 'nora', 'public', 'garden', 'One raised bed, two bags of compost, and one very pleased crew. The seed labels go in tomorrow.', { alt: 'Rows of plants in raised garden beds' }],
  ['drying-rack', 'freja', 'public', 'aarhus', 'The patched elbows went onto the drying rack like little flags after the workshop.', { alt: 'Fabric hanging out to dry on a clothesline' }],
  ['night-side', 'emil', 'public', 'munich', 'The second side of this record is the whole reason I bought it. Here it is on the decks before doors.', { alt: 'A vinyl record spinning on a turntable', clip: true }],
  ['keep-a-seat', 'sofia', 'public', 'porto', 'If you arrive late, there is always a seat. This month we’re testing three kinds of bread for soup night.', { alt: 'A dining table set with plates and glasses' }],
  ['window-notes', 'ines', 'public', 'berlin', 'A Berlin stairwell with warmer colours than any of the postcards. I’m keeping this photo for the next drawing circle.', { alt: 'Sunlight falling on a tiled staircase', portrait: true }, [["Lena","Did you keep the sketch of the handrail? The curve was so good."]]],
  ['espresso-sketch', 'lena', 'met', 'berlin', 'The open table is back next month. I’ll bring the one-colour prompts again because the coffee sketches were so good.', { alt: 'Coffee beside a sketchbook on a desk', portrait: true }],
  ['school-of-sardines', 'me', 'public', 'porto', 'Trying a sardine dish for the supper club and looking for a good use for the last of these lemons.', { alt: 'A tin of sardines and lemons in a kitchen', portrait: true }, [['Lena', 'Lemon zest and parsley! I wrote it down at https://example.org/sardines'], ['Rowan', 'Great idea. My version is on example.org/sardine-toast', false]]],
  ['lake-after-rain', 'ava', 'met', 'potsdam', 'Stayed for five minutes after the rain and caught the first little patch of sun across the lake.', { alt: 'Soft ripples reflecting evening light', clip: true }, [["Mira","The sky looks like a print with two inks."]]],
  ['half-a-drawer', 'ellie', 'public', null, 'I made a shallow tray for half-finished repairs. The problem is now that everything in it looks far too official.'],
  ['hills-without-rush', 'jonas', 'public', 'portugal', 'One lesson from this month’s ride: a bakery break is always worth an extra kilometre.'],
  ['candle-test', 'ravi', 'close', 'hamburg', 'Tried out the candle supplies before the next workshop. Definitely making more of these.', { alt: 'Candle-making supplies on a wooden table', portrait: true }],
  ['after-last-tram', 'rowan', 'met', 'leipzig', 'We missed the last tram and ended up walking home with the brass player. Best part of the night.', { alt: 'A tram passing through a city street at night', portrait: true }],
  ['parade-of-leaves', 'amina', 'public', 'garden', 'I meant to rake these up but the colours were too good. They can stay another day.', { alt: 'Autumn leaves scattered on the ground' }, [["Sofia","The very last yellow one is my favourite."]]],
  ['mug-swaps', 'mads', 'public', 'denmark', 'Sold two mugs and traded three. Apparently we all want to drink coffee from someone else’s favourite shape.'],
  ['floating-dots', 'christopher', 'public', 'berlin', 'I tried to film a quick fix for the old board. The solder joint is tiny, but you can see where it gave out.', { alt: 'Hands using a soldering iron on a circuit board', clip: true }],
  ['riverside-rails', 'karla', 'public', 'prague', 'Came for the bridge; spent the afternoon looking at the railings and the tram wires.', { alt: 'A tram on a street in Prague', portrait: true }],
  ['lighter-packing', 'me', 'close', null, 'Committed to bringing one tiny bag to sketch night. It has two pens and enough tape to fix anything but my mistakes.'],
  ['pocket-patch', 'freja', 'public', 'denmark', 'One square of fabric from a worn-out coat is enough to rebuild a pocket. We’re saving the scraps for next week.'],
  ['low-tide', 'noah', 'public', 'hamburg', 'I tried to catch the yellow crane from the other bank. Next time I’ll bring the longer lens.', { alt: 'The river port on the Elbe in Hamburg' }],
  ['mend-together', 'ben', 'public', 'lake', 'A photo from the chair repair table. We started with a wobbly seat and ended up making a new little jig.', { alt: 'Hand tools arranged on a wooden workbench' }, [["Ellie","The clamp idea from that table worked on my stool too."],["Ben","We’re keeping the jig out for a few more days."]]],
  ['paper-terraces', 'ines', 'public', 'porto', 'Took the steep route to the studio for once. These are the rooftops I’d like to turn into print blocks.', { alt: 'Rooftops overlooking the river in Porto' }],
  ['shadow-count', 'marco', 'public', 'tempelhof', 'I stopped to watch the evening shadows cross the path. This time of year the light changes while you’re still looking at it.', { alt: 'Long shadows from people walking across pavement', clip: true }],
  ['room-for-drawing', 'lena', 'close', 'berlin', 'The room is booked. Please bring anything you’re halfway through, or borrow paper from the big drawer.', undefined, [["Marco","I’ll bring the lamp so we can see what we’re drawing."]]],
  ['safer-lane', 'jonas', 'public', 'berlin', 'The old detour is closed now. Keep left after the underpass and follow the blue signs to the canal.'],
  ['a-short-shift', 'nora', 'public', 'garden', 'Two people are enough to do the watering round, even on a windy Tuesday. Message us if you want to try it.'],
  ['small-pot-lid', 'mira', 'close', 'leipzig', 'The smallest of these bowls has taken me three attempts. I finally left this one alone.', { alt: 'Ceramic bowls set on a wooden table', portrait: true }],
  ['play-it-later', 'emil', 'public', null, 'The new mix is mostly B sides and a tune someone left in the booth with no sleeve. I’ll post the track list once I find it.'],
  ['steam-lines', 'lucas', 'public', 'lisbon', 'The first coffee before we turn the sign round. This cup made it through another busy week without a chip.', { alt: 'Hot coffee being poured into an orange cup', clip: true }],
  ['night-shift-spare', 'christopher', 'met', 'xhain', 'The spare key is back where you’d expect. If you borrowed the blue wire stripper, please leave it next to the soldering station.'],
  ['old-linen', 'ellie', 'public', 'netherlands', 'A stack of old linen went from rags to cloth wraps. I took a little roll home for tool handles.'],
  ['no-sugar-needed', 'sofia', 'public', 'porto', 'For the plum recipe: wait two days longer than you think. The fruit gets sweet all on its own.'],
  ['edge-of-the-bed', 'amina', 'public', 'berlin', 'The marigolds did surprisingly well along the shady edge. I left a jar of seeds by the gate for next year.'],
  ['green-tiles', 'karla', 'public', 'cologne', 'I walk past these colours all the time. The dark green beside the orange is going into the last print in this series.', { alt: 'Colourful buildings in Cologne’s old town', portrait: true }],
  ['side-bench', 'ben', 'met', 'potsdam', 'I left the sanding block on the bench out back. Bring a scrap of wood if you want to try the new jig.'],
  ['colour-stripes', 'ava', 'close', 'potsdam', 'I tried the same stripe of sky six times. The photo can be my reference for next weekend.', { alt: 'A sunset reflected in an autumn lake', portrait: true }],
  ['soup-tally', 'me', 'public', 'berlin', 'We served twenty-three bowls before anyone thought to count. Next time I’ll bring another ladle.', { alt: 'A pot of vegetable soup being stirred on the stove', clip: true }],
  ['wrapping-paper-test', 'freja', 'public', 'aarhus', 'Used the little blocks to stamp some wrapping paper. Neat rows look better when a few edges are off.', { alt: 'Wooden letter stamps scattered on brown paper', portrait: true }],
  ['cabin-list', 'noah', 'met', 'poland', 'The cabin has board games, a record player, and exactly one good mug. Bring something to read if you’re coming on Friday.'],
  ['evening-tape', 'rowan', 'met', 'loft', 'The recorder fit under the piano stool. I think the sound of people moving chairs is my favourite bit.'],
  ['dough-overnight', 'lucas', 'public', 'lisbon', 'Put the dough in the fridge overnight and it finally behaved. The folding diagram will be on the café wall this week.', undefined, [["Sofia","Mine keeps sticking at the second fold. I’ll try this."]]],
  ['two-layers', 'ines', 'public', 'porto', 'I used two inks on this one. The colours in the middle happened where I pressed a little harder.', { alt: 'A printmaker working with paper by hand' }],
  ['third-try', 'ravi', 'met', 'hamburg', 'Third try at getting the drawer to shut without rattling. Finally realised the handle was the noisy bit.'],
  ['tile-rhythm', 'lena', 'public', 'berlin', 'The kitchen tiles sent me down a rabbit hole. I filmed a little of the mosaic work before I put the tools away.', { alt: 'A work-in-progress mosaic being assembled by hand', clip: true, portrait: true }],
  ['to-the-point', 'marco', 'close', null, 'Keeping the sharpening stone at home for a while. If you need it, text me before you carry your tools over.'],
  ['garden-gate-update', 'nora', 'public', 'garden', 'The gate will close a little earlier this weekend while we replace the hinge. Morning drop-in is on as usual.'],
  ['along-the-new-path', 'jonas', 'public', 'potsdam', 'The new gravel path is finally rideable. Leave a little more space behind the next bike until it settles.'],
  ['glaze-tickets', 'mads', 'public', 'copenhagen', 'Numbered each glaze test and still forgot which was which by the time the kiln cooled. I’m labelling the bottoms next time.'],
  ['shop-window', 'karla', 'public', 'cologne', 'The print shop is putting two of my street panels in its window next week. Stop in if you happen to pass it.'],
  ['gathering-swipe', 'me', 'met', 'berlin', 'Someone brought a box of leftover postcards to the table. We used the backs to write down recipes.', { alt: 'Vintage postcards with handwritten notes', portrait: true }],
  ['small-signs', 'amina', 'public', 'berlin', 'The new signs have pictures for things we plant before they have leaves. I hope the kids can tell what I drew.'],
  ['window-clamp', 'christopher', 'met', 'berlin', 'The bent clamp straightened out after half an hour in the vise. Lesson learned: put the spacer back first.'],
  ['borrowed-modern', 'mira', 'close', 'leipzig', 'Going to borrow a very loud orange for the next colour study. There’s a sample on my desk if anyone wants to compare inks.'],
  ['greenroom-supper', 'rowan', 'public', 'leipzig', 'Come early if you can. We’re using the old greenroom as a shared kitchen while the music space airs out.', undefined, [["Mira","I’ll bring the little stovetop in case we run out of burners."]]],
  ['far-shore', 'ava', 'public', 'potsdam', 'Back on the far shore. I took a photo this time so I could get the reflections right in the next watercolour.', { alt: 'Autumn trees reflected in the lake', portrait: true }],
  ['one-more-chair', 'sofia', 'public', 'portugal', 'We still have a spare seat this week. Bring a jar if you want to take the last spoonful of soup home.'],
  ['loop-before-dark', 'noah', 'met', 'hamburg', 'Found a shorter way home via the river. Might be our last after-work walk before everyone starts carrying bike lights.'],
  ['good-scraps', 'ellie', 'public', null, 'That pile of good scraps is finally a tray with handles. It fits the kettle and the biscuits if I balance them just right.'],
  ['sunday-supply-run', 'emil', 'public', 'munich', 'The listening room needs a spare needle and a few folding chairs. We can borrow the chairs from upstairs if nobody has extras.'],
];

function dayLabel(index: number): string {
  const calendarDaysBack = 1 + Math.floor(index / 2);
  const date = new Date(Date.UTC(2026, 9, 23 - calendarDaysBack));
  const month = date.getUTCMonth() === 9 ? 'Oct' : 'Sep';
  return `${month} ${date.getUTCDate()}, ${index % 2 === 0 ? '17:30' : '10:15'}`;
}

export const expandedDemoPosts: Post[] = entries.map(([slug, authorId, audience, place, text, media, replies], index) => {
  const id = `demo-post-${slug}`;
  const likes = (index * 17 + 7) % 35;
  const comments: Comment[] = replies?.map(([author, text, met], number) => ({
    id: `${id}-reply-${number + 1}`, author, text, ...(met === false ? { metAuthor: false } : {}),
  })) ?? [];
  return {
    id, authorId, audience, text, likes, liked: likes > 0 && index % 7 === 0, comments,
    time: dayLabel(index),
    location: place ? locations[place] : undefined,
    ...(media && {
      image: demoPhoto(`demo-posts/${slug}`),
      imageAlt: media.alt,
      ...(media.portrait && { mediaLayout: 'portrait' as const }),
      ...(media.clip && { video: demoVideo(`demo-posts/${slug}`) }),
    }),
  };
});
