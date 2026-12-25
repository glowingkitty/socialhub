import {test,expect} from '@playwright/test';
import {healthy} from '../helpers';
import {readShareCode} from '../qr';
import {earlierLook,inNewLook} from '../refined';
test.beforeEach(async({page},testInfo)=>{test.skip(testInfo.project.name!=='phone','Explicit responsive matrix');await page.emulateMedia({reducedMotion:'reduce'});});
test('people shows nearby circles and private profile cards',async({page})=>{
 await page.goto('/#people');await expect(page.getByRole('heading',{name:'Berlin',exact:true}).first()).toBeVisible();await expect(page.getByRole('button',{name:"View Marco's profile",exact:true})).toBeVisible();
 await healthy(page);
});
test('public profile signup saves a browser-local demo identity',async({page})=>{
 await page.goto('/dev/preview/pages/ProfilePage?chrome=0&variant=public');await page.getByRole('button',{name:'Sign up',exact:true}).click();const signup=page.getByRole('dialog',{name:'Create a demo profile'});await signup.getByLabel('Name',{exact:true}).fill('Jamie Reed');await signup.getByLabel('Email',{exact:true}).fill('jamie@example.test');await signup.getByRole('button',{name:'Create demo profile',exact:true}).click();await expect(page.getByRole('heading',{name:'Jamie Reed',exact:true})).toBeVisible();
 // Saving is sealed in the background: wait for it before leaving the page.
 await page.evaluate(()=>(window as unknown as {__shFlush:()=>Promise<void>}).__shFlush());await page.reload();await expect(page.getByRole('heading',{name:'Jamie Reed',exact:true})).toBeVisible();await healthy(page);
});
test('share presets persist the chosen alias, channels and generated link',async({page})=>{
 await page.goto('/dev/preview/ShareProfile?chrome=0');await expect(page.locator('.qr')).toBeVisible();
 // The demo's presets are not part of the refined page: your own name, a code for it, and no contact methods on show.
 if(await inNewLook(page)){
  await expect(page.getByRole('heading',{name:'Alex',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Select what to share',exact:true})).toHaveCount(0);await expect(page.getByRole('button',{name:'Show Signal',exact:true})).toHaveCount(0);
  const code=new URL((await readShareCode(page))!);expect(code.hash).toBe('#profile');expect(code.searchParams.get('name')).toBe('Alex');
  await page.reload();expect(await readShareCode(page)).toBe(code.href);await healthy(page);return;
 }
 await page.getByRole('button',{name:'Select what to share',exact:true}).click();const settings=page.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByLabel('Profile preset',{exact:true}).selectOption('community');await settings.getByLabel('Shared display name',{exact:true}).fill('Alex Builds');await settings.getByLabel('Shared display name',{exact:true}).press('Tab');await settings.getByRole('button',{name:'Done',exact:true}).click();await expect(page.getByRole('heading',{name:'Alex Builds',exact:true})).toBeVisible();await page.reload();await expect(page.getByRole('heading',{name:'Alex Builds',exact:true})).toBeVisible();await page.getByRole('button',{name:'Select what to share',exact:true}).click();await expect(settings.getByLabel('Demo share URL')).toHaveValue(/preset=community.*name=Alex/);await settings.getByLabel('Profile preset',{exact:true}).selectOption('public');await settings.getByRole('button',{name:'Done',exact:true}).click();await expect(page.getByRole('button',{name:'Show Signal',exact:true})).toHaveCount(0);await healthy(page);
});
test('utility controls depend on their container width and profile transitions run both ways',async({page})=>{
 await page.setViewportSize({width:1512,height:982});await page.emulateMedia({reducedMotion:'no-preference'});
 await page.goto('/people');await expect(page.getByRole('button',{name:'Open settings',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Search this section',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Open menu',exact:true})).toBeHidden();
 await page.getByRole('button',{name:"View Marco's profile",exact:true}).first().click();await expect(page.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Open menu',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Open settings',exact:true})).toBeHidden();await expect.poll(()=>page.locator('#main-content').evaluate(node=>Math.round(node.getBoundingClientRect().width))).toBe(430);
 await page.getByRole('button',{name:'Back to people',exact:true}).click();await expect(page.getByRole('heading',{name:'Berlin',exact:true}).first()).toBeVisible();await expect.poll(()=>page.locator('#main-content').evaluate(node=>Math.round(node.getBoundingClientRect().width))).toBe(1512);await expect(page.getByRole('button',{name:'Open settings',exact:true})).toBeVisible();
 await page.setViewportSize({width:768,height:844});await expect(page.getByRole('button',{name:'Open menu',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Open settings',exact:true})).toBeHidden();await healthy(page);
});
test('compact profile preserves its source position',async({page})=>{
 await page.setViewportSize({width:162,height:613});await page.goto('/dev/preview/pages/ProfilePage?chrome=0&variant=connected');const portrait=await page.locator('.profile-header .portrait').boundingBox();expect(portrait?.width).toBeCloseTo(103,0);expect(portrait?.y).toBeCloseTo(35,0);await healthy(page);
});
test.describe(()=>{
earlierLook(test,'place and size of the earlier page\'s code at watch width; the refined page is measured in components/refined-share.spec.ts "at watch width the code fills the page and every control is reachable"');
test('compact sharing preserves the code\'s source position',async({page})=>{
 await page.setViewportSize({width:162,height:613});
 await page.goto('/dev/preview/ShareProfile?chrome=0');await expect(page.locator('.qr')).toBeVisible();const qr=await page.locator('.qr-card').boundingBox();expect(qr?.y).toBeCloseTo(57,0);expect(qr?.width).toBeCloseTo(162,0);
});
});
test('compact sharing keeps its controls reachable',async({page})=>{
 await page.setViewportSize({width:162,height:613});await page.goto('/dev/preview/ShareProfile?chrome=0');await expect(page.locator('.qr')).toBeVisible();
 if(await inNewLook(page)){
  for(const button of await page.getByRole('region',{name:'Share profile'}).getByRole('button').all()){await button.scrollIntoViewIfNeeded();await expect(button).toBeInViewport({ratio:1});}
  await page.getByRole('button',{name:'Add someone without scanning',exact:true}).click();const sheet=page.getByRole('dialog',{name:'Add someone',exact:true});await expect(sheet).toBeVisible();await expect.poll(()=>sheet.evaluate(el=>[el,...el.querySelectorAll('*')].filter(part=>part.getBoundingClientRect().right>innerWidth+1).map(part=>part.className))).toEqual([]);
  // The sheet ends on a fraction of a pixel.
  for(const button of await sheet.getByRole('button').all()){await button.scrollIntoViewIfNeeded();await expect(button).toBeInViewport({ratio:.99});}
  await healthy(page);return;
 }
 await page.getByRole('button',{name:'Select what to share',exact:true}).click();const settings=page.getByRole('dialog',{name:'Select what to share',exact:true});await expect(settings).toBeVisible();await expect.poll(()=>settings.evaluate(el=>el.scrollWidth<=el.clientWidth+1)).toBe(true);await settings.getByRole('combobox',{name:'Profile preset',exact:true}).selectOption('community');for(const channel of ['Phone','Email','Signal','Instagram','WhatsApp']){const option=settings.getByRole('checkbox',{name:channel,exact:true});await option.scrollIntoViewIfNeeded();await expect(option).toBeInViewport();await option.check();}await settings.getByRole('button',{name:'Done',exact:true}).click();await expect(settings).toHaveCount(0);await healthy(page);
});
