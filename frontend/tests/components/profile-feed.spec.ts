import {test,expect} from '@playwright/test';
import {inNewLook} from '../refined';
import {preview,healthy,listen,events as previewEvents} from '../helpers';
import * as fixtures from '../../src/lib/fixtures';
import {visiblePosts} from '../../src/lib/circles';
import {MEDIA_OFF} from '../media';

const key='socialhub-ui-demo-v1';
const originalPostIds=['craft-night','drawing','garden','studio-motion','repair'];

test('People cover returns to colour on hover and focus while the avatar stays original',async({page},testInfo)=>{
 await page.emulateMedia({reducedMotion:'no-preference'});
 await preview(page,'ProfileCard');
 const card=page.getByRole('button',{name:"View Marco's profile",exact:true});
 const cover=card.locator('.cover-monochrome'),avatar=card.locator('.portrait');
 await expect(cover).toHaveCSS('filter','grayscale(1)');await expect(cover).toHaveCSS('opacity','1');
 await expect(cover).toHaveCSS('opacity','1');
 await expect(avatar).toHaveCSS('filter','none');
 await expect(avatar).toHaveAttribute('src',MEDIA_OFF?/^data:image\/svg\+xml/:/\/marco\.jpg$/);
 await expect(card.locator('.identity')).toHaveText('Marco');
 await expect(card.getByText('Berlin',{exact:true})).toHaveCount(0);
 // A visible fade on the shared collection hover timing (180 ms since 6116735b, was 240 ms).
 const fade=await cover.evaluate(element=>({duration:parseFloat(getComputedStyle(element).transitionDuration),token:getComputedStyle(element).getPropertyValue('--collection-hover-duration').trim()}));
 expect(fade.token).toBe('180ms');expect(fade.duration).toBeCloseTo(.18,3);
 // The refined design's cards lie flat (components/refined-people.spec.ts).
 if(!await inNewLook(page))expect(await card.evaluate(element=>getComputedStyle(element).filter)).toContain('drop-shadow(');
 await page.screenshot({path:testInfo.outputPath('profile-rest.png')});
 await card.hover();
 await expect(cover).toHaveCSS('opacity','0');
 await expect(avatar).toHaveCSS('filter','none');
 await page.screenshot({path:testInfo.outputPath('profile-hover.png')});
 await page.mouse.move(0,0);
 await expect(cover).toHaveCSS('filter','grayscale(1)');await expect(cover).toHaveCSS('opacity','1');
 await card.click();await page.mouse.move(0,0);
 await expect(cover).toHaveCSS('filter','grayscale(1)');await expect(cover).toHaveCSS('opacity','1');
 await page.mouse.click(0,0);await page.keyboard.press('Tab');
 await expect(cover).toHaveCSS('opacity','0');
 await expect(card).toBeFocused();
 await listen(page);await page.keyboard.press('Enter');
 await expect.poll(()=>previewEvents(page)).toEqual(['profile']);
 await healthy(page);
});

test('chosen display names remain complete and reduced motion removes cover animation',async({page})=>{
 await page.emulateMedia({reducedMotion:'reduce'});
 await preview(page,'ProfileCard','nickname');
 const nickname=page.getByRole('button',{name:"View Moss's profile",exact:true});
 await expect(nickname.locator('.identity')).toHaveText('Moss');
 await expect(nickname.getByText('Berlin',{exact:true})).toHaveCount(0);
 const cover=nickname.locator('.cover-monochrome');
 expect(await cover.evaluate(element=>parseFloat(getComputedStyle(element).transitionDuration))).toBeLessThan(.001);
 await page.keyboard.press('Tab');await expect(nickname).toBeFocused();await expect(cover).toHaveCSS('opacity','0');
 await preview(page,'ProfileCard','chosenName');
 await expect(page.getByRole('button',{name:"View Jo & the bicycles's profile",exact:true}).locator('.identity')).toHaveText('Jo & the bicycles');
 await healthy(page);
});

for(const schemaVersion of [1,2,3])test(`feed adds varied examples to saved schema ${schemaVersion} without resetting user data`,async({page})=>{
 const oldPosts=structuredClone(fixtures.posts.filter(post=>originalPostIds.includes(post.id)&&(schemaVersion===2||post.id!=='studio-motion')));
 const workshop=oldPosts.find(post=>post.id==='craft-night')!;
 workshop.text='My edited workshop note — keep this wording.';workshop.liked=true;workshop.likes=77;workshop.comments.push({id:'my-comment',author:'Bee',text:'Keep my own comment too.'});
 if(schemaVersion===1)for(const post of oldPosts){delete post.mediaLayout;delete post.video;}
 const authored={id:'my-saved-post',authorId:'me',text:'My own saved post stays first.',time:'Just now',audience:'met' as const,liked:false,likes:2,comments:[]};
 const saved={
  ...structuredClone({...fixtures}),schemaVersion,
  me:{...structuredClone(fixtures.me),name:'Bee',about:'My own profile text.'},
  people:structuredClone(fixtures.people).map(person=>person.id==='lena'?{...person,name:'Lantern',following:false}:person),
  posts:[authored,...oldPosts],
  selectedEvent:'garden-afternoon',selectedSpace:'studio',selectedChat:'makers',selectedPerson:'amina',
  meetingRequests:{lena:'A saved meeting request'},activeSharePreset:'community',dismissedMeetingRequests:['jonas'],
  profileTabs:{amina:'projects'},sectionScroll:{people:345,posts:123},sectionQueries:{people:'garden'},
  contacts:[{id:'own-contact',name:'My saved contact',email:'friend@example.test',phone:'',notes:'Keep this note.'}]
 };
 await preview(page,'ProfileCard');
 await page.evaluate(({key,saved})=>localStorage.setItem(key,JSON.stringify(saved)),{key,saved});
 await preview(page,'pages/PostsPage');
 await expect(page.getByText(authored.text,{exact:true})).toBeVisible();
 await expect(page.getByText(workshop.text,{exact:true})).toBeVisible();
 // The feed pages 10 posts at a time; the latest own post is the compact row above it (not a
 // .post-entry); cards render only near the viewport.
 await expect(page.locator('.latest-own-row')).toContainText(authored.text);
 await expect(page.locator('.post-entry')).toHaveCount(Math.min(10,-1+visiblePosts([authored,...oldPosts,...fixtures.posts.filter(post=>!oldPosts.some(saved=>saved.id===post.id))],saved.people,saved.me).filter(post=>post.authorId!=='me'||post.id===authored.id).length));
 await expect.poll(()=>page.evaluate(key=>JSON.parse((globalThis as any).__shStored(key)!).schemaVersion,key)).toBe(5);
 const merged=await page.evaluate(key=>JSON.parse((globalThis as any).__shStored(key)!),key);
 expect(merged.posts).toHaveLength(fixtures.posts.length+1);
 expect(new Set(merged.posts.map((post:{id:string})=>post.id)).size).toBe(merged.posts.length);
 expect(merged.posts[0]).toEqual(authored);
 expect(merged.posts.find((post:{id:string})=>post.id===workshop.id)).toEqual(workshop);
 for(const field of ['me','people','events','spaces','conversations','selectedEvent','selectedSpace','selectedChat','selectedPerson','meetingRequests','sharePresets','activeSharePreset','dismissedMeetingRequests','profileTabs','sectionScroll','sectionQueries','contacts'] as const)expect(merged[field],`${field} must survive the example merge`).toEqual(saved[field]);
 const additions=merged.posts.filter((post:{id:string})=>!originalPostIds.includes(post.id)&&post.id!==authored.id);
 expect(additions).toHaveLength(fixtures.posts.length-originalPostIds.length);
 expect(new Set(additions.map((post:{authorId:string})=>post.authorId)).size).toBeGreaterThanOrEqual(6);
 expect(additions.some((post:{audience:string})=>post.audience==='public')).toBe(true);
 expect(additions.some((post:{image?:string})=>!post.image)).toBe(true);
 expect(additions.filter((post:{comments:unknown[]})=>post.comments.length>0).length).toBeGreaterThanOrEqual(7);
 await page.evaluate(()=>(globalThis as any).__shFlush());await page.reload();await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 expect(await page.evaluate(key=>JSON.parse((globalThis as any).__shStored(key)!),key)).toEqual(merged);
 await healthy(page);
});
