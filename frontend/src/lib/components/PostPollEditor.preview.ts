import { namingPoll } from "./PostPoll.preview";

const poll = { questions: namingPoll.questions.slice(0, 1) };
export default {
  poll,
  onChange: () => undefined,
  onRemove: () => undefined,
};
export const variants = {
  publicRequired: { requiresPublic: true },
};
