import { backend } from "#lib/backend";
import { notify, toggleSpace } from "#lib/demo";
import type { SpaceItem } from "#lib/types";

/** Save or unsave a space, from its page or its card. */
export function saveSpace(space: Pick<SpaceItem, "id" | "saved">) {
  const spaces = backend().spaces;
  if (spaces) void spaces.save(space.id, !space.saved).catch((error: Error) => notify(error.message));
  else toggleSpace(space.id);
}
