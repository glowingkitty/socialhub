import {test,expect,type Locator,type Page} from '@playwright/test';
import {preview,healthy} from '../helpers';
// Reference geometry is asserted after mounting, without entrance animation offsets.
test.use({reducedMotion:'reduce'});
async function screenshot(page:Page,name:string){await page.screenshot({path:`test-results/geometry/${name}.png`});}
async function geometry(locator:Locator,expected:Partial<{x:number;y:number;width:number;height:number}>,tolerance=1.5){
 await expect(locator).toBeAttached();
 await expect.poll(async()=>{const box=await locator.boundingBox();return box&&Object.entries(expected).every(([key,value])=>Math.abs(box[key as keyof typeof box]-value!)<=tolerance);},{message:`Expected reference geometry ${JSON.stringify(expected)}`}).toBe(true);
}
test('share mobile preserves edge-crossing circles, QR, portrait and actions',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ShareProfile');
 await geometry(page.locator('.share-profile'),{x:0,y:0,width:390,height:812});
 await geometry(page.locator('.top-circle'),{x:-98.5,y:-98,width:587,height:587});
 await geometry(page.locator('.bottom-circle'),{x:-98.5,y:738,width:587,height:587});
 await geometry(page.locator('.qr-card'),{x:77,y:99,width:236,height:236});
 await geometry(page.locator('.portrait-wrap'),{x:110,y:397,width:170,height:170});
 await geometry(page.locator('h1'),{y:589});await geometry(page.locator('.contact-methods'),{y:630});
 await geometry(page.getByRole('button',{name:'Select what to share',exact:true}),{y:701});
 const request=await page.locator('.meeting-request').boundingBox();expect(request!.y+request!.height).toBeCloseTo(804,0);
 await expect(page.getByRole('img',{name:/QR code opening/})).toBeVisible();await healthy(page);await screenshot(page,'share-phone-390x812');
});
test('profile mobile preserves clipped circle and original portrait/name/action baselines',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await preview(page,'ProfileHeader');
 await geometry(page.locator('.header-circle'),{x:-98.5,y:-420,width:587,height:587});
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
 await geometry(page.locator('.place-picker'),{x:31,y:402,width:328});
 // "Where did you meet?" starts as one compact button (no map, no location request).
 await geometry(page.getByRole('button',{name:/Add where you met/}),{x:31,y:402,width:328,height:46});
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
test('share preferences and incoming request retain functional decisions',async({page})=>{
 await preview(page,'ShareProfile');await page.getByRole('button',{name:'Select what to share',exact:true}).click();
 const settings=page.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByRole('button',{name:'Keep in touch',exact:true}).click();
 await expect(settings.getByRole('checkbox',{name:'Email',exact:true})).toBeChecked();await settings.getByRole('button',{name:'Done',exact:true}).click();
 await page.getByRole('button',{name:/says you have met. Respond to request/}).click();const request=page.getByRole('dialog',{name:'Respond to meeting request',exact:true});
 await expect(request.getByRole('button',{name:'Accept connection',exact:true})).toBeVisible();await request.getByRole('button',{name:'Decline',exact:true}).click();
 await expect(page.getByRole('button',{name:/says you have met. Respond to request/})).toHaveCount(0);
});
test('desktop profile retains the oversized clipped ellipse and overlapping portrait',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await preview(page,'ProfileHeader');
 await geometry(page.locator('.header-circle'),{y:-1223,width:1967,height:1566});await geometry(page.locator('.portrait'),{y:269,width:170,height:170});
 await geometry(page.locator('h1'),{y:457});await geometry(page.locator('.lives-in'),{y:494});await geometry(page.locator('.description'),{y:524});await geometry(page.locator('.actions'),{y:552,height:56});
 const arc=await page.locator('.header-circle').boundingBox();expect(arc!.x).toBeLessThan(0);expect(arc!.x+arc!.width).toBeGreaterThan(1440);await healthy(page);await screenshot(page,'profile-laptop');
});
test('desktop share retains the right panel and ellipse extending beyond panel edges',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await page.goto('/people');await page.getByRole('button',{name:'Share your profile',exact:true}).click();
// The pane keeps one 14 px gap to the top, right and bottom edges (owner request 30 Nov 2026).
 const pane=page.getByRole('region',{name:'Share your profile',exact:true});await expect(pane).toBeVisible();await geometry(pane,{x:430,y:14,width:996,height:872});
 const panel=await page.locator('.share-profile').boundingBox(),arc=await page.locator('.top-circle').boundingBox();
 expect(arc!.width).toBeCloseTo(1967,0);expect(arc!.height).toBe(1566);expect(arc!.x).toBeLessThan(panel!.x);expect(arc!.x+arc!.width).toBeGreaterThan(panel!.x+panel!.width);expect(arc!.y).toBeCloseTo(panel!.y-1101,0);expect(arc!.y+arc!.height).toBeGreaterThan(panel!.y);
 await expect(page.locator('.qr-card')).toBeVisible();await healthy(page);await screenshot(page,'share-laptop-panel');
});
test('profile page preserves header origin in bare preview and app route',async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});
 await preview(page,'pages/ProfilePage');await geometry(page.locator('.profile-header .portrait'),{y:82,width:170,height:170});
 await geometry(page.getByRole('button',{name:'Back to people',exact:true}),{y:19});
 // App route: the detail pane opens below the 80px global top bar, which stays visible.
 await page.goto('/people?person=amina');await geometry(page.locator('.profile-header .portrait'),{y:162,width:170,height:170});
 await geometry(page.locator('.profile-header h1'),{y:345});await geometry(page.locator('.profile-header .actions'),{y:445,height:56});
 await healthy(page);await screenshot(page,'profile-route-phone-390x812');
});
// City + distance replaces the former two-line relationship heading (2.9px shorter).
for(const screen of [
 // People and Posts: no map above, just the two-line group heading. Events and Spaces:
 // the mini map (249px), then the heading.
 {route:'people',selector:'.people-grid .profile-card',box:{x:15,y:166.4,width:174,height:174}},
 {route:'posts',selector:'.post-card',box:{x:14,y:166.4,width:362}},
 {route:'events',selector:'.gathering',box:{x:14,y:351.4,width:362,height:130}},
 {route:'spaces',selector:'.gathering',box:{x:14,y:351.4,width:362,height:130}},
 {route:'chats',selector:'.chat-item',box:{x:14,y:163,width:362,height:93}}
])test(`${screen.route} phone retains its first-card reference position`,async({page},info)=>{
 test.skip(info.project.name!=='phone');await page.setViewportSize({width:390,height:812});await page.goto(`/${screen.route}`);
 await geometry(page.locator(screen.selector).first(),screen.box);await healthy(page);await screenshot(page,`${screen.route}-phone-390x812`);
});
test('desktop profile route retains People master list and original right-panel geometry',async({page},info)=>{
 test.skip(info.project.name!=='laptop');await page.goto('/people?person=amina');
 await geometry(page.locator('.profile-pane'),{x:430,y:14,width:996,height:872});
 await expect(page.locator('#main-content').getByRole('heading',{name:'Berlin',exact:true}).first()).toBeVisible();
 await expect(page.locator('#main-content .people-grid .profile-card').first()).toBeVisible();
 await geometry(page.locator('.profile-header .portrait'),{x:843,y:289,width:170,height:170});
 await geometry(page.locator('.profile-header h1'),{y:477});await geometry(page.locator('.profile-header .actions'),{y:573,height:56});
 const pane=await page.locator('.profile-pane').boundingBox(),ellipse=await page.locator('.header-circle').boundingBox();
 const borderTop=await page.locator('.profile-pane').evaluate(element=>element.clientTop);
 expect(ellipse!.y).toBeCloseTo(pane!.y+borderTop-1223,0);expect(ellipse!.x).toBeLessThan(pane!.x);expect(ellipse!.x+ellipse!.width).toBeGreaterThan(pane!.x+pane!.width);
 await healthy(page);await screenshot(page,'profile-route-laptop-panel');
});
