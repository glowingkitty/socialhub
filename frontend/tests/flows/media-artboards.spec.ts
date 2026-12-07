import {test,expect,type Page} from '@playwright/test';
import {mkdir} from 'node:fs/promises';
import {MEDIA_OFF} from '../media';

// Each test sets its own viewport. Run only once, rather than once per device project.
test.beforeEach(async({page},info)=>{
 test.skip(info.project.name!=='phone','Explicit viewport coverage runs once.');
 await page.emulateMedia({reducedMotion:'reduce'});
});
const viewer=(page:Page)=>page.getByRole('dialog',{name:'Fullscreen post media',exact:true});
const preview=(variant:string,extra='')=>`/dev/preview/PostCard?chrome=0&width=1440&variant=${variant}${extra}`;
async function capture(page:Page,name:string,fullPage=true){await mkdir('test-results/artboards/media',{recursive:true});await page.screenshot({path:`test-results/artboards/media/${name}.png`,fullPage});}

test('real video advances; mute, reactions and comments survive fullscreen reopening',async({page})=>{
 test.skip(MEDIA_OFF,'Media-off mode loads no video (tests/flows/media-off.spec.ts covers its placeholder).');
 await page.setViewportSize({width:390,height:844});await page.goto(preview('video'));
 await page.getByRole('button',{name:'Open video fullscreen',exact:true}).click();
 const dialog=viewer(page),video=dialog.locator('video');await expect(dialog).toBeVisible();
 await expect.poll(()=>video.evaluate(el=>(el as HTMLVideoElement).readyState)).toBeGreaterThanOrEqual(2);
 await expect(video).toHaveJSProperty('paused',false);
 await expect(dialog.getByRole('button',{name:'Pause video',exact:true})).toBeVisible();
 await expect.poll(()=>video.evaluate(el=>(el as HTMLVideoElement).currentTime)).toBeGreaterThan(.2);
 const initialTime=await video.evaluate(el=>(el as HTMLVideoElement).currentTime);
 await expect.poll(()=>video.evaluate(el=>(el as HTMLVideoElement).currentTime)).not.toBe(initialTime);
 await dialog.getByRole('button',{name:'Unmute video',exact:true}).click();
 await expect(video).toHaveJSProperty('muted',false);
 await expect.poll(()=>page.evaluate(()=>localStorage.getItem('socialhub-video-muted'))).toBe('false');
 const initialLiked=await dialog.getByRole('button',{name:/^(Like|Unlike) post$/}).getAttribute('aria-pressed');
 await dialog.getByRole('button',{name:/^(Like|Unlike) post$/}).click();
 const toggled=initialLiked==='true'?'false':'true';
 await expect(dialog.getByRole('button',{name:/^(Like|Unlike) post$/})).toHaveAttribute('aria-pressed',toggled);
 await dialog.getByRole('button',{name:'Show comments',exact:true}).click();
 await dialog.getByRole('textbox',{name:'Add a comment',exact:true}).fill('Those colours made my afternoon.');
 await dialog.getByRole('button',{name:'Post',exact:true}).click();
 await expect(dialog.getByText('Those colours made my afternoon.',{exact:true})).toBeVisible();
 await capture(page,'video-phone-comments',false);
 await dialog.getByRole('button',{name:'Close fullscreen media',exact:true}).click();await expect(dialog).toHaveCount(0);
 const card=page.getByRole('article');await expect(card.getByRole('button',{name:/^(Like|Unlike) post$/})).toHaveAttribute('aria-pressed',toggled);
 await card.locator('[data-post-action="comments"]').click();await expect(card.getByText('Those colours made my afternoon.',{exact:true})).toBeVisible();
 await card.getByRole('button',{name:'Open video fullscreen',exact:true}).click();
 await expect(viewer(page).getByRole('button',{name:'Mute video',exact:true})).toBeVisible();
 await expect(viewer(page).locator('video')).toHaveJSProperty('muted',false);
});

test('scrolling never opens media; only the visible card plays, muted, including an old saved opt-in',async({page})=>{
 await page.setViewportSize({width:390,height:844});
 await page.addInitScript(()=>localStorage.setItem('socialhub-media-focus','true'));
 for(const variant of ['portrait','video']){
  await page.goto(preview(variant));await page.getByRole('article').waitFor();
  await page.getByRole('button',{name:variant==='video'?'Open video fullscreen':'Open photo fullscreen',exact:true}).scrollIntoViewIfNeeded();
  await page.mouse.wheel(0,400);await page.mouse.wheel(0,-400);await page.waitForTimeout(400);
  await expect(viewer(page)).toHaveCount(0);
  // A visible card plays its clip silently, one video at a time (3311d9d4); media-off loads none.
  if(variant==='video'){
   if(MEDIA_OFF)await expect(page.locator('video')).toHaveCount(0);
   else{const feed=page.getByRole('article').locator('video');await expect(page.locator('video')).toHaveCount(1);await expect(feed).toHaveCount(1);await expect(feed).toHaveJSProperty('muted',true);}
  }
  await page.getByRole('button',{name:variant==='video'?'Open video fullscreen':'Open photo fullscreen',exact:true}).click();await expect(viewer(page)).toBeVisible();
  if(variant==='video')await (MEDIA_OFF?expect(viewer(page).locator('video')).toHaveCount(0):expect(viewer(page).locator('video')).toHaveJSProperty('paused',false));
  await page.keyboard.press('Escape');await expect(viewer(page)).toHaveCount(0);
 }
});

for(const viewport of [{width:162,height:300},{width:390,height:844},{width:768,height:1024},{width:1440,height:900}]){
 test(`post media fits ${viewport.width}px and preserves source aspect ratios`,async({page})=>{
  await page.setViewportSize(viewport);
  for(const variant of ['','portrait','textOnly']){
   await page.goto(preview(variant));const card=page.getByRole('article');await expect(card).toBeVisible();
   await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
   const cardBox=await card.boundingBox();expect(cardBox!.x).toBeGreaterThanOrEqual(0);expect(cardBox!.x+cardBox!.width).toBeLessThanOrEqual(viewport.width+.5);
   if(variant!=='textOnly'){
    const media=await card.locator('.post-media').boundingBox();expect(media).not.toBeNull();
    // Shared media geometry scaled to the cached700px desktop card width.
    // Phone landscape362x226 comes from cached high-fidelity context;
    // portrait/compact media heights follow the metadata-based implementation.
    // Fresh exact variant references remain unavailable because of Figma quota.
    const expected=viewport.width<=250?(variant==='portrait'?154/235:154/116):viewport.width>=900?(variant==='portrait'?700/766:700/437):(variant==='portrait'?362/580:1.6);
    // Wide windows fit the whole card into the viewport (7a40c649, 118e1eb6): a 700/766 portrait
    // card is taller than 900px, so its frame gives up height and the photo is contained, uncropped.
    if(viewport.width>=900&&variant==='portrait'){
     expect(Math.abs(cardBox!.height-viewport.height)).toBeLessThanOrEqual(1);
     expect(Math.abs(media!.width-cardBox!.width)).toBeLessThanOrEqual(2);
     expect(media!.width/media!.height).toBeGreaterThan(expected+.01);
     await expect(card.locator('img.post-media')).toHaveCSS('object-fit','contain');
    }else expect(media!.width/media!.height).toBeCloseTo(expected,2);
   }
   await capture(page,`${variant||'landscape'}-${viewport.width}`);
  }
  await page.goto(preview('video'));await page.getByRole('button',{name:'Open video fullscreen',exact:true}).click();
  await expect(viewer(page)).toBeVisible();await expect(viewer(page).getByRole('button',{name:'Close fullscreen media'})).toBeInViewport();await expect(viewer(page).getByRole('button',{name:'Show comments'})).toBeInViewport();
  await capture(page,`fullscreen-${viewport.width}`,false);
 });
}
