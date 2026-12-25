/** What a project shows in the refined design (docs/ui/refined): its picture, colour and people. */
import { demo, personById } from "./demo";
import { postMedia } from "./demo-post-store";
import { pictureSrc } from "./media";
import { usePictureTint } from "./picture-tint";
import { pictureType, typePictureColour } from "./type-pictures";
import type { Person, Post, Project } from "./types";

/** Its first photo, a video's still frame, or nothing (then the drawing for its tags is shown). */
export function projectCover(project: Project): string | undefined {
  if (project.mediaCount) {
    const media = postMedia({ id: project.id } as Post)[0];
    return media?.feed || media?.thumbnail || undefined;
  }
  return project.image ? pictureSrc(`project/${project.id}`, project.image) : undefined;
}

export function useCoverTint(cover: string | undefined, interests: string[] | undefined): string {
  const drawn = typePictureColour(pictureType({ interests }));
  return usePictureTint(cover, drawn) ?? drawn;
}

/** Who makes it, as far as this device knows them; never somebody else's name for an unknown id. */
export function projectPeople(project: Project): Person[] {
  const ids = project.memberIds.length ? project.memberIds : [project.own ? "me" : project.ownerId ?? ""];
  return ids.map((id) => id === demo.me.id ? demo.me : personById(id)).filter((person, index) => ids[index] === "me" || person?.id === ids[index]);
}
export function peopleLine(people: Person[]): string {
  const name = people[0]?.name.split(" ")[0] ?? "";
  return people.length > 1 ? `${name} +${people.length - 1}` : name;
}
