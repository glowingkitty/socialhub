import { closeEventRsvp } from "../event-rsvp";
import {test,expect,type Page,type Locator} from '@playwright/test';
import {mkdir} from 'node:fs/promises';
import {resolve} from 'node:path';
import {healthy} from '../helpers';
import {earlierLook} from '../refined';
import {showPeople} from '../gatherings';

// These cases supply their own viewport matrix. Running them in both configured
// projects would duplicate all four sizes and overwrite comparative screenshots.
test.beforeEach(async({page},testInfo)=>{test.skip(testInfo.project.name!=='phone','Explicit responsive viewport matrix runs once.');await page.emulateMedia({reducedMotion:'reduce'});});
const sizes=[{width:162,height:724},{width:390,height:812},{width:768,height:1024},{width:1512,height:982}];
const folder=resolve('test-results/artboards');
async function screenshot(page:Page,name:string,width:number){
 await mkdir(folder,{recursive:true});
 await page.evaluate(()=>document.fonts.ready);
 await expect(page.locator('.toast')).toBeHidden({timeout:6000});
 await healthy(page);
 await page.screenshot({path:resolve(folder,`${name}-${width}.png`),animations:'disabled'});
}
async function box(locator:Locator){const result=await locator.boundingBox();expect(result).not.toBeNull();return result!;}
function near(actual:number,expected:number,tolerance=1.1){expect(Math.abs(actual-expected)).toBeLessThanOrEqual(tolerance);}
// At 162px a gathering stays a list row like on wider screens (6116735b): the image fills the
// card's height on the left, the text sits to its right, and the card grows with its text.
async function listRow(card:Locator){
 const outer=await box(card),image=await box(card.locator('.image-wrap')),content=await box(card.locator('.content'));
 near(image.x,outer.x);near(image.y,outer.y);near(image.height,outer.height);
 expect(content.x).toBeGreaterThanOrEqual(image.x+image.width-1.1);near(content.x+content.width,outer.x+outer.width);
 expect(outer.height).toBeGreaterThanOrEqual(130);
}
// First cards sit below the two-line group heading ("Events nearby" / "Berlin") under the map.
async function section(page:Page,name:'People'|'Events'|'Spaces'|'Chats',width:number){
 if(width<=260){await page.getByRole('button',{name:'Switch section',exact:true}).click();await page.getByRole('navigation',{name:'Compact main navigation'}).getByRole('link',{name,exact:true}).click();}
 else await page.getByRole('navigation',{name:'Main navigation'}).getByRole('link',{name,exact:true}).click();
}
async function detailShell(page:Page,width:number){
 if(width>=900){
  const rail=await box(page.locator('#main-content'));
  const panel=await box(page.locator('#context-pane'));
  // One --pane-gap (14px) to the top, right and bottom edges (08d6118b).
  near(panel.y,14);near(panel.height,page.viewportSize()!.height-28);
  expect(panel.x).toBeGreaterThanOrEqual(rail.x+rail.width);expect(panel.x-(rail.x+rail.width)).toBeLessThanOrEqual(16);
  const header=await box(page.locator('.app-header'));near(header.x,0);near(header.width,430);
  const avatar=await box(page.getByRole('button',{name:'Your profile',exact:true}));expect(avatar.x+avatar.width).toBeLessThanOrEqual(430);
  const nav=await box(page.getByRole('navigation',{name:'Main navigation'}));near(nav.x+nav.width/2,208,2);
 }else if(width<=260){
  await expect(page.getByRole('navigation',{name:'Main navigation'})).toBeHidden();
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }
}

test.describe('sizes of the earlier design',()=>{
 earlierLook(test,'measures card, map, picture and pane sizes of the earlier design; the refined ones are measured below ("refined lists and pages keep to their column") and in components/refined-shell.spec.ts');
 for(const size of sizes)test(`lists and pages at ${size.width}px`,async({page})=>{
  test.setTimeout(120000);page.setDefaultTimeout(12000);await page.setViewportSize(size);
  const compact=size.width<=260,desktop=size.width>=900;
  await page.goto('/events?palette=terracotta');
  const event=page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true});await expect(event).toBeVisible();
  const map=await box(page.locator('.map-wrap'));near(map.x,0);near(map.y,0);near(map.height,compact?103:desktop?410:249);
  const mine=await box(page.getByRole('heading',{name:'My upcoming events',exact:true}));expect(mine.y).toBeGreaterThan(map.height);
  const card=await box(event);expect(card.y).toBeGreaterThan(mine.y);if(compact)await listRow(event);else near(card.height,desktop?194:130);
  if(size.width===390){near(card.x,14);near(card.width,362);}if(compact){near(card.x,5);near(card.width,152);}
  await event.click();const detail=page.locator('article.detail');await expect(detail.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();
  await detailShell(page,size.width);if(compact){const hero=await box(detail.locator('.hero'));near(hero.x,5);near(hero.y,113);near(hero.width,152);near(hero.height,152);}
  if(desktop)near((await box(page.locator('#main-content .gathering').first())).height,130);
  await detail.getByRole('button',{name:'Back to Events',exact:true}).click();
  await section(page,'Spaces',size.width);await expect(page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true})).toBeVisible();
  // Saved spaces are pinned above the nearer ones, so measure whichever card is first.
  const top=page.locator('.section-list[data-section="spaces"] .gathering').first();
  const space=await box(top);near(space.y,compact?165.9:desktop?549.4:351.4);if(compact)await listRow(top);else near(space.height,desktop?194:130);if(size.width===390)near(space.width,362);
  await page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true}).click();await expect(page.locator('article.detail').getByRole('heading',{name:'xHain Hack & Makespace',exact:true})).toBeVisible();await detailShell(page,size.width);
  await page.locator('article.detail').getByRole('button',{name:/^Back to /}).click();
  await section(page,'Chats',size.width);const chat=page.getByRole('button',{name:/Open conversation with Christopher/});await expect(chat).toBeVisible();
  if(compact){const row=await box(chat);near(row.x,6);near(row.y,39);near(row.width,150);near(row.height,128);}
  if(desktop){near((await box(chat)).height,111.6);await chat.click();await expect(page.getByRole('region',{name:'Conversation with Christopher',exact:true})).toBeVisible();await detailShell(page,size.width);}
 });
});

for(const size of sizes)test(`refined lists and pages keep to their column at ${size.width}px`,async({page})=>{
 page.setDefaultTimeout(12000);await page.setViewportSize(size);
 await page.goto('/events?design=refined&theme=dark');
 const slot=page.locator('.gathering-slot').filter({has:page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true})});await expect(slot).toBeVisible();
 // The picture stays inside its card, the card inside the list, and nothing scrolls sideways.
 const list=await box(page.locator('#main-content')),card=await box(slot),picture=await box(slot.locator('.item-card-picture'));
 expect(card.x).toBeGreaterThanOrEqual(list.x);expect(card.x+card.width).toBeLessThanOrEqual(list.x+list.width+1.1);
 expect(picture.x).toBeGreaterThanOrEqual(card.x-1.1);expect(picture.x+picture.width).toBeLessThanOrEqual(card.x+card.width+1.1);
 await healthy(page);
 await slot.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();
 const pane=page.getByRole('region',{name:'Event details',exact:true});await expect(pane.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();
 const opened=await box(pane);expect(opened.x).toBeGreaterThanOrEqual(-1.1);expect(opened.x+opened.width).toBeLessThanOrEqual(size.width+1.1);
 if(size.width>=900)expect(opened.x).toBeGreaterThanOrEqual((await box(page.locator('#main-content'))).width-1.1);
 await healthy(page);
});

for(const size of sizes){
 test(`full artboard flows and comparative stills at ${size.width}px`,async({page})=>{
  test.setTimeout(120000);page.setDefaultTimeout(12000);await page.setViewportSize(size);
  const errors:string[]=[];page.on('pageerror',error=>errors.push(error.message));
  const compact=size.width<=260,desktop=size.width>=900;
  const pane=(kind:'Event'|'Space')=>page.getByRole('region',{name:`${kind} details`,exact:true});

  await test.step('events list, selected layout, RSVP, section return and back',async()=>{
   await page.goto('/events?palette=terracotta');
   const first=page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true});await expect(first).toBeVisible();
   // The fixture's joined events come first ("My upcoming events"), the other cards below.
   const mine=await box(page.getByRole('heading',{name:/^(My upcoming events|You’re going)$/}));expect(mine.y).toBeGreaterThan((await box(page.locator('.map-wrap'))).y);
   const card=await box(first);expect(card.y).toBeGreaterThan(mine.y);
   await expect(page.getByRole('heading',{name:'Events near you',exact:true})).toHaveCount(0);
   await screenshot(page,'events-list',size.width);await first.click();
   const detail=pane('Event');await expect(detail.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();
   if(desktop){await expect(page.locator('#main-content').getByRole('button',{name:'View An Afternoon in the Garden',exact:true})).toBeVisible();}
   await screenshot(page,'events-detail',size.width);
   await detail.getByRole('button',{name:'Join event',exact:true}).click();await expect(detail.getByRole('button',{name:'Going · Leave event',exact:true})).toHaveAttribute('aria-pressed','true');
   await closeEventRsvp(page);
   if(compact){await showPeople(detail);await detail.locator('.attending a').or(detail.locator('.person-grid').getByRole('button')).filter({visible:true}).first().click();await expect(page.locator('#context-pane .profile-page')).toBeVisible();await page.goBack();}
   else if(desktop){await section(page,'People',size.width);await section(page,'Events',size.width);}
   else {await detail.getByRole('button',{name:'Back to Events',exact:true}).click();await section(page,'People',size.width);await section(page,'Events',size.width);await page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();}
   await expect(pane('Event').getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();await expect(detail.getByRole('button',{name:'Going · Leave event',exact:true})).toHaveAttribute('aria-pressed','true');
   await closeEventRsvp(page);
   await pane('Event').getByRole('button',{name:'Back to Events',exact:true}).click();await expect(pane('Event')).toHaveCount(0);await expect(page.locator('.map-wrap')).toBeVisible();
  });

  await test.step('spaces list, selected layout, functional circular controls and back',async()=>{
   await section(page,'Spaces',size.width);const first=page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true});await expect(first).toBeVisible();
   await screenshot(page,'spaces-list',size.width);await first.click();const detail=pane('Space');await expect(detail.getByRole('heading',{name:'xHain Hack & Makespace',exact:true})).toBeVisible();
   await expect(detail.getByRole('link',{name:'Website',exact:true})).toHaveCount(0);
   await expect(detail.getByRole('link',{name:/^Navigate/}).or(detail.getByRole('button',{name:/^Navigate/})).filter({visible:true}).first().locator('svg').first()).toBeVisible();
   await screenshot(page,'spaces-detail',size.width);
   await detail.getByRole('button',{name:'Save',exact:true}).click();
   await expect(detail.getByRole('button',{name:'Saved',exact:true})).toHaveAttribute('aria-pressed','true');
   if(compact){await showPeople(detail);await detail.locator('.visitors a').or(detail.locator('.person-grid').getByRole('button')).filter({visible:true}).first().click();await expect(page.locator('#context-pane .profile-page')).toBeVisible();await page.goBack();}
   else if(desktop){await section(page,'People',size.width);await section(page,'Spaces',size.width);}
   else {await detail.getByRole('button',{name:/^Back to /}).click();await section(page,'People',size.width);await section(page,'Spaces',size.width);await page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true}).click();}
   await expect(pane('Space').getByRole('button',{name:'Saved',exact:true})).toHaveAttribute('aria-pressed','true');
   await pane('Space').getByRole('button',{name:/^Back to /}).click();await expect(pane('Space')).toHaveCount(0);
  });

  await test.step('chat list scopes, selected conversation, multiline send and restoration',async()=>{
   await section(page,'Chats',size.width);const first=page.getByRole('button',{name:/Open conversation with Christopher/});await expect(first).toBeVisible();
   if(desktop){await expect(page.locator('.conversation')).toBeHidden();await expect(page.getByRole('tab',{name:/Default|Sub Community X|Public profile/})).toHaveCount(0);}
   await screenshot(page,'chats-list',size.width);
   // One list of all chats (no profile sections): groups and new connections are in it too.
   if(desktop){await expect(page.getByRole('button',{name:/Open conversation with Friday Makers/})).toBeVisible();await expect(page.getByRole('button',{name:/Open conversation with Sofia/})).toBeVisible();}
   await first.click();const conversation=page.getByRole('region',{name:'Conversation with Christopher',exact:true});await expect(conversation).toBeVisible();
   if(compact){await page.setViewportSize({width:162,height:197});await expect(page.getByRole('textbox',{name:'Message',exact:true})).toBeVisible();}
   const input=page.getByRole('textbox',{name:'Message',exact:true}),text=`Artboard ${size.width}: hello.\nI’ll bring the tea.`;
   await input.fill(`Artboard ${size.width}: hello.`);await input.press('Shift+Enter');await input.pressSequentially('I’ll bring the tea.');await expect(input).toHaveValue(text);await expect(page.getByRole('log',{name:'Messages'}).getByText(`Artboard ${size.width}: hello.`,{exact:true})).toHaveCount(0);await input.press('Enter');
   const sent=page.getByRole('log',{name:'Messages'}).locator('.bubble p').filter({hasText:`Artboard ${size.width}: hello.`});await expect(sent).toHaveText(text);await expect(input).toHaveValue('');
   await screenshot(page,'chats-detail',size.width);await page.reload();await expect(page.getByRole('log',{name:'Messages'}).locator('.bubble p').filter({hasText:`Artboard ${size.width}: hello.`})).toHaveText(text);
   // Chats send any file as an encrypted file message (b80cbb58, docs/specs/chat-files.md): a tile in the composer, then a file row in the chat.
   if(size.width===390){await page.getByLabel('Choose an attachment',{exact:true}).setInputFiles({name:'meetup-note.txt',mimeType:'text/plain',buffer:Buffer.from('Local demonstration attachment')});await expect(page.getByRole('list',{name:'Attachments'}).getByRole('listitem')).toHaveCount(1);await page.getByRole('button',{name:'Send',exact:true}).click();const file=page.getByRole('log',{name:'Messages'}).locator('.cf-file').filter({hasText:'meetup-note.txt'});await expect(file).toHaveCount(1);await expect(file).toContainText(/\d+ B/);await expect(page.getByRole('list',{name:'Attachments'})).toHaveCount(0);}
   await page.getByRole('button',{name:'Back to chats',exact:true}).click();await expect(page.getByRole('region',{name:'Conversation with Christopher',exact:true})).toHaveCount(0);await expect(page.getByRole('button',{name:/Open conversation with Christopher/})).toBeVisible();
  });
  await healthy(page);expect(errors).toEqual([]);
 });
}
