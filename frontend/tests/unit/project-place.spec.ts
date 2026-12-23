import { expect, test } from "@playwright/test";
import { emptyPlace, followMentions, linkedPlace, pickPlace, pickText, placeBody, placeFromBody, projectsAt, projectsAtSpace, removePlace } from "../../src/lib/project-place";
import type { MessageMention, Project } from "../../src/lib/types";

// Same cases as apple/SocialHubKit/Tests/SocialHubKitTests/ProjectPlaceTests.swift.
const xhain: MessageMention = { kind: "space", id: "xhain", name: "xHain hack+makespace", area: "Berlin" };
const cbase: MessageMention = { kind: "space", id: "cbase", name: "c-base", area: "Berlin" };
const event: MessageMention = { kind: "event", id: "ev1", name: "Hack night" };

test("the first space in the description becomes the place", () => {
  let place = followMentions(emptyPlace, [xhain, cbase]);
  expect(place.linked?.id).toBe("xhain");
  expect(placeBody(place)).toEqual({ space: { id: "xhain", name: "xHain hack+makespace" } });
  place = followMentions(place, []);
  expect(place.linked).toBeUndefined();
});

test("removing the suggestion sticks", () => {
  let place = removePlace(followMentions(emptyPlace, [xhain]));
  place = followMentions(place, [xhain]);
  expect(place.linked).toBeUndefined();
  expect(followMentions(place, [xhain, cbase]).linked?.id).toBe("cbase");
});

test("a hand-picked place wins", () => {
  let place = followMentions(pickPlace(emptyPlace, cbase), [xhain]);
  expect(place.linked?.id).toBe("cbase");
  place = followMentions(pickText(place, "Garage behind the bakery"), [xhain]);
  expect(placeBody(place)).toEqual({ location: "Garage behind the bakery" });
  expect(removePlace(place).text).toBe("");
});

test("editing keeps what was saved and a removed space stays removed", () => {
  const mentions = [{ kind: "space" as const, id: "xhain", name: "xHain hack+makespace" }];
  expect(followMentions(placeFromBody({ title: "Ball pit", text: "at @xHain hack+makespace", mentions }), [xhain]).linked).toBeUndefined();
  const linked = placeFromBody({ title: "Ball pit", text: "", space: { id: "xhain" }, mentions });
  expect(linked.linked?.name).toBe("xHain hack+makespace");
  expect(linked.byHand).toBe(true);
});

test("the space page lists only projects linked here", () => {
  const project = (id: string, space?: string): Project => ({ id, title: id, description: "", image: "", memberIds: [], spaceId: "",
    body: { title: id, text: "", ...(space ? { space: { id: space } } : {}) } }) as Project;
  const listed = [project("public", "xhain")];
  const known = [project("met", "xhain"), project("elsewhere", "cbase"), project("none"), project("public", "xhain")];
  expect(projectsAtSpace("xhain", listed, known).map((p) => p.id)).toEqual(["public", "met"]);
  expect(projectsAtSpace("nowhere", listed, known)).toEqual([]);
});

const hackathon: MessageMention = { kind: "event", id: "hack", name: "Winter hackathon", startsAt: "2026-12-27T10:00:00+01:00" };

test("an event comes before a space and a removed event stays removed", () => {
  let place = followMentions(emptyPlace, [xhain, hackathon]);
  expect(placeBody(place)).toEqual({ event: { id: "hack", name: "Winter hackathon" } });
  place = followMentions(removePlace(place), [xhain, hackathon]);
  expect(place.linked?.id).toBe("xhain");
  expect(event.kind).toBe("event");
});

test("a private event is named only by devices that can open it", () => {
  const place = pickPlace(emptyPlace, hackathon);
  expect(placeBody(place, true)).toEqual({ event: { id: "hack" } });
  const project = { id: "p", title: "Ball pit", description: "", image: "", memberIds: [], spaceId: "", body: { title: "Ball pit", text: "", event: { id: "hack" } } } as Project;
  expect(linkedPlace(project)).toBeUndefined();
  expect(linkedPlace(project, (id) => (id === "hack" ? hackathon : undefined))?.name).toBe("Winter hackathon");
  expect(projectsAt("event", "hack", [], [project]).map((p) => p.id)).toEqual(["p"]);
  expect(projectsAt("space", "hack", [], [project])).toEqual([]);
});
