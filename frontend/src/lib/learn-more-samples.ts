// i18n-ignore-file: invented sample people and their messages for the Learn more use cases (they stand for what people write)
/**
 * Invented sample people for the Learn more use cases (docs/specs/learn-more.md): generated
 * avatars, no photos, made-up names and places, so nobody can mistake them for real people.
 */
import { generatedAvatarSrc } from "./generated-avatar";
import { visitPeople } from "./demo";
import type { EventItem, Message, Person, Post, Project, SpaceItem } from "./types";

function sample(id: string, name: string, tagline: string, interests: string[]): Person {
  return {
    id: `sample-${id}`, name, handle: `sample_${id}`, location: "Berlin", tagline, about: tagline,
    avatar: generatedAvatarSrc(`learn-more-sample-${id}`), cover: "", connected: true, following: false,
    mutual: 0, interests, dummy: true,
  };
}

export const SAMPLE_PEOPLE = {
  mia: sample("mia", "Mia Example", "Builds tiny robots, loves good coffee.", ["making", "technology"]),
  ole: sample("ole", "Ole Sample", "Bikes, maps and long walks.", ["cycling"]),
  ana: sample("ana", "Ana Demo", "Draws on the train.", ["drawing", "art"]),
  kai: sample("kai", "Kai Placeholder", "Repairs everything twice.", ["crafts"]),
};

// Cards resolve people by id (personById): register the samples so they show as themselves.
for (const person of Object.values(SAMPLE_PEOPLE)) visitPeople.set(person.id, person);

/** Where you met Mia (an invented meetup). */
export const SAMPLE_MEETING = {
  name: "Sample Robot Meetup", city: "Berlin", date: "2026-11-14",
};

export const SAMPLE_EVENT: EventItem = {
  id: "sample-event", title: "Repair Café (sample)", venue: "Sample Workshop", date: "Sat, Jan 9", time: "14:00–17:00",
  image: "", description: "Bring something broken, leave with it fixed.", category: "Making", attendees: ["sample-mia", "sample-kai"], going: true,
} as unknown as EventItem;

export const SAMPLE_SPACE: SpaceItem = {
  id: "sample-space", title: "Sample Makerspace", distance: "600 m away", rating: "", image: "",
  description: "Open evenings for anyone curious.", category: "Hack & makespace", visitors: ["sample-ana", "sample-ole"], saved: true,
} as unknown as SpaceItem;

export const SAMPLE_MESSAGES: { message: Message; own: boolean }[] = [
  { own: false, message: { id: "sample-1", authorId: "sample-mia", text: "Great meeting you at the robot meetup! Want to build the line follower together?", time: "18:02" } },
  { own: true, message: { id: "sample-2", authorId: "me", text: "Yes! Saturday at the makerspace?", time: "18:05" } },
];
export const SAMPLE_CALL: Message = {
  id: "sample-call", authorId: "me", text: "", time: "18:20", call: { media: "audio", outcome: "completed", seconds: 312, outgoing: true },
} as Message;

export const SAMPLE_POST: Post = {
  id: "sample-post", authorId: "sample-ana", text: "Finished the little robot from the meetup. It follows lines now! (sample)",
  time: "1 h ago", audience: "met", liked: true, likes: 5, comments: [],
} as Post;

export const SAMPLE_PROJECT: Project = {
  id: "sample-project", title: "Line-following robots (sample)", description: "Building small robots together, one weekend at a time.",
  image: "", memberIds: ["sample-mia", "sample-ana", "sample-kai"], spaceId: "",
};
