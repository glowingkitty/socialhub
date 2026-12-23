import { expect, test } from "@playwright/test";
import { emptyPlace, followMentions, pickSpace, pickText, placeBody, placeFromBody, projectsAtSpace, removePlace } from "../../src/lib/project-place";
import type { MessageMention, Project } from "../../src/lib/types";

// Same cases as apple/SocialHubKit/Tests/SocialHubKitTests/ProjectPlaceTests.swift.
const xhain: MessageMention = { kind: "space", id: "xhain", name: "xHain hack+makespace", area: "Berlin" };
const cbase: MessageMention = { kind: "space", id: "cbase", name: "c-base", area: "Berlin" };
const event: MessageMention = { kind: "event", id: "ev1", name: "Hack night" };

test("the first space in the description becomes the place", () => {
  let place = followMentions(emptyPlace, [event, xhain, cbase]);
  expect(place.space?.id).toBe("xhain");
  expect(placeBody(place)).toEqual({ space: { id: "xhain", name: "xHain hack+makespace" } });
  place = followMentions(place, []);
  expect(place.space).toBeUndefined();
});

test("removing the suggestion sticks", () => {
  let place = removePlace(followMentions(emptyPlace, [xhain]));
  place = followMentions(place, [xhain]);
  expect(place.space).toBeUndefined();
  expect(followMentions(place, [xhain, cbase]).space?.id).toBe("cbase");
});

test("a hand-picked place wins", () => {
  let place = followMentions(pickSpace(emptyPlace, cbase), [xhain]);
  expect(place.space?.id).toBe("cbase");
  place = followMentions(pickText(place, "Garage behind the bakery"), [xhain]);
  expect(placeBody(place)).toEqual({ location: "Garage behind the bakery" });
  expect(removePlace(place).text).toBe("");
});

test("editing keeps what was saved and a removed space stays removed", () => {
  const mentions = [{ kind: "space" as const, id: "xhain", name: "xHain hack+makespace" }];
  expect(followMentions(placeFromBody({ title: "Ball pit", text: "at @xHain hack+makespace", mentions }), [xhain]).space).toBeUndefined();
  const linked = placeFromBody({ title: "Ball pit", text: "", space: { id: "xhain" }, mentions });
  expect(linked.space?.name).toBe("xHain hack+makespace");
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
