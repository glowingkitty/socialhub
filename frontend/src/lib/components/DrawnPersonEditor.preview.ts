import { PEOPLE_CHOICES } from "#lib/drawn-pictures/drawn-picture";

const person = (index: number) => (PEOPLE_CHOICES[index] as { person: object }).person;
export default {
  person: { style: "curls", hair: "teal", skin: "4", background: "plum", wear: "plain", cloth: "#f2c94c", wrap: "#e7a13c", frame: "#241a15", extras: ["glasses"] },
  onDone: (chosen: object) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `done:${JSON.stringify(chosen)}` })),
};
export const variants = { headscarf: { person: person(3) }, bald: { person: person(10) } };
export const layout = "fill";
