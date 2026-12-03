import type { MessageReaction } from "./types";

/** The fixture side of the rule: my reaction moves to `emoji` (or goes), other people's stay. */
export function applyReaction(reactions: MessageReaction[] | undefined, emoji: string, active: boolean, me = { id: "me", name: "You" }) {
  const isMe = (id: string) => id === me.id || id === "me";
  const next = (reactions ?? []).map((reaction) => {
    if (active ? !reaction.mine && reaction.emoji !== emoji : reaction.emoji !== emoji) return reaction;
    return { ...reaction, mine: false, people: reaction.people.filter(({ id }) => !isMe(id)) };
  }).filter((reaction) => reaction.people.length);
  if (!active) return next;
  const index = next.findIndex((reaction) => reaction.emoji === emoji);
  if (index < 0) return [...next, { emoji, people: [me], mine: true }];
  next[index] = { ...next[index], mine: true, people: [...next[index].people, me] };
  return next;
}
