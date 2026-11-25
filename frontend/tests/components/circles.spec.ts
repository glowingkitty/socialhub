import {test,expect} from '@playwright/test';
import {preview,healthy} from '../helpers';
import {people,posts,me} from '../../src/lib/fixtures';
import {circleContext,peopleCircles,postCircles,orderPeople,fillCircleMetadata} from '../../src/lib/circles';
import {examplePopulation} from '../../src/lib/population';
import type {Person} from '../../src/lib/types';

const context=circleContext(me);
const hierarchy=['current:berlin','current:potsdam','current:leipzig','current:hamburg','following'];

test('cities combine relationships while retaining explicit presence, distance and origin privacy',()=>{
 const groups=peopleCircles([...people,...people],context,'visit-a');
 expect(groups.map(group=>group.id)).toEqual(hierarchy);
 expect(groups.map(group=>group.tier)).toEqual([1,2,2,2,4]);
 const ids=groups.flatMap(group=>group.people.map(person=>person.id));expect(new Set(ids).size).toBe(ids.length);
 expect(ids).not.toContain('amina');expect(people.find(person=>person.id==='amina')).toMatchObject({connected:false,following:false});
 expect(groups[0].people.map(person=>person.id)).toEqual(expect.arrayContaining(['marco','lena','christopher']));
 expect(groups.find(group=>group.id==='following')!.people.map(person=>person.id)).toEqual(expect.arrayContaining(['jonas','emil','ines']));
 expect(people.filter(person=>!person.connected).every(person=>person.currentCity===null)).toBe(true);
 const suppliedPresence={...people.find(person=>person.id==='jonas')!,currentCity:'PrivateCity',homeCity:'Berlin'};
 expect(peopleCircles([suppliedPresence],context,'visit').map(group=>({id:group.id,title:group.title}))).toEqual([{id:'following',title:'Following'}]);
 const savedFollower={...suppliedPresence};expect(fillCircleMetadata(savedFollower,people.find(person=>person.id==='jonas'))).toBe(false);expect(savedFollower.currentCity).toBe('PrivateCity');
 const originOnly={...people[0],id:'unknown-presence',connected:true,closeFriend:false,following:false,currentCity:null,homeCity:'Berlin',location:'Berlin'};
 expect(peopleCircles([originOnly],context,'visit').map(group=>group.title)).toEqual(['Location not shared']);
});

test('people shuffle once per seed while posts keep original ordering and consent visibility',()=>{
 expect(orderPeople(people,'same').map(person=>person.id)).toEqual(orderPeople([...people].reverse(),'same').map(person=>person.id));
 expect(orderPeople(people,'same').map(person=>person.id)).not.toEqual(orderPeople(people,'another').map(person=>person.id));
 const groups=postCircles([...posts,...posts],people,me,context);
 expect(groups.map(group=>group.id)).toEqual(hierarchy);
 const visible=groups.flatMap(group=>group.posts);expect(new Set(visible.map(post=>post.id)).size).toBe(visible.length);
 expect(visible.some(post=>post.authorId==='me')).toBe(true);
 for(const group of groups)expect(group.posts).toEqual(posts.filter(post=>group.posts.some(visible=>visible.id===post.id)));
 for(const filter of ['all','following','discover'] as const){
  const filtered=postCircles(posts,people,me,context,filter).flatMap(group=>group.posts);
  expect(filtered.some(post=>post.authorId!=='me'&&post.audience==='met'&&!people.find(person=>person.id===post.authorId)?.connected)).toBe(false);
  if(filter==='discover')expect(filtered.every(post=>post.audience==='public')).toBe(true);
 }
 expect(postCircles(posts,people,me,context,'all','public').flatMap(group=>group.posts).every(post=>post.audience==='public')).toBe(true);
 expect(postCircles(posts,people,me,context,'all','met').flatMap(group=>group.posts).every(post=>post.audience==='met')).toBe(true);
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

for(const component of ['PeoplePage','PostsPage'])test(`bare ${component} renders city groups once`,async({page},info)=>{
 await preview(page,`pages/${component}`);
 const group=component==='PeoplePage'?'.section-group':'.section-group';
 const idsByCity=await page.locator(group).evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-group')));
 // Each city splits by relationship (close friends, then people met); cities nearest first.
 const cities=[...new Set(idsByCity.filter(id=>id?.startsWith('city:')).map(id=>id!.split(':')[1]))];
 expect(cities.slice(0,3)).toEqual(['berlin','potsdam','leipzig']);
 expect(new Set(idsByCity).size).toBe(idsByCity.length);
 await expect(page.getByRole('heading',{level:2,name:'Berlin',exact:true}).first()).toBeVisible();
 await expect(page.locator('.group-kicker').first()).toHaveText(component==='PeoplePage'?'Close friends nearby':'Posts from close friends nearby');
 const selector=component==='PeoplePage'?'[data-person-id]':'[data-post-id]';
 const ids=await page.locator(selector).evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-person-id')??node.getAttribute('data-post-id')));expect(new Set(ids).size).toBe(ids.length);
 if(component==='PeoplePage'){await page.mouse.move(0,0);await expect(page.locator('[data-person-id="amina"]')).toHaveCount(0);}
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
 const merged=await page.evaluate(()=>JSON.parse(localStorage.getItem('socialhub-ui-demo-v1')!));
 expect(merged.schemaVersion).toBe(5);expect(merged.people).toHaveLength(people.length);
 expect(merged.people.find((person:Person)=>person.id==='marco')).toEqual(marco);
 expect(merged.people.find((person:Person)=>person.id==='amina')).toMatchObject({connected:false,following:false});
 expect(merged.posts.slice(0,2)).toEqual([authored,originalPost]);expect(merged.posts).toHaveLength(posts.length+1);
 for(const field of ['me','events','spaces','conversations','contacts','meetingRequests','sectionScroll','sectionQueries'] as const)expect(merged[field]).toEqual(saved[field]);
 await page.reload();expect(await page.evaluate(()=>JSON.parse(localStorage.getItem('socialhub-ui-demo-v1')!))).toEqual(merged);
});

test('profile origins and post audiences stay explicit in bare profiles',async({page})=>{
 await preview(page,'pages/ProfilePage','originAbout');
 await expect(page.getByText('From Hamburg, Germany · @lena',{exact:true})).toBeVisible();
 await expect(page.getByText('Based in Berlin · @lena',{exact:true})).toHaveCount(0);
 await preview(page,'pages/ProfilePage','following');
 await page.getByRole('button',{name:'Show list',exact:true}).click();
 await expect(page.getByText(posts.find(post=>post.id==='jonas-public-notebook')!.text,{exact:true})).toBeVisible();
 await expect(page.getByText(posts.find(post=>post.id==='canal-loop')!.text,{exact:true})).toHaveCount(0);
 const expectPublic = async () => {
  await page.getByRole('button',{name:'Show list',exact:true}).click();
  const audiences = page.locator('.post-card .audience');
  await expect(audiences.first()).toBeVisible();
  expect(await audiences.evaluateAll(items=>items.map(item=>item.getAttribute('title')))).toEqual(
   Array(await audiences.count()).fill('Public'),
  );
 };
 await preview(page,'pages/ProfilePage','public');await expectPublic();
 await preview(page,'pages/ProfilePage','own');
 await page.getByRole('button',{name:'Show list',exact:true}).click();
 await expect(page.getByText(posts.find(post=>post.id==='my-community-note')!.text,{exact:true})).toBeVisible();
 await page.goto(page.url()+'&view=public');await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
 await expectPublic();
 await healthy(page);
});


test('sample population is stable, fictional and spread across cities',()=>{
 const small=examplePopulation(24),large=examplePopulation(480);
 expect(large.slice(0,24)).toEqual(small);
 expect(new Set(large.map(person=>person.id)).size).toBe(480);
 expect(new Set(large.map(person=>person.name)).size).toBe(480);
 expect(large.every(person=>person.id.startsWith('example-person-')&&person.connected&&person.currentCity)).toBe(true);
 const groups=peopleCircles(large,context,'fixed');
 expect(groups.map(group=>group.title)).toEqual(['Berlin','Potsdam','Leipzig','Dresden','Hamburg']);
 expect(groups.map(group=>group.distanceKm)).toEqual([0,35,150,165,255]);
});

test('synthetic profiles open correctly and only interactions persist across reduced population',async({page})=>{
 await page.addInitScript(()=>localStorage.setItem('socialhub-demo-settings-v1',JSON.stringify({nearbyPeople:480,profileCards:'background'})));
 await preview(page,'pages/PeoplePage');
 const card=page.locator('[data-person-id="example-person-180"]'),id=await card.getAttribute('data-person-id');
 const name=examplePopulation(480).find(person=>person.id===id)!.name;
 await card.getByRole('button').click();
 await expect(page.getByRole('heading',{name,exact:true})).toBeVisible();
 await page.getByRole('button',{name:'Following',exact:true}).or(page.getByRole('button',{name:'Follow',exact:true})).click();
 const stored=await page.evaluate(()=>JSON.parse(localStorage.getItem('socialhub-ui-demo-v1')!));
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
 await expect(page.getByText('From Hamburg, Germany · @example.480',{exact:true})).toHaveCount(0);
 await page.getByRole('tab',{name:'About me',exact:true}).click();
 await expect(page.getByText('From Hamburg, Germany · @example.480',{exact:true})).toBeVisible();
 await healthy(page);
});
