import {test,expect} from '@playwright/test';
import {healthy} from '../helpers';

const section=(page:import('@playwright/test').Page)=>page.locator('.section-stack');
const nav=(page:import('@playwright/test').Page)=>page.getByRole('navigation',{name:'Main navigation'});

test('hash sections keep one app shell with Back, Forward, global queries and directional motion',async({page},info)=>{
 const errors:string[]=[];page.on('pageerror',error=>errors.push(error.message));
 let documents=0;page.on('request',request=>{if(request.resourceType()==='document'&&request.frame()===page.mainFrame())documents++;});
 await page.goto('/?palette=orchid&theme=dark#people');await expect(section(page)).toHaveAttribute('data-section','people');
 await page.evaluate(()=>{(window as any).__originalShell=document.querySelector('.app-shell');});
 await nav(page).getByRole('link',{name:'Events',exact:true}).click();
 await expect(section(page)).toHaveAttribute('data-section','events');await expect(section(page)).toHaveAttribute('data-direction','1');
 await expect(page).toHaveURL(/\/#events|#events$/);expect(new URL(page.url()).pathname).toBe('/');
 await nav(page).getByRole('link',{name:'Chats',exact:true}).click();await expect(section(page)).toHaveAttribute('data-section','chats');
 await page.goBack();await expect(section(page)).toHaveAttribute('data-section','events');await expect(section(page)).toHaveAttribute('data-direction','-1');
 await page.goForward();await expect(section(page)).toHaveAttribute('data-section','chats');await expect(section(page)).toHaveAttribute('data-direction','1');
 expect(await page.evaluate(()=>(window as any).__originalShell===document.querySelector('.app-shell'))).toBe(true);
 expect(documents).toBe(1);expect(new URL(page.url()).searchParams.get('palette')).toBe('orchid');expect(new URL(page.url()).searchParams.get('theme')).toBe('dark');
 await healthy(page);expect(errors).toEqual([]);await page.screenshot({path:`test-results/hash-navigation/sections-${info.project.name}.png`,animations:'disabled'});
});

test('legacy URLs redirect to fragments and unknown fragments safely render People',async({page})=>{
 await page.goto('/events?palette=lagoon');await expect(section(page)).toHaveAttribute('data-section','events');
 await expect(page).toHaveURL(/\/\?palette=lagoon#events$/);
 await page.goto('/?palette=orchid#unrecognized-section');await expect(section(page)).toHaveAttribute('data-section','people');
 await expect(nav(page).getByRole('link',{name:'People',exact:true})).toHaveAttribute('aria-current','page');
 await page.goto('/?palette=lagoon#spaces');await expect(section(page)).toHaveAttribute('data-section','spaces');await page.reload();await expect(section(page)).toHaveAttribute('data-section','spaces');
 await healthy(page);
});

test('a profile detail remains mounted while hash sections change',async({page},info)=>{
 await page.goto('/?palette=terracotta#people');await page.getByRole('button',{name:"View Marco Weber's profile",exact:true}).click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});await expect(pane.getByRole('heading',{name:'Marco Weber',exact:true})).toBeVisible();
 await page.evaluate(()=>{(window as any).__originalPane=document.querySelector('.context-pane');});
 if(page.viewportSize()!.width<900){
  // A narrow viewport gives the detail the whole screen. Close it to reveal
  // navigation, while desktop keeps the independent right pane visible.
  await pane.getByRole('button',{name:'Back to people',exact:true}).click();
  await expect(pane).toHaveCount(0);
  await nav(page).getByRole('link',{name:'Events',exact:true}).click();await expect(section(page)).toHaveAttribute('data-section','events');await healthy(page);return;
 }
 await nav(page).getByRole('link',{name:'Events',exact:true}).click();await expect(section(page)).toHaveAttribute('data-section','events');
 await expect(pane.getByRole('heading',{name:'Marco Weber',exact:true})).toBeVisible();expect(new URL(page.url()).searchParams.get('panel')).toBe('profile:marco');
 expect(await page.evaluate(()=>(window as any).__originalPane===document.querySelector('.context-pane'))).toBe(true);
 await page.screenshot({path:`test-results/hash-navigation/profile-pane-${info.project.name}.png`,animations:'disabled'});
 await page.goBack();await expect(section(page)).toHaveAttribute('data-section','people');await expect(pane).toBeVisible();await healthy(page);
});

test('share QR links point at the same root app with a profile fragment',async({page})=>{
 await page.goto('/?palette=orchid#people');await page.getByRole('button',{name:'Share your profile',exact:true}).click();
 await page.getByRole('button',{name:'Select what to share',exact:true}).click();
 const input=page.getByRole('textbox',{name:'Demo share URL',exact:true});await expect(input).not.toHaveValue('');
 const url=new URL(await input.inputValue());expect(url.pathname).toBe('/');expect(url.hash).toBe('#profile');expect(url.searchParams.get('palette')).toBe('orchid');expect(url.searchParams.has('panel')).toBe(false);
 await healthy(page);
});

test('hash-only navigation actually animates section content and respects reduced motion',async({page})=>{
 await page.emulateMedia({reducedMotion:'no-preference'});await page.goto('/#people');await expect(section(page)).toHaveAttribute('data-section','people');
 await page.waitForTimeout(350);
 await page.evaluate(()=>{
  (window as any).__sectionMotion=[];const until=performance.now()+900;
  const sample=()=>{for(const element of document.querySelectorAll('.section-content')){const matrix=getComputedStyle(element).transform;(window as any).__sectionMotion.push(matrix==='none'?0:new DOMMatrixReadOnly(matrix).m41);}if(performance.now()<until)requestAnimationFrame(sample);};requestAnimationFrame(sample);
 });
 await nav(page).getByRole('link',{name:'Events',exact:true}).click();await expect(section(page)).toHaveAttribute('data-section','events');
 await expect.poll(()=>page.evaluate(()=>(window as any).__sectionMotion.some((x:number)=>x>1))).toBe(true);
 await expect.poll(()=>page.evaluate(()=>(window as any).__sectionMotion.some((x:number)=>x< -1))).toBe(true);
 await page.emulateMedia({reducedMotion:'reduce'});await nav(page).getByRole('link',{name:'Posts',exact:true}).click();await expect(section(page)).toHaveAttribute('data-section','posts');
 await expect(page.locator('.section-content')).toHaveCount(1);await expect(page.locator('.section-content')).toHaveCSS('transform','none');await healthy(page);
});

test('the artboard explorer opens live sections through canonical app fragments',async({page})=>{
 await page.goto('/dev/artboards');
 await expect(page.locator('iframe')).toHaveAttribute('src','/?palette=terracotta#people');
 await expect(page.frameLocator('iframe').locator('.section-stack')).toHaveAttribute('data-section','people');
 await page.locator('details').filter({has:page.locator('summary').filter({hasText:'Events'})}).locator('summary').click();
 await page.getByRole('button',{name:'Events · live route',exact:true}).click();
 await expect(page.locator('iframe')).toHaveAttribute('src','/?palette=terracotta#events');
 await expect(page.frameLocator('iframe').locator('.section-stack')).toHaveAttribute('data-section','events');
 const href=await page.getByRole('link',{name:'Open this state ↗',exact:true}).getAttribute('href');
 const url=new URL(href!,page.url());expect(url.pathname).toBe('/');expect(url.hash).toBe('#events');
});
