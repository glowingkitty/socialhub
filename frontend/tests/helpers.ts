import { expect, type Page } from '@playwright/test';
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
