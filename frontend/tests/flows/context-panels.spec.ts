import { closeEventRsvp } from "../event-rsvp";
import {test,expect} from '@playwright/test';
import {inNewLook} from '../refined';
test('entity details replace the persistent pane and return to their underlying section',async({page})=>{
 const desktop=page.viewportSize()!.width>=900;
 await page.goto('/#people');await page.getByRole('button',{name:"View Marco's profile",exact:true}).first().click();
 const pane=page.locator('#context-pane');await expect(pane.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();
 await pane.getByRole('button',{name:'Message',exact:true}).click();await expect(pane.getByRole('region',{name:'Conversation with Marco',exact:true})).toBeVisible();
 await pane.getByRole('textbox',{name:'Message',exact:true}).fill('Let’s meet at the workshop.');await pane.getByRole('textbox',{name:'Message',exact:true}).press('Enter');await expect(pane.getByRole('log',{name:'Messages',exact:true}).getByText('Let’s meet at the workshop.',{exact:true})).toBeVisible();
 // The chat was opened from Marco's profile, so Back returns there (real history), then to People.
 if(!desktop){await pane.getByRole('button',{name:'Back to Marco',exact:true}).click();await expect(pane.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);}
 await page.getByRole('navigation',{name:'Main navigation',exact:true}).getByRole('link',{name:'Events',exact:true}).click();
 if(desktop)await expect(pane.getByRole('textbox',{name:'Message',exact:true})).toBeVisible();
 await page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).first().click();await expect(pane.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();
 const refined=await inNewLook(page),going=pane.getByRole('button',{name:refined?'Going':'Going · Leave event',exact:true});
 await pane.getByRole('button',{name:'Join event',exact:true}).click();await expect(going).toHaveAttribute('aria-pressed','true');
 await closeEventRsvp(page);
 await (refined?pane.getByTestId('event-space-card').first().getByRole('button',{name:'View xHain Hack & Makespace',exact:true}):pane.locator('.venue').getByRole('button')).click();await expect(pane.getByRole('heading',{name:'xHain Hack & Makespace',exact:true})).toBeVisible();await expect(page).toHaveURL(/#events$/);
 await page.goBack();await expect(pane.getByRole('heading',{name:'Neurodivergent Crafting Night',exact:true})).toBeVisible();await expect(going).toBeVisible();
 await closeEventRsvp(page);
 // Back follows the real history: on phones the event came from the Events list; on desktop it
 // replaced the open chat, so Back returns to that chat.
 if(desktop){await pane.getByRole('button',{name:'Back to Chat',exact:true}).click();await expect(pane.getByRole('region',{name:'Conversation with Marco',exact:true})).toBeVisible();}
 else{await pane.getByRole('button',{name:'Back to Events',exact:true}).click();await expect(pane).toHaveCount(0);}
 await expect(page.locator('.section-stack')).toHaveAttribute('data-section','events');
 expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);
});
test('long chat logs fade at their own scrolling edges while the composer stays usable',async({page})=>{
 await page.goto('/#chats');await page.getByRole('button',{name:/Open conversation with Christopher/}).first().click();
 const pane=page.locator('#context-pane'),input=pane.getByRole('textbox',{name:'Message',exact:true}),log=pane.getByRole('log',{name:'Messages',exact:true});
 for(let index=0;index<12;index++){await input.fill(`A longer conversation message ${index+1}.`);await input.press('Enter');}
 await expect.poll(()=>log.evaluate(el=>el.scrollHeight-el.clientHeight)).toBeGreaterThan(200);
 await log.evaluate(el=>el.scrollTop=(el.scrollHeight-el.clientHeight)/2);
 const top=page.locator('[data-scroll-owner="chat-messages"][data-scroll-edge="top"]'),bottom=page.locator('[data-scroll-owner="chat-messages"][data-scroll-edge="bottom"]');
 await expect(top).toHaveCSS('opacity','1');await expect(bottom).toHaveCSS('opacity','1');
 const rect=await log.boundingBox(),a=await top.boundingBox(),b=await bottom.boundingBox();expect(Math.abs(a!.y-rect!.y)).toBeLessThan(1);expect(Math.abs(b!.y+b!.height-rect!.y-rect!.height)).toBeLessThan(1);
 await input.fill('The composer remains outside the fade.');await input.press('Enter');await expect(log.getByText('The composer remains outside the fade.',{exact:true})).toBeVisible();await expect(input).toBeInViewport();
});
test('compact profile control retains the current section and opens your own pane',async({page},info)=>{
 test.skip(info.project.name!=='phone','Explicit compact viewport runs once.');await page.setViewportSize({width:162,height:613});await page.goto('/#chats');
 await page.getByRole('button',{name:'Switch section',exact:true}).click();await page.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('link',{name:'Profile',exact:true}).click();
 const pane=page.locator('#context-pane');await expect(pane.getByRole('tab',{name:'About me',exact:true})).toBeVisible();await expect(page.locator('.section-stack')).toHaveAttribute('data-section','chats');await expect(page).toHaveURL(/#chats$/);
 await pane.getByRole('button',{name:'Back to chats',exact:true}).click();await expect(pane).toHaveCount(0);await expect(page.getByRole('button',{name:'Switch section',exact:true})).toBeVisible();
});
test('desktop pane leaves filtering and creation controls above the section navigation',async({page})=>{
 test.skip(page.viewportSize()!.width<900,'Desktop split geometry.');
 // Exercise controls independently of the optional portrait-media auto viewer.
 await page.addInitScript(()=>localStorage.setItem('socialhub-media-focus','false'));await page.goto('/#posts');
 await page.getByRole('button',{name:'Your profile',exact:true}).click();const pane=page.locator('#context-pane');await expect(pane.getByRole('tab',{name:'About me',exact:true})).toBeVisible();
 const refined=await inNewLook(page),filter=page.locator('.app-shell > .filter-fab, .app-shell > .view-pill > .filter-fab');await filter.click();
 const sheet=page.getByRole('dialog',{name:'Filter posts',exact:true});
 if(refined){await sheet.getByRole('button',{name:/^Post visibility/}).click();await sheet.locator('[data-option="public"]').click();}
 else await page.getByRole('combobox',{name:'Post visibility',exact:true}).selectOption('public');
 await expect.poll(()=>page.locator('#main-content .post-card').count()).toBeGreaterThan(0);await expect(page.locator('#main-content [data-post-action="audience"]:not([data-audience="public"])')).toHaveCount(0);
 if(refined){await sheet.getByRole('button',{name:'Done',exact:true}).click();await sheet.getByRole('button',{name:'Show results',exact:true}).click();await expect(sheet).toBeHidden();}else await filter.click();
 const nav=(await page.getByRole('navigation',{name:'Main navigation',exact:true}).boundingBox())!;
 const plus=(await pane.getByRole('button',{name:'Create post',exact:true}).boundingBox())!;
 expect(plus.y+plus.height/2).toBeCloseTo(nav.y+nav.height/2,0);
 expect(plus.x).toBeGreaterThan(nav.x+nav.width);
 await page.getByRole('button',{name:'Create post',exact:true}).click();await expect(pane.getByRole('textbox',{name:'Your post',exact:true})).toBeFocused();await expect(pane.getByRole('tab',{name:'About me',exact:true})).toBeVisible();
});
