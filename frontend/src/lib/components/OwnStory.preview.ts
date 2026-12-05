import { ownProfileApi } from "#lib/own-profile";

// The fixtures implementation (this browser's storage), as on the demo profile.
export default { api: ownProfileApi(true)! };
