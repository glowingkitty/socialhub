import type { Page, Locator } from '@playwright/test';
import { expect, test } from '../../refined';
import {healthy} from '../../helpers';
import {closeSettings,openSettings} from '../../refined-settings';

const generated='[data-person-id^="example-person-"]';
async function openMenu(page:Page){
 if(page.viewportSize()!.width<=260){
  await page.getByRole('button',{name:'Switch section',exact:true}).click();
  await page.getByRole('button',{name:'More',exact:true}).click();
 }
 await openSettings(page,'About');
 await expect(page.getByTestId('sample-population')).toBeVisible();
}
async function inViewport(control:Locator){await control.scrollIntoViewIfNeeded();await expect(control).toBeInViewport();}

/** Sample population: a row with the current size that opens the sizes in a sheet.
 * Keyboard: Space chooses the focused size (a radio) and closes the sheet; Enter keeps the
 * current one and closes it. */
async function choosePopulation(page:Page,label:string,how:'click'|'keyboard'='click'){
 const row=page.getByTestId('sample-population');
 if(how==='keyboard'){await row.focus();await page.keyboard.press('Enter');}else await row.click();
 const sheet=page.getByRole('dialog',{name:'Sample population'});
 const option=sheet.getByRole('radio',{name:label,exact:true});
 if(how==='keyboard'){await option.focus();await page.keyboard.press(await option.isChecked()?'Enter':'Space');}else await option.click();
 await expect(sheet).toHaveCount(0);
}

/** People card style: a row with the current style that opens the two styles in a sheet. */
async function chooseStyle(page:Page,label:string,how:'click'|'keyboard'='click'){
 const row=page.getByTestId('appearance-cards');
 if(how==='keyboard'){await row.focus();await page.keyboard.press('Enter');}else await row.click();
 const sheet=page.getByRole('dialog',{name:'People card style'});
 const option=sheet.getByRole('radio',{name:label,exact:true});
 if(how==='keyboard'){await option.focus();await page.keyboard.press(await option.isChecked()?'Enter':'Space');}else await option.click();
 await expect(sheet).toHaveCount(0);
}

test('keyboard: sample size and card style apply at once and survive a reload', async ({ page }) => {
 await page.goto('/#people');await expect(page.locator(generated)).toHaveCount(72);
 await openMenu(page);
 await choosePopulation(page,'24 people','keyboard');
 await expect(page.getByTestId('sample-population')).toContainText('24 people');await expect(page.locator(generated)).toHaveCount(24);
 await openSettings(page,'Appearance');await chooseStyle(page,'Full portrait','keyboard');
 await closeSettings(page);
 await page.reload();await expect(page.locator(generated)).toHaveCount(24);
 await expect(page.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
 await openSettings(page,'Appearance');await expect(page.getByTestId('appearance-cards')).toContainText('Full portrait');
 await healthy(page);
});

test('very small window: every row scrolls into reach and Escape steps back', async ({ page }, info) => {
 test.skip(info.project.name!=='phone','The small window is set here, so once is enough.');
 await page.setViewportSize({width:162,height:197});await page.goto('/#people');await openMenu(page);
 await inViewport(page.getByTestId('sample-population'));await choosePopulation(page,'24 people','keyboard');
 await openSettings(page,'Appearance');
 await inViewport(page.getByTestId('appearance-cards'));await chooseStyle(page,'Full portrait','keyboard');
 await page.screenshot({path:'test-results/settings/refined-compact.png'});
 await closeSettings(page);await healthy(page);
});
