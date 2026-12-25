import {test,expect,type Page} from '../motion';
import {inNewLook} from '../refined';
// The list's width beside an open item: 400px in the refined design (`MacPersonOpen`), 430 in the earlier one.
const listColumn=async(page:Page)=>await inNewLook(page)?400:430;
async function bare(page:Page,name:string){await page.goto(`/dev/preview/${name}?chrome=0&width=${page.viewportSize()!.width}`);await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();await expect(page.locator('.preview-toolbar')).toHaveCount(0);await page.evaluate(()=>document.fonts.ready);}
async function sample(page:Page,selector:string,action:()=>Promise<unknown>){
 await page.evaluate(selector=>{(window as any).__samples=new Promise(resolve=>{const samples:any[]=[];const started=performance.now();const frame=()=>{const rect=document.querySelector(selector)?.getBoundingClientRect();samples.push({time:performance.now()-started,width:rect?.width,x:rect?.x,layoutWidth:document.querySelector('#main-content,.people-list')?.getBoundingClientRect().width});if(performance.now()-started<750)requestAnimationFrame(frame);else resolve(samples);};requestAnimationFrame(frame);});},selector);
 await action();return await page.evaluate(()=>(window as any).__samples) as {time:number;width:number;x:number;layoutWidth:number}[];
}
function continuous(samples:{time:number;width:number;layoutWidth:number}[],start:number,end:number,layoutWidth:number){
 const changing=samples.filter(s=>s.width<start-2&&s.width>end+2);
 expect(changing.length,`visible cards should interpolate across several actual frames: ${JSON.stringify(samples)}`).toBeGreaterThan(3);
 expect(new Set(changing.map(s=>Math.round(s.width))).size).toBeGreaterThan(3);
 const first=changing[0],last=changing.at(-1)!;
 // Ease-in-out: slow start, fast middle, slow end (never linear).
 const span=last.time-first.time,at=(fraction:number)=>changing.reduce((best,s)=>Math.abs(s.time-first.time-fraction*span)<Math.abs(best.time-first.time-fraction*span)?s:best);
 const quarter=at(.25),threeQuarters=at(.75);
 expect(quarter.width-threeQuarters.width,'middle half should cover more distance than the first quarter').toBeGreaterThan(first.width-quarter.width);
 expect(quarter.width-threeQuarters.width,'middle half should cover more distance than the last quarter').toBeGreaterThan(threeQuarters.width-last.width);
 expect(last.time-first.time,'movement should finish within the 360ms page transition plus frame tolerance').toBeLessThan(430);
 expect(samples.at(-1)!.width).toBeCloseTo(end,0);
 for(const frame of changing)expect(frame.layoutWidth,'layout must already have its final width while cards visibly interpolate').toBeCloseTo(layoutWidth,0);
}
test('bare AppShell centers share and expands contextual panes with visible-card motion at fixed final left geometry', { tag: '@motion' }, async ({page})=>{
 await bare(page,'AppShell');const header=page.locator('.app-header');const share=header.getByRole('button',{name:'Share your profile',exact:true});const avatar=header.getByRole('button',{name:'Your profile',exact:true});
 const a=await share.boundingBox(),b=await avatar.boundingBox();expect(Math.abs(a!.y+a!.height/2-b!.y-b!.height/2)).toBeLessThan(1);
 const card=page.locator('.people-grid > [data-person-id]').first();
 // Only cards on screen move (layout-motion.ts); the request cards above the grid (5bf226ad,
 // 9e169ed2) put it below the fold, so bring the first card into view first.
 if(page.viewportSize()!.width>=900){await card.scrollIntoViewIfNeeded();
  // The refined bars left with that and wait until the list moves back.
  if(await inNewLook(page)){const hidden=page.locator('.app-shell[data-chrome-hidden]');await expect(hidden).toHaveCount(1);await page.evaluate(()=>window.scrollBy(0,-12));await expect(hidden).toHaveCount(0);}}
 const column=await listColumn(page);
 const initialCard=(await card.boundingBox())!.width;
 const samples=await sample(page,`[data-person-id="${await card.getAttribute('data-person-id')}"]`,()=>share.click());const pane=page.getByRole('region',{name:'Share your profile',exact:true});await expect(pane).toBeVisible();await expect(pane.getByRole('img',{name:/QR code opening/})).toBeVisible();
 if(page.viewportSize()!.width>=900){continuous(samples,initialCard,(await card.boundingBox())!.width,column);expect((await page.locator('#main-content').boundingBox())!.width).toBeCloseTo(column,0);
  // The refined share page covers the window; the profile below opens beside the list in both.
  expect((await pane.boundingBox())!.x).toBeCloseTo(await inNewLook(page)?0:column,0);await expect(header.getByRole('button',{name:'Open menu',exact:true})).toBeVisible();await expect(header.getByRole('button',{name:'Open settings',exact:true})).toBeHidden();}
 else expect((await pane.boundingBox())!.width).toBeCloseTo(390,0);
 await page.screenshot({path:`test-results/shell-preview/share-${page.viewportSize()!.width}.png`});
 await pane.getByRole('button',{name:'Close share profile',exact:true}).click();await expect(pane).toHaveCount(0);await avatar.click();await expect(page.locator('.context-pane .profile-page')).toBeVisible();if(page.viewportSize()!.width>=900)await expect.poll(async()=>Math.round((await page.locator('#context-pane').boundingBox())!.x)).toBe(column);await expect(page.locator('.context-pane').getByRole('tab',{name:'About me',exact:true})).toBeVisible();await page.waitForTimeout(600);await page.screenshot({path:`test-results/shell-preview/own-profile-${page.viewportSize()!.width}.png`});await page.locator('.context-pane').getByRole('button',{name:'Back to people',exact:true}).click();await expect(page.locator('.context-pane')).toHaveCount(0);
 expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);
});
test('bare People page expands a person beside the same list', { tag: '@motion' }, async ({page})=>{await bare(page,'pages/PeoplePage');const column=await listColumn(page);const card=page.locator('.people-grid > [data-person-id]').first();const width=(await card.boundingBox())!.width;const samples=await sample(page,`[data-person-id="${await card.getAttribute('data-person-id')}"]`,()=>card.getByRole('button').click());await expect(page.locator('.profile-pane')).toBeVisible();if(page.viewportSize()!.width>=900){continuous(samples,width,(await card.boundingBox())!.width,column-48);expect((await page.locator('.people-list').boundingBox())!.width).toBeCloseTo(column-48,0);expect((await page.locator('.profile-pane').boundingBox())!.x).toBeCloseTo(column,0);}else expect((await page.locator('.profile-pane').boundingBox())!.width).toBeCloseTo(390,0);await page.getByRole('button',{name:'Back to people',exact:true}).click();await expect(page.locator('.profile-pane')).toHaveCount(0);});
test('reduced motion opens directly without intermediate narrowing',async({page})=>{await page.emulateMedia({reducedMotion:'reduce'});await bare(page,'AppShell');await page.getByRole('button',{name:'Share your profile',exact:true}).click();await expect(page.locator('#context-pane')).toBeVisible();if(page.viewportSize()!.width>=900)expect((await page.locator('#main-content').boundingBox())!.width).toBeCloseTo(await listColumn(page),0);});

test('a scrolled People preview animates the currently visible cards when opening a profile', { tag: '@motion' }, async ({page})=>{
 test.skip(page.viewportSize()!.width<900,'Desktop list narrowing.');
 await bare(page,'pages/PeoplePage');
 const card=page.locator('.people-grid > [data-person-id]').nth(30);
 await card.scrollIntoViewIfNeeded();
 const width=(await card.boundingBox())!.width;
 const samples=await sample(page,`[data-person-id="${await card.getAttribute('data-person-id')}"]`,()=>card.getByRole('button').click());
 await expect(page.locator('.profile-pane')).toBeVisible();
 continuous(samples,width,(await card.boundingBox())!.width,await listColumn(page)-48);
});

for (const section of ['events','spaces']) test(`the ${section} list moves its cards into the column when one opens`, { tag: '@motion' }, async ({page})=>{
 test.skip(page.viewportSize()!.width<900,'Desktop list narrowing.');
 await page.addInitScript(()=>{const moved:string[]=(window as any).__moved=[];const animate=Element.prototype.animate;
  Element.prototype.animate=function(keyframes,options){if(Array.isArray(keyframes)&&keyframes[0]?.translate)moved.push(this.className);return animate.call(this,keyframes,options);};});
 await page.goto(`/#${section}`);const card=page.locator('.gathering,.item-card').filter({visible:true}).first();await expect(card).toBeVisible();
 await page.getByRole('button',{name:/^View /}).filter({visible:true}).first().click();await expect(page.locator('#context-pane')).toBeVisible();
 await expect.poll(()=>page.evaluate(()=>(window as any).__moved.filter((name:string)=>/gathering|item-card/.test(name)).length)).toBeGreaterThan(0);
});
