import {test,expect,type Page} from '@playwright/test';
import {healthy} from '../helpers';
import {MEDIA_OFF} from '../media';
import {openSettings} from '../settings';

async function toggleMenu(page:Page){
 await page.locator('button:is([aria-label="Open settings"],[aria-label="Open menu"]):visible').first().click();
}
async function menuGlyphs(page:Page){
 const accent=await page.locator('html').evaluate(element=>getComputedStyle(element).getPropertyValue('--accent').trim());
 const colour=`rgb(${[1,3,5].map(offset=>parseInt(accent.slice(offset,offset+2),16)).join(', ')})`;
 // The trailing glyphs (⌕ ↗) sit in Settings → About.
 await openSettings(page,'About');
 const glyphs=page.locator('.settings-page .menu-item > span');await expect(glyphs).toHaveCount(MEDIA_OFF ? 3 : 4);
 await expect(page.getByRole('link', {name:/Watch UI walkthroughs/})).toHaveCount(MEDIA_OFF ? 0 : 1);
 for(const glyph of await glyphs.all())await expect(glyph).toHaveCSS('color',colour);
 return colour;
}
async function menu(page:Page){await toggleMenu(page);await menuGlyphs(page);await openSettings(page,'Appearance');await expect(page.getByRole('combobox',{name:'Appearance',exact:true})).toBeVisible();}
const effective=(page:Page,value:string)=>expect(page.locator('html')).toHaveAttribute('data-theme',value);
const choice=(page:Page,value:string)=>expect(page.locator('html')).toHaveAttribute('data-appearance',value);

test('settings appearance persists across palette, hash navigation, panes, reload and live System changes',async({page},testInfo)=>{
 const errors:string[]=[];page.on('pageerror',error=>errors.push(error.message));
 await page.emulateMedia({colorScheme:'dark',reducedMotion:'reduce'});
 await page.goto('/?palette=lagoon#people');
 await effective(page,'dark');await choice(page,'system');
 await page.emulateMedia({colorScheme:'light'});await effective(page,'light');
 await page.emulateMedia({colorScheme:'dark'});await effective(page,'dark');
 await menu(page);const selector=page.getByRole('combobox',{name:'Appearance',exact:true});
 await expect(selector.locator('option')).toHaveText(['Light','Dark','System']);
 await selector.selectOption('dark');await effective(page,'dark');await choice(page,'dark');
 expect(new URL(page.url()).searchParams.get('theme')).toBe('dark');
 await page.getByRole('combobox',{name:'Color palette',exact:true}).selectOption('orchid');
 await expect(page.locator('html')).toHaveAttribute('data-palette','orchid');await effective(page,'dark');await menuGlyphs(page);await openSettings(page,'Appearance');
 await expect.poll(()=>page.evaluate(()=>localStorage.getItem('socialhub-appearance'))).toBe('dark');
 expect(new URL(page.url()).hash).toBe('#people');
 await healthy(page);await page.screenshot({path:testInfo.outputPath('settings-orchid-dark.png')});
 await toggleMenu(page);
 await page.getByRole('navigation',{name:'Main navigation',exact:true}).getByRole('link',{name:'Posts',exact:true}).click();
 await expect(page.locator('.section-stack')).toHaveAttribute('data-section','posts');
 expect(new URL(page.url()).searchParams.get('theme')).toBe('dark');
 await page.locator('.post-card .author').first().click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});await expect(pane).toBeVisible();
 const panel=new URL(page.url()).searchParams.get('panel');expect(panel).toMatch(/^profile:/);
 await page.reload();await expect(pane).toBeVisible();await effective(page,'dark');
 expect(new URL(page.url()).hash).toBe('#posts');expect(new URL(page.url()).searchParams.get('panel')).toBe(panel);
 expect(new URL(page.url()).searchParams.get('palette')).toBe('orchid');
 await page.screenshot({path:testInfo.outputPath('profile-pane-orchid-dark.png')});
 if(page.viewportSize()!.width>=900){
  await menu(page);await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('system');
  await choice(page,'system');expect(new URL(page.url()).searchParams.get('panel')).toBe(panel);expect(new URL(page.url()).hash).toBe('#posts');await expect(pane).toBeVisible();
 }else{
  await pane.getByRole('button',{name:'Back to posts',exact:true}).click();
  await menu(page);await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('system');await choice(page,'system');
 }
 await page.emulateMedia({colorScheme:'light'});await effective(page,'light');await choice(page,'system');
 await page.emulateMedia({colorScheme:'dark'});await effective(page,'dark');await choice(page,'system');
 // A cold URL without an explicit appearance restores the preference rather than forcing Light.
 await page.goto('/?palette=orchid#events');await effective(page,'dark');await choice(page,'system');
 await page.emulateMedia({colorScheme:'light'});await effective(page,'light');
 await page.emulateMedia({colorScheme:'dark'});await effective(page,'dark');
 await menu(page);await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('light');await effective(page,'light');
 await page.reload();await effective(page,'light');await choice(page,'light');expect(new URL(page.url()).hash).toBe('#events');
 expect(new URL(page.url()).searchParams.get('palette')).toBe('orchid');
 expect(await page.evaluate(()=>localStorage.getItem('socialhub-appearance'))).toBe('light');
 await menu(page);const glyphColour=await menuGlyphs(page);await page.locator('.menu-item').filter({hasText:'Search this section'}).click();const closeSearch=page.getByRole('button',{name:'Close search',exact:true});await expect(closeSearch).toHaveCSS('color',glyphColour);await closeSearch.click();
 await healthy(page);expect(errors).toEqual([]);
});

test('Watch appearance settings preserve pure black and palette-coloured controls',async({page},testInfo)=>{
 test.skip(testInfo.project.name!=='phone','Explicit Watch viewport runs once.');
 await page.setViewportSize({width:162,height:197});await page.emulateMedia({colorScheme:'light',reducedMotion:'reduce'});
 await page.goto('/?palette=terracotta#people');
 const openWatchMenu=async()=>{await page.getByRole('button',{name:'Switch section',exact:true}).click();const more=page.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('button',{name:'More',exact:true});await more.scrollIntoViewIfNeeded();await more.click();await openSettings(page,'Appearance');};
 await openWatchMenu();await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('dark');await effective(page,'dark');
 const palette=page.getByRole('combobox',{name:'Color palette',exact:true});await palette.scrollIntoViewIfNeeded();await palette.selectOption('lagoon');
 await expect(page.locator('html')).toHaveAttribute('data-palette','lagoon');await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await page.reload();await effective(page,'dark');await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await openWatchMenu();await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('system');await choice(page,'system');
 await page.emulateMedia({colorScheme:'dark'});await effective(page,'dark');await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await page.emulateMedia({colorScheme:'light'});await effective(page,'light');await expect(page.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');
 await page.reload();await page.getByRole('button',{name:'Switch section',exact:true}).click();await page.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('link',{name:'Posts',exact:true}).click();
 await expect(page.locator('.section-stack')).toHaveAttribute('data-section','posts');expect(new URL(page.url()).searchParams.get('theme')).toBe('system');expect(new URL(page.url()).searchParams.get('palette')).toBe('lagoon');
 await healthy(page);await page.screenshot({path:testInfo.outputPath('watch-lagoon-system.png')});
});


test('browser history restores appearance and the selected pane together after settings changes',async({page})=>{
 await page.emulateMedia({colorScheme:'dark',reducedMotion:'reduce'});
 await page.goto('/?palette=orchid&theme=dark#posts');await effective(page,'dark');
 await page.locator('.post-card .author').first().click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});await expect(pane).toBeVisible();
 const selected=new URL(page.url()).searchParams.get('panel');expect(selected).toMatch(/^profile:/);
 await pane.getByRole('button',{name:'Back to posts',exact:true}).click();await expect(pane).toBeHidden();
 await menu(page);await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('light');await effective(page,'light');await choice(page,'light');await toggleMenu(page);
 await expect.poll(()=>new URL(page.url()).searchParams.get('theme')).toBe('light');
 await page.goBack();await expect(pane).toBeVisible();await effective(page,'dark');await choice(page,'dark');
 expect(new URL(page.url()).searchParams.get('panel')).toBe(selected);expect(new URL(page.url()).hash).toBe('#posts');await expect(page.locator('html')).toHaveAttribute('data-palette','orchid');
 await page.goForward();await expect(pane).toBeHidden();await effective(page,'light');await choice(page,'light');expect(new URL(page.url()).searchParams.has('panel')).toBe(false);
 await page.goBack();await expect(pane).toBeVisible();await effective(page,'dark');await page.reload();await expect(pane).toBeVisible();await effective(page,'dark');await choice(page,'dark');expect(new URL(page.url()).searchParams.get('panel')).toBe(selected);
 await pane.getByRole('button',{name:'Back to posts',exact:true}).click();await expect(pane).toBeHidden();await menu(page);await page.getByRole('combobox',{name:'Appearance',exact:true}).selectOption('system');await choice(page,'system');await toggleMenu(page);
 await page.goBack();await expect(pane).toBeVisible();await choice(page,'dark');await effective(page,'dark');
 await page.goForward();await expect(pane).toBeHidden();await choice(page,'system');await page.emulateMedia({colorScheme:'light'});await effective(page,'light');expect(new URL(page.url()).hash).toBe('#posts');await expect(page.locator('html')).toHaveAttribute('data-palette','orchid');await healthy(page);
});
