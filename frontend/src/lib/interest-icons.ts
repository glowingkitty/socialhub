/** The refined design draws an icon in front of every tag. Icons follow the boards; the rest take their category's. */
import type { LucideName } from "#lib/design/generated/lucide";
import { curatedEntry } from "#lib/interests";

const CATEGORY: Record<string, LucideName> = {
  sports: "dumbbell", fitness: "dumbbell", outdoors: "trees", creative: "palette", crafts: "scissors", music: "music", tech: "cpu", games: "dices",
  food: "utensils", learning: "book-open", culture: "landmark", causes: "heart-handshake", community: "users", lifestyle: "sun", family: "house",
};
const INTEREST: Record<string, LucideName> = {
  climbing: "mountain", mountaineering: "mountain", hiking: "footprints", walking: "footprints", running: "footprints", camping: "tent", cycling: "bike",
  mountain_biking: "bike", indoor_cycling: "bike", cycling_advocacy: "bike", swimming: "waves", wild_swimming: "waves", surfing: "waves",
  gardening: "sprout", urban_gardening: "sprout", community_gardens: "sprout", houseplants: "leaf", photography: "camera", film_photography: "camera",
  ceramics: "shapes", design: "pen-tool", graphic_design: "pen-tool", ux_design: "pen-tool", making: "hammer", woodworking: "hammer", repair: "wrench",
  reading: "book-open", libraries: "library", cooking: "chef-hat", baking: "croissant", bread_baking: "croissant", coffee: "coffee", craft_beer: "beer",
  languages: "languages", travel: "plane", filmmaking: "video", privacy: "lock", mechanical_keyboards: "keyboard", public_transport: "train-front",
  // Told apart where they stand side by side as tiles (Home's finer topics).
  sewing: "spool", textiles: "spool", embroidery: "spool", visible_mending: "spool", jewellery_making: "gem", bookbinding: "book",
  candle_making: "flame", upcycling: "recycle", metalwork: "anvil", model_building: "blocks", painting: "brush", watercolour: "brush",
  drawing: "pencil", illustration: "pencil", urban_sketching: "pencil", calligraphy: "pen-tool", creative_writing: "feather", poetry: "feather",
  theatre: "drama", acting: "drama", improv: "drama", film: "clapperboard", animation: "clapperboard", "3d_printing": "box", "3d_art": "box",
  robotics: "bot", ai: "brain", programming: "code", web_development: "code", app_development: "code", open_source: "git-branch",
  electronics: "circuit-board", cybersecurity: "shield-check", game_development: "gamepad-2", video_games: "gamepad-2", pc_gaming: "gamepad-2",
  console_gaming: "gamepad-2", retro_gaming: "gamepad-2", indie_games: "gamepad-2", esports: "gamepad-2", hackathons: "lightbulb",
  startups: "rocket", amateur_radio: "radio-tower", drones: "drone", virtual_reality: "glasses", self_hosting: "server", home_automation: "house",
  data_science: "chart-column", chess: "chess-knight", card_games: "spade", puzzles: "puzzle", escape_rooms: "key-round", tabletop_rpgs: "swords",
  larp: "swords", wargaming: "swords", pub_quizzes: "beer", darts: "target", party_games: "party-popper", singing: "mic-vocal", choir: "mic-vocal",
  karaoke: "mic-vocal", guitar: "guitar", bass_guitar: "guitar", piano: "piano", drums: "drum", live_music: "ticket", djing: "disc-3",
  vinyl: "disc-3", electronic_music: "audio-lines", music_production: "audio-lines", music_festivals: "tent", wine: "wine", cocktails: "martini",
  tea: "coffee", vegan_food: "vegan", vegetarian_food: "salad", healthy_eating: "salad", barbecue: "flame", desserts: "cake", street_food: "pizza",
  italian_food: "pizza", brunch: "egg-fried", fermentation: "flask-conical", stargazing: "telescope", astronomy: "telescope", birdwatching: "bird",
  sailing: "sailboat", kayaking: "sailboat", canoeing: "sailboat", fishing: "fish", football: "volleyball", basketball: "volleyball",
  volleyball: "volleyball", picnics: "shopping-bag", skiing: "snowflake", snowboarding: "snowflake", geocaching: "map-pinned",
  orienteering: "compass", foraging: "leaf", history: "history", philosophy: "lightbulb", science: "flask-conical", biology: "flask-conical",
  physics: "atom", maths: "calculator", politics: "landmark", debate: "message-circle", public_speaking: "mic", museums: "landmark", comics: "book",
  podcasts: "mic", first_aid: "heart", personal_finance: "credit-card", education: "graduation-cap", makerspaces: "hammer", neighbourhood: "house",
  language_exchange: "languages", book_swaps: "book", clothes_swaps: "shirt", potlucks: "utensils", coworking: "keyboard", lgbtq: "heart",
  mentoring: "lightbulb", tutoring: "graduation-cap", dogs: "dog", cats: "cat", parenting: "baby", kids_activities: "baby", meditation: "sun",
  volunteering: "heart-handshake", climate_action: "globe", nature_conservation: "trees", animal_welfare: "dog", food_banks: "shopping-bag",
  open_mic: "mic-vocal", community_radio: "radio-tower", faith_communities: "heart-handshake",
};

export function interestIcon(key: string): LucideName {
  return INTEREST[key] ?? CATEGORY[curatedEntry(key)?.category ?? ""] ?? "tag";
}
