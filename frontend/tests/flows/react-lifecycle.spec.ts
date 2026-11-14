import {test,expect} from '@playwright/test';
import {healthy} from '../helpers';

test('resetting demo data restores the default profile tab',async({page})=>{
 const desktop=page.viewportSize()!.width>=900;
 await page.goto('/#people');
 await page.getByRole('button',{name:'Your profile',exact:true}).click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});
 const tabs=pane.getByRole('tablist',{name:'Profile sections'});
 await tabs.getByRole('tab',{name:'About me',exact:true}).click();
 await expect(tabs.getByRole('tab',{name:'About me',exact:true})).toHaveAttribute('aria-selected','true');
 // Phones give the profile the whole viewport. Desktop keeps that profile
 // mounted while the independent left-hand settings menu resets its data.
 if(!desktop){await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);}
 await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
 await page.getByRole('button',{name:'Reset example data',exact:true}).click();
 if(!desktop)await page.getByRole('button',{name:'Your profile',exact:true}).click();
 await expect(tabs.getByRole('tab',{name:'Posts',exact:true})).toHaveAttribute('aria-selected','true');
 await expect(tabs.getByRole('tab',{name:'About me',exact:true})).toHaveAttribute('aria-selected','false');
 await page.reload();
 await expect(tabs.getByRole('tab',{name:'Posts',exact:true})).toHaveAttribute('aria-selected','true');
 await healthy(page);
});
