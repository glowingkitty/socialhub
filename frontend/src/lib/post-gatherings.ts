import { eventMention, projectMention, spaceMention } from "./chat-mentions";
import { congressEvents } from "./conference-schedule";
import { demo } from "./demo";
import { itemProjects } from "./gatherings";
import type { MessageMention } from "./types";

export function gatheringLink(kind: MessageMention["kind"], id: string, origin = location.origin) {
  const url = new URL("/", origin);
  url.searchParams.set("panel", `${kind}:${id}`);
  return url.href;
}

export function postGatherings(text: string, origin = location.origin) {
  const lines = text.trimEnd().split("\n");
  const links: Pick<MessageMention, "kind" | "id">[] = [];
  while (lines.length && links.length < 10) {
    try {
      const url = new URL(lines.at(-1)!.trim());
      if (url.origin !== origin || url.pathname !== "/" || url.username || url.password) break;
      const match = /^(project|event|space):([a-zA-Z0-9._:-]{1,128})$/.exec(url.searchParams.get("panel") ?? "");
      if (!match) break;
      const kind = match[1] as MessageMention["kind"];
      if (!links.some((item) => item.kind === kind && item.id === match[2])) links.unshift({ kind, id: match[2] });
      lines.pop();
    } catch {
      break;
    }
  }
  return { text: links.length ? lines.join("\n").trimEnd() : text, links };
}

export function projectOptions() {
  return [...new Map([...itemProjects, ...demo.projects.map((project) => [project.id, project] as const)]).values()];
}

export function projectNamedInPost(text: string, title: string) {
  const pattern = (value: string) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const name = title.trim();
  if (!name) return false;
  const forms = [...new Set([name, name.replace(/\s+/g, "")])];
  return new RegExp(`(?:^|[^\\p{L}\\p{N}_.])@(?:${forms.map(pattern).join("|")})(?![\\p{L}\\p{N}_])`, "iu").test(text);
}

export function projectMentionsInPost(text: string) {
  return projectOptions().filter((project) => projectNamedInPost(text, project.title)).map(projectMention);
}

export function resolveGathering({ kind, id }: Pick<MessageMention, "kind" | "id">): MessageMention | undefined {
  if (kind === "project") {
    const item = itemProjects.get(id) ?? demo.projects.find((project) => project.id === id);
    return item && projectMention(item);
  }
  if (kind === "event") {
    const item = demo.events.find((event) => event.id === id) ?? congressEvents.find((event) => event.id === id);
    return item && eventMention(item);
  }
  const item = demo.spaces.find((space) => space.id === id);
  return item && spaceMention(item);
}
