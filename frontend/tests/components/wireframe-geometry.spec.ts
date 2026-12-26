import {test,expect,type Locator,type Page} from '@playwright/test';
import {preview,healthy} from '../helpers';
import {earlierLook,inNewLook} from '../refined';
// Reference geometry is asserted after mounting, without entrance animation offsets.
test.use({reducedMotion:'reduce'});
async function screenshot(page:Page,name:string){await page.screenshot({path:`test-results/geometry/${name}.png`});}
async function geometry(locator:Locator,expected:Partial<{x:number;y:number;width:number;height:number}>,tolerance=1.5){
 await expect(locator).toBeAttached();
 await expect.poll(async()=>{const box=await locator.boundingBox();return box&&Object.entries(expected).every(([key,value])=>Math.abs(box[key as keyof typeof box]-value!)<=tolerance);},{message:`Expected reference geometry ${JSON.stringify(expected)}`}).toBe(true);
}
test.describe(()=>{
earlierLook(test,'places of the earlier page\'s circles, code, portrait and buttons; the refined page is measured in components/refined-share.spec.ts "my code, the name, the meeting place and the two buttons, nothing without a function"');
test('share mobile preserves edge-crossing circles, QR, portrait and actions',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ShareProfile');
 await geometry(page.locator('.share-profile'),{x:0,y:0,width:390,height:812});
 await geometry(page.locator('.top-circle'),{x:-98.5,y:-98,width:587,height:587});
 // The bottom circle shows only while requests are pending (the demo has three).
 await geometry(page.locator('.bottom-circle'),{x:-98.5,y:738,width:587,height:587});
 // One column (docs/specs/invite-links.md): the QR code and photo share the height that is left.
 await geometry(page.locator('.qr-card'),{x:84,y:98.6,width:221.8,height:221.8});
 await geometry(page.getByRole('button',{name:'Share profile link',exact:true}),{y:333.5,height:40});
 await geometry(page.locator('.portrait-wrap'),{x:118.4,y:389.5,width:153.3,height:153.3});
 await geometry(page.locator('h1'),{y:550.8});await geometry(page.locator('.contact-methods'),{y:591.8});
 await geometry(page.getByRole('button',{name:'Select what to share',exact:true}),{y:649.8});
 await expect(page.locator('.profile-link')).toHaveCount(0);
 await screenshot(page,'share-phone-390x812');
});
});
test('share mobile shows a QR code that opens your profile',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ShareProfile');
 await expect(page.getByRole('img',{name:/QR code opening/})).toBeVisible();await healthy(page);
});
test('profile mobile preserves clipped circle and original portrait/name/action baselines',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ProfileHeader');
 await geometry(page.locator('.header-circle'),{x:-98.5,y:-420,width:587,height:587});
 if(await inNewLook(page)){
  // `PhPerson`: a 156px portrait, a larger name, a 200px wide Message between two round buttons.
  await geometry(page.locator('.portrait'),{x:117,y:82,width:156,height:156});
  await geometry(page.locator('h1'),{y:252,height:40});await geometry(page.locator('.lives-in'),{y:298});
  await geometry(page.locator('.refined-actions .main-button'),{x:95,y:340.4,width:200,height:60});
  await expect(page.locator('.banner')).toHaveCount(0);await screenshot(page,'profile-phone-390x812');return;
 }
 await geometry(page.locator('.portrait'),{x:110,y:82,width:170,height:170});
 await geometry(page.locator('h1'),{y:265,height:31});
 // Unified profile: "Lives in …" sits under the name, then the bio and the actions
 // (a wide Message with labelled Follow and connection buttons, 56px tall).
 await geometry(page.locator('.lives-in'),{y:302});await geometry(page.locator('.description'),{y:332,width:245});
 await geometry(page.locator('.actions'),{y:365,height:56});await geometry(page.locator('.profile-header'),{height:446});
 await expect(page.locator('.banner')).toHaveCount(0);await screenshot(page,'profile-phone-390x812');
});
test('contact form mobile preserves the photo, platform row, field stack, map and bottom save action',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ContactForm');
 await geometry(page.locator('.top-circle'),{x:-98.5,y:-424,width:587,height:587});
 await geometry(page.locator('.photo-circle'),{x:110,y:93,width:170,height:170});
 await geometry(page.getByRole('group',{name:'Linked accounts'}),{x:31,y:294,width:328,height:46});
 await geometry(page.getByLabel('Name',{exact:true}),{x:31,y:348,width:328,height:46});
 if(!await inNewLook(page))await geometry(page.locator('.place-picker'),{x:31,y:402,width:328});
 // "Where did you meet?" starts as one compact button (no map, no location request).
 await geometry(page.getByRole('button',{name:/Add where you met/}),{x:31,width:328,...(await inNewLook(page)?{height:52}:{y:402,height:46})});
 await expect(page.locator('.place-picker .map-preview, .place-picker .place-map')).toHaveCount(0);
 await geometry(page.getByRole('button',{name:'Save contact',exact:true}),{x:108,y:761,width:174,height:40});
 await expect(page.getByText('Capture a photo',{exact:false})).toBeVisible();await screenshot(page,'contact-phone-390x812');
});
test('add contact route keeps the camera area, search and manual entry placement',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await page.goto('/add_contact');
 await expect(page.getByRole('heading',{name:'Tap via NFC or scan QR code'})).toBeVisible();
 await geometry(page.locator('.scanner'),{x:0,y:0,width:390,height:812});
 // Phones: full-screen task mode (no tab bar), the 812 frame's 489px camera area.
 await geometry(page.locator('.camera-area'),{x:0,y:0,width:390,height:489});
 await geometry(page.locator('.manual-entry'),{x:-98.5,y:720,width:587,height:587});
 await geometry(page.getByRole('textbox',{name:'Search SocialHub username'}),{x:31,y:559,width:328,height:46});
 await expect(page.getByRole('button',{name:'Add a contact manually',exact:true})).toBeVisible();await healthy(page);await screenshot(page,'scanner-phone-390x812');
});
test('share preferences keep their functional decisions',async({page})=>{
 await preview(page,'ShareProfile');await expect(page.getByRole('img',{name:/QR code opening/})).toBeVisible();
 // The demo's presets and channels are not part of the refined page: it offers nothing of them.
 if(await inNewLook(page)){await expect(page.getByRole('button',{name:'Select what to share',exact:true})).toHaveCount(0);await expect(page.getByRole('button',{name:/^Show (Phone|Email|Signal|Instagram|WhatsApp)$/})).toHaveCount(0);return;}
 await page.getByRole('button',{name:'Select what to share',exact:true}).click();
 const settings=page.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByRole('button',{name:'Keep in touch',exact:true}).click();
 await expect(settings.getByRole('checkbox',{name:'Email',exact:true})).toBeChecked();await settings.getByRole('button',{name:'Done',exact:true}).click();await expect(settings).toHaveCount(0);
});
test('the people who say you\'ve met lead to the requests',async({page})=>{
 await preview(page,'ShareProfile');
 const circle=page.getByRole('button',{name:'3 people say you’ve met',exact:true});await expect(circle).toBeVisible();await circle.click();await expect(circle).toHaveCount(0);
});
test('desktop profile retains the oversized clipped ellipse and overlapping portrait',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await preview(page,'ProfileHeader');
 await geometry(page.locator('.header-circle'),{y:-1223,width:1967,height:1566});
 if(await inNewLook(page)){
  await geometry(page.locator('.portrait'),{y:269,width:156,height:156});await geometry(page.locator('h1'),{y:439,height:40});
  await geometry(page.locator('.lives-in'),{y:485});await geometry(page.locator('.refined-actions .main-button'),{x:620,y:527.4,width:200,height:60});
 }else{
  await geometry(page.locator('.portrait'),{y:269,width:170,height:170});
  await geometry(page.locator('h1'),{y:457});await geometry(page.locator('.lives-in'),{y:494});await geometry(page.locator('.description'),{y:524});await geometry(page.locator('.actions'),{y:552,height:56});
 }
 const arc=await page.locator('.header-circle').boundingBox();expect(arc!.x).toBeLessThan(0);expect(arc!.x+arc!.width).toBeGreaterThan(1440);await healthy(page);await screenshot(page,'profile-laptop');
});
test.describe(()=>{
earlierLook(test,'the earlier page\'s side panel and ellipse; the refined page covers the window, measured in components/refined-share.spec.ts "on the app\'s page the share screen covers the window and closes"');
test('desktop share retains the right panel and ellipse extending beyond panel edges',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await page.goto('/people');await page.getByRole('button',{name:'Share your profile',exact:true}).click();
// The pane keeps one 14 px gap to the top, right and bottom edges (owner request 30 Nov 2026).
 const pane=page.getByRole('region',{name:'Share your profile',exact:true});await expect(pane).toBeVisible();await geometry(pane,{x:430,y:14,width:996,height:872});
 const panel=await page.locator('.share-profile').boundingBox(),arc=await page.locator('.top-circle').boundingBox();
 expect(arc!.width).toBeCloseTo(1967,0);expect(arc!.height).toBe(1566);expect(arc!.x).toBeLessThan(panel!.x);expect(arc!.x+arc!.width).toBeGreaterThan(panel!.x+panel!.width);expect(arc!.y).toBeCloseTo(panel!.y-1101,0);expect(arc!.y+arc!.height).toBeGreaterThan(panel!.y);
 await expect(page.locator('.qr-card')).toBeVisible();await healthy(page);await screenshot(page,'share-laptop-panel');
});
});
test('profile page preserves header origin in bare preview and app route',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});
 await preview(page,'pages/ProfilePage');const refined=await inNewLook(page);
 await geometry(page.locator('.profile-header .portrait'),refined?{y:118,width:156,height:156}:{y:82,width:170,height:170});
 await geometry(page.getByRole('button',{name:'Back to people',exact:true}),{y:19});
 // App route: the detail pane opens below the 80px global top bar, which stays visible.
 // Refined (`PhPerson`): the page starts at the window's top edge, so both stand the same.
 await page.goto('/people?person=amina');await geometry(page.locator('.profile-header .portrait'),refined?{y:118,width:156,height:156}:{y:162,width:170,height:170});
 await geometry(page.locator('.profile-header h1'),{y:refined?288:345});await geometry(page.locator(refined?'.refined-actions .main-button':'.profile-header .actions'),refined?{y:376.4,height:60}:{y:445,height:56});
 await healthy(page);await screenshot(page,'profile-route-phone-390x812');
});
// Refined: the boards' 16px margin; the first card of `R2EventsD` and `R2Spaces` stands at 288.
// City + distance replaces the former two-line relationship heading (2.9px shorter).
for(const screen of [
 // Posts: the inline composer (a666093a) and the compact "Your latest post" row (fe012a23)
 // sit above the two-line group heading, so the first other person's card starts lower.
 // People starts with the "Shown around …" line, its pull hint (first two visits) and the "In town now" kicker (docs/specs/people-location.md).
 {route:'people',selector:'.people-grid .profile-card',box:{x:15,y:232,width:174,height:174},refined:{selector:'.people-grid .profile-card',box:{x:16,y:216.2,width:173,height:173}}},
 {route:'posts',selector:'.post-card',box:{x:14,y:416.9,width:362},refined:{selector:'.post-card',box:{x:16,y:420.4,width:358}}},
 // The joined demo event leads under its one-line "My upcoming events" heading.
 {route:'events',selector:'.gathering',box:{x:14,y:333,width:362,height:130},refined:{selector:'.item-card',box:{x:16,y:288,width:358,height:306}}},
 {route:'spaces',selector:'.gathering',box:{x:14,y:351.4,width:362,height:130},refined:{selector:'.item-card',box:{x:16,y:288,width:358,height:306}}},
 {route:'chats',selector:'.chat-item',box:{x:14,y:163,width:362,height:93},refined:{selector:'.chat-item',box:{x:16,y:142,width:358,height:87.1}}}
])test(`${screen.route} phone retains its first-card reference position`,async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await page.goto(`/${screen.route}`);
 // People: the demo's request cards sit above the grid (docs/specs/invite-links.md); the reference is the grid without them.
 if(screen.route==='people'){
  // One stack (docs/specs/message-requests.md "One request stack"): the demo message request first, then the three "says you've met".
  await page.getByRole('button',{name:'Decline message request from spokeandsteel.cc',exact:true}).click();
  for(const name of ['Amina','Sofia','Ellie']){await page.getByRole('button',{name:`Reject ${name}`,exact:true}).click();}await expect(page.getByTestId('request-card')).toHaveCount(0);
  // The last reject is stored once the card has left (its follow-up says so); reloading earlier raced it.
  await expect(page.getByRole('group',{name:'Block or report Ellie'})).toBeVisible();await page.reload();await expect(page.getByTestId('request-card')).toHaveCount(0);await expect(page.getByTestId('message-request-card')).toHaveCount(0);}
 const {selector,box}=await inNewLook(page)?screen.refined:screen;
 await geometry(page.locator(selector).first(),box);await healthy(page);await screenshot(page,`${screen.route}-phone-390x812`);
});
test('desktop profile route retains People master list and original right-panel geometry',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await page.goto('/people?person=amina');
 // Refined (`MacPersonOpen`): a 400px list and 16px to the window's edges.
 const refined=await inNewLook(page);
 await geometry(page.locator('.profile-pane'),refined?{x:400,y:16,width:1024,height:868}:{x:430,y:14,width:996,height:872});
 await expect(page.locator('#main-content').getByRole('heading',{name:refined?'New people nearby Berlin':'Berlin',exact:true}).first()).toBeVisible();
 await expect(page.locator('#main-content .people-grid .profile-card').first()).toBeVisible();
 await geometry(page.locator('.profile-header .portrait'),refined?{x:826,y:147,width:172,height:172}:{x:843,y:283,width:170,height:170});
 if(refined)await geometry(page.locator('.refined-actions .main-button'),{x:812,y:421.4,width:200,height:60});
 else{await geometry(page.locator('.profile-header h1'),{y:471});await geometry(page.locator('.profile-header .actions'),{y:567,height:56});}
 const pane=await page.locator('.profile-pane').boundingBox(),ellipse=await page.locator('.header-circle').boundingBox();
 const borderTop=await page.locator('.profile-pane').evaluate(element=>element.clientTop);
 expect(ellipse!.y).toBeCloseTo(pane!.y+borderTop-(refined?1150:1223),0);expect(ellipse!.x).toBeLessThan(pane!.x);expect(ellipse!.x+ellipse!.width).toBeGreaterThan(pane!.x+pane!.width);
 await healthy(page);await screenshot(page,'profile-route-laptop-panel');
});
