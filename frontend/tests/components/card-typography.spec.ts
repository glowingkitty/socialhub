import {test,expect,type Locator} from '@playwright/test';
import {preview,healthy,listen,events} from '../helpers';

// Body copy stays at the shared 16px root size while card headings retain
// their reference hierarchy. Compact and Watch layouts must still fit.
test.use({reducedMotion:'reduce'});
async function font(locator:Locator) {
 return locator.evaluate(element=>Number.parseFloat(getComputedStyle(element).fontSize));
}
async function within(inner:Locator,outer:Locator) {
 const child=await inner.boundingBox(),parent=await outer.boundingBox();
 expect(child).not.toBeNull();expect(parent).not.toBeNull();
 expect(child!.x).toBeGreaterThanOrEqual(parent!.x-1);
 expect(child!.y).toBeGreaterThanOrEqual(parent!.y-1);
 expect(child!.x+child!.width).toBeLessThanOrEqual(parent!.x+parent!.width+1);
 expect(child!.y+child!.height).toBeLessThanOrEqual(parent!.y+parent!.height+1);
}

for(const variant of ['','space','compact','compactSpace'])test(`gathering ${variant||'event'} metadata is 16px without clipping`,async({page},info)=>{
 await preview(page,'GatheringCard',variant);
 const card=page.locator('.gathering'),metadata=page.locator('.metadata');
 expect(await font(metadata)).toBe(16);
 const desktop=page.viewportSize()!.width>=900,compact=variant.startsWith('compact');
 // Titles match the People grid names (1.05rem bold); details stay at 16px.
 expect(await font(card.locator('strong'))).toBe(16.8);
 await expect(card).toHaveCSS('height',desktop&&!compact?'194px':'130px');
 await expect(card.locator('.thumbnail')).toBeVisible();
 await within(metadata,card.locator('.content'));
 await within(card.locator('.familiar'),card.locator('.content'));
 const text=await metadata.evaluate(element=>({height:element.clientHeight,scroll:element.scrollHeight}));
 expect(text.scroll).toBeLessThanOrEqual(text.height+1);
 await listen(page,'preview-open','window');await card.focus();await page.keyboard.press('Enter');
 await expect.poll(()=>events(page)).toHaveLength(1);
 await healthy(page);await page.screenshot({path:`test-results/typography/gathering-${variant||'event'}-${info.project.name}.png`});
});

for(const variant of ['','compact','empty','group'])test(`chat ${variant||'default'} uses 16px preview copy`,async({page},info)=>{
 await preview(page,'ChatListItem',variant);
 const card=page.locator('.chat-item');expect(await font(card.locator('.excerpt'))).toBe(16);
 expect(await font(card.locator('time'))).toBeLessThanOrEqual(16);
 await within(card.locator('.excerpt'),card);
 await within(card.locator('.heading'),card);
 await listen(page,'preview-open-chat','window');await card.focus();await page.keyboard.press('Enter');
 await expect.poll(()=>events(page)).toHaveLength(1);await healthy(page);
 if(!variant)await page.screenshot({path:`test-results/typography/chat-${info.project.name}.png`});
});

test('message body stays 16px and wraps inside its bubble',async({page},info)=>{
 await preview(page,'MessageBubble','long');const bubble=page.locator('.bubble');
 expect(await font(bubble.locator('p'))).toBe(16);await within(bubble.locator('p'),bubble);
 expect(await font(bubble.locator('time'))).toBeLessThanOrEqual(16);await healthy(page);
 await page.screenshot({path:`test-results/typography/message-${info.project.name}.png`});
});

test('Watch metadata remains 16px and chat copy fits below that ceiling',async({page})=>{
 await page.setViewportSize({width:162,height:197});
 for(const variant of ['watchEvent','watchSpace']) {
  await preview(page,'GatheringCard',variant);const card=page.locator('.gathering');
  expect(await font(card.locator('.metadata'))).toBe(16);
  await within(card.locator('.metadata'),card);await within(card.locator('.familiar'),card);await healthy(page);
 }
 await preview(page,'ChatListItem','watch');const card=page.locator('.chat-item');
 expect(await font(card.locator('.excerpt'))).toBeLessThanOrEqual(16);
 await within(card.locator('.excerpt'),card);await within(card.locator('time'),card);await healthy(page);
});
