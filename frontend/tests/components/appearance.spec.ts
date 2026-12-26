import {test,expect,type Page,type Locator} from '@playwright/test';
import {healthy} from '../helpers';
import {inNewLook} from '../refined';
import {MEDIA_OFF} from '../media';
const palettes=['terracotta','lagoon','orchid'] as const;
const modes=['light','dark'] as const;
function rgb(colour:string):number[]{
 if(colour.startsWith('#')){const text=colour.slice(1),hex=text.length===3?text.split('').map(char=>char+char).join(''):text;return [0,2,4].map(offset=>parseInt(hex.slice(offset,offset+2),16));}
 const values=colour.match(/[\d.]+/g)!.slice(0,3).map(Number);return colour.startsWith('color(srgb ')?values.map(value=>value*255):values;
}
function contrast(first:string,second:string){const lum=(colour:string)=>rgb(colour).map(value=>value/255).map(value=>value<=.04045?value/12.92:((value+.055)/1.055)**2.4).reduce((sum,value,index)=>sum+value*[.2126,.7152,.0722][index],0);const a=lum(first),b=lum(second);return (Math.max(a,b)+.05)/(Math.min(a,b)+.05);}
async function bare(page:Page,component:string,palette:string,theme:string){await page.goto(`/dev/preview/${component}?chrome=0&width=${page.viewportSize()!.width}&palette=${palette}&theme=${theme}`);await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();await expect(page.locator('.preview-toolbar')).toHaveCount(0);await expect(page.locator('html')).toHaveAttribute('data-theme',theme);}
/** What a see-through button colour looks like over the refined viewer's dark ground. */
function onViewer(colour:string):string{const [,,,alpha='1']=colour.match(/[\d.]+/g)!,own=rgb(colour),ground=[10,18,20];return `rgb(${own.map((value,index)=>value*Number(alpha)+ground[index]*(1-Number(alpha))).join(', ')})`;}
/** The section icons are drawn in the page itself (section-glyphs.ts). */
async function drawn(icon:Locator){return icon.locator('svg').evaluate(element=>{const box=element.getBoundingClientRect();return {paint:getComputedStyle(element).fill,width:box.width,height:box.height,colour:getComputedStyle(element.parentElement!).color};});}
async function paint(icon:Locator){return icon.evaluate(element=>{const style=getComputedStyle(element,'::after'),box=element.getBoundingClientRect();return {paint:style.backgroundColor,mask:style.maskImage,width:box.width,height:box.height,colour:getComputedStyle(element).color};});}

test('button icons follow each palette in light and dark without changing the original artwork',async({page},testInfo)=>{
 test.setTimeout(90_000);await page.emulateMedia({reducedMotion:'reduce'});
 for(const theme of modes){const activePaints=new Set<string>(),inactivePaints=new Set<string>();
  for(const palette of palettes){
   await bare(page,'BottomNav',palette,theme);
   const active=page.getByRole('link',{name:'People',exact:true}),inactive=page.getByRole('link',{name:'Events',exact:true});
   const activeIcon=await drawn(active.locator('.icon')),inactiveIcon=await drawn(inactive.locator('.icon'));
   const activeColours=await active.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));
   expect(activeIcon.paint).toBe(activeColours.colour);
   // Tab bar icons are 28px since the taller bar (Marco's request), 22px on the refined boards.
   const size=await inNewLook(page)?22:28;expect(activeIcon.width).toBe(size);expect(activeIcon.height).toBe(size);
   expect(contrast(activeIcon.paint,activeColours.background)).toBeGreaterThanOrEqual(3);
   expect(inactiveIcon.paint).toBe(inactiveIcon.colour);
   activePaints.add(activeIcon.paint);inactivePaints.add(inactiveIcon.paint);
   await healthy(page);
   await bare(page,'MessageComposer',palette,theme);
   await page.getByRole('button',{name:'Add',exact:true}).click();
   const attach=page.getByRole('button',{name:'File',exact:true}),attachment=await paint(attach.locator('.icon'));
   expect(attachment.mask).toContain('chats-detail-gridicons-attachment.svg');expect(attachment.width).toBe(22);expect(attachment.height).toBe(22);
   const attachStyle=await attach.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));
   expect(attachment.paint).toBe(attachStyle.colour);expect(contrast(attachment.paint,attachStyle.background)).toBeGreaterThanOrEqual(3);
   await page.getByRole('button',{name:'Close',exact:true}).click();
   // Send only appears once there is something to send.
   const send=page.getByRole('button',{name:'Send',exact:true});await expect(send).toHaveCount(0);
   await page.getByRole('textbox',{name:'Message',exact:true}).fill('See you at the garden.');await expect(send).toBeEnabled();
   await expect.poll(async()=>send.evaluate(element=>{const style=getComputedStyle(element);return [style.color,style.backgroundColor];}).then(([text,background])=>contrast(text,background))).toBeGreaterThanOrEqual(4.5);
   const enabled=await send.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor,shadow:getComputedStyle(element).filter}));expect(contrast(enabled.colour,enabled.background)).toBeGreaterThanOrEqual(4.5);expect(enabled.shadow).toContain('drop-shadow(');
   // A filled control hosting the existing icon must inherit its inverse ink, rather than force an accent.
   await page.evaluate(()=>{const source=document.querySelector('.icon')!;const button=document.createElement('button');button.className='button primary';button.dataset.testid='filled-icon-contract';button.setAttribute('aria-label','Filled icon colour contract');button.append(source.cloneNode(true));document.querySelector('.component-stage')!.append(button);});
   const filled=page.getByRole('button',{name:'Filled icon colour contract',exact:true});const filledPaint=await paint(filled.locator('.icon'));const filledStyle=await filled.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));expect(filledPaint.paint).toBe(filledStyle.colour);expect(contrast(filledPaint.paint,filledStyle.background)).toBeGreaterThanOrEqual(4.5);
  }
  expect(activePaints.size).toBe(3);expect(inactivePaints.size).toBe(3);
 }
});

test('dark palettes keep photos and QR untouched with readable surfaces and external control artwork',async({page},testInfo)=>{
 test.setTimeout(90_000);const backgrounds=new Set<string>();
 for(const palette of palettes){
  await bare(page,'ShareProfile',palette,'dark');
  const tokens=await page.locator('html').evaluate(element=>{const style=getComputedStyle(element);return Object.fromEntries(['--page','--surface','--surface-strong','--ink','--muted','--accent','--inverse'].map(key=>[key,style.getPropertyValue(key).trim()]));});
  backgrounds.add(tokens['--page']);expect(contrast(tokens['--ink'],tokens['--surface'])).toBeGreaterThanOrEqual(7);expect(contrast(tokens['--muted'],tokens['--surface-strong'])).toBeGreaterThanOrEqual(4.5);expect(contrast(tokens['--inverse'],tokens['--accent'])).toBeGreaterThanOrEqual(4.5);
  // The refined share screen shows the code and the name, no portrait or contact list.
  const refined=await inNewLook(page);
  if(!refined)await expect(page.locator('.portrait')).toHaveCSS('filter','none');
  const qr=page.getByRole('img',{name:/QR code opening/});await expect(qr).toBeVisible();await expect(qr).toHaveCSS('filter','none');await expect(page.locator('.qr-card, .share-code')).toHaveCSS('background-color','rgb(255, 255, 255)');
  const closeButton=page.getByRole('button',{name:'Close share profile',exact:true});
  if(refined){
   const close=await closeButton.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));expect(contrast(close.colour,close.background)).toBeGreaterThanOrEqual(4.5);
  }else{
  await expect(page.locator('.contact-methods img').first()).toHaveCSS('filter','none');
  const back=await paint(page.getByRole('button',{name:'Close share profile',exact:true}).locator('.icon'));expect(back.mask).toContain('profile-share-weui-back-filled.svg');expect(back.width).toBe(13.5);expect(back.height).toBe(24);expect(back.paint).toBe(back.colour);
  }
  await healthy(page);await page.screenshot({path:testInfo.outputPath(`share-${palette}-dark.png`)});
  await bare(page,'pages/PostsPage',palette,'dark');await expect(page.getByRole('button',{name:'Open photo fullscreen'}).first().locator('img')).toHaveCSS('filter','none');await healthy(page);await page.screenshot({path:testInfo.outputPath(`posts-${palette}-dark.png`)});
 }
 expect(backgrounds.size).toBe(3);
});


test('video play overlays and fullscreen textual controls follow every palette in both appearances',async({page},testInfo)=>{
 test.setTimeout(90_000);await page.emulateMedia({reducedMotion:'reduce'});
 for(const theme of modes)for(const palette of palettes){
  await page.goto(`/dev/preview/PostCard?chrome=0&width=${page.viewportSize()!.width}&variant=video&palette=${palette}&theme=${theme}`);
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  const play=page.locator('.play-symbol');await expect(play).toHaveText('▶');
  const overlay=await play.evaluate(element=>{const style=getComputedStyle(element),box=element.getBoundingClientRect();return {colour:style.color,background:style.backgroundColor,accent:getComputedStyle(document.documentElement).getPropertyValue('--accent').trim(),width:box.width,height:box.height};});
  expect(rgb(overlay.colour)).toEqual(rgb(overlay.accent));expect(contrast(overlay.colour,overlay.background)).toBeGreaterThanOrEqual(4.5);expect(overlay.width).toBe(60);expect(overlay.height).toBe(60);
  if(theme==='dark'&&palette==='lagoon')await page.screenshot({path:testInfo.outputPath('video-play-lagoon-dark.png')});
  await page.getByRole('button',{name:'Open video fullscreen',exact:true}).click();
  const viewer=page.getByRole('dialog',{name:'Fullscreen post media',exact:true});await expect(viewer).toBeVisible();
  // Media-off mode shows the video placeholder without playback controls.
  for(const name of MEDIA_OFF?['Close fullscreen media']:['Close fullscreen media','Unmute video']){
   const control=viewer.getByRole('button',{name,exact:true});
   const style=await control.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));
   // The refined viewer is dark in every palette, so its buttons are white; today they carry the accent.
   const refined=await inNewLook(page);expect(rgb(style.colour)).toEqual(refined?[255,255,255]:rgb(overlay.accent));expect(contrast(style.colour,refined?onViewer(style.background):style.background)).toBeGreaterThanOrEqual(4.5);
  }
  await viewer.getByRole('button',{name:'Show comments',exact:true}).click();
  const close=viewer.getByRole('button',{name:'Close comments',exact:true});await expect(close).toBeVisible();
  const drawer=await close.evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));
  // Refined round buttons on a sheet use the text colour.
  const ink=await page.locator('html').evaluate(element=>getComputedStyle(element).getPropertyValue('--ink').trim());
  expect(rgb(drawer.colour)).toEqual(rgb(await inNewLook(page)?ink:overlay.accent));expect(contrast(drawer.colour,drawer.background)).toBeGreaterThanOrEqual(4.5);
  if(theme==='dark'&&palette==='lagoon')await page.screenshot({path:testInfo.outputPath('fullscreen-comments-lagoon-dark.png')});
  await close.click();await viewer.getByRole('button',{name:'Close fullscreen media',exact:true}).click();await expect(viewer).toHaveCount(0);await healthy(page);
 }
});
