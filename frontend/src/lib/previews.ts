import type { ComponentType } from "react";
import { observable } from "./store";
const components = import.meta.glob<{ default: ComponentType<any> }>(
  "/src/lib/components/*.tsx",
  { eager: true },
);
const pages = import.meta.glob<{ default: ComponentType<any> }>(
  "/src/lib/pages/*.tsx",
  { eager: true },
);
export const componentModules = Object.fromEntries(
  Object.entries(components).map(([path, module]) => [
    path,
    () => Promise.resolve(module),
  ]),
);
export const pageModules = Object.fromEntries(
  Object.entries(pages).map(([path, module]) => [
    path,
    () => Promise.resolve(module),
  ]),
);
export const fixtureModules = import.meta.glob<{
  default: Record<string, unknown>;
  variants?: Record<string, Record<string, unknown>>;
  layout?: string;
  hidden?: boolean;
}>("/src/lib/{components,pages}/*.preview.ts");
export function previewEntries() {
  return Object.keys(fixtureModules)
    .filter((path) => !path.includes("AppShell"))
    .map((path) => ({
      name: path.split("/").pop()!.replace(".preview.ts", ""),
      path: path.includes("/pages/")
        ? "pages/" + path.split("/").pop()!.replace(".preview.ts", "")
        : path.split("/").pop()!.replace(".preview.ts", ""),
      kind: path.includes("/pages/") ? "Screen" : "Component",
    }));
}
export function cloneProps(value: any): any {
  if (Array.isArray(value)) return observable(value.map(cloneProps));
  if (
    value &&
    typeof value === "object" &&
    Object.getPrototypeOf(value) === Object.prototype
  )
    return observable(
      Object.fromEntries(
        Object.entries(value).map(([k, v]) => [k, cloneProps(v)]),
      ),
    );
  return value;
}
