import {test,expect,type Page,type Locator} from '@playwright/test';
import {healthy} from '../helpers';
import {inNewLook} from '../refined';

const palettes=['terracotta','lagoon','orchid'] as const;
function rgb(colour:string):number[]{
 if(colour.startsWith('#')){const hex=colour.slice(1);const full=hex.length===3?hex.split('').map(char=>char+char).join(''):hex;return [0,2,4].map(offset=>parseInt(full.slice(offset,offset+2),16));}
 const channels=colour.match(/[\d.]+/g)!.slice(0,3).map(Number);
 return colour.startsWith('color(srgb ')?channels.map(value=>value*255):channels;
}
function contrast(first:string,second:string):number{
 const light=(colour:string)=>rgb(colour).map(value=>value/255).map(value=>value<=.04045?value/12.92:((value+.055)/1.055)**2.4).reduce((sum,value,index)=>sum+value*[.2126,.7152,.0722][index],0);
 const a=light(first),b=light(second);return (Math.max(a,b)+.05)/(Math.min(a,b)+.05);
}
async function bare(page:Page,component:string,palette:string,variant=''){
 await page.goto(`/dev/preview/${component}?chrome=0&width=${page.viewportSize()!.width}&theme=light&palette=${palette}${variant?`&variant=${variant}`:''}`);
 await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expect(page.locator('.preview-toolbar')).toHaveCount(0);
 await expect(page.locator('html')).toHaveAttribute('data-palette',palette);
}
async function readable(locator:Locator,background:string){
 await expect(locator).toBeAttached();
 const colour=await locator.evaluate(element=>getComputedStyle(element).color);
 expect(contrast(colour,background)).toBeGreaterThanOrEqual(4.5);
}

for(const height of [197,613])test(`Watch ${height} stays OLED black with legible controls in all palettes`,async({page},testInfo)=>{
 test.skip(testInfo.project.name!=='phone','Explicit Watch viewports run once; wider-theme checks run in both projects.');
 test.setTimeout(90_000);
 await page.setViewportSize({width:162,height});await page.emulateMedia({reducedMotion:'reduce'});
 const examples=[
  {component:'pages/PeoplePage',text:'.group-heading h2',surface:false},
  {component:'pages/PostsPage',text:'.post-card .post-text',surface:true},
  {component:'PostCard',variant:'ai',text:'.post-text',surface:true},
  {component:'GatheringCard',text:'.metadata',surface:true},
  {component:'GatheringCard',variant:'watchSpace',text:'.metadata',surface:true},
  {component:'ChatListItem',text:'.excerpt',surface:true},
  {component:'ProfileHeader',text:'h1',surface:false},
  {component:'ShareProfile',text:'.select-sharing',surface:false},
  {component:'MessageComposer',text:'.send',surface:false}
 ];
 for(const palette of palettes){
  for(const example of examples){
   await bare(page,example.component,palette,example.variant);
   await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
   await expect(page.locator('body')).toHaveCSS('background-color','rgb(0, 0, 0)');
   await expect(page.locator('.preview-canvas')).toHaveCSS('background-color','rgb(0, 0, 0)');
   const tokens=await page.locator('html').evaluate(element=>{const style=getComputedStyle(element);return Object.fromEntries(['--page','--surface','--surface-strong','--muted','--ink','--line','--accent','--inverse'].map(name=>[name,style.getPropertyValue(name).trim()]));});
   expect(tokens['--page']).toBe('#000');
   expect(contrast(tokens['--ink'],tokens['--page'])).toBeGreaterThanOrEqual(7);
   expect(contrast(tokens['--muted'],tokens['--surface-strong'])).toBeGreaterThanOrEqual(4.5);
   expect(contrast(tokens['--line'],tokens['--surface-strong'])).toBeGreaterThanOrEqual(3);
   expect(contrast(tokens['--inverse'],tokens['--accent'])).toBeGreaterThanOrEqual(4.5);
   const text=page.locator(example.text).first();
   if(example.component==='MessageComposer'){
    await page.getByRole('textbox',{name:'Message',exact:true}).fill('Hello');
    const send=page.getByRole('button',{name:'Send',exact:true});await expect(send).toBeEnabled();
    await expect.poll(async()=>send.evaluate(element=>{const style=getComputedStyle(element);return [style.color,style.backgroundColor];}).then(([text,background])=>contrast(text,background))).toBeGreaterThanOrEqual(4.5);
    const colours=await send.evaluate(element=>{const style=getComputedStyle(element);return {text:style.color,background:style.backgroundColor,shadow:style.filter};});
    expect(contrast(colours.text,colours.background)).toBeGreaterThanOrEqual(4.5);
    expect(colours.shadow).toContain('drop-shadow(');
   }else{
    await readable(text,example.surface?tokens['--surface']:tokens['--page']);
   }
   const portrait=page.locator('.portrait').first();
   if(await portrait.count())await expect(portrait).toHaveCSS('filter','none');
   if(example.component==='ShareProfile'){
    const qr=page.getByRole('img',{name:/QR code opening/});await expect(qr).toBeVisible();
    await expect(qr).toHaveCSS('filter','none');
    await expect(page.locator('.qr-card')).toHaveCSS('background-color','rgb(255, 255, 255)');
    expect(await qr.evaluate(async element=>{const image=element as HTMLImageElement;await image.decode();const canvas=document.createElement('canvas');canvas.width=image.naturalWidth;canvas.height=image.naturalHeight;const context=canvas.getContext('2d')!;context.drawImage(image,0,0);return Array.from(context.getImageData(0,0,1,1).data);})).toEqual([255,255,255,255]);
   }
   if(example.component==='GatheringCard'){
    const bounds=await page.locator('.content').evaluate(element=>{const text=element.querySelector('.friend-label')!;const parent=element.getBoundingClientRect(),label=text.getBoundingClientRect();return {bottom:label.bottom,limit:parent.bottom-parseFloat(getComputedStyle(element).paddingBottom)};});
    expect(bounds.bottom).toBeLessThanOrEqual(bounds.limit+1);
   }
   if(example.component==='PostCard'){
    await expect(page.locator('.post-media')).toHaveCSS('filter','none');
    await expect(page.locator('.media-ai')).toHaveCSS('background-color','rgb(20, 20, 20)');
   }
   if(example.component==='pages/PostsPage')expect(await page.locator('.icon').first().evaluate(element=>getComputedStyle(element,'::after').maskImage)).toContain('/figma/');
   await healthy(page);
   if(palette==='terracotta'){
    await text.scrollIntoViewIfNeeded();await expect(text).toBeInViewport();
    await page.screenshot({path:testInfo.outputPath(`${example.component.replaceAll('/','-')}-${example.variant||'default'}-${height}.png`)});
    if(example.component==='PostCard'){
     // AI media say so in the button name ("Open photo fullscreen, AI generated").
     await page.getByRole('button',{name:/^Open photo fullscreen/}).click();
     const viewer=page.getByRole('dialog',{name:'Fullscreen post media',exact:true});
     await expect(viewer).toHaveCSS('background-color','rgb(0, 0, 0)');
     const action=viewer.getByRole('button',{name:'Show comments',exact:true});
     const colours=await action.evaluate(element=>{const style=getComputedStyle(element);return {text:style.color,background:style.backgroundColor};});
     expect(contrast(colours.text,colours.background)).toBeGreaterThanOrEqual(4.5);
     await expect(viewer.locator('.stage img')).toHaveCSS('filter','none');
     await page.screenshot({path:testInfo.outputPath(`fullscreen-media-${height}.png`)});
     await viewer.getByRole('button',{name:'Close fullscreen media',exact:true}).click();
    }
   }
  }
 }
 {const url=new URL(page.url());url.searchParams.set('theme','dark');await page.goto(url.toString());}
 await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
});

test('phone and laptop retain each palette and explicit dark theme',async({page})=>{
 const refined={terracotta:'rgb(251, 245, 238)',lagoon:'rgb(242, 249, 248)',orchid:'rgb(250, 245, 252)'},refinedDark={terracotta:'rgb(21, 16, 13)',lagoon:'rgb(11, 23, 25)',orchid:'rgb(23, 16, 31)'};
 const lightPages={terracotta:'rgb(252, 248, 241)',lagoon:'rgb(242, 249, 248)',orchid:'rgb(250, 245, 252)'};
 const darkPages={terracotta:'rgb(21, 16, 14)',lagoon:'rgb(11, 23, 25)',orchid:'rgb(23, 16, 31)'};
 for(const palette of palettes){
  await bare(page,'ProfileCard',palette);
  const pageColour=await page.locator('html').evaluate(element=>getComputedStyle(element).getPropertyValue('--page').trim());
  expect(rgb(pageColour)).toEqual(rgb((await inNewLook(page)?refined:lightPages)[palette]));
  {const url=new URL(page.url());url.searchParams.set('theme','dark');await page.goto(url.toString());}
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  await expect(page.locator('html')).toHaveCSS('background-color',(await inNewLook(page)?refinedDark:darkPages)[palette]);
 }
});

test('a framed Watch preview is black while its surrounding canvas keeps the wider palette',async({page})=>{
 await page.goto('/dev/preview/ChatListItem?chrome=0&width=162&palette=lagoon');
 const frame=page.frameLocator('iframe.viewport-frame');
 await expect(frame.locator('[data-preview-ready="true"]')).toBeAttached();
 await expect(page.locator('html')).toHaveCSS('background-color','rgb(242, 249, 248)');
 await expect(frame.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await expect(frame.locator('.preview-canvas')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await expect(frame.locator('.portrait')).toHaveCSS('filter','none');
});


test('Watch unread badges leave visible message text unobscured',async({page},testInfo)=>{
 test.skip(testInfo.project.name!=='phone','Explicit Watch viewport runs once.');
 for(const height of [197,613]){
  await page.setViewportSize({width:162,height});await page.emulateMedia({reducedMotion:'reduce'});
  for(const palette of palettes){
   await bare(page,'ChatListItem',palette);
   const overlaps=await page.locator('.chat-item').evaluate(element=>{
    const excerpt=element.querySelector('.excerpt')!,badge=element.querySelector('.unread')!.getBoundingClientRect(),bounds=excerpt.getBoundingClientRect();
    const range=document.createRange();range.selectNodeContents(excerpt);
    return Array.from(range.getClientRects()).filter(rect=>rect.bottom<=bounds.bottom+1&&rect.top>=bounds.top-1).some(rect=>rect.right>badge.left&&rect.left<badge.right&&rect.bottom>badge.top&&rect.top<badge.bottom);
   });
   expect(overlaps).toBe(false);
   await healthy(page);
   if(palette==='terracotta')await page.screenshot({path:testInfo.outputPath(`chat-unread-${height}.png`)});
  }
 }
});

test('Watch black surfaces override every explicit dark palette without recolouring QR or portraits',async({page},testInfo)=>{
 test.skip(testInfo.project.name!=='phone','Explicit Watch viewports run once.');
 await page.emulateMedia({reducedMotion:'reduce'});
 for(const height of [197,613])for(const palette of palettes){
  await page.setViewportSize({width:162,height});
  await page.goto(`/dev/preview/ShareProfile?chrome=0&width=162&palette=${palette}&theme=dark`);
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  await expect(page.locator('html')).toHaveAttribute('data-theme','dark');
  await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
  await expect(page.locator('body')).toHaveCSS('background-color','rgb(0, 0, 0)');
  await expect(page.locator('.qr-card, .share-code')).toHaveCSS('background-color','rgb(255, 255, 255)');
  await expect(page.getByRole('img',{name:/QR code opening/})).toHaveCSS('filter','none');
  if(await inNewLook(page)){
   const close=await page.getByRole('button',{name:'Close share profile',exact:true}).evaluate(element=>({colour:getComputedStyle(element).color,background:getComputedStyle(element).backgroundColor}));
   expect(contrast(close.colour,close.background)).toBeGreaterThanOrEqual(4.5);await healthy(page);continue;
  }
  await expect(page.locator('.portrait')).toHaveCSS('filter','none');
  const back=await page.getByRole('button',{name:'Close share profile',exact:true}).locator('.icon').evaluate(element=>({paint:getComputedStyle(element,'::after').backgroundColor,mask:getComputedStyle(element,'::after').maskImage}));
  expect(back.mask).toContain('profile-share-weui-back-filled.svg');expect(contrast(back.paint,'#000')).toBeGreaterThanOrEqual(4.5);
  await healthy(page);
  if(palette==='lagoon')await page.screenshot({path:testInfo.outputPath(`share-lagoon-dark-watch-${height}.png`)});
 }
});
