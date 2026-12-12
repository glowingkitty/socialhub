import type { PostPollDefinition } from "#lib/types";

export const namingPoll: PostPollDefinition = { questions: [
  { prompt: "What should we call the neighbourhood garden?", options: ["The Harbour", "The Greenhouse", "The Orchard"] },
  { prompt: "When should we meet?", options: ["Saturday", "Sunday"] },
] };
const totals = [[2, 1, 0], [1, 2]];

const preview = {
  id: "naming-poll",
  poll: namingPoll,
  load: async () => ({ totals, answers: null }),
  vote: async (_id: string, answers: number[]) => ({
    totals: totals.map((row, index) => row.map((count, choice) => count + Number(answers[index] === choice))),
    answers,
  }),
};

export default preview;
export const variants = {
  results: { ...preview, vote: undefined },
  firstBallot: {
    ...preview,
    load: async () => ({ totals: [[0, 0, 0], [0, 0]], answers: null }),
    vote: async (_id: string, answers: number[]) => ({
      totals: namingPoll.questions.map((question, index) => question.options.map((_, choice) => Number(answers[index] === choice))),
      answers,
    }),
  },
  error: { ...preview, load: async () => { throw new Error("poll_unavailable"); } },
};
