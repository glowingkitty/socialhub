import {test,expect,type Locator} from '../motion';
import {preview} from '../helpers';
import {settled} from '../settle';
// The post author row reads as plain text (owner, 30 Nov 2026): no surface or shadow.
const selector='button:visible:not(.post-card .author),[role="button"]:visible,a.button:visible,.bottom-nav a:visible,.my-profile:visible';
async function buttonStyles(locator:Locator){return locator.evaluateAll(elements=>elements.map(element=>{const style=getComputedStyle(element);return {label:element.getAttribute('aria-label')||element.textContent?.trim().slice(0,60),shadow:style.filter,properties:style.transitionProperty};}));}
async function elevated(locator: Locator) {
  await expect.poll(async () => {
    const styles = await buttonStyles(locator);
    if (!styles.length) return 'No visible button surfaces';
    return styles.filter(({ shadow, properties }) =>
      !shadow.includes('drop-shadow(') || !properties.includes('filter') || !properties.includes('scale'));
  }).toEqual([]);
}
test('all button surfaces have shadows and transition properties on every route and sharing sheet', { tag: '@motion' }, async ({page})=>{
 await page.emulateMedia({reducedMotion:'no-preference'});
 for(const route of ['people','posts','events','spaces','chats','add_contact','profile']){await page.goto(`/${route}`);await expect(page.locator('main')).toBeAttached();await settled(page);await elevated(page.locator(selector));}
 await preview(page,'ShareProfile');await elevated(page.locator(selector));await page.getByRole('button',{name:'Select what to share',exact:true}).click();
 await elevated(page.getByRole('dialog',{name:'Select what to share',exact:true}).locator('button'));
});
test('hover and held press change shadow and scale while disabled buttons remain stable', { tag: '@motion' }, async ({page})=>{
 await page.emulateMedia({reducedMotion:'no-preference'});await preview(page,'BottomNav');const link=page.getByRole('link',{name:'Events',exact:true});
 const normal=await link.evaluate(element=>getComputedStyle(element).filter);await link.hover();
 await expect.poll(()=>link.evaluate(element=>Number(getComputedStyle(element).scale))).toBeCloseTo(1.015,2);
 const hovered=await link.evaluate(element=>getComputedStyle(element).filter);expect(hovered).not.toBe(normal);
 await link.evaluate(element=>element.addEventListener('click',event=>event.preventDefault(),{once:true}));await page.mouse.down();
 await expect.poll(()=>link.evaluate(element=>Number(getComputedStyle(element).scale))).toBeCloseTo(.97,2);
 await expect.poll(()=>link.evaluate(element=>getComputedStyle(element).filter)).not.toBe(hovered);await page.mouse.up();
 await preview(page,'MessageComposer','disabled');const disabled=page.getByRole('button',{name:'Attach a local file',exact:true});await expect(disabled).toBeDisabled();
 const baseline=await disabled.evaluate(element=>({shadow:getComputedStyle(element).filter,scale:getComputedStyle(element).scale}));await disabled.hover();await page.mouse.down();
 expect(await disabled.evaluate(element=>({shadow:getComputedStyle(element).filter,scale:getComputedStyle(element).scale}))).toEqual(baseline);await page.mouse.up();
});
test('reduced motion keeps button scale stable',async({page})=>{
 await page.emulateMedia({reducedMotion:'reduce'});await preview(page,'BottomNav');const link=page.getByRole('link',{name:'Events',exact:true});await link.hover();
 expect(await link.evaluate(element=>getComputedStyle(element).scale)).toBe('1');
 const durations=await link.evaluate(element=>getComputedStyle(element).transitionDuration.split(',').map(value=>parseFloat(value)));
 expect(Math.max(...durations)).toBeLessThan(.001);
});
