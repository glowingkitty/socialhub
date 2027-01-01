// i18n-ignore-file: invented people, places and posts for the review pictures of Home.
/**
 * The moments of Home as pictures (docs/specs/home.md "States"): `?scene=morning|afternoon|evening|
 * event|day-after|sunday|first-day|visitor`. Dev server and test builds only. The browser's clock must
 * be set to `SCENES[name]` (frontend/scripts/home-pictures.mjs does). Everyone here is invented; the
 * faces and pictures are drawn by the app.
 */
import { checkinState } from "../checkin-state";
import { demo, setDemoPersistenceEnabled } from "../demo";
import { ownLocation } from "../own-location";
import type { Conversation, EventItem, Person, Post, SpaceItem } from "../types";

export const SCENES = {
  morning: "2026-12-28T08:10:00", afternoon: "2026-12-28T15:20:00", evening: "2026-12-28T19:10:00", event: "2026-12-28T19:40:00",
  "day-after": "2026-12-29T10:30:00", sunday: "2026-12-27T14:00:00", "first-day": "2026-12-28T11:00:00", visitor: "2026-12-28T11:00:00",
} as const;
type Scene = keyof typeof SCENES;

const at = (day: number, time: string, month = 12) => new Date(`${month === 1 ? 2027 : 2026}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}T${time}:00`).toISOString();

const someone = (id: string, home: string, more: Partial<Person> = {}): Person => ({
  id, name: id[0].toUpperCase() + id.slice(1), handle: id, location: home, homeCity: home, currentCity: "Berlin", tagline: "", about: "", avatar: "", cover: "",
  connected: true, following: false, mutual: 0, interests: [], ...more,
}) as Person;
const metAt = (date: string, eventId = "crafting-night") => ({ name: "Crafting Night", eventId, date, source: "nearby" as const });

const people = (): Person[] => [
  someone("lena", "Berlin", { closeFriend: true, interests: ["crafts"] }),
  someone("cleo", "Berlin", { interests: ["crafts"] }),
  someone("sofia", "Hamburg", { interests: ["music"] }),
  someone("amina", "Lisbon"),
  someone("jonas", "Berlin"),
  someone("milo", "Berlin", { closeFriend: true }),
  someone("theo", "Berlin"),
  someone("ida", "Berlin"),
];
const stranger = (id: string, interests: string[]) => someone(id, "Berlin", { connected: false, publicDirectory: true, currentCity: undefined, interests });

const event = (id: string, title: string, start: string, end: string, venue: string, interests: string[], attendees: string[] = [], more: Partial<EventItem> = {}): EventItem => ({
  id, title, venue, spaceId: "", date: "", time: "", startsAt: start, endsAt: end, image: "", description: "", category: "", attendees, going: false, address: "Berlin",
  x: 0, y: 0, latitude: 52.51, longitude: 13.43, interests, ...more,
});
const events = (): EventItem[] => [
  event("crafting-night", "Crafting Night", at(28, "19:00"), at(28, "21:30"), "The Workshop", ["crafts", "knitting"], ["cleo", "sofia"], { going: true }),
  event("late-soup", "Late Soup", at(28, "22:00"), at(28, "23:30"), "Neighbours’ Room", ["cooking"], ["cleo", "sofia"]),
  event("dinner", "Dinner for Everyone", at(29, "19:30"), at(29, "22:00"), "Harbour Makers", ["cooking"], ["amina", "cleo"]),
  event("board-games", "Board Game Night", at(29, "19:00"), at(29, "22:00"), "The Workshop", ["board_games", "chess"], ["lena", "milo"]),
  event("winter-walk", "Winter Walk", at(30, "11:00"), at(30, "14:00"), "Canal Bridge", ["hiking"], ["lena", "sofia"]),
  event("potluck", "New Year’s Eve Potluck", at(31, "20:00"), at(31, "23:59"), "Neighbours’ Room", ["cooking"], ["milo"]),
  event("crafting-next", "Crafting Night", at(4, "19:00", 1), at(4, "21:30", 1), "The Workshop", ["crafts"], ["noa", "ravi", "cleo"]),
  event("rehearsal", "Open Rehearsal", at(9, "18:00", 1), at(9, "20:00", 1), "City Park Hall", ["live_music"], ["elif", "noa"]),
];
const space = (id: string, title: string, interests: string[], hours: string): SpaceItem => ({
  id, title, distance: "", rating: "", image: "", description: "", category: "", visitors: [], saved: false, address: "Berlin", interests, hours,
  x: 0, y: 0, latitude: 52.5, longitude: 13.42,
});
const spaces = (): SpaceItem[] => [
  space("neighbours", "Neighbours’ Room", ["board_games", "volunteering"], "Mon–Sun 10:00–22:00"),
  space("workshop", "The Workshop", ["crafts", "programming"], "Mon–Sat 10:00–22:00"),
  space("garden", "Canal Garden", ["gardening"], "Sat 10:00–16:00"),
];
const chat = (id: string, sentAt: string, from = id, more: Partial<Conversation> = {}): Conversation => ({
  id, personIds: [id], title: id[0].toUpperCase() + id.slice(1), unread: 0, met: true,
  messages: [{ id: `${id}-1`, authorId: from, text: "See you soon!", time: "", sentAt }], ...more,
});
const chats = (): Conversation[] => [
  chat("jonas", at(24, "18:00")), chat("cleo", at(27, "17:00"), "me"),
  chat("climbing", at(28, "06:05"), "theo", { title: "Climbing crew", personIds: ["theo", "ida", "milo", "jonas"], group: { name: "Climbing crew", admins: ["theo"], creatorId: "theo" } }),
  chat("lena", "2026-11-22T12:00:00Z", "me"), chat("milo", "2026-12-10T12:00:00Z", "me"), chat("ida", "2026-11-10T12:00:00Z", "me"),
];
const post = (id: string, authorId: string, text: string, createdAt: string): Post =>
  ({ id, authorId, text, time: "", createdAt, audience: "met", liked: false, likes: 0, comments: [] });
const posts = (): Post[] => [
  post("kickflip", "milo", "First clean kickflip after six weeks! Falling is a skill too, and by now I’m really good at it.", at(28, "06:10")),
  post("lamp", "lena", "The new lamp is finished! It only took four evenings, two burnt fingers and a lot of tea.", at(28, "14:15")),
  post("playing", "sofia", "Anyone up for playing together? I have a guitar, two shakers and no plan.", at(27, "18:00")),
];

/** Fills the fixtures demo with the scene's people. Returns whether it is shown without an account. */
export function showScene(name: string): boolean {
  if (!(name in SCENES)) return false;
  const scene = name as Scene;
  setDemoPersistenceEnabled(false);
  ownLocation.current = null;
  Object.assign(demo.me, { name: "Alex", avatar: "", homeCity: "Berlin", currentCity: "Berlin", interests: ["crafts", "board_games"] });
  demo.contacts = [];
  const met = ["noa", "ravi", "elif", "sam"];
  demo.people = [...people(), stranger("elif", ["painting", "board_games"]), stranger("ravi", ["repair", "crafts"])];
  demo.events = events();
  demo.spaces = spaces();
  demo.conversations = chats();
  demo.posts = posts();
  Object.assign(checkinState, { loaded: true, event: null, space: null, here: null, dismissed: [] });
  checkinState.settings.enabled = true;
  if (scene === "evening") demo.people.find(({ id }) => id === "sofia")!.homeCity = "Hamburg";
  if (scene === "event") {
    checkinState.event = { eventId: "crafting-night", endsAt: at(28, "21:30") };
    checkinState.here = { eventId: "crafting-night", count: 2, people: demo.people.filter(({ id }) => id === "cleo" || id === "sofia").map((person) => ({ ...person, met: true })) };
  }
  if (scene === "day-after") {
    const interests: Record<string, string[]> = { noa: ["live_music"], ravi: ["repair"], elif: ["painting"], sam: ["hiking"] };
    demo.people = [...people(), ...met.map((id) => someone(id, "Berlin", { meetingPlace: metAt("2026-12-28T20:00:00"), interests: interests[id] }))];
  }
  if (scene === "sunday") {
    for (const item of demo.events) item.going = item.id === "winter-walk";
    demo.events = demo.events.filter(({ id }) => id !== "crafting-night");
  }
  if (scene === "first-day" || scene === "visitor") {
    demo.people = [stranger("elif", ["painting", "board_games", "sewing"]), stranger("ravi", ["repair", "crafts", "chess", "robotics"]), stranger("mila", ["live_music", "ceramics", "card_games"])];
    demo.spaces = demo.spaces.map((item) => (item.id === "workshop" ? { ...item, interests: [...item.interests ?? [], "sewing", "knitting", "robotics", "3d_printing"] } : item));
    demo.conversations = [];
    demo.posts = [];
    demo.events = demo.events.map((item) => ({ ...item, going: false, attendees: [] }));
  }
  const now = Date.now();
  const past = (time?: string) => !!time && Date.parse(time) <= now;
  demo.conversations = demo.conversations.filter((chat) => past(chat.messages.at(-1)?.sentAt));
  demo.posts = demo.posts.filter((item) => past(item.createdAt));
  return scene === "visitor";
}
