#!/usr/bin/env node
// Photographs the refined design's shared parts and the five sections, to hold beside the boards
// (docs/ui/refined, shoot.mjs). Run in E2B:
//   e2b-run --cwd frontend -- node scripts/refined-shots.mjs [name …]
// In German: SHOT_LOCALE=de-DE.
// Result: frontend/test-results/refined/app/<name>-<width>-<dark|light>.png (never committed).
import { spawn } from "node:child_process";
import { mkdirSync } from "node:fs";
import { chromium } from "@playwright/test";

const base = "http://127.0.0.1:5187";
const preview = (component, variant) => `/dev/preview/${component}?chrome=0${variant ? `&variant=${variant}` : ""}`;
const CHAT = "/chats?panel=chat%3Alena";
const SHOTS = {
  heading: preview("SectionHeader"), "heading-title": preview("SectionHeader", "title"),
  round: preview("RoundButton", "soft"), "round-close": preview("RoundButton"), "round-add": preview("RoundButton", "primary"),
  actions: preview("ActionRow"), "actions-event": preview("ActionRow", "event"), "actions-long": preview("ActionRow", "long"),
  sections: preview("ProfileSections"), "sections-middle": preview("ProfileSections", "middle"),
  pills: preview("ChoicePills"), "pills-interests": preview("ChoicePills", "interests"), tags: preview("InterestChips"), "tags-own": preview("InterestChips", "own"),
  sheet: preview("BottomSheet", "picture"), "sheet-plain": preview("BottomSheet", "plain"), "sheet-steps": preview("BottomSheet", "steps"),
  nav: preview("BottomNav"), top: preview("TopBar"), "top-back": preview("TopBar", "back"), "top-own": preview("TopBar", "ownProfile"),
  view: preview("ViewControls"), "view-people": preview("ViewControls", "people"), "view-small": preview("ViewControls", "collapsed"),
  card: preview("ItemCard"), "card-going": preview("ItemCard", "going"), "card-space": preview("ItemCard", "space"), "card-long": preview("ItemCard", "long"),
  "card-event": preview("GatheringCard"), "card-saved": preview("GatheringCard", "space"),
  "post-empty": preview("PostComposer", "refinedEmpty"), "post-writing": preview("PostComposer", "refinedWriting"),
  "post-later": preview("PostComposer", "refinedLater"), "post-too-long": preview("PostComposer", "refinedTooLong"),
  "post-add": preview("PostComposer", "refinedWriting"), "post-place": preview("PostComposer", "refinedWriting"), "post-poll": preview("PostComposer", "refinedWriting"),
  "post-audience": preview("PostBoxAudienceSheet"), "post-time": preview("PostScheduleSheet"), "post-time-near": preview("PostScheduleSheet", "collision"),
  "app-post-writing": "/posts", "app-people": "/people", "app-posts": "/posts", "app-events": "/events", "app-spaces": "/spaces", "app-chats": "/chats",
  met: preview("MetCard"), "met-long": preview("MetCard", "long"),
  person: preview("ProfileCard", "note"), "person-grid": preview("PersonGrid"), "post-grid": preview("PostGrid"), "post-grid-badges": preview("PostGrid", "ai"),
  "event-new": preview("EventComposer"), "event-edit": preview("EventComposer", "editing"), "event-similar": preview("EventComposer", "similar"),
  "space-new": preview("SpaceComposer"), "space-edit": preview("SpaceComposer", "editing"), checkin: preview("CheckinSheet"), navigate: preview("NavigateAction"), "checkin-space": preview("CheckinSheet", "spaceFirst"),
  person: preview("ProfileCard", "note"), "person-grid": preview("PersonGrid"),
  project: preview("ProjectDetail", "art"), "project-about": preview("ProjectDetail", "art"), "project-events": preview("ProjectDetail", "art"), "project-own": preview("ProjectDetail", "own"),
  "project-new": preview("ProjectComposer"), "project-edit": preview("ProjectComposer", "editing"), "project-links": preview("ProjectComposer", "editing"), "project-card": preview("ProjectCard", "art"),
  "app-my-projects": "/profile", "app-project": "/people?panel=project:open-sketchbook",
  share: preview("ShareProfile", "meeting"), "share-alone": preview("ShareProfile", "alone"), "share-scan": preview("ShareProfile", "scan"), "share-denied": preview("ShareProfile", "meeting"),
  "share-add": preview("ShareProfile", "meeting"), "share-guest": preview("AddSomeoneSheet", "guest"), "app-share": "/?panel=share#people",
  "app-my-projects": "/profile", "app-event": "/events?panel=event:drawing-circle", "app-project": "/people?panel=project:open-sketchbook",
  "app-people": "/people", "app-posts": "/posts", "app-events": "/events", "app-spaces": "/spaces", "app-chats": "/chats",
  "person-about": preview("pages/ProfilePage", "originAbout"), "person-reach": preview("pages/ProfilePage", "originAbout"), "person-both": preview("pages/ProfilePage", "mutual"), "person-contact": preview("pages/ProfilePage", "contactReach"), "person-new": preview("pages/ProfilePage", "following"),
  "met-sheet": preview("MetSheet"), invite: preview("GroupInviteSheet"), place: preview("PlaceChooser"), "met-sheet-cafe": preview("MetSheet", "cafe"), "app-relation": "/people", "app-filter-set": "/people", "app-met": "/people", "app-place": "/people",
  requests: preview("PeopleRequests"), filter: preview("PeopleFilterSheet"), "filter-interests": preview("PeopleFilterSheet"), "filter-two": preview("PeopleFilterSheet", "two"), "filter-needs": preview("PeopleFilterSheet", "needs"),
  search: preview("SearchBar"), "app-filter": "/people", "app-search": "/people",
  "app-where": "/people", "app-people-swipe": "/people", "app-people-pull": "/people", "app-people-down": "/people",
  "settings-networks": preview("RefinedSettingsMenu"), "app-settings": "/people", ...Object.fromEntries(["account", "plan", "connected", "privacy", "security", "notifications", "appearance", "ai", "storage", "backups", "report-problem", "legal"].map((id) => [`app-settings-${id}`, "/people"])),
  "app-chat": CHAT, "app-chat-emoji": CHAT, "app-chat-stickers": CHAT, "app-chat-recording": CHAT, "app-chat-project": CHAT, "app-chats-catchup": "/chats", "app-events-chat": "/events?panel=chat%3Alena",
  "app-event": "/?panel=event:crafting#events", "app-space": "/?panel=space:xhain#spaces",
  // An opened item's sections: "app-event@People" presses that section first.
  "app-person": "/people", "app-scrolled": "/spaces",
  "app-post": "/posts", "app-comments": "/posts", "app-card-comments": "/posts", "app-post-tall": "/posts", "app-posts-grid": "/posts", "app-posts-filter": "/posts", "app-plus-top": "/posts", "app-plus-over": "/posts",
};
/** Pressed one after another before the picture is taken. */
const PRESS = {
  "post-too-long": ["textarea"], "post-writing": ["textarea", "[data-channel=ch_mastodon]", "[data-channel=ch_mastodon]"], "post-later": ["textarea"],
  "post-add": ["button[aria-label='Add to your post']"], "post-place": [".post-box-place"],
  "post-poll": ["button[aria-label='Add to your post']", ".post-box-tiles button:nth-child(6)"], "app-post-writing": ["[data-post-composer] textarea"],
};
const look = (path, theme) => { const url = new URL(path, base); url.searchParams.set("design", "refined"); url.searchParams.set("theme", theme); return url.pathname + url.search + url.hash; };
/** What stands open in an open chat before the picture. */
async function chatStep(page, name) {
  const composer = page.locator(".composer");
  if (name === "app-chat-recording") {
    // Without a pointer press the microphone records hands-free.
    await composer.locator(".mic").evaluate((button) => button.click());
    await page.waitForTimeout(4000);
  } else if (name === "app-chat-project") {
    await composer.locator("textarea").fill("@sketch");
    await page.locator(".mention-picker [role=option]").first().click();
    await composer.locator("textarea").press("End");
    await page.keyboard.type("I’ve seen your project, looks really cool!");
    await composer.locator(".send").click();
    await page.waitForTimeout(600);
  } else {
    await composer.locator(".emoji").click();
    await page.waitForSelector(".emoji-panel");
    if (name === "app-chat-stickers") await page.locator(".panel-tab").nth(1).click();
    await page.waitForTimeout(600);
  }
}
const wanted = process.argv.slice(2);
const names = wanted.length ? wanted : Object.keys(SHOTS);
const server = spawn("pnpm", ["dev"], { stdio: "ignore", detached: true, env: { ...process.env, VITE_SOCIALHUB_TEST: "1" } });
// The scan page needs a camera: Chromium's test picture, which only the full build has.
const cameraShots = names.some((name) => name.startsWith("share"));
const browser = await chromium.launch({ ...(cameraShots ? { channel: "chromium" } : {}), args: ["--use-fake-device-for-media-stream", ...(cameraShots ? [] : ["--use-fake-ui-for-media-stream"])] });
let failed = 0;
try {
  for (let tries = 0; ; tries++) {
    if (await fetch(`${base}/people`).then((response) => response.ok, () => false)) break;
    if (tries > 300) throw new Error("The dev server did not start.");
    await new Promise((resolve) => setTimeout(resolve, 1000));
  }
  mkdirSync("test-results/refined/app", { recursive: true });
  const looks = [[390, 844], [820, 1180], [1440, 900]].flatMap(([width, height]) => ["dark", "light"].map((theme) => ({ width, height, theme })));
  await Promise.all(looks.map(async ({ width, height, theme }) => {
    const page = await browser.newPage({ viewport: { width, height }, reducedMotion: "reduce", locale: process.env.SHOT_LOCALE ?? "en-US" });
    page.on("pageerror", (error) => { failed++; console.log(`${width} ${theme} ${page.url()}: ${error.message}`); });
    page.setDefaultTimeout(15000);
    for (const name of names) try {
      const [path, press] = name.replace("+filter", "").split(":");
      const [view, section] = path.split("@");
      if (cameraShots) await page.context().grantPermissions(["camera"]);
      await page.goto(`${base}${look(SHOTS[view], theme)}`, { waitUntil: "domcontentloaded" });
      await page.waitForSelector(name.startsWith("app-") ? ".app-shell .bottom-nav" : "[data-preview-ready]", { state: "attached", timeout: 90000 });
      await page.waitForSelector(name.startsWith("app-") ? ".app-shell .bottom-nav" : "[data-preview-ready]", { state: "attached", timeout: 40000 });
      await page.waitForFunction(() => document.fonts.status === "loaded" && [...document.images].every((image) => image.complete || image.loading === "lazy"), null, { timeout: 8000 })
        .catch(() => console.log(`${name} ${width} ${theme}: a picture is still loading`));
      await page.waitForTimeout(name.startsWith("app-") ? 1500 : 250);
      // "app-events+filter": the list with its filter sheet.
      if (name.endsWith("+filter")) { await page.locator("button[popovertarget]:visible").first().click(); await page.waitForTimeout(600); }
      if (name === "share-denied") {
        await page.evaluate(() => { navigator.mediaDevices.getUserMedia = async () => { throw new DOMException("", "NotAllowedError"); }; });
        await page.locator(".share-switch button").nth(1).click();
      }
      if (name === "share-add") await page.locator(".share-actions .round-button").click();
      if (name.startsWith("share-") || name === "app-share") await page.waitForTimeout(1200);
      if (name === "invite") for (const row of [0, 1]) await page.locator(".invite-rows button").nth(row).click();
      if (name === "person-reach") { await page.locator(".reach-toggle button").click(); await page.waitForTimeout(300); }
      if (["app-relation", "app-met", "app-place"].includes(name)) {
        await page.locator('[data-person-id="lena"] .profile-card, [data-person-id="lena"]').first().click();
        await page.locator(name === "app-relation" ? ".relation-button" : ".met-card-edit").click();
        if (name === "app-place") await page.locator(".met-sheet-field").click();
        await page.waitForTimeout(900);
      }
      if (name === "app-person") { await page.locator(".profile-card").first().click(); await page.waitForTimeout(1500); }
      if (name.startsWith("app-settings")) { await page.getByRole("button", { name: "Open menu" }).click(); await page.locator(".settings-me").waitFor(); }
      if (name.startsWith("app-settings-")) await page.locator(`[data-settings-group="${name.slice(13)}"] button`).click();
      if (name.startsWith("app-settings")) { await page.mouse.move(0, 0); await page.waitForTimeout(600); }
      if (name === "app-scrolled") { await page.mouse.move(195, 500); await page.mouse.wheel(0, 260); await page.waitForTimeout(800); }
      for (const target of PRESS[name] ?? []) { await page.locator(target).first().click(); await page.waitForTimeout(400); }
      if (name === "app-post" || name === "app-comments") {
        await page.locator(".post-card .media-button").first().click();
        if (name === "app-comments") await page.locator(".media-actions button").nth(1).click();
        await page.waitForTimeout(800);
      }
      if (name === "app-post-tall") { await page.locator('.post-card.portrait .media-button').first().click(); await page.waitForTimeout(800); }
      if (name === "app-posts-grid") { await page.locator('.view-pill button').nth(1).click(); await page.waitForTimeout(800); }
      if (name === "app-posts-filter") { await page.locator(".view-pill button").nth(3).click(); await page.waitForTimeout(500); await page.getByRole("switch").first().click(); await page.waitForTimeout(300); }
      if (name.startsWith("app-plus")) {
        if (name === "app-plus-over") { await page.evaluate(() => window.scrollTo(0, 560)); await page.waitForTimeout(300); }
        await page.locator(".add-fab").evaluate((button) => button.click());
        await page.waitForTimeout(800);
      }
      if (name === "app-card-comments") { await page.locator(".post-card footer .counts").first().click(); await page.waitForTimeout(800); }
      if (name.startsWith("filter")) {
        await page.evaluate(() => document.querySelector(".filter-panel").showPopover());
        if (name === "filter-interests") await page.locator("button.filter-row-head").click();
        await page.waitForTimeout(500);
      }
      if (name === "app-search") { await page.locator(".search-fab").click(); await page.locator(".search-bar input").fill("Le"); await page.waitForTimeout(600); }
      if (name === "app-filter") { await page.locator(".view-pill .filter-fab").click(); await page.waitForTimeout(600); }
      if (name === "app-filter-set") {
        await page.locator(".view-pill .filter-fab").click();
        for (const value of ["Berlin", "1990"]) if (await page.locator(".filter-setup").count()) {
          await page.locator(".filter-setup").first().click();
          const field = page.locator("dialog[open] input, dialog[open] select").last();
          await field.fill(value).catch(() => field.selectOption(value));
          await page.locator("dialog[open] button.primary, dialog[open] .main-button").last().click();
          await page.waitForTimeout(500);
        }
      }
      if (name === "app-where") { await page.getByTestId("people-location-line").click(); await page.waitForTimeout(1500); }
      if (name === "app-people-down") { await page.mouse.move(195, 500); await page.mouse.wheel(0, 520); await page.waitForTimeout(800); }
      if (name === "app-people-swipe") {
        const box = await page.locator(".request-card").boundingBox();
        await page.mouse.move(box.x + 100, box.y + 100); await page.mouse.down(); await page.mouse.move(box.x + 170, box.y + 104, { steps: 6 }); await page.waitForTimeout(250);
      }
      if (name === "app-people-pull") await page.evaluate(async () => {
        const touch = (type, y) => document.querySelector(".people-location").dispatchEvent(new TouchEvent(type, { bubbles: true, touches: y === null ? [] : [new Touch({ identifier: 1, target: document.body, clientX: 180, clientY: y })] }));
        touch("touchstart", 200); for (let y = 220; y <= 460; y += 40) { touch("touchmove", y); await new Promise((done) => setTimeout(done, 40)); }
        await new Promise((done) => setTimeout(done, 900));
      });
      if (section) {
        await page.locator(".opened-item").getByRole("tab", { name: section, exact: true }).click();
        await page.locator(".opened-section").first().evaluate((node) => node.scrollIntoView({ block: "center" }));
        await page.waitForTimeout(700);
      }
      if (name === "navigate") { await page.locator(".navigate-round").click(); await page.waitForTimeout(1200); }
      // A form's page: "event-new:Date" presses the button whose name starts with "Date".
      if (press) { await page.getByRole("dialog").getByRole("button", { name: new RegExp(`^${press}`) }).first().click(); await page.waitForTimeout(400); }
      if (name === "app-chats-catchup") {
        // Three weeks later the demo's chats have gone quiet.
        await page.clock.setFixedTime(Date.now() + 21 * 86_400_000);
        await page.reload();
        await page.waitForSelector(".app-shell .bottom-nav");
        await page.waitForTimeout(1500);
      }
      if (name.startsWith("app-chat-")) await chatStep(page, name);
      if (name === "app-my-projects") { await page.getByRole("tab", { name: "Projects", exact: true }).click(); await page.waitForTimeout(800); }
      if (name === "project-about") { await page.getByRole("tab", { name: "About" }).click(); await page.waitForTimeout(600); }
      if (name === "project-events") { await page.getByRole("tab", { name: "Events" }).click(); await page.waitForTimeout(600); }
      if (name === "project-links") { await page.getByRole("button", { name: "Links (optional)" }).click(); await page.waitForTimeout(300); }
      await page.screenshot({ path: `test-results/refined/app/${name}-${width}-${theme}.png` });
      // The app keeps an unsent recording as a draft; the next picture starts without it.
      if (name === "app-chat-recording") { await page.locator(".voice-cancel").click(); await page.waitForTimeout(500); }
    } catch (error) {
      failed++;
      console.log(`${name} ${width} ${theme}: ${error.message.split("\n")[0]} (${await page.locator("body").innerText().then((text) => text.slice(0, 160).replaceAll("\n", " "), () => "")})`);
    }
    await page.close();
  }));
} finally {
  await browser.close();
  process.kill(-server.pid);
}
console.log(`${names.length} views at three widths, dark and light; ${failed} page errors`);
process.exit(failed ? 1 : 0);
