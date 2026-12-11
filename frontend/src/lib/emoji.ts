/**
 * Local emoji set for the chat composer's emoji panel (UI prototype): categories with
 * names and search keywords, plus "recently used" kept in this browser only.
 */
import { t, type MessageKey, type MessageParams } from "#lib/i18n";

/** A catalog key whose message takes no values (so `t(key)` needs no second argument). */
export type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

export interface EmojiItem {
  char: string;
  name: string;
  keywords: string[];
}
export interface EmojiCategory {
  id: string;
  /** English name (the Apple fixtures' fallback); the UI shows `emojiCategoryLabel`. */
  label: string;
  /** Shown on the category tab. */
  icon: string;
  items: EmojiItem[];
}

// "emoji name; extra search words" per line. Names and search words stay English for now (the
// emoji's accessible name and search); category names are translated.
const RAW: [string, string, string, string][] = [
  [
    "smileys",
    "Smileys & people", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "😀",
    `😀 grinning face; happy smile
😃 grinning face with big eyes; happy joy
😄 grinning face with smiling eyes; happy laugh
😁 beaming face; grin
😆 laughing face; lol haha
😅 grinning face with sweat; relief nervous
😂 face with tears of joy; lol laugh cry
🙂 slightly smiling face; smile
😉 winking face; wink
😊 smiling face with smiling eyes; blush happy
😇 smiling face with halo; angel innocent
🥰 smiling face with hearts; love adore
😍 smiling face with heart eyes; love crush
😘 face blowing a kiss; kiss love
😋 face savoring food; yum tasty
😜 winking face with tongue; silly joke
🤗 hugging face; hug thanks
🤔 thinking face; hmm think
😎 smiling face with sunglasses; cool
🥳 partying face; party celebrate birthday
😌 relieved face; calm peaceful
😴 sleeping face; sleep tired zzz
😢 crying face; sad tear
😭 loudly crying face; sob sad
😮 face with open mouth; wow surprised
😬 grimacing face; awkward oops
🙃 upside down face; silly irony
🥺 pleading face; please puppy eyes
👋 waving hand; hello hi bye
👍 thumbs up; yes like ok agree
👎 thumbs down; no dislike
👏 clapping hands; applause bravo
🙌 raising hands; hooray celebrate
🙏 folded hands; please thanks pray
💪 flexed biceps; strong power
✌️ victory hand; peace
🤝 handshake; deal agree
👀 eyes; look see`,
  ],
  [
    "hearts",
    "Hearts & feelings", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "❤️",
    `❤️ red heart; love like
🧡 orange heart; love
💛 yellow heart; love friendship
💚 green heart; love nature
💙 blue heart; love trust
💜 purple heart; love
🖤 black heart; love
🤍 white heart; love
💕 two hearts; love
💖 sparkling heart; love
💔 broken heart; sad breakup
✨ sparkles; magic shiny new
🔥 fire; hot lit
💯 hundred points; perfect score
🎉 party popper; celebrate congrats
💬 speech balloon; chat talk
💡 light bulb; idea
⭐ star; favourite`,
  ],
  [
    "animals",
    "Animals & nature", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "🐱",
    `🐶 dog face; puppy pet
🐱 cat face; kitten pet
🐭 mouse face; mouse
🐰 rabbit face; bunny
🦊 fox; fox
🐻 bear; bear
🐼 panda; panda
🐨 koala; koala
🐸 frog; frog
🐝 honeybee; bee garden
🐌 snail; slow garden
🦋 butterfly; garden pretty
🐢 turtle; slow
🐬 dolphin; sea
🌱 seedling; plant sprout garden grow
🌿 herb; plant leaf
🌻 sunflower; flower garden
🌸 cherry blossom; flower spring
🌈 rainbow; pride colours
☀️ sun; sunny weather
🌧️ cloud with rain; rain weather
❄️ snowflake; snow cold winter
🌙 crescent moon; night`,
  ],
  [
    "food",
    "Food & drink", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "🍕",
    `🍎 red apple; fruit
🍓 strawberry; fruit
🍉 watermelon; fruit summer
🍋 lemon; fruit sour
🥑 avocado; food
🥕 carrot; vegetable garden
🍅 tomato; vegetable garden
🥐 croissant; breakfast bakery
🥨 pretzel; snack
🍕 pizza; food
🍔 hamburger; burger food
🌮 taco; food
🍜 steaming bowl; noodles ramen
🍰 shortcake; cake dessert
🎂 birthday cake; birthday party
🍪 cookie; snack sweet
☕ hot beverage; coffee tea
🍵 teacup; tea
🧃 beverage box; juice
🍻 clinking beer mugs; cheers drinks`,
  ],
  [
    "activities",
    "Activities", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "⚽",
    `⚽ soccer ball; football sport
🏀 basketball; sport
🎾 tennis; sport
🚲 bicycle; bike ride
🧘 person in lotus position; yoga calm
🎨 artist palette; art paint craft
🧶 yarn; knitting craft
🧵 thread; sewing craft
🎸 guitar; music
🎹 musical keyboard; piano music
🎤 microphone; sing karaoke
🎧 headphone; music listen
🎮 video game; gaming play
🧩 puzzle piece; game
📚 books; read study
🎭 performing arts; theatre
🏕️ camping; outdoors tent
🎲 game die; board game`,
  ],
  [
    "travel",
    "Travel & places", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "🚆",
    `🚆 train; travel
🚇 metro; subway u-bahn
🚌 bus; travel
🚗 automobile; car
🛴 kick scooter; scooter
✈️ airplane; flight travel
🚀 rocket; launch space
🏠 house; home
🏡 house with garden; home garden
🏢 office building; work
🏛️ classical building; museum
⛲ fountain; park
🌍 globe showing Europe-Africa; world earth
🗺️ world map; map travel
📍 round pushpin; location pin place
⛺ tent; camping`,
  ],
  [
    "objects",
    "Objects & symbols", // i18n-ignore: English fallback (exported to the Apple fixtures); shown through emojiCategoryLabel
    "💡",
    `📱 mobile phone; phone
💻 laptop; computer work
⌨️ keyboard; typing
📷 camera; photo picture
🔧 wrench; tool fix repair
🔨 hammer; tool build
🪛 screwdriver; tool
🧰 toolbox; tools maker
🔌 electric plug; power
🔋 battery; power
📅 calendar; date event
⏰ alarm clock; time
🎁 wrapped gift; present birthday
✉️ envelope; letter mail
📌 pushpin; pin note
✅ check mark button; done yes
❌ cross mark; no wrong
❓ question mark; question
❗ exclamation mark; important
➕ plus; add
♻️ recycling symbol; recycle green`,
  ],
];

export const EMOJI_CATEGORIES: EmojiCategory[] = RAW.map(([id, label, icon, lines]) => ({
  id,
  label,
  icon,
  items: lines.split("\n").map((line) => {
    const space = line.indexOf(" ");
    const char = line.slice(0, space);
    const [name, extra = ""] = line.slice(space + 1).split(";");
    return { char, name: name.trim(), keywords: extra.trim().split(/\s+/).filter(Boolean) };
  }),
}));

/** Category id → its name in the catalog (same ids on Apple, `EmojiPanel.categoryLabel`). */
const LABEL_KEYS: Record<string, PlainKey> = {
  smileys: "emoji.categorySmileys",
  hearts: "emoji.categoryHearts",
  animals: "emoji.categoryAnimals",
  food: "emoji.categoryFood",
  activities: "emoji.categoryActivities",
  travel: "emoji.categoryTravel",
  objects: "emoji.categoryObjects",
};
/** A category's name in the UI language. */
export function emojiCategoryLabel(category: Pick<EmojiCategory, "id" | "label">) {
  const key = LABEL_KEYS[category.id];
  return key ? t(key) : category.label;
}

const ALL = EMOJI_CATEGORIES.flatMap((category) => category.items);
const BY_CHAR = new Map(ALL.map((item) => [item.char, item]));

export function emojiByChar(char: string) {
  return BY_CHAR.get(char);
}

/** Emoji whose name or keywords start with any of the query's words. */
export function searchEmoji(query: string): EmojiItem[] {
  const words = query.toLocaleLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return [];
  return ALL.filter((item) => {
    const terms = [...item.name.toLocaleLowerCase().split(/[\s-]+/), ...item.keywords.map((word) => word.toLocaleLowerCase())];
    return words.every((word) => terms.some((term) => term.startsWith(word)));
  });
}

const RECENT_KEY = "socialhub-recent-emoji";
const RECENT_LIMIT = 24;

/** Recently used emoji, newest first (this browser only; empty when storage is unavailable). */
export function recentEmoji(): EmojiItem[] {
  try {
    const stored = JSON.parse(localStorage.getItem(RECENT_KEY) ?? "[]");
    return Array.isArray(stored) ? stored.map((char) => BY_CHAR.get(String(char))).filter((item): item is EmojiItem => !!item) : [];
  } catch {
    return [];
  }
}

export function rememberEmoji(char: string): EmojiItem[] {
  const next = [char, ...recentEmoji().map((item) => item.char).filter((item) => item !== char)].slice(0, RECENT_LIMIT);
  try {
    localStorage.setItem(RECENT_KEY, JSON.stringify(next));
  } catch {
    /* Recently used stays for this panel session only. */
  }
  return next.map((item) => BY_CHAR.get(item)).filter((item): item is EmojiItem => !!item);
}
