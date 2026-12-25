import {test,expect,type Page,type Locator} from '@playwright/test';
import {healthy} from '../helpers';
import {CARDS,POPULATION,choiceControl,choose,closeSettings,expectChoice,openSettings} from '../settings';
import {inNewLook} from '../refined';

const generated='[data-person-id^="example-person-"]';
async function openMenu(page:Page){
 if(page.viewportSize()!.width<=260){
  await page.getByRole('button',{name:'Switch section',exact:true}).click();
  await page.getByRole('button',{name:'More',exact:true}).click();
 }
 await openSettings(page,'About');
 await expect(await choiceControl(page,POPULATION)).toBeVisible();
}
async function closeMenu(page:Page){
 if(await inNewLook(page))return closeSettings(page);
 await page.getByRole('button',{name:'Close settings',exact:true}).click();
 await expect(page.locator('.menu')).toHaveCount(0);
}
async function inViewport(control:Locator){await control.scrollIntoViewIfNeeded();await expect(control).toBeInViewport();}

test('keyboard settings persist and a smaller population keeps an edited sample profile',async({page},info)=>{
 await page.goto('/#people');await expect(page.locator(generated)).toHaveCount(72);
 await openMenu(page);
 await choose(page,POPULATION,'180','keyboard');
 await expectChoice(page,POPULATION,'180','180 people');await expect(page.locator(generated)).toHaveCount(180);
 await openSettings(page,'Appearance');
 await choose(page,CARDS,'portrait','keyboard');
 await expectChoice(page,CARDS,'portrait','Full portrait');await expect(page.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
 await page.screenshot({path:`test-results/settings/settings-${info.project.name}.png`});await closeMenu(page);
 // This identity sits beyond the smaller sample. Its follow edit must survive
 // lowering the pool, as well as a cold reload of the page.
 await page.locator('[data-person-id="example-person-180"] button').click();
 const pane=page.locator('#context-pane');await pane.getByRole('button',{name:'Following',exact:true}).click();
 await expect(pane.getByRole('button',{name:'Follow',exact:true})).toHaveAttribute('aria-pressed','false');
 await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);
 await openMenu(page);await choose(page,POPULATION,'24');await expectChoice(page,POPULATION,'24','24 people');
 await expect(page.locator(generated)).toHaveCount(25);
 await expect(page.locator('[data-person-id="example-person-180"]')).toHaveCount(1);
 await expect.poll(()=>page.evaluate(()=>JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1')||'{}').people?.find((person:{id:string})=>person.id==='example-person-180')?.following)).toBe(false);
 await page.reload();await expect(page.locator(generated)).toHaveCount(25);
 await expect(page.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
 await openMenu(page);await expectChoice(page,POPULATION,'24','24 people');await openSettings(page,'Appearance');await expectChoice(page,CARDS,'portrait','Full portrait');await openSettings(page,'About');
 await choose(page,POPULATION,'180');await expect(page.locator(generated)).toHaveCount(180);
 await openSettings(page,'Appearance');await choose(page,CARDS,'background');await expect(page.locator('.people-list .portrait-reveal')).toHaveCount(0);await closeMenu(page);
 await page.locator('[data-person-id="example-person-180"] button').click();
 await expect(pane.getByRole('button',{name:'Follow',exact:true})).toHaveAttribute('aria-pressed','false');
 await healthy(page);
});

test('touch can reach and change both native settings',async({browser},info)=>{
 const context=await browser.newContext({baseURL:'http://127.0.0.1:5187',viewport:info.project.use.viewport,hasTouch:true,isMobile:true});
 const page=await context.newPage();await page.goto('/#people');
 await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().tap();
 const settings=page.getByRole('dialog',{name:'Settings',exact:true}),refined=await inNewLook(page);
 if(refined)await settings.getByRole('button',{name:'Legal',exact:true}).tap();
 await settings.getByRole('button',{name:'About',exact:true}).tap();
 await inViewport(await choiceControl(page,POPULATION));await choose(page,POPULATION,'24','tap');
 if(refined)await settings.getByRole('button',{name:'Back to Legal'}).tap();
 await settings.getByRole('button',{name:'Back to Settings'}).tap();await settings.getByRole('button',{name:'Appearance',exact:true}).tap();
 await inViewport(await choiceControl(page,CARDS));await choose(page,CARDS,'portrait','tap');
 await expectChoice(page,CARDS,'portrait','Full portrait');await openSettings(page,'About');await expectChoice(page,POPULATION,'24','24 people');
 await expect(page.locator(generated)).toHaveCount(24);await expect(page.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
 await healthy(page);await page.screenshot({path:`test-results/settings/settings-touch-${info.project.name}.png`});await context.close();
});

test('compact menu scrolls both settings into reach',async({page},info)=>{
 test.skip(info.project.name!=='phone','Explicit compact viewport runs once.');
 await page.setViewportSize({width:162,height:197});await page.goto('/#people');await openMenu(page);
 await inViewport(await choiceControl(page,POPULATION));await choose(page,POPULATION,'24','keyboard');await expectChoice(page,POPULATION,'24','24 people');
 await openSettings(page,'Appearance');
 await inViewport(await choiceControl(page,CARDS));await choose(page,CARDS,'portrait','keyboard');await expectChoice(page,CARDS,'portrait','Full portrait');
 await expect(page.locator(generated)).toHaveCount(24);await expect(page.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
 await healthy(page);await page.screenshot({path:'test-results/settings/settings-compact.png'});
 await closeMenu(page);await openMenu(page);
 if(await inNewLook(page)){await page.getByRole('button',{name:'Back to Legal'}).focus();await page.keyboard.press('Escape');}
 await page.getByRole('button',{name:'Back to Settings'}).focus();await page.keyboard.press('Escape');await expect(page.getByRole('button',{name:'Back to Settings'})).toHaveCount(0);
 await page.getByRole('button',{name:'Close settings',exact:true}).focus();await page.keyboard.press('Escape');await expect(page.locator('.menu')).toHaveCount(0);
});
