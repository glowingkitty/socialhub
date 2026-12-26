import {test,expect} from '@playwright/test';
import {preview,healthy,showAllPosts} from '../helpers';
import {inNewLook} from '../refined';
import {profileView} from '../post-views';
import {people,posts,me} from '../../src/lib/fixtures';
import {expandedDemoPosts} from '../../src/lib/demo-posts';
import {circleContext,visiblePosts,orderPeople,fillCircleMetadata} from '../../src/lib/circles';
import {groupByCircles} from '../../src/lib/circle-order';
import {examplePopulation} from '../../src/lib/population';
import type {Person} from '../../src/lib/types';

const context=circleContext(me);
const people_=(list:Person[])=>groupByCircles('people',orderPeople(list,'visit-a'),person=>person,context.city);

test('circles keep explicit presence, distance and origin privacy',()=>{
 const groups=people_([...people,...people].filter((person,index,all)=>all.findIndex(other=>other.id===person.id)===index));
 const ids=groups.flatMap(group=>group.items.map(person=>person.id));expect(new Set(ids).size).toBe(ids.length);
 expect(groups.find(group=>group.key==='circle-a:city:berlin')!.items.map(person=>person.id).sort()).toEqual(['lena','marco']);
 expect(groups.find(group=>group.key==='circle-b:city:berlin')!.items.map(person=>person.id)).toEqual(['christopher']);
 // Not met (followed or discovered): circle e by public home city, never by a current presence.
 expect(people.filter(person=>!person.connected).every(person=>person.currentCity===null)).toBe(true);
 const suppliedPresence={...people.find(person=>person.id==='jonas')!,currentCity:'PrivateCity',homeCity:'Berlin'};
 expect(people_([suppliedPresence]).map(group=>({key:group.key,heading:group.heading}))).toEqual([{key:'circle-e:city:berlin',heading:{kicker:'Other people nearby',title:'Berlin'}}]);
 const savedFollower={...suppliedPresence};expect(fillCircleMetadata(savedFollower,people.find(person=>person.id==='jonas'))).toBe(false);expect(savedFollower.currentCity).toBe('PrivateCity');
 const originOnly={...people[0],id:'unknown-presence',connected:true,closeFriend:false,following:false,currentCity:null,homeCity:'Berlin',location:'Berlin'};
 expect(people_([originOnly]).map(group=>group.heading)).toEqual([{kicker:"People you've met",title:'Around the world'}]);
});

test('people shuffle once per seed while posts keep original ordering and consent visibility',()=>{
 expect(orderPeople(people,'same').map(person=>person.id)).toEqual(orderPeople([...people].reverse(),'same').map(person=>person.id));
 expect(orderPeople(people,'same').map(person=>person.id)).not.toEqual(orderPeople(people,'another').map(person=>person.id));
 const visible=visiblePosts([...posts,...posts],people,me);
 expect(new Set(visible.map(post=>post.id)).size).toBe(visible.length);
 expect(visible.some(post=>post.authorId==='me')).toBe(true);
 expect(visible).toEqual(posts.filter(post=>visible.some(shown=>shown.id===post.id)));
 for(const filter of ['all','following','discover'] as const){
  const filtered=visiblePosts(posts,people,me,filter);
  expect(filtered.some(post=>post.authorId!=='me'&&post.audience==='met'&&!people.find(person=>person.id===post.authorId)?.connected)).toBe(false);
  if(filter==='discover')expect(filtered.every(post=>post.audience==='public')).toBe(true);
 }
 expect(visiblePosts(posts,people,me,'all','public').every(post=>post.audience==='public')).toBe(true);
 expect(visiblePosts(posts,people,me,'all','met').every(post=>post.audience==='met')).toBe(true);
});

test('metadata migration fills absent fields without changing customized content or explicit unknown presence',()=>{
 const original=people.find(person=>person.id==='marco')!;
 const saved=structuredClone(original);delete saved.currentCity;delete saved.homeCity;delete saved.country;delete saved.closeFriend;
 saved.name='My chosen name';saved.following=false;saved.connected=false;
 expect(fillCircleMetadata(saved,original)).toBe(true);
 expect(saved).toMatchObject({name:'My chosen name',following:false,connected:false,currentCity:'Berlin',homeCity:'Berlin',country:'Germany',closeFriend:true});
 saved.currentCity=null;saved.homeCity='My home';saved.country='My country';saved.closeFriend=false;
 const explicit=structuredClone(saved);expect(fillCircleMetadata(saved,original)).toBe(false);expect(saved).toEqual(explicit);
 const customized={...original,location:'My saved city'} as Person;delete customized.currentCity;delete customized.homeCity;delete customized.country;
 fillCircleMetadata(customized,original);expect(customized).toMatchObject({homeCity:'My saved city',currentCity:null});expect(customized.country).toBeUndefined();
});

for(const component of ['PeoplePage','PostsPage'])test(`bare ${component} renders circle groups once`,async({page},info)=>{
 await preview(page,`pages/${component}`);
 // The feed pages 10 posts at a time: list every page to see all circles.
 if(component==='PostsPage')await showAllPosts(page);
 const keys=await page.locator('.section-group').evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-group')!));
 if (component === 'PeoplePage') {
   // Default order (docs/specs/people-location.md): in town now, new people, met who live here.
   expect(keys[0]).toBe('in-town');
   expect(keys.filter(key => key === 'met-local')).toHaveLength(1);
   expect(keys.indexOf('met-local')).toBeGreaterThan(keys.findIndex(key => key.startsWith('circle-e:')));
   await expect(page.getByRole('heading', { name: /In town now$/ })).toBeVisible();
 } else {
   expect(keys.slice(0, 2)).toEqual(['circle-a:city:berlin', 'circle-a:city:potsdam']);
   const circles = keys.map(key => key.slice(0, 8));
   expect([...circles].sort()).toEqual(circles);
   await expect(page.getByRole('heading', { level: 2, name: /Berlin$/ }).first()).toBeVisible();
   await expect(page.locator('.section-group').locator('.group-kicker, .section-kicker').first()).toHaveText('Posts from close friends nearby');
 }
 expect(new Set(keys).size).toBe(keys.length);
 const selector=component==='PeoplePage'?'[data-person-id]':'[data-post-id]';
 const ids=await page.locator(selector).evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-person-id')??node.getAttribute('data-post-id')));expect(new Set(ids).size).toBe(ids.length);
 // People you haven't met (Amina) are in "New people".
 if(component==='PeoplePage'){await page.mouse.move(0,0);await expect(page.locator('[data-group^="circle-e:"] [data-person-id="amina"]')).toHaveCount(1);}
 await healthy(page);await page.screenshot({path:info.outputPath(`${component}-circles.png`),fullPage:true,animations:'disabled'});
});

test('schema 3 migration appends circle seeds and preserves saved relations, edits, posts and explicit metadata',async({page})=>{
 const savedPeople=structuredClone(people.filter(person=>!['ravi','rowan','karla','emil','ines','lucas','freja','mads','nora'].includes(person.id)));
 for(const person of savedPeople){delete person.currentCity;delete person.homeCity;delete person.country;delete person.closeFriend;}
 const marco=savedPeople.find(person=>person.id==='marco')!;marco.name='Saved name';marco.following=false;marco.connected=false;marco.currentCity=null;marco.homeCity='Saved origin';marco.country='Saved country';marco.closeFriend=false;
 const originalPost={...structuredClone(posts[0]),text:'My edited original post',liked:true,likes:91};
 const authored={...structuredClone(posts[0]),id:'my-actual-saved-post',authorId:'me',text:'Keep my authored post first'};
 const saved={schemaVersion:3,people:savedPeople,me:structuredClone(me),posts:[authored,originalPost],events:[],spaces:[],conversations:[],contacts:[{id:'saved',name:'Keep contact',email:'friend@example.test',phone:'',notes:'My note'}],meetingRequests:{amina:'Keep consent pending'},sectionScroll:{people:123},sectionQueries:{people:'my query'}};
 await preview(page,'ProfileCard');await page.evaluate(saved=>localStorage.setItem('socialhub-ui-demo-v1',JSON.stringify(saved)),saved);
 await preview(page,'pages/PeoplePage');
 const merged=await page.evaluate(()=>JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1')!));
 expect(merged.schemaVersion).toBe(5);expect(merged.people).toHaveLength(people.length);
 expect(merged.people.find((person:Person)=>person.id==='marco')).toEqual(marco);
 expect(merged.people.find((person:Person)=>person.id==='amina')).toMatchObject({connected:false,following:false});
 expect(merged.posts.slice(0,2)).toEqual([authored,originalPost]);expect(merged.posts).toHaveLength(posts.length+1);
 for(const field of ['me','events','spaces','conversations','contacts','meetingRequests','sectionScroll','sectionQueries'] as const)expect(merged[field]).toEqual(saved[field]);
  await page.evaluate(()=>(globalThis as any).__shFlush());await page.reload();await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();expect(await page.evaluate(()=>JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1')!))).toEqual(merged);
});

test('profile origins and post audiences stay explicit in bare profiles',async({page})=>{
 await preview(page,'pages/ProfilePage','originAbout');
 await expect(page.getByText('From Hamburg, Germany',{exact:true})).toBeVisible();
 await expect(page.getByText(/^Based in /)).toHaveCount(0);
 await preview(page,'pages/ProfilePage','following');
 const views=page.getByRole('group',{name:'Profile post views',exact:true}),refined=await inNewLook(page);
 await profileView(views,'Show list');
 await expect(page.getByText(posts.find(post=>post.id==='jonas-public-notebook')!.text,{exact:true})).toBeVisible();
 await expect(page.getByText(posts.find(post=>post.id==='canal-loop')!.text,{exact:true})).toHaveCount(0);
 // Your own posts open as a list already (415efe55); other people's as a grid.
 const showList = async (own:boolean) => {
  if(own&&refined)await expect(page.locator('.post-grid')).toHaveCount(0);
  else if(own)await expect(page.getByRole('button',{name:'Show grid',exact:true})).toBeVisible();
  else await profileView(views,'Show list');
 };
 const expectPublic = async (own=false) => {
  await showList(own);
  // Others see each post's audience, read-only (c31b912f; it was hidden from 29 Nov 2026): the
  // public view shows public posts only, and never the author's change-audience controls.
  await expect(page.locator('.post-card').first()).toBeVisible();
  await expect(page.locator('.post-card .post-own-icons')).toHaveCount(0);
  const cards = page.locator('.post-card');
  await expect(cards.locator('.post-audience-icon')).toHaveCount(await cards.count());
  await expect(cards.locator('.post-audience-icon:not([data-audience=public])')).toHaveCount(0);
  await cards.first().getByRole('button',{name:'Post details',exact:true}).click();
  const details = page.getByRole('dialog',{name:'Post details',exact:true});
  await expect(details).toBeVisible();
  await expect(details.getByRole('button',{name:'Change who can see this'})).toHaveCount(0);
  await details.getByRole('button',{name:'Close',exact:true}).click();
 };
 await preview(page,'pages/ProfilePage','public');
 if(refined){
  // Too few posts for a filter button, all with pictures: the grid stays, and each opens as a whole.
  const tile=page.locator('.post-grid-tile'),id=await tile.first().getAttribute('data-post-id');
  await expect(tile).toHaveCount(1);
  await expect(views.getByRole('button',{name:'Search and filter'})).toHaveCount(0);
  await tile.click();
  const viewer=page.getByRole('dialog',{name:'Fullscreen post media'});
  await expect(viewer.locator('.viewer-text')).toHaveText([...posts,...expandedDemoPosts].find(post=>post.id===id)!.text);
  await viewer.getByRole('button',{name:'Post details',exact:true}).click();
  const details=page.getByRole('dialog',{name:'Post details',exact:true});
  await expect(details.locator('.post-audience-icon[data-audience=public]').or(details.getByText('Public',{exact:true})).first()).toBeVisible();
  await expect(details.getByRole('button',{name:'Change who can see this'})).toHaveCount(0);
 }else await expectPublic();
 await preview(page,'pages/ProfilePage','own');
 await showList(true);
 await expect(page.getByText(posts.find(post=>post.id==='my-community-note')!.text,{exact:true})).toBeVisible();
 await page.goto(page.url()+'&view=public');await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expectPublic(true);
 await healthy(page);
});


test('sample population is stable, fictional and spread across cities',()=>{
 const small=examplePopulation(24),large=examplePopulation(480);
 expect(large.slice(0,24)).toEqual(small);
 expect(new Set(large.map(person=>person.id)).size).toBe(480);
 expect(new Set(large.map(person=>person.name)).size).toBe(480);
 // Demo filler: never connected, no current presence, ordered by home city in "Other people".
 expect(large.every(person=>person.id.startsWith('example-person-')&&!person.connected&&!person.closeFriend&&person.currentCity===null&&person.dummy)).toBe(true);
 const groups=groupByCircles('people',large,person=>person,context.city);
 expect(groups.map(group=>group.heading)).toEqual([
  {kicker:'Other people nearby',title:'Berlin'},{kicker:'Other people nearby',title:'Potsdam'},
  {kicker:'Other people',title:'Leipzig'},{kicker:'Other people',title:'Dresden'},{kicker:'Other people',title:'Hamburg'},
 ]);
 const distances=groups.map(group=>group.distanceKm!);expect(distances[0]).toBe(0);expect(distances).toEqual([...distances].sort((a,b)=>a-b));expect(distances[1]).toBeLessThanOrEqual(50);
});

test('synthetic profiles open correctly and only interactions persist across reduced population',async({page})=>{
 await page.addInitScript(()=>localStorage.setItem('socialhub-demo-settings-v1',JSON.stringify({nearbyPeople:480,profileCards:'background'})));
 await preview(page,'pages/PeoplePage');
 const card=page.locator('[data-person-id="example-person-180"]'),id=await card.getAttribute('data-person-id');
 const name=examplePopulation(480).find(person=>person.id===id)!.name;
 await card.getByRole('button').click();
 await expect(page.getByRole('heading',{name,exact:true})).toBeVisible();
 await page.getByRole('button',{name:'Following',exact:true}).or(page.getByRole('button',{name:'Follow',exact:true})).click();
 const stored=await page.evaluate(()=>JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1')!));
 expect(stored.people.filter((person:Person)=>person.id.startsWith('example-person-'))).toHaveLength(1);
 expect(stored.people.find((person:Person)=>person.id===id)?.name).toBe(name);
 await page.getByRole('button',{name:'Back to people',exact:true}).click();
 await expect(page.locator(`[data-person-id="${id}"]`)).toHaveCount(1);
 await page.reload();await expect(page.locator(`[data-person-id="${id}"]`)).toBeAttached();
 await page.locator(`[data-person-id="${id}"]`).getByRole('button').click();
 await expect(page.getByRole('heading',{name,exact:true})).toBeVisible();
 await healthy(page);
});

test('synthetic deep links resolve outside the selected population',async({page})=>{
 await page.addInitScript(()=>localStorage.setItem('socialhub-demo-settings-v1',JSON.stringify({nearbyPeople:24,profileCards:'background'})));
 await preview(page,'pages/PeoplePage');
 await page.goto(page.url()+'&person=example-person-480');
 await expect(page.getByRole('heading',{name:examplePopulation(480)[479].name,exact:true})).toBeVisible();
 await expect(page.getByText('From Hamburg, Germany',{exact:true})).toHaveCount(0);
 await page.getByRole('tab',{name:'About me',exact:true}).click();
 await expect(page.getByText('From Hamburg, Germany',{exact:true})).toBeVisible();
 await healthy(page);
});
