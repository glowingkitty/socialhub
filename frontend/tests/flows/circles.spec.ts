import {test,expect,type Page} from '@playwright/test';
import {healthy} from '../helpers';
import {posts,people} from '../../src/lib/fixtures';
const personOrder=(page:Page)=>page.locator('[data-person-id]').evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-person-id')));
const feedPosts=(page:Page)=>page.locator('#main-content [data-post-id]');
const postOrder=(page:Page)=>feedPosts(page).evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-post-id')));

test('People circles preserve seeded order through filters, profile interactions and reload',async({page},info)=>{
 await page.goto('/#people');await expect(page.locator('.section-group').first()).toBeVisible();const groupCount=await page.locator('.section-group').count();
 const initial=await personOrder(page);expect(new Set(initial).size).toBe(initial.length);
 await expect(page.locator('[data-group^="circle-e:"] [data-person-id="jonas"]')).toBeAttached();
 await expect(page.locator('[data-group^="circle-e:"] [data-person-id="emil"]')).toBeAttached();
 await expect(page.locator('[data-group^="circle-e:"] [data-person-id="ines"]')).toBeAttached();
 await page.getByRole('button',{name:'Search and filter',exact:true}).click();
 await page.getByRole('tab',{name:'Close friends',exact:true}).click();
 // The filter narrows the list to close friends: in town now, here, then other cities.
 await expect(page.locator('.section-group').first()).toHaveAttribute('data-group','in-town');
 const closeKeys=await page.locator('.section-group').evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-group')!));
 expect(closeKeys.slice(0,2)).toEqual(['in-town','met-local']);expect(closeKeys.slice(2).every(key=>key.startsWith('circle-c:'))).toBe(true);
 await page.getByRole('tab',{name:'Nearby',exact:true}).click();expect(await personOrder(page)).toEqual(initial);
 await page.getByRole('button',{name:'Show results',exact:true}).click();
 await page.getByRole('button',{name:"View Marco's profile",exact:true}).click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});await expect(pane.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();
 await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);expect(await personOrder(page)).toEqual(initial);
 await page.getByRole('button',{name:'Search and filter',exact:true}).click();
 await page.getByRole('tab',{name:'Discover',exact:true}).click();
 await page.getByRole('button',{name:'Show results',exact:true}).click();
 await page.getByRole('button',{name:"View Amina's profile",exact:true}).click();
 await expect(pane.getByRole('button',{name:'Follow',exact:true})).toBeVisible();await expect(pane.getByRole('button',{name:'We’ve met',exact:true})).toBeVisible();
 await pane.getByRole('button',{name:'Back to people',exact:true}).click();
 await page.getByRole('button',{name:'Search and filter',exact:true}).click();
 await page.getByRole('tab',{name:'Nearby',exact:true}).click();expect(await personOrder(page)).toEqual(initial);
 await page.getByRole('button',{name:'Show results',exact:true}).click();
 await page.reload();await expect(page.locator('.section-group')).toHaveCount(groupCount);expect(await personOrder(page)).toEqual(initial);
 await healthy(page);await page.screenshot({path:info.outputPath('people-circles.png'),animations:'disabled'});
});

test('Posts share circle hierarchy with real audience filters and independent author panes',async({page},info)=>{
 await page.goto('/#posts');await expect(page.locator('.section-group').first()).toBeVisible();const groupCount=await page.locator('.section-group').count();
 const initial=await postOrder(page);expect(new Set(initial).size).toBe(initial.length);
 const assertConsent=async()=>{
  const visible=await postOrder(page);
  const invalid=posts.filter(post=>visible.includes(post.id)&&post.authorId!=='me'&&post.audience==='met'&&!people.find(person=>person.id===post.authorId)?.connected).map(post=>post.id);expect(invalid).toEqual([]);
 };
 await assertConsent();await page.getByRole('button',{name:'Search and filter',exact:true}).click();
 await page.getByRole('combobox',{name:'Post visibility',exact:true}).selectOption('public');
 const publicOrder=await postOrder(page);expect(publicOrder.length).toBeLessThan(initial.length);await assertConsent();
 await page.getByRole('combobox',{name:'Post visibility',exact:true}).selectOption('met');
 const metOrder=await postOrder(page);expect(metOrder.length).toBeGreaterThan(0);expect(metOrder.every(id=>!publicOrder.includes(id))).toBe(true);await assertConsent();
 await page.getByRole('combobox',{name:'Post visibility',exact:true}).selectOption('all');
 await page.getByRole('tab',{name:'Following',exact:true}).click();await assertConsent();
 await page.getByRole('tab',{name:'Discover',exact:true}).click();await assertConsent();
 const discover=await postOrder(page);expect(discover.length).toBeGreaterThan(0);
 await page.getByRole('tab',{name:'Nearby',exact:true}).click();expect(await postOrder(page)).toEqual(initial);
 await page.getByRole('button',{name:'Show results',exact:true}).click();
 const first=page.locator('#main-content .post-entry').first();await first.locator('button.author').click();
 await expect(page.getByRole('region',{name:'Profile details',exact:true})).toBeVisible();expect(new URL(page.url()).hash).toBe('#posts');
 await page.getByRole('region',{name:'Profile details',exact:true}).getByRole('button',{name:'Back to posts',exact:true}).click();
 await page.reload();await expect(page.locator('.section-group')).toHaveCount(groupCount);expect(await postOrder(page)).toEqual(initial);
 await healthy(page);await page.screenshot({path:info.outputPath('post-circles.png'),animations:'disabled'});
});

test('unshared follower presence cannot be found through People search or leak met posts',async({page})=>{
 const fixtures=await import('../../src/lib/fixtures');
 const saved={...structuredClone({...fixtures}),schemaVersion:4};
 const jonas=saved.people.find(person=>person.id==='jonas')!;jonas.currentCity='PrivateCity';jonas.location='LegacyTravelCity';jonas.homeCity='Berlin';
 await page.addInitScript(saved=>localStorage.setItem('socialhub-ui-demo-v1',JSON.stringify(saved)),saved);
 await page.goto('/#people');await expect(page.locator('.section-group').first()).toBeVisible();
 await page.getByRole('button',{name:'Search and filter',exact:true}).click();
 const search=page.getByRole('textbox',{name:'Search people',exact:true});
 for(const query of ['PrivateCity','LegacyTravelCity']){await search.fill(query);await expect(page.locator('[data-person-id="jonas"]')).toHaveCount(0);await expect(page.getByText('No people match. Try another name or explore Discover.',{exact:true})).toBeVisible();}
 await search.fill('Berlin');await expect(page.locator('[data-person-id="jonas"]')).toBeVisible();
 await page.getByRole('button',{name:'Show results',exact:true}).click();
 await page.getByRole('button',{name:"View spokeandsteel.cc's profile",exact:true}).click();
 const pane=page.getByRole('region',{name:'Profile details',exact:true});await expect(pane).toBeVisible();
 await pane.getByRole('button',{name:'Show list',exact:true}).click();
 await expect(pane.getByText(posts.find(post=>post.id==='canal-loop')!.text,{exact:true})).toHaveCount(0);
 await expect(pane.getByText(posts.find(post=>post.id==='jonas-public-notebook')!.text,{exact:true})).toBeVisible();
 await pane.getByRole('tab',{name:'About me',exact:true}).click();await expect(pane.getByText('From Berlin, Germany',{exact:true})).toBeVisible();
 expect(await page.evaluate(()=>JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1')!).people.find((person:any)=>person.id==='jonas').currentCity)).toBe('PrivateCity');
 await healthy(page);
});
