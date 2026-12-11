const modelRoot = "/models/private-photo/";
const modelFiles = new Set(["face_detect.tflite", "moderator.tflite"]);
const liteRtFile = /^litert\/litert_wasm(?:_compat|_jspi|_threaded)?_internal\.(?:js|wasm)$/;
const sdkWasmFile = /^\/(?:assets|node_modules\/[^?]*\/dist)\/(?:FaceWeb|ModeratorWeb)(?:-[\w-]{8})?\.wasm$/;
const eventOrigin = "https://events.desertant.com";
const versions = new Map([["face", "v1.0.0"], ["moderator", "v1.1.0"]]);
const maximumLicenseBytes = 2048;

export interface PhotoLicenseContext {
  origin: string;
  appId: string;
  apiKey: string;
  installId(): string;
  token(): string | undefined;
}

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error("private_photo_network_denied");
  }
  return value as Record<string, unknown>;
}

function exactFields(value: Record<string, unknown>, fields: string[]) {
  return Object.keys(value).length === fields.length
    && fields.every(field => Object.hasOwn(value, field));
}

function assetRequest(url: URL, origin: string, method: string) {
  if (method !== "GET" || url.origin !== origin || url.search || url.hash) return false;
  if (sdkWasmFile.test(url.pathname)) return true;
  if (!url.pathname.startsWith(modelRoot)) return false;
  const file = url.pathname.slice(modelRoot.length);
  return modelFiles.has(file) || liteRtFile.test(file);
}

async function licenseBody(request: Request, url: URL, context: PhotoLicenseContext) {
  const { pathname } = url;
  if (request.method !== "POST" || url.origin !== eventOrigin || url.search || url.hash
    || !["/api/v1/license", "/api/v1/activate"].includes(pathname)
    || request.headers.get("content-type") !== "application/json") {
    throw new Error("private_photo_network_denied");
  }

  const raw = await request.text();
  if (raw.length > maximumLicenseBytes) throw new Error("private_photo_network_denied");
  const data = object(JSON.parse(raw));
  const model = data.model;
  if (typeof model !== "string" || !versions.has(model) || data.modelVersion !== versions.get(model)) {
    throw new Error("private_photo_network_denied");
  }
  if (context.apiKey ? data.key !== context.apiKey : Object.hasOwn(data, "key")) {
    throw new Error("private_photo_network_denied");
  }
  const fields = context.apiKey ? ["model", "modelVersion", "key"] : ["model", "modelVersion"];
  if (pathname === "/api/v1/license") {
    const sdk = object(data.sdk);
    const app = object(data.app);
    if (!exactFields(data, [...fields, "installId", "sdk", "platform", "app"])
      || !exactFields(sdk, ["name", "version"]) || !exactFields(app, ["id"])
      || data.installId !== context.installId() || data.platform !== "web"
      || sdk.name !== "desert-ant-core" || sdk.version !== "6.0.1" || app.id !== context.appId) {
      throw new Error("private_photo_network_denied");
    }
  } else if (!exactFields(data, [...fields, "license"])
    || typeof data.license !== "string" || data.license !== context.token()) {
    throw new Error("private_photo_network_denied");
  }
  return JSON.stringify(data);
}

/** Install in the isolated worker before importing the SDK. No caller-supplied headers survive. */
export function photoModelFetch(
  fetchAsset: typeof fetch,
  context: PhotoLicenseContext,
  cache?: Cache,
): typeof fetch {
  return async (input, init) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    if (url.username || url.password) throw new Error("private_photo_network_denied");
    if (assetRequest(url, context.origin, request.method)) {
      const saved = await cache?.match(url.href).catch(() => undefined);
      if (saved) return saved;
      const response = await fetchAsset(url.href, { credentials: "omit", redirect: "error", referrerPolicy: "no-referrer" });
      if (response.ok && url.pathname.startsWith(modelRoot)) {
        await cache?.put(url.href, response.clone()).catch(() => undefined);
      }
      return response;
    }
    return fetchAsset(url.href, {
      method: "POST",
      body: await licenseBody(request, url, context),
      headers: { "Content-Type": "application/json" },
      credentials: "omit",
      redirect: "error",
      referrerPolicy: "no-referrer",
      signal: request.signal,
    });
  };
}
