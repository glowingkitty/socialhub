import {test,expect,type Locator} from '@playwright/test';
import {preview,healthy,listen,events} from '../helpers';

async function portraitRatio(card:Locator){
 const portrait=await card.locator('.portrait').boundingBox(),bounds=await card.boundingBox();
 return portrait && bounds ? portrait.width/bounds.width : Number.NaN;
}

test('portrait mode fills the card, reveals the existing colored avatar on hover and keyboard focus',async({page},info)=>{
 await page.emulateMedia({reducedMotion:'no-preference'});
 await preview(page,'ProfileCard','portraitReveal');
 const card=page.locator('.profile-card');
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(1,2);
 await expect(card.locator('.portrait')).toHaveCSS('filter','none');
 await expect(card.locator('.identity strong')).toHaveText(/\S/);
 await expect(card.locator('.identity small')).toHaveCount(0);
 await page.screenshot({path:`test-results/profile-card/portrait-rest-${info.project.name}.png`});
 await card.hover();
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(.49,2);
 await expect(card.locator('.portrait')).toHaveCSS('border-bottom-left-radius','0px');
 await expect(card.locator('.cover')).toHaveCSS('filter','none');
 await page.screenshot({path:`test-results/profile-card/portrait-reveal-${info.project.name}.png`});
 await page.mouse.move(0,0);
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(1,2);
 await page.keyboard.press('Tab');
 await expect(card).toBeFocused();
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(.49,2);
 await listen(page);await page.keyboard.press('Enter');
 await expect.poll(()=>events(page)).toEqual(['profile']);
 await healthy(page);
});

test('background mode retains its avatar and crossfades the monochrome cover',async({page})=>{
 await preview(page,'ProfileCard');const card=page.locator('.profile-card');
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(.49,2);
 await expect(card.locator('.cover-monochrome')).toHaveCSS('opacity','1');
 await card.hover();await expect(card.locator('.cover-monochrome')).toHaveCSS('opacity','0');
 await expect(card.locator('.cover-monochrome')).toHaveCSS('filter','grayscale(1)');
});

test('portrait mode remains usable at compact widths and without motion',async({page},info)=>{
 await page.setViewportSize({width:162,height:197});await page.emulateMedia({reducedMotion:'reduce'});
 await preview(page,'ProfileCard','portraitReveal');const card=page.locator('.profile-card');
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(1,2);
 await page.keyboard.press('Tab');await expect.poll(()=>portraitRatio(card)).toBeCloseTo(.49,2);
 const durations=await card.locator('.portrait').evaluate(el=>getComputedStyle(el).transitionDuration.split(',').map(parseFloat));
 expect(Math.max(...durations)).toBeLessThan(.001);
 await healthy(page);await page.screenshot({path:`test-results/profile-card/portrait-compact-${info.project.name}.png`});
});

test('touch opens directly without a hover-only extra tap',async({browser},info)=>{
 const context=await browser.newContext({baseURL:'http://127.0.0.1:5187',viewport:info.project.use.viewport,hasTouch:true,isMobile:true});
 const page=await context.newPage();await preview(page,'ProfileCard','portraitReveal');
 const card=page.locator('.profile-card');await expect.poll(()=>portraitRatio(card)).toBeCloseTo(1,2);
 await listen(page);await card.tap();await expect.poll(()=>events(page)).toEqual(['profile']);
 await expect.poll(()=>portraitRatio(card)).toBeCloseTo(1,2);
 await healthy(page);await context.close();
});

test("saved contacts keep their own background visible in portrait mode", async ({ page }) => {
  for (const variant of ["contactBackground", "contactPlaceholder"]) {
    await page.goto(`/dev/preview/ProfileCard?chrome=0&variant=${variant}`);
    const card = page.getByRole("button", { name: "View Robin's profile" });
    const portrait = card.locator("img.portrait");
    const cover = card.locator("img.cover");
    await expect(cover).toBeVisible();
    await expect(portrait).toBeVisible();
    const [photo, background] = await Promise.all([portrait.getAttribute("src"), cover.getAttribute("src")]);
    expect(background).not.toBe(photo);
    expect(background?.startsWith("data:image/svg+xml")).toBe(variant === "contactPlaceholder");
    const frame = (await card.boundingBox())!;
    const headshot = (await portrait.boundingBox())!;
    expect(headshot.width).toBeLessThan(frame.width * 0.6);
  }
});
