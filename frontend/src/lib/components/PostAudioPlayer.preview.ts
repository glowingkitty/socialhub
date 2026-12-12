import { postAudioWav } from "#lib/post-audio";

const seconds = 4;
const file = postAudioWav(new Float32Array(seconds * 16_000)).file;
let source: string | undefined;

export default {
  clip: {
    duration: seconds,
    source: async () => source ??= URL.createObjectURL(file),
    transcript: {
      text: "Bring the drill to the workshop on Saturday.",
      lang: "en",
      words: "Bring the drill to the workshop on Saturday.".split(" ")
        .map((word, index) => ({ word, start: index * 0.5, end: (index + 1) * 0.5 })),
    },
  },
};
