import {test,expect} from '@playwright/test';
import {preview,healthy} from '../helpers';
test('gathering labels preserve spaces and support empty attendee lists',async({page})=>{
 await preview(page,'GatheringCard');
 // The refined card shows the faces, a name and how many more; its page says who is going.
 const people=page.locator('.familiar, .item-card-people');
 await expect(people).toHaveText(/^Christopher( is going| \+\d+)?$/);
 const item={id:'empty-proof',title:'An open table',venue:'Community studio',date:'Fri, Oct 23',time:'18:00',image:'media:photo/craft',description:'Everyone is welcome.',category:'Crafting',attendees:[],going:false,address:'Berlin',x:50,y:50};
 await page.goto(`/dev/preview/GatheringCard?chrome=0&width=${page.viewportSize()!.width}&props=${encodeURIComponent(JSON.stringify({item}))}`);
 await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expect(page.getByRole('button',{name:'View An open table',exact:true})).toBeVisible();
 await expect(people).toHaveText('Be the first to go');
 await expect(page.locator('.faces img, .item-card-faces img')).toHaveCount(0);
 await healthy(page);
});
