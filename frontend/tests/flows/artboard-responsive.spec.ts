import {test,expect,type Page,type Locator} from '@playwright/test';
import {mkdir} from 'node:fs/promises';
import {resolve} from 'node:path';
import {healthy} from '../helpers';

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
// First cards sit below the two-line group heading ("Events nearby" / "Berlin") under the map.
async function section(page:Page,name:'People'|'Events'|'Spaces'|'Chats',width:number){
 if(width<=260){await page.getByRole('button',{name:'Switch section',exact:true}).click();await page.getByRole('navigation',{name:'Compact main navigation'}).getByRole('link',{name,exact:true}).click();}
 else await page.getByRole('navigation',{name:'Main navigation'}).getByRole('link',{name,exact:true}).click();
}
async function detailShell(page:Page,width:number){
 if(width>=900){
  const rail=await box(page.locator('#main-content'));
  const panel=await box(page.locator('#context-pane'));
  near(panel.y,20);near(panel.height,page.viewportSize()!.height-34);
  expect(panel.x).toBeGreaterThanOrEqual(rail.x+rail.width);expect(panel.x-(rail.x+rail.width)).toBeLessThanOrEqual(16);
  const header=await box(page.locator('.app-header'));near(header.x,0);near(header.width,430);
  const avatar=await box(page.getByRole('button',{name:'Your profile',exact:true}));expect(avatar.x+avatar.width).toBeLessThanOrEqual(430);
  const nav=await box(page.getByRole('navigation',{name:'Main navigation'}));near(nav.x+nav.width/2,215,2);
 }else if(width<=260){
  await expect(page.getByRole('navigation',{name:'Main navigation'})).toBeHidden();
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }
}

for(const size of sizes){
 test(`full artboard flows and comparative stills at ${size.width}px`,async({page})=>{
  test.setTimeout(120000);page.setDefaultTimeout(12000);await page.setViewportSize(size);
  const errors:string[]=[];page.on('pageerror',error=>errors.push(error.message));
  const compact=size.width<=260,desktop=size.width>=900;

  await test.step('events list, selected layout, RSVP, section return and back',async()=>{
   await page.goto('/events?palette=terracotta');
   const first=page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true});await expect(first).toBeVisible();
   const map=await box(page.locator('.map-wrap'));near(map.x,0);near(map.y,0);near(map.height,compact?103:desktop?410:249);
   const card=await box(first);near(card.y,compact?165.9:desktop?549.4:351.4);near(card.height,compact?322:desktop?194:130);
   if(size.width===390){near(card.x,14);near(card.width,362);}if(compact){near(card.x,5);near(card.width,152);}
   await expect(page.getByRole('heading',{name:'Events near you',exact:true})).toHaveCount(0);
   await screenshot(page,'events-list',size.width);await first.click();
   const detail=page.locator('article.detail');await expect(detail.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();
   await detailShell(page,size.width);if(compact){const hero=await box(detail.locator('.hero'));near(hero.x,5);near(hero.y,113);near(hero.width,152);near(hero.height,152);}
   if(desktop){await expect(page.locator('#main-content').getByRole('button',{name:'View An Afternoon in the Garden',exact:true})).toBeVisible();near((await box(page.locator('#main-content .gathering').first())).height,130);}
   await screenshot(page,'events-detail',size.width);
   await detail.getByRole('button',{name:'Join event',exact:true}).click();await expect(detail.getByRole('button',{name:'Going · Leave event',exact:true})).toHaveAttribute('aria-pressed','true');
   if(compact){await detail.locator('.attending a').first().click();await expect(page.locator('#context-pane .profile-page')).toBeVisible();await page.goBack();}
   else if(desktop){await section(page,'People',size.width);await section(page,'Events',size.width);}
   else {await detail.getByRole('button',{name:'Events',exact:true}).click();await section(page,'People',size.width);await section(page,'Events',size.width);await page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();}
   await expect(page.locator('article.detail').getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Going · Leave event',exact:true})).toHaveAttribute('aria-pressed','true');
   await page.locator('article.detail').getByRole('button',{name:'Events',exact:true}).click();await expect(page.locator('article.detail')).toHaveCount(0);await expect(page.locator('.map-wrap')).toBeVisible();
  });

  await test.step('spaces list, selected layout, functional circular controls and back',async()=>{
   await section(page,'Spaces',size.width);const first=page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true});await expect(first).toBeVisible();
   const card=await box(first);near(card.y,compact?165.9:desktop?549.4:351.4);near(card.height,compact?340:desktop?194:130);if(size.width===390)near(card.width,362);
   await screenshot(page,'spaces-list',size.width);await first.click();const detail=page.locator('article.detail');await expect(detail.getByRole('heading',{name:'xHain Hack & Makespace',exact:true})).toBeVisible();await detailShell(page,size.width);
   await expect(detail.getByRole('button',{name:'website',exact:true})).toBeVisible();await expect(detail.getByRole('button',{name:'navigate',exact:true})).toBeVisible();await screenshot(page,'spaces-detail',size.width);
   await detail.getByRole('button',{name:'website',exact:true}).click();await expect(detail.getByRole('status')).toHaveText('No website is provided for this sample space.');await detail.getByRole('button',{name:'website',exact:true}).click();
   const save=detail.locator('button.save');await save.click();await expect(save).toHaveAttribute('aria-pressed','true');
   await detail.getByRole('button',{name:'navigate',exact:true}).click();await expect(detail.getByRole('region',{name:'Map of community spaces'}).last()).toBeInViewport();
   if(compact){await detail.locator('.visitors a').first().click();await expect(page.locator('#context-pane .profile-page')).toBeVisible();await page.goBack();}
   else if(desktop){await section(page,'People',size.width);await section(page,'Spaces',size.width);}
   else {await detail.getByRole('button',{name:'Spaces',exact:true}).click();await section(page,'People',size.width);await section(page,'Spaces',size.width);await page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true}).click();}
   await expect(page.locator('article.detail button.save')).toHaveAttribute('aria-pressed','true');
   await page.locator('article.detail').getByRole('button',{name:'Spaces',exact:true}).click();await expect(page.locator('article.detail')).toHaveCount(0);
  });

  await test.step('chat list scopes, selected conversation, multiline send and restoration',async()=>{
   await section(page,'Chats',size.width);const first=page.getByRole('button',{name:/Open conversation with Christopher Lang/});await expect(first).toBeVisible();
   if(compact){const card=await box(first);near(card.x,6);near(card.y,39);near(card.width,150);near(card.height,128);}
   if(desktop){await expect(page.locator('.conversation')).toBeHidden();near((await box(first)).height,111.6);await expect(page.getByRole('tab',{name:/Default/})).toBeVisible();}
   await screenshot(page,'chats-list',size.width);
   if(desktop){await page.getByRole('tab',{name:/Sub Community X/}).click();await expect(page.getByRole('button',{name:/Open conversation with Friday Makers/})).toBeVisible();await expect(first).toHaveCount(0);await page.getByRole('tab',{name:/Public profile/}).click();await expect(page.getByRole('button',{name:/Open conversation with Sofia Martins/})).toBeVisible();await page.getByRole('tab',{name:/Default/}).click();}
   await first.click();const conversation=page.getByRole('region',{name:'Conversation with Christopher Lang',exact:true});await expect(conversation).toBeVisible();
   if(desktop)await detailShell(page,size.width);if(compact){await page.setViewportSize({width:162,height:197});await expect(page.getByRole('textbox',{name:'Message',exact:true})).toBeVisible();}
   const input=page.getByRole('textbox',{name:'Message',exact:true}),text=`Artboard ${size.width}: hello.\nI’ll bring the tea.`;
   await input.fill(`Artboard ${size.width}: hello.`);await input.press('Shift+Enter');await input.pressSequentially('I’ll bring the tea.');await expect(input).toHaveValue(text);await expect(page.getByRole('log',{name:'Messages'}).getByText(`Artboard ${size.width}: hello.`,{exact:true})).toHaveCount(0);await input.press('Enter');
   const sent=page.getByRole('log',{name:'Messages'}).locator('.bubble p').filter({hasText:`Artboard ${size.width}: hello.`});await expect(sent).toHaveText(text);await expect(input).toHaveValue('');
   await screenshot(page,'chats-detail',size.width);await page.reload();await expect(page.getByRole('log',{name:'Messages'}).locator('.bubble p').filter({hasText:`Artboard ${size.width}: hello.`})).toHaveText(text);
   if(size.width===390){await page.getByLabel('Choose a local attachment',{exact:true}).setInputFiles({name:'meetup-note.txt',mimeType:'text/plain',buffer:Buffer.from('Local demonstration attachment')});await expect(page.getByText('File contents stay on your device.',{exact:true})).toBeVisible();await page.getByRole('button',{name:'Send',exact:true}).click();await expect(page.getByRole('log',{name:'Messages'}).getByText('Local attachment: meetup-note.txt (file contents are not uploaded)',{exact:true})).toBeVisible();}
   await page.getByRole('button',{name:'Back to chats',exact:true}).click();await expect(page.getByRole('region',{name:'Conversation with Christopher Lang',exact:true})).toHaveCount(0);await expect(page.getByRole('button',{name:/Open conversation with Christopher Lang/})).toBeVisible();
  });
  await healthy(page);expect(errors).toEqual([]);
 });
}
