import {chromium,expect} from '@playwright/test';
import {writeFile,mkdir} from 'node:fs/promises';
const base=process.argv[2];if(!base?.startsWith('https://'))throw Error('Pass the HTTPS deployment URL.');
const results=[];
for(const path of ['/','/people','/posts','/events','/spaces','/chats','/add_contact','/profile','/dev/preview','/dev/artboards','/palettes/index.html','/proof/index.html','/robots.txt','/images/marco.jpg','/figma/profile-share-group49.svg','/proof/refinement-phone.mp4','/proof/refinement-phone.vtt','/proof/refinement-laptop.mp4','/proof/refinement-compact.mp4','/media/studio-moment.mp4']){
 const response=await fetch(new URL(path,base));const robots=response.headers.get('x-robots-tag');if(!response.ok||!robots?.includes('noindex'))throw Error(`${path}: ${response.status}, indexing header ${robots}`);if(path==='/robots.txt'&&!(await response.text()).includes('Disallow: /'))throw Error('robots exclusion missing');results.push({path,status:response.status,robots});if(path!=='/robots.txt')await response.body?.cancel();
}
const browser=await chromium.launch();
try{for(const viewport of [{width:162,height:613},{width:390,height:844},{width:768,height:1024},{width:1512,height:982}]){
 const context=await browser.newContext({viewport,timezoneId:'Europe/Berlin',reducedMotion:'reduce'});const page=await context.newPage();const errors=[];page.on('pageerror',e=>errors.push(e.message));
 for(const section of ['people','posts','events','spaces','chats','add_contact','profile']){
  await page.goto(new URL(`/?palette=orchid#${section}`,base).href);
  await expect(page.locator('html')).toHaveAttribute('data-palette','orchid');
  // Assert the actual visible product surface; map headings are intentionally
  // screen-reader-only, and the scanner intentionally covers the app navigation.
  if(section==='people'){await expect(page.getByRole('button',{name:"View Marco's profile",exact:true})).toBeVisible();await expect(page.locator('.section-group')).toHaveCount(11);await expect(page.getByRole('heading',{level:2,name:'Berlin',exact:true}).first()).toBeVisible();}
  if(section==='posts'){await expect(page.getByRole('button',{name:'Like post',exact:true}).first()).toBeVisible();await expect(page.locator('.section-group')).toHaveCount(9);await expect(page.getByRole('form',{name:'Create a post'})).toBeVisible();await expect(page.locator('#main-content [data-author-id=me]')).toHaveCount(1);await expect(page.locator('#main-content .latest-own-row[data-pinned-post]')).toHaveAttribute('data-post-id','my-workbench-update');}
  if(section==='events'){await expect(page.getByRole('region',{name:'Map of events',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true})).toBeVisible();}
  if(section==='spaces'){await expect(page.getByRole('region',{name:'Map of community spaces',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'View xHain Hack & Makespace',exact:true})).toBeVisible();}
  if(section==='chats')await expect(page.getByRole('button',{name:/Open conversation with Christopher/})).toBeVisible();
  if(section==='profile')await expect(page.getByRole('tab',{name:'About me',exact:true})).toBeVisible();
  if(section==='add_contact'){await expect(page.getByRole('textbox',{name:'Search SocialHub username',exact:true})).toBeVisible();if(viewport.width>260){await expect(page.getByRole('heading',{name:'Tap via NFC or scan QR code',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Add a contact manually',exact:true})).toBeInViewport();}}
  else if(viewport.width<=260){await expect(page.getByRole('button',{name:section==='profile'?'Back to people':'Switch section',exact:true})).toBeVisible();}
  else{const nav=page.getByRole('navigation',{name:'Main navigation'});await expect(nav).toBeVisible();await expect(nav.getByRole('link')).toHaveCount(5);}
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);
  const broken=await page.locator('img').evaluateAll(images=>images.filter(image=>image.complete&&image.naturalWidth===0).map(image=>image.src));expect(broken).toEqual([]);
 }
 await page.goto(new URL('/?palette=lagoon&theme=dark#people',base).href);
 await expect(page.locator('html')).toHaveAttribute('data-theme','dark');
 if(viewport.width<=260)await expect(page.locator('body')).toHaveCSS('background-color','rgb(0, 0, 0)');
 expect(errors).toEqual([]);results.push({viewport,sections:7,darkMode:true,pageErrors:errors});await context.close();
}}finally{await browser.close();}
await mkdir('test-results',{recursive:true});await writeFile('test-results/deployment-smoke.json',JSON.stringify({base,checkedAt:new Date().toISOString(),results},null,2)+'\n');console.log('Deployed routing, noindex headers, robots exclusion, and all seven screens passed at compact, phone, tablet and desktop widths.');
