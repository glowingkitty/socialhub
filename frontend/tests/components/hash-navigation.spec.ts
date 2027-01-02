import {test,expect} from '@playwright/test';
import {preview,healthy} from '../helpers';
import {inNewLook} from '../refined';

test('bare bottom navigation uses canonical fragments and preserves global preferences and pane',async({page})=>{
 await preview(page,'BottomNav','events');
 await page.goto(`/dev/preview/BottomNav?chrome=0&width=${page.viewportSize()!.width}&palette=orchid&theme=dark&panel=profile%3Aamina&variant=events`);
 const nav=page.getByRole('navigation',{name:'Main navigation'});
 await expect(nav.getByRole('link')).toHaveCount(5);
 for(const section of [await inNewLook(page)?'home':'posts','people','events','communities','chats']){
  const link=nav.getByRole('link',{name:section[0].toUpperCase()+section.slice(1),exact:true});
  const url=new URL((await link.getAttribute('href'))!,page.url());
  expect(url.pathname).toBe('/');expect(url.hash).toBe(`#${section}`);
  expect(url.searchParams.get('palette')).toBe('terracotta');
  expect(url.searchParams.get('theme')).toBe('dark');expect(url.searchParams.get('panel')).toBe('profile:amina');
  expect(url.searchParams.has('chrome')).toBe(false);expect(url.searchParams.has('variant')).toBe(false);
 }
 await expect(nav.getByRole('link',{name:'Events',exact:true})).toHaveAttribute('aria-current','page');await healthy(page);
});

test('compact navigation opens with the keyboard and links every section to the root app',async({page})=>{
 await page.setViewportSize({width:162,height:197});await preview(page,'CompactNav','events');
 const toggle=page.getByRole('button',{name:'Switch section',exact:true});await toggle.focus();await page.keyboard.press('Enter');
 await expect(toggle).toHaveAttribute('aria-expanded','true');
 const nav=page.getByRole('navigation',{name:'Compact main navigation'});
 for(const [name,section]of [['People','people'],await inNewLook(page)?['Home','home']:['Posts','posts'],['Events','events'],['Spaces','communities'],['Chats','chats'],['Contact','add_contact'],['Profile','profile']]){
  const href=await nav.getByRole('link',{name,exact:true}).getAttribute('href');expect(href).toBe(`/?palette=terracotta#${section}`);
 }
 await healthy(page);
});
