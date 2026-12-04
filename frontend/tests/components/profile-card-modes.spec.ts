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

// Owner rule: every People card (saved contacts, directory entries, dummies) shows the large
// profile picture by default; only pointer hover shrinks it into the corner and reveals the
// background chosen by the shared resolver. Touch devices (hover: none) keep the large picture.
async function covered(card:Locator){
 const portrait=await card.locator('img.portrait').boundingBox(),frame=await card.boundingBox();
 if(!portrait||!frame) return false;
 return Math.abs(portrait.x-frame.x)<2&&Math.abs(portrait.y-frame.y)<2&&Math.abs(portrait.width-frame.width)<2&&Math.abs(portrait.height-frame.height)<2;
}
for(const [variant,name,generated] of [['contactBackground','Robin',false],['contactPlaceholder','Robin',true],['contactInitials','Robin',false],['directoryNoPicture','Sam',true]] as const){
 test(`${variant}: large picture by default, hover reveals its own background`,async({page})=>{
  await page.emulateMedia({reducedMotion:'no-preference'});
  await preview(page,'ProfileCard',variant);
  const card=page.getByRole('button',{name:`View ${name}'s profile`});
  const portrait=card.locator('img.portrait'),cover=card.locator('img.cover');
  await expect(card).toHaveClass(/portrait-reveal/);
  await expect.poll(()=>covered(card)).toBe(true);
  await expect(card.locator('.portrait-shade')).toHaveCSS('opacity','1');
  const [photo,background]=await Promise.all([portrait.getAttribute('src'),cover.getAttribute('src')]);
  expect(background).toBeTruthy();
  expect(background).not.toBe(photo);
  if(generated) expect(background!.startsWith('data:image/svg+xml')).toBe(true);
  if(variant==='contactInitials') expect(decodeURIComponent(photo!)).toContain('>RO</text>');
  await card.hover();
  await expect.poll(()=>portraitRatio(card)).toBeCloseTo(.49,2);
  await expect(cover).toBeVisible();
  await expect(card.locator('.portrait-shade')).toHaveCSS('opacity','0');
  await page.mouse.move(0,0);
  await expect.poll(()=>covered(card)).toBe(true);
  await healthy(page);
 });
}

test('hover: none keeps the large picture on a saved contact',async({browser},info)=>{
 const context=await browser.newContext({baseURL:'http://127.0.0.1:5187',viewport:info.project.use.viewport,hasTouch:true,isMobile:true});
 const page=await context.newPage();await preview(page,'ProfileCard','contactBackground');
 expect(await page.evaluate(()=>matchMedia('(hover: none)').matches)).toBe(true);
 const card=page.getByRole('button',{name:"View Robin's profile"});
 await expect.poll(()=>covered(card)).toBe(true);
 await card.hover();
 await expect.poll(()=>covered(card)).toBe(true);
 await healthy(page);await context.close();
});
