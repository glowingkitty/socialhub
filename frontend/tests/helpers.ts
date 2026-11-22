import { expect, type Locator, type Page } from '@playwright/test';
export async function healthy(page:Page){
 await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);
 const broken=await page.locator('img').evaluateAll(images=>images.filter(image=>image instanceof HTMLImageElement&&image.complete&&image.naturalWidth===0).map(image=>image.getAttribute('src')));
 expect(broken).toEqual([]);
 await expect(page.getByText(/Render Error|Internal Error|500 Internal/,{exact:false})).toHaveCount(0);
}
export async function preview(page:Page,component:string,variant=''){
 const width=page.viewportSize()!.width;
 await page.goto(`/dev/preview/${component}?chrome=0&palette=terracotta&width=${width}${variant?`&variant=${variant}`:''}`);
 await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expect(page.locator('.preview-toolbar')).toHaveCount(0);
 await healthy(page);
}
export async function listen(page:Page,event='preview-action',target:'document'|'window'='document'){
 await page.evaluate(({event,target})=>{(window as any).__previewEvents=[];(target==='document'?document:window).addEventListener(event,(e:Event)=>(window as any).__previewEvents.push((e as CustomEvent).detail));},{event,target});
}
export async function events(page:Page){return page.evaluate(()=>(window as any).__previewEvents);}

/**
 * The map toggle is a round, icon-only button (48×48, no visible text): the map icon in the
 * list view, the list icon while the map is shown, crossfaded when it switches.
 */
export async function expectIconToggle(toggle: Locator, showing: 'map' | 'list') {
  await expect(toggle).toHaveAccessibleName(showing === 'map' ? 'Show map' : 'Show list');
  await expect(toggle).toHaveText('');
  // Layout size (a hover/press scale does not count).
  const box = await toggle.evaluate((element: HTMLElement) => ({ width: element.offsetWidth, height: element.offsetHeight }));
  expect(box).toEqual({ width: 48, height: 48 });
  expect(await toggle.evaluate((element) => getComputedStyle(element).borderRadius)).toBe('50%');
  const shown = showing === 'map' ? '.map-icon' : '.list-icon';
  const hidden = showing === 'map' ? '.list-icon' : '.map-icon';
  await expect.poll(() => toggle.locator(shown).evaluate((element) => Number(getComputedStyle(element).opacity))).toBe(1);
  await expect.poll(() => toggle.locator(hidden).evaluate((element) => Number(getComputedStyle(element).opacity))).toBe(0);
}
