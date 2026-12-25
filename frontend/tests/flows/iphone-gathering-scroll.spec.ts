import { expect, test } from "../motion";

const count = 500;
const fixtureCard = 'button[aria-label^="View Gathering "]';
/** The whole card: the picture is inside the button, or beside it in the refined design. */
const fixtureSlot = `.gathering-slot:has(${fixtureCard})`;
const baseline = process.env.SH_GATHERING_BASELINE === "1";
// Fixed-size synthetic tiles keep network and provider availability out of the comparison.
const tile = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAIAAADTED8xAAAACXBIWXMAAAABAAAAAQBPJcTWAAADzklEQVR4nO3asQmAMBRF0ew/obiAUwi2dpJCA97zuAP8IqfL2I8t1Tm55Qfr1cbyCz4OAN0DAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOnG7IMw+9MAsPQAsPQAsPQAsPQAsPQAsPQAsPQAsPQAsPQAsPQAsPR8hnvY8oP1agAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQDoAAEgHAADpAAAgHQAApAMAgHQAAJAOAADSAQBAOgAASAcAAOkAACAdAACkAwCAdAAAkA4AANIBAEA6AABIBwAA6QAAIB0AAKQDAIB0AACQDgAA0gEAQLoL7hQpDsE4wUUAAAAASUVORK5CYII=", "base64");

for (const section of ["events", "spaces"]) {
  test(`${section} 500-card scroll`, { tag: "@motion" }, async ({ page, browserName }) => {
    test.setTimeout(60_000);
    const errors: string[] = [];
    page.on("crash", () => errors.push("Page crashed"));
    page.on("pageerror", (error) => errors.push(error.message));
    await page.route(/tile\.openstreetmap\.org|\/public\/map-images\//, (route) =>
      route.fulfill({ contentType: "image/png", body: tile }));
    await page.goto("/people");
    await page.evaluate(async ({ count, section }) => {
      const modulePath = "/src/lib/demo.ts";
      const { demo, saveDemo } = await import(modulePath);
      demo[section] = Array.from({ length: count }, (_, index) => ({
        ...demo[section][0],
        id: `scroll-fixture-${index}`, title: `Gathering ${index}`, image: "", cover: undefined,
        live: true, audience: "public", attendees: [], visitors: [], address: "Example street",
        latitude: 52.51 + (index % 25) * 0.003, longitude: 13.38 + Math.floor(index / 25) * 0.003,
      }));
      saveDemo();
    }, { count, section });
    await page.getByRole("navigation", { name: "Main navigation" })
      .getByRole("link", { name: section === "events" ? "Events" : "Spaces", exact: true }).click();
    const cards = page.locator(fixtureCard);
    await expect(cards).toHaveCount(count);
    await expect(page.locator(".section-map-wrap .leaflet-container")).toHaveCount(1);

    const cdp = browserName === "chromium" ? await page.context().newCDPSession(page) : undefined;
    await cdp?.send("HeapProfiler.collectGarbage");
    const heapBefore = await cdp?.send("Runtime.getHeapUsage");
    const result = await cards.first().evaluate(async (card, fixtureSlot) => {
      let owner: HTMLElement | null = card.parentElement;
      while (owner && !["auto", "scroll"].includes(getComputedStyle(owner).overflowY)) owner = owner.parentElement;
      const scroller = owner ?? document.scrollingElement!;
      const end = scroller.scrollHeight - scroller.clientHeight;
      const frameMs: number[] = [];
      let previous = await new Promise<number>(requestAnimationFrame);
      const start = previous;
      while (previous - start < 4_000) {
        scroller.scrollTop = end * Math.min((previous - start + 16) / 4_000, 1);
        const now = await new Promise<number>(requestAnimationFrame);
        frameMs.push(now - previous);
        previous = now;
      }
      // The final sample may straddle the deadline on a slow renderer. Verify separately that
      // the last card can still be reached and presented after the timed portion.
      scroller.scrollTop = end;
      await new Promise<number>(requestAnimationFrame);
      frameMs.sort((a, b) => a - b);
      return {
        scrollPx: scroller.scrollTop, totalPx: end,
        frames: frameMs.length, p95FrameMs: frameMs[Math.floor(frameMs.length * 0.95)],
        slowFrames: frameMs.filter((ms) => ms > 32).length,
        cardImages: document.querySelectorAll(`${fixtureSlot} :is(.image-wrap, .item-card-picture) img`).length,
        cardMaps: document.querySelectorAll(`${fixtureSlot} :is(.map-preview, .leaflet-container)`).length,
      };
    }, fixtureSlot);
    await cdp?.send("HeapProfiler.collectGarbage");
    const heapAfter = await cdp?.send("Runtime.getHeapUsage");
    const dom = await cdp?.send("Memory.getDOMCounters");
    console.log(JSON.stringify({ section, baseline, heapBefore, heapAfter, dom, ...result }));
    expect(result.scrollPx).toBeGreaterThan(result.totalPx * 0.95);
    expect(errors).toEqual([]);
    if (!baseline) {
      expect(result.cardMaps).toBe(0);
      expect(result.cardImages).toBe(count);
    }
    await expect(cards.last()).toBeInViewport();
  });
}
