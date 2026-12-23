import { chromium, expect } from '@playwright/test';
import { mkdir, writeFile, readFile, readdir, stat, copyFile, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { generatedPostPhoto } from './proof-steps/posts-discovery.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const output=process.env.PROOF_OUTPUT_DIR ? path.resolve(process.env.PROOF_OUTPUT_DIR) : path.join(root,'static/proof');
const sourceDir=path.join(root,'test-results/proof-source');
const baseURL=process.env.PROOF_BASE_URL||'http://127.0.0.1:5187';
const devices={phone:{width:390,height:844},laptop:{width:1440,height:900},compact:{width:162,height:613},tablet:{width:768,height:1024}};
const validationOnly=process.env.PROOF_VALIDATE_ONLY==='1';
const resume=process.env.PROOF_RESUME==='1';
// Current proof covers the present hash navigation and persistent-pane contract.
// Older scenarios remain explicit opt-in historical recordings until migrated.
const selectedClips=process.env.PROOF_CLIPS?.split(',').filter(Boolean)??['refinement-phone','refinement-laptop','refinement-compact'];
const hash=data=>createHash('sha256').update(data).digest('hex');
async function files(dir){const result=[];for(const name of (await readdir(dir)).sort()){const full=path.join(dir,name);if((await stat(full)).isDirectory())result.push(...await files(full));else result.push(full);}return result;}
const sourceHash=hash(Buffer.concat(await Promise.all((await files(path.join(root,'src'))).map(async file=>Buffer.concat([Buffer.from(path.relative(root,file)+'\n'),await readFile(file)])))));
const captureScriptSha256=hash(await readFile(fileURLToPath(import.meta.url)));
const manifest={captureScriptSha256,createdAt:new Date().toISOString(),sourceHash,baseURL,visualReview:'pending',note:'Assertions passed when each clip was recorded. Human/agent frame review is required before a visual pass.',clips:[]};
await mkdir(output,{recursive:true});await mkdir(sourceDir,{recursive:true});
if(resume){
 const existing=JSON.parse(await readFile(path.join(output,'manifest.json'),'utf8'));
 if(existing.sourceHash!==sourceHash)throw Error('Cannot resume: application source changed.');
 for(const clip of existing.clips)for(const [file,expected] of [[path.join(output,clip.video),clip.videoSha256],[path.join(output,clip.captions),clip.captionSha256],[path.join(root,clip.sourceVideo),clip.sourceSha256]])if(hash(await readFile(file))!==expected)throw Error(`Cannot resume: evidence hash mismatch ${file}`);
 Object.assign(manifest,existing,{resumedAt:new Date().toISOString(),captureInterruption:'Continued filtered capture after verifying unchanged application source and all previous source/video/caption hashes.'});
 console.log(`Resuming ${existing.clips.length} verified clips on unchanged source ${sourceHash}`);
}

try { await fetch(baseURL+'/people'); } catch { throw Error('Start the local app with pnpm --dir frontend dev before running proof.'); }
const browser=await chromium.launch();
const checkpointDelay=name=>validationOnly?0:['community','connections','public-profile','share-presets','portrait-media','desktop-contacts','desktop-panels','compact-community','compact-connections','tablet-community'].includes(name)?2400:1200;
async function healthy(page){await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);const dialogOverflow=await page.locator('dialog:visible').evaluateAll(dialogs=>dialogs.filter(dialog=>dialog.scrollWidth>dialog.clientWidth+1).map(dialog=>({label:dialog.getAttribute('aria-label'),scrollWidth:dialog.scrollWidth,clientWidth:dialog.clientWidth})));expect(dialogOverflow,'Visible dialogs must not clip horizontal content').toEqual([]);const broken=await page.locator('img').evaluateAll(images=>images.filter(image=>image.complete&&image.naturalWidth===0).map(image=>image.src));expect(broken).toEqual([]);}
async function bare(page,name,variant='',props){await page.goto(`${baseURL}/dev/preview/${name}?chrome=0&palette=terracotta&width=${page.viewportSize().width}${variant?'&variant='+encodeURIComponent(variant):''}${props?'&props='+encodeURIComponent(JSON.stringify(props)):''}`);await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();await expect(page.locator('.preview-toolbar')).toHaveCount(0);await referenceGeometry(page,name);}
async function referenceGeometry(page,name){
 if(page.viewportSize().width!==390)return;
 const height=page.viewportSize().height;
 const slots={ShareProfile:[['.top-circle',-98,587,587],['.qr-card',99,236,236],['.portrait-wrap',397,170,170],['.bottom-circle',height-74,587,587]],ProfileHeader:[['.header-circle',-420,587,587],['.portrait',82,170,170],['.actions',380,306,44]],ContactForm:[['.top-circle',-424,587,587],['.photo-circle',93,170,170],['.platforms',294,328,46],['input[placeholder="Name"]',348,328,46]]}[name];
 if(!slots)return;
 for(const [selector,y,width,height] of slots){const box=await page.locator(selector).boundingBox();expect(box,`${name} ${selector} reference slot`).toBeTruthy();expect(Math.abs(box.y-y)).toBeLessThan(2);expect(Math.abs(box.width-width)).toBeLessThan(2);expect(Math.abs(box.height-height)).toBeLessThan(2);expect(Math.abs(box.x+box.width/2-195)).toBeLessThan(2);}
}
async function listen(page,event='preview-action',target='document'){await page.evaluate(({event,target})=>{window.__proofEvents=[];(target==='document'?document:window).addEventListener(event,e=>window.__proofEvents.push(e.detail));},{event,target});}
async function happened(page,value){await expect.poll(()=>page.evaluate(()=>window.__proofEvents)).toContainEqual(value);}
function time(seconds){const milliseconds=Math.max(0,Math.round(seconds*1000));return `${String(Math.floor(milliseconds/3600000)).padStart(2,'0')}:${String(Math.floor(milliseconds/60000)%60).padStart(2,'0')}:${String(Math.floor(milliseconds/1000)%60).padStart(2,'0')}.${String(milliseconds%1000).padStart(3,'0')}`;}
function media(command,args){const result=spawnSync(command,args,{timeout:60000,encoding:'utf8',maxBuffer:1024*1024});if(result.status!==0)throw Error(`${command} failed: ${result.stderr?.slice(-1600)}`);return result.stdout;}
async function capture(name,title,device,initial,scenario){
 if(selectedClips&&!selectedClips.includes(`${name}-${device}`))return;
 if(resume&&manifest.clips.some(clip=>clip.id===`${name}-${device}`))return;
 console.log(`${validationOnly?'Validating':'Recording'} ${name} (${device})`);
 const viewport=devices[device];const directory=path.join(sourceDir,`${name}-${device}-${Date.now()}`);await mkdir(directory,{recursive:true});
 const context=await browser.newContext({viewport,timezoneId:'Europe/Berlin',...(validationOnly?{}:{recordVideo:{dir:directory,size:viewport}}),reducedMotion:['bottomnav','desktop-panels','refinement'].includes(name)?'no-preference':'reduce'});
 const start=Date.now();const page=await context.newPage();const errors=[];page.on('pageerror',error=>errors.push(error.message));
 const cues=[];let ready=0;
 const checkpoint=async(text)=>{if(name==='refinement')await page.waitForTimeout(300);await healthy(page);cues.push({start:(Date.now()-start)/1000,text});await page.waitForTimeout(checkpointDelay(name));};
 try{
  await initial(page);await page.evaluate(()=>document.fonts.ready);await page.waitForTimeout(350);ready=(Date.now()-start)/1000;await checkpoint(title);await scenario(page,checkpoint);await healthy(page);expect(errors).toEqual([]);await page.waitForTimeout(700);
 }catch(error){await context.close();throw Error(`${name}/${device}: ${error.message}`);}
 if(validationOnly){await context.close();console.log(`Validated ${name}-${device}`);return;}
 const video=page.video();await context.close();const source=await video.path();
 const id=`${name}-${device}`;const destination=path.join(output,id+'.mp4');const trim=Math.max(0,ready-.25);
 media('ffmpeg',['-y','-loglevel','error','-ss',String(trim),'-i',source,'-an','-c:v','libx264','-preset','fast','-crf','23','-pix_fmt','yuv420p','-movflags','+faststart',destination]);
 const duration=Number(media('ffprobe',['-v','error','-show_entries','format=duration','-of','default=noprint_wrappers=1:nokey=1',destination]).trim());
 if(duration>35)throw Error(`${id} is ${duration.toFixed(1)}s; shorten capture actions before publication.`);
 const adjusted=cues.map((cue,index)=>({start:Math.max(0,cue.start-trim),end:Math.min(duration,index+1<cues.length?cues[index+1].start-trim:duration),text:cue.text}));
 const vtt='WEBVTT\n\n'+adjusted.map((cue,index)=>`${index+1}\n${time(cue.start)} --> ${time(cue.end)}\n${cue.text}\n`).join('\n');
 for(const cue of adjusted)if(cue.end<=cue.start||cue.end>duration+.001)throw Error('Invalid caption timing');
 await writeFile(path.join(output,id+'.vtt'),vtt);
 const frameDir=path.join(output,'frames',id);await rm(frameDir,{recursive:true,force:true});await mkdir(frameDir,{recursive:true});
 // Prioritize each settled action, opening and final state; fill remaining
 // review slots with five-second samples without dropping action boundaries.
 const finalStamp=Math.max(0,duration-.25);
 const boundaries=[0,...adjusted.slice(1).map(cue=>Math.min(duration-.01,cue.start)),finalStamp].sort((a,b)=>a-b).filter((value,index,array)=>array.findIndex(other=>Math.abs(value-other)<.2)===index);
 let stamps=boundaries.length<=12?boundaries:Array.from({length:12},(_,index)=>boundaries[Math.round(index*(boundaries.length-1)/11)]);
 for(let sample=5;sample<duration&&stamps.length<12;sample+=5)if(!stamps.some(stamp=>Math.abs(stamp-sample)<.2))stamps.push(sample);
 stamps.sort((a,b)=>a-b);
 const frames=[];for(let index=0;index<stamps.length;index++){const timestamp=stamps[index];const filename=`frame-${String(index).padStart(2,'0')}.png`;media('ffmpeg',['-y','-loglevel','error','-ss',String(timestamp),'-i',destination,'-frames:v','1',path.join(frameDir,filename)]);frames.push({timestamp,path:`frames/${id}/${filename}`});}
 const clip={id,title,device,viewport,duration,video:id+'.mp4',captions:id+'.vtt',videoSha256:hash(await readFile(destination)),captionSha256:hash(vtt),sourceVideo:path.relative(root,source),sourceSha256:hash(await readFile(source)),readyTimestamp:ready,trimLeadingSeconds:trim,frames,assertions:'passed',visualReview:'pending'};
 manifest.visualReview='pending';delete manifest.review;delete manifest.reviewSha256;delete manifest.reviewedAt;manifest.clips.push(clip);await writeFile(path.join(output,'manifest.json'),JSON.stringify(manifest,null,2)+'\n');console.log(`Saved ${id}: ${duration.toFixed(1)}s, ${frames.length} review frames`);
}
const nav=(page,name)=>page.getByRole('navigation',{name:'Main navigation'}).getByRole('link',{name,exact:true});
const components=[
 ['PostShare','Share a post with recent contacts and groups.',async(p,c)=>{const share=p.getByRole('region',{name:'Share post'});const send=share.getByRole('button',{name:'Send',exact:true});await expect(send).toBeDisabled();await expect(share.getByRole('img',{name:'QR code for this post'})).toBeVisible();await share.getByRole('button',{name:'Christopher',exact:true}).click();await share.getByRole('button',{name:'Friday Makers, group'}).click();await expect(send).toBeEnabled();await c('Select a contact and group to enable Send.');await send.click();await expect(share.getByText('Sent to Christopher and Friday Makers.')).toBeVisible();await c('Send the post link to both local chats.');}],
 ['PostComposer','Compose a local photo post.',async(p,c)=>{const form=p.getByRole('form',{name:'Create a post'});await expect(form.getByRole('button',{name:'Post',exact:true})).toBeDisabled();await c('The post starts with text and attachment controls.');const chooser=p.waitForEvent('filechooser');await form.getByRole('button',{name:'Add photos or a video'}).click();await (await chooser).setFiles(await generatedPostPhoto(p));await expect(form.getByAltText('Photo preview')).toBeVisible();await expect(form.getByRole('button',{name:'Post',exact:true})).toBeEnabled();await c('The local photo preview is ready to post.');}],
 ['ProfileCard','View people nearby.',async(p,c)=>{await listen(p);await p.getByRole('button',{name:"View Marco's profile"}).click();await happened(p,'profile');await c('A person’s card opens their profile.');}],
 ['PostCard','Read posts from people you have met.',async(p,c)=>{await p.getByRole('button',{name:'Like post',exact:true}).click();await expect(p.getByRole('button',{name:'Unlike post'})).toBeVisible();await c('Like a post from your community.');await p.locator('[data-post-action="comments"]').click();await p.getByRole('textbox',{name:'Add a comment'}).fill('See you next Friday!');await p.getByRole('button',{name:'Post',exact:true}).click();await expect(p.getByText('See you next Friday!',{exact:false})).toBeVisible();await expect(p.locator('.counts')).toHaveText('2 · Lena and Alex');await c('Keep the conversation going with a comment.');}],
 ['BottomNav','Navigate between the five sections.',async(p,c)=>{await expect(p.getByRole('link')).toHaveCount(5);const people=p.getByRole('link',{name:'People',exact:true}),events=p.getByRole('link',{name:'Events',exact:true});await people.hover();await p.waitForTimeout(220);await c('Hover over People.');await events.hover();await p.waitForTimeout(220);await c('Hover over Events.');await events.evaluate(element=>element.addEventListener('click',event=>event.preventDefault(),{once:true}));await p.mouse.down();await p.waitForTimeout(180);await c('Press and hold the navigation control.');await p.mouse.up();await p.waitForTimeout(220);await p.keyboard.press('Tab');await events.focus();await c('Release the control and show keyboard focus.');}],
 ['GatheringCard','Open an event card.',async(p,c)=>{await listen(p,'preview-open','window');await p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();await happened(p,null);await c('Open an event to see the details.');}],
 ['CommunityMap','Explore an illustrative map of nearby events.',async(p,c)=>{await listen(p,'preview-map-select','window');await p.getByRole('button',{name:'View Neurodivergent Crafting Night on events map',exact:true}).click();await happened(p,'crafting');await c('Select a place to explore what is happening there.');}],
 ['ChatListItem','Open a conversation.',async(p,c)=>{await listen(p,'preview-open-chat','window');await p.getByRole('button',{name:/Open conversation with Christopher/}).click();await happened(p,null);await c('A chat card opens your conversation.');}],
 ['MessageBubble','Read a message.',async(p,c)=>{await expect(p.getByText('How was your weekend?',{exact:false})).toBeVisible();await c('Messages wrap naturally, with a readable timestamp.');}],
 ['MessageComposer','Write a message.',async(p,c)=>{await listen(p,'preview-send-message','window');await p.getByRole('textbox',{name:'Message',exact:true}).fill('See you at crafting night!');await c('Write a message to your people.');await p.getByRole('textbox',{name:'Message',exact:true}).press('Enter');await happened(p,'See you at crafting night!');await expect(p.getByRole('textbox',{name:'Message',exact:true})).toHaveValue('');await c('Press Enter to send.');}],
 ['ProfileHeader','View a profile.',async(p,c)=>{await listen(p);await p.getByRole('button',{name:'Follow',exact:true}).click();await happened(p,'follow');await c('Follow, say hello, or ask to confirm where you met.');}],
 ['ContactForm','Enter a contact.',async(p,c)=>{await listen(p);await p.getByRole('button',{name:'Save contact'}).click();await expect(p.getByRole('alert')).toBeInViewport();await c('A name, account or phone is required before saving.');await p.getByLabel('Name',{exact:true}).fill('Robin Lee');await p.getByLabel('Phone number').fill('+49 30 123456');await p.getByRole('button',{name:'Save contact'}).click();await expect.poll(()=>p.evaluate(()=>window.__proofEvents.length)).toBe(1);await c('Submit the contact through the form.');}],
 ['ShareProfile','Share a profile with the QR code.',async(p,c)=>{await expect(p.getByRole('img',{name:/QR code opening/})).toBeVisible();await p.getByRole('button',{name:'Select what to share',exact:true}).click();const settings=p.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByRole('button',{name:'Keep in touch',exact:true}).click();await expect(settings.getByRole('checkbox',{name:'Email',exact:true})).toBeChecked();await c('Choose what to share.');await settings.getByRole('button',{name:'Done',exact:true}).click();await p.getByRole('button',{name:/says you have met. Respond to request/}).click();const request=p.getByRole('dialog',{name:'Respond to meeting request',exact:true});await expect(request.getByRole('button',{name:'Accept connection',exact:true})).toBeVisible();await c('Respond to a meeting request.');await request.getByRole('button',{name:'Decline',exact:true}).click();await expect(p.getByRole('button',{name:/says you have met. Respond to request/})).toHaveCount(0);await c('Decline the sample request.');}]
];
try{
 // Verify focused component behavior before broader route recordings.
 for(const device of ['phone','laptop']){
  for(const [name,title,scenario] of components){if(device==='laptop'&&!['PostComposer','PostShare','PostCard','BottomNav','GatheringCard','CommunityMap'].includes(name))continue;await capture(name.toLowerCase(),title,device,p=>bare(p,name),scenario);}
 }
 for(const device of ['phone','laptop']){
  await capture('community','Browse people, posts, events, and spaces.',device,async p=>{await p.goto(baseURL+'/people?palette=terracotta');await expect(p.getByRole('heading',{name:'People nearby in Berlin'})).toBeVisible();},async(p,c)=>{
   await p.getByRole('button',{name:"View Amina's profile"}).click();await expect(p.getByRole('heading',{name:'Amina',exact:true})).toBeVisible();await c('Open a person’s profile.');
   await p.getByRole('button',{name:'Follow',exact:true}).click();await expect(p.getByRole('button',{name:'Following',exact:true})).toBeVisible();await nav(p,'Posts').click();await p.getByRole('button',{name:'Like post',exact:true}).first().click();await expect(p.getByRole('button',{name:'Unlike post'}).first()).toBeVisible();await c('Follow a person and like a post.');
   await nav(p,'Events').click();await p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();await p.getByRole('button',{name:'Join event',exact:true}).click();await expect(p.getByRole('button',{name:'Going · Leave event'})).toBeVisible();await c('Join an event and make a plan to meet.');
   await p.getByRole('button',{name:'xHain Hack & Makespace ↗',exact:true}).click();await p.getByRole('button',{name:'Save',exact:true}).click();await expect(p.getByRole('button',{name:'Saved',exact:true})).toBeVisible();await c('Explore the venue and save a place to come back to.');
  });
  await capture('connections','Use chats, contact requests, and your profile.',device,async p=>{await p.goto(baseURL+'/chats?palette=lagoon');await expect(p.getByRole('heading',{name:/Recent chats from/})).toBeVisible();},async(p,c)=>{
   await p.getByRole('button',{name:/Open conversation with Christopher/}).click();await p.getByRole('textbox',{name:'Message',exact:true}).fill('See you at crafting night!');await p.getByRole('textbox',{name:'Message',exact:true}).press('Enter');await expect(p.getByRole('log',{name:'Messages'}).getByText('See you at crafting night!',{exact:true})).toBeVisible();await c('Send a message to someone you know.');
   await p.goto(baseURL+'/add_contact?palette=lagoon');await p.getByRole('textbox',{name:'Search SocialHub username',exact:true}).fill('marco');await p.locator('.results').getByRole('button',{name:/Marco/}).click();await expect(p.getByRole('heading',{name:'You found Marco.'})).toBeVisible();await c('A scan opens a profile; connection is always your choice.');await p.getByRole('button',{name:'Send connection request',exact:false}).click();await expect(p.getByRole('heading',{name:'Connection request sent.'})).toBeVisible();await c('Send a request; personal details stay private until acceptance.');
   await p.goto(baseURL+'/profile?palette=lagoon');await p.getByRole('tab',{name:'About me',exact:true}).click();const about=p.getByTestId('about-private');await about.getByRole('button').click();await about.getByRole('textbox').fill('Here for good people and creative afternoons.');await about.getByRole('button',{name:/^Save/}).click();await expect(p.getByText('Here for good people and creative afternoons.')).toBeVisible();await c('Edit your profile description.');
  });
 }

 // Expanded saved-artboard states: each clip uses a fresh local demo context.
 await capture('public-profile','Explore the public profile and its content tabs.','phone',async p=>{
  await p.goto(baseURL+'/people?person=marco&view=public');await expect(p.getByRole('button',{name:'Signup',exact:true})).toBeVisible();
 },async(p,c)=>{
  await p.getByRole('button',{name:'Signup',exact:true}).click();const signup=p.getByRole('dialog',{name:'Create a demo profile',exact:true});await expect(signup.getByRole('textbox',{name:'Name',exact:true})).toBeVisible();await c('The public profile opens a browser-local demo signup form.');await signup.getByRole('button',{name:'Close signup',exact:true}).click();
  await p.getByRole('tab',{name:'About me',exact:true}).click();await expect(p.getByText('Personal contact details are shared after a meeting request is accepted.')).toBeVisible();await c('About me keeps personal contact details private.');
  await p.getByRole('tab',{name:'We both have met',exact:true}).click();await expect(p.getByRole('heading',{name:'Familiar faces',exact:true})).toBeVisible();await c('Browse the familiar-faces tab.');
  await p.getByRole('tab',{name:'Events',exact:true}).click();await expect(p.locator('.narrow .gathering').first()).toBeVisible();await c('See events shown on the profile.');
  await p.getByRole('tab',{name:'Projects',exact:true}).click();await p.getByRole('button',{name:/^View project /}).first().click();const project=p.getByRole('dialog').filter({has:p.getByRole('button',{name:'Close project',exact:true})});await expect(project.getByRole('heading',{name:'People making together',exact:true})).toBeVisible();await c('Open a project to see the people making it together.');await project.getByRole('button',{name:'Close project',exact:true}).click();
 });
 await capture('share-presets','Choose a saved sharing profile.','phone',async p=>{await bare(p,'ShareProfile');},async(p,c)=>{
  await p.getByRole('button',{name:'Select what to share',exact:true}).click();const settings=p.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByRole('combobox',{name:'Profile preset',exact:true}).selectOption('community');await settings.getByRole('textbox',{name:'Shared display name',exact:true}).fill('Alex at the studio');await settings.getByRole('checkbox',{name:'Email',exact:true}).check();await settings.getByRole('checkbox',{name:'Phone',exact:true}).uncheck();await c('Choose a saved preset, shared name, and contact channels.');await settings.getByRole('button',{name:'Done',exact:true}).click();await expect(p.getByRole('heading',{name:'Alex at the studio',exact:true})).toBeVisible();await expect(p.getByRole('button',{name:'Show Phone',exact:true})).toHaveCount(0);await p.getByRole('button',{name:'Show Signal',exact:true}).click();await expect(p.locator('.channel-value')).toBeVisible();await c('The selected name and available sample channels update.');
  await p.getByRole('button',{name:'Select what to share',exact:true}).focus();await p.keyboard.press('ArrowRight');await expect(p.getByRole('heading',{name:'Alex',exact:true})).toBeVisible();await expect(p.getByRole('button',{name:'Show Signal',exact:true})).toHaveCount(0);await c('Switch to the public preset with the keyboard.');await p.keyboard.press('ArrowLeft');await expect(p.getByRole('heading',{name:'Alex at the studio',exact:true})).toBeVisible();await expect.poll(()=>p.evaluate(()=>JSON.parse(globalThis.__shStored('socialhub-ui-demo-v1')).sharePresets.find(p=>p.id==='community').displayName)).toBe('Alex at the studio');await c('Return to the saved community preset.');
 });
 await capture('portrait-media','Open portrait video and choose when it plays.','phone',async p=>{
  await bare(p,'PostCard','video');await p.locator('.post-media').first().scrollIntoViewIfNeeded();await expect(p.getByRole('dialog',{name:'Fullscreen post media',exact:true})).toHaveCount(0);await expect(p.locator('video')).toHaveJSProperty('paused',true);await p.getByRole('button',{name:'Open video fullscreen',exact:true}).click();const viewer=p.getByRole('dialog',{name:'Fullscreen post media',exact:true});await expect(viewer).toBeVisible();await expect(viewer.locator('video')).toHaveJSProperty('paused',true);await viewer.getByRole('button',{name:'Play video',exact:true}).click();await expect.poll(()=>viewer.locator('video').evaluate(video=>video.currentTime)).toBeGreaterThan(.2);
 },async(p,c)=>{
  const viewer=p.getByRole('dialog',{name:'Fullscreen post media',exact:true});const video=viewer.locator('video');const started=await video.evaluate(element=>element.currentTime);await expect.poll(()=>video.evaluate(element=>element.currentTime)).toBeGreaterThan(started+.3);await c('Real video playback advances in the fullscreen viewer.');await viewer.getByRole('button',{name:'Unmute video',exact:true}).click();await expect(video).toHaveJSProperty('muted',false);await c('The sound control changes the video mute state.');await viewer.getByRole('button',{name:'Mute video',exact:true}).click();await expect(video).toHaveJSProperty('muted',true);await viewer.getByRole('button',{name:'Show comments',exact:true}).click();await viewer.getByRole('textbox',{name:'Add a comment',exact:true}).fill('Those colours made my afternoon.');await viewer.getByRole('button',{name:'Post',exact:true}).click();await expect(viewer.getByText('Those colours made my afternoon.',{exact:true})).toBeVisible();await c('Post a comment without leaving the video.');await viewer.getByRole('button',{name:'Close fullscreen media',exact:true}).click();await expect(viewer).toHaveCount(0);await c('Close the viewer and return to the portrait post.');
 });
 await capture('desktop-contacts','Use the desktop scanner and manual contact panel.','laptop',async p=>{await p.goto(baseURL+'/add_contact');await expect(p.getByRole('heading',{name:'Tap via NFC or scan QR code',exact:true})).toBeVisible();},async(p,c)=>{
  await p.getByRole('button',{name:'Add a contact manually',exact:true}).click();await expect(p.getByRole('textbox',{name:'Name',exact:true})).toBeVisible();await c('Manual entry keeps the People list beside the contact panel.');await p.getByRole('button',{name:'Save contact',exact:true}).click();await expect(p.getByRole('alert')).toBeInViewport();await p.getByRole('textbox',{name:'Name',exact:true}).fill('Nora Beck');await p.getByRole('textbox',{name:'Phone number',exact:true}).fill('+49 30 123456');await p.getByRole('button',{name:'Save contact',exact:true}).click();await expect(p.getByRole('region',{name:'Contact details'}).getByRole('heading',{name:'Nora Beck',exact:true})).toBeVisible();await expect.poll(()=>p.evaluate(()=>JSON.parse(globalThis.__shStored('socialhub-ui-demo-v1')).contacts.some(c=>c.name==='Nora Beck'))).toBe(true);await c('Validate the form and save a contact only in this browser.');await p.getByRole('region',{name:'Contact details'}).getByRole('link',{name:'Call +49 30 123456'}).hover();await c('The saved contact opens beside People with its ways to reach them.');
 });
 await capture('desktop-panels','Open and close the desktop profile panel.','laptop',async p=>{await p.goto(baseURL+'/people');await expect(p.getByRole('heading',{name:'People nearby in Berlin',exact:true})).toBeVisible();},async(p,c)=>{
  await p.getByRole('button',{name:"View Amina's profile",exact:true}).click();await expect(p.locator('.profile-pane')).toBeVisible();await expect.poll(()=>p.locator('.profile-pane').evaluate(el=>el.getBoundingClientRect().x)).toBeCloseTo(430,0);await c('The profile panel enters beside the People list.');await p.getByRole('button',{name:'Back to people',exact:true}).click();await expect(p.locator('.profile-pane')).toHaveCount(0);await p.getByRole('button',{name:'Search this section',exact:true}).click();await expect(p.getByRole('textbox',{name:'Search people',exact:true})).toBeVisible();await p.getByRole('button',{name:'Close search',exact:true}).click();await p.getByRole('button',{name:'Open settings',exact:true}).click();await expect(p.getByTestId('appearance-palette')).toBeVisible();await c('Open the working search and settings utilities.');await p.getByRole('button',{name:'Open settings',exact:true}).click();await nav(p,'Events').click();await p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();await expect(p.locator('article.detail')).toBeVisible();await c('Open an event in its desktop detail panel.');await p.locator('article.detail').getByRole('button',{name:'Events',exact:true}).click();await nav(p,'Spaces').click();await p.getByRole('button',{name:'View xHain Hack & Makespace',exact:true}).click();await expect(p.locator('article.detail').getByRole('heading',{name:'xHain Hack & Makespace',exact:true})).toBeVisible();await c('Open a space beside the remaining list.');await p.locator('article.detail').getByRole('button',{name:'Spaces',exact:true}).click();await expect(p.locator('article.detail')).toHaveCount(0);await c('Close the detail panel to return to the list.');
 });
 // Current proof records settings, city grouping, manual media and quick panes.
 for(const device of ['phone','laptop'])await capture('refinement','Portrait cards fill their existing frame at rest.',device,async p=>{
  await bare(p,'ProfileCard','portraitReveal');
 },async(p,c)=>{
  const card=p.locator('.profile-card');
  const ratio=async()=>card.evaluate(el=>el.querySelector('.portrait').getBoundingClientRect().width/el.getBoundingClientRect().width);
  await expect.poll(ratio).toBeCloseTo(1,2);await card.hover();await expect.poll(ratio).toBeCloseTo(.49,2);
  await c('Hover reveals the color background and the original bottom-left portrait.');
  await p.goto(baseURL+'/#people');await expect(p.locator('.section-group').first().locator('.group-title')).toHaveText('Berlin');
  await expect(p.locator('.section-group').last().locator('.group-title')).toHaveText('Following');
  await expect(p.locator('.section-group').last().locator('.profile-card')).not.toHaveCount(0);
  await c('City groups begin in Berlin, followed by the other current cities.');
  await p.locator('.section-group').last().locator('.group-title').scrollIntoViewIfNeeded();await expect(p.locator('.section-group').last().locator('.profile-card').first()).toBeInViewport();await c('Following stays last, after every current-city group.');
  await p.locator('.section-group').first().locator('.group-title').scrollIntoViewIfNeeded();
  const header=p.locator('.app-header'),preferences=header.getByRole('button',{name:device==='laptop'?'Open settings':'Open menu',exact:true});
  await preferences.click();await p.getByRole('dialog',{name:'Settings'}).getByRole('button',{name:'About',exact:true}).click();const population=p.getByTestId('sample-population');
  await (await p.getByTestId('sample-population').click(),await p.locator('dialog[open] label').filter({has:p.locator('input[value="24"]')}).click());const small=await p.locator('[data-person-id]').count();
  await (await p.getByTestId('sample-population').click(),await p.locator('dialog[open] label').filter({has:p.locator('input[value="180"]')}).click());await expect.poll(()=>p.locator('[data-person-id]').count()).toBe(small+156);
  await p.getByRole('button',{name:'Back to Settings'}).click();await p.getByRole('dialog',{name:'Settings'}).getByRole('button',{name:'Appearance',exact:true}).click();await p.getByTestId('appearance-cards').selectOption('portrait');
  await expect(p.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);
  await c('Settings expand the sample from 24 to 180 and apply full portraits.');await p.getByRole('button',{name:'Close settings',exact:true}).click();
  const navigation=await nav(p,'People').elementHandle();
  const sameNavigation=async()=>expect(await navigation.evaluate(el=>el.isConnected)).toBe(true);
  await p.getByRole('button',{name:"View Marco's profile",exact:true}).first().click();const pane=p.locator('#context-pane');
  await expect(pane.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();await sameNavigation();await c('Profiles open in the contextual pane; navigation stays in place.');
  await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);
  await header.getByRole('button',{name:'Share your profile',exact:true}).click();await expect(pane.getByRole('img',{name:/QR code opening/})).toBeVisible();await sameNavigation();
  await c('Sharing opens quickly in the same detail area.');await pane.getByRole('button',{name:'Close share profile',exact:true}).click();await expect(pane).toHaveCount(0);
  await nav(p,'Posts').click();await expect(p.locator('.section-stack')).toHaveAttribute('data-section','posts');await sameNavigation();
  await expect(p.locator('.section-group').first().locator('.group-title')).toHaveText('Berlin');
  const openVideo=p.getByRole('button',{name:'Open video fullscreen',exact:true}).first();await openVideo.scrollIntoViewIfNeeded();
  await expect(p.getByRole('dialog',{name:'Fullscreen post media',exact:true})).toHaveCount(0);await expect(openVideo.locator('video')).toHaveJSProperty('paused',true);
  await c('Scrolling to a video leaves it paused in the feed.');
  await openVideo.click();const viewer=p.getByRole('dialog',{name:'Fullscreen post media',exact:true}),video=viewer.locator('video');
  await expect(video).toHaveJSProperty('paused',true);await viewer.getByRole('button',{name:'Play video',exact:true}).click();await expect.poll(()=>video.evaluate(el=>el.currentTime)).toBeGreaterThan(.3);
  await c('Open fullscreen, then choose Play to start the video.');
  await viewer.getByRole('button',{name:'Pause video',exact:true}).click();await expect(video).toHaveJSProperty('paused',true);await c('Pause stops playback without leaving the viewer.');
  await viewer.getByRole('button',{name:'Close fullscreen media',exact:true}).click();await expect(viewer).toHaveCount(0);
  await preferences.click();await p.getByRole('dialog',{name:'Settings'}).getByRole('button',{name:'Appearance',exact:true}).click();await p.getByTestId('appearance-theme').click();await p.locator('dialog[open] label').filter({has:p.locator('input[value="dark"]')}).click();await p.getByTestId('appearance-palette').click();await p.locator('dialog[open] label').filter({has:p.locator('input[value="lagoon"]')}).click();await p.getByRole('button',{name:'Close settings',exact:true}).click();
  await expect(p.locator('html')).toHaveAttribute('data-theme','dark');await expect(p.locator('html')).toHaveAttribute('data-palette','lagoon');await sameNavigation();await c('Dark appearance and the Lagoon palette apply across the controls.');
 });
 await capture('refinement','Compact city groups on a pure-black canvas.','compact',async p=>{
  await p.goto(baseURL+'/#people');await expect(p.getByRole('button',{name:'Switch section',exact:true})).toBeVisible();
 },async(p,c)=>{
  const black=async()=>{await expect(p.locator('html')).toHaveCSS('background-color','rgb(0, 0, 0)');await expect(p.locator('body')).toHaveCSS('background-color','rgb(0, 0, 0)');};
  const compactMenu=async item=>{await p.getByRole('button',{name:'Switch section',exact:true}).click();await p.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('button',{name:item,exact:true}).click();};
  const choose=async name=>{await p.getByRole('button',{name:'Switch section',exact:true}).click();await p.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('link',{name,exact:true}).click();await expect(p.locator('.section-stack')).toHaveAttribute('data-section',name.toLowerCase());};
  await black();await expect(p.locator('.section-group').first().locator('.group-title')).toHaveText('Berlin');await expect(p.locator('.section-group').last().locator('.group-title')).toHaveText('Following');
  await compactMenu('More');await p.getByRole('dialog',{name:'Settings'}).getByRole('button',{name:'About',exact:true}).click();const population=p.getByTestId('sample-population'),style=p.getByTestId('appearance-cards');
  await (await p.getByTestId('sample-population').click(),await p.locator('dialog[open] label').filter({has:p.locator('input[value="24"]')}).click());const small=await p.locator('[data-person-id]').count();await (await p.getByTestId('sample-population').click(),await p.locator('dialog[open] label').filter({has:p.locator('input[value="72"]')}).click());await expect.poll(()=>p.locator('[data-person-id]').count()).toBe(small+48);
  await p.getByRole('button',{name:'Back to Settings'}).click();await p.getByRole('dialog',{name:'Settings'}).getByRole('button',{name:'Appearance',exact:true}).click();await (await p.getByTestId('appearance-cards').click(),await p.locator('dialog[open] label').filter({has:p.locator('input[value="portrait"]')}).click());await expect(p.locator('.people-list .profile-card:not(.portrait-reveal)')).toHaveCount(0);await style.scrollIntoViewIfNeeded();await c('Compact settings change population and portrait style.');
  await p.getByTestId('appearance-theme').click();await p.locator('dialog[open] label').filter({has:p.locator('input[value="dark"]')}).click();await p.getByTestId('appearance-palette').click();await p.locator('dialog[open] label').filter({has:p.locator('input[value="lagoon"]')}).click();await black();await p.getByRole('button',{name:'Close settings',exact:true}).click();
  await p.getByRole('button',{name:"View Marco's profile",exact:true}).first().click();const pane=p.locator('#context-pane');await expect(pane.getByRole('heading',{name:'Marco',exact:true})).toBeVisible();await black();await c('A profile opens full width; compact surfaces remain pure black.');
  await pane.getByRole('button',{name:'Back to people',exact:true}).click();await expect(pane).toHaveCount(0);await compactMenu('Share');await expect(pane.getByRole('img',{name:/QR code opening/})).toBeVisible();await c('Sharing keeps its readable QR code and profile controls.');
  await pane.getByRole('button',{name:'Close share profile',exact:true}).click();await expect(pane).toHaveCount(0);await choose('Posts');
  await expect(p.locator('.section-group').first().locator('.group-title')).toHaveText('Berlin');const openVideo=p.getByRole('button',{name:'Open video fullscreen',exact:true}).first();await openVideo.scrollIntoViewIfNeeded();
  await expect(p.getByRole('dialog',{name:'Fullscreen post media',exact:true})).toHaveCount(0);await expect(openVideo.locator('video')).toHaveJSProperty('paused',true);await c('A video entering view stays paused in the compact feed.');
  await openVideo.click();const viewer=p.getByRole('dialog',{name:'Fullscreen post media',exact:true}),video=viewer.locator('video');await expect(video).toHaveJSProperty('paused',true);await viewer.getByRole('button',{name:'Play video',exact:true}).click();await expect.poll(()=>video.evaluate(el=>el.currentTime)).toBeGreaterThan(.3);await c('Fullscreen playback starts only after pressing Play.');
  await viewer.getByRole('button',{name:'Pause video',exact:true}).click();await expect(video).toHaveJSProperty('paused',true);await viewer.getByRole('button',{name:'Close fullscreen media',exact:true}).click();await expect(viewer).toHaveCount(0);await choose('People');await black();await c('Close the viewer and return to portrait cards on black.');
 });
 const compactNav=async(p,name)=>{await p.getByRole('button',{name:'Switch section',exact:true}).click();await p.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('link',{name,exact:true}).click();};
 await capture('compact-community','Browse five sections in the compact web layout.','compact',async p=>{await p.goto(baseURL+'/people');await expect(p.getByRole('button',{name:'Switch section',exact:true})).toBeVisible();},async(p,c)=>{
  await expect(p.locator('.profile-card').first()).toBeVisible();await c('People cards use the compact layout.');await compactNav(p,'Posts');await expect(p.locator('.post-card').first()).toBeVisible();await c('Switch to posts with the compact section menu.');await compactNav(p,'Events');await p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();await expect(p.getByRole('button',{name:'Join event',exact:true})).toBeVisible();await c('Open an event in the narrow viewport.');await p.locator('article.detail').getByRole('button',{name:'Events',exact:true}).click();await compactNav(p,'Spaces');await p.getByRole('button',{name:'View xHain Hack & Makespace',exact:true}).click();await expect(p.locator('article.detail button.save')).toBeVisible();await c('Open a space with its compact actions.');await p.locator('article.detail').getByRole('button',{name:'Spaces',exact:true}).click();await compactNav(p,'Chats');await p.getByRole('button',{name:/Open conversation with Christopher/}).click();await p.getByRole('textbox',{name:'Message',exact:true}).fill('See you soon!');await p.getByRole('textbox',{name:'Message',exact:true}).press('Enter');await expect(p.getByRole('log',{name:'Messages'}).getByText('See you soon!',{exact:true})).toBeVisible();await c('Send a message through the compact conversation.');
 });
 await capture('compact-connections','Use compact contact, profile, and sharing views.','compact',async p=>{await p.goto(baseURL+'/add_contact');await expect(p.getByRole('textbox',{name:'Search SocialHub username',exact:true})).toBeVisible();},async(p,c)=>{
  await p.getByRole('button',{name:'Add a contact manually',exact:true}).click();await p.getByRole('textbox',{name:'Name',exact:true}).fill('Nora Beck');await p.getByRole('button',{name:'Save contact',exact:true}).click();await expect(p.getByRole('region',{name:'Contact details'}).getByRole('heading',{name:'Nora Beck',exact:true})).toBeVisible();await c('Save a browser-local contact in the compact form.');await p.goto(baseURL+'/profile');await p.getByRole('tab',{name:'About me',exact:true}).click();await expect(p.getByRole('heading',{name:'A little about me',exact:true})).toBeVisible();await c('Read the compact profile and its About me tab.');await p.getByRole('button',{name:'Back to people',exact:true}).click();await p.getByRole('button',{name:'Switch section',exact:true}).click();await p.getByRole('navigation',{name:'Compact main navigation',exact:true}).getByRole('button',{name:'Share',exact:true}).click();await expect(p.getByRole('img',{name:/QR code opening/})).toBeVisible();await c('Open the compact profile QR view.');await p.getByRole('button',{name:'Select what to share',exact:true}).click();const settings=p.getByRole('dialog',{name:'Select what to share',exact:true});await settings.getByRole('button',{name:'Keep in touch',exact:true}).click();await expect(settings.getByRole('checkbox',{name:'Email',exact:true})).toBeChecked();await c('Choose shared channels in the compact preferences sheet.');await settings.getByRole('button',{name:'Done',exact:true}).click();await p.getByRole('button',{name:'Close share profile',exact:true}).click();await expect(p.getByRole('dialog',{name:'Share your profile',exact:true})).toHaveCount(0);
 });
 await capture('tablet-community','Explore events, chats, and profiles on tablet.','tablet',async p=>{await p.goto(baseURL+'/events');await expect(p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true})).toBeVisible();},async(p,c)=>{
  await p.getByRole('button',{name:'View Neurodivergent Crafting Night',exact:true}).click();await p.getByRole('button',{name:'Join event',exact:true}).click();await expect(p.getByRole('button',{name:'Going · Leave event',exact:true})).toBeVisible();await c('Open an event and join from the tablet layout.');await nav(p,'Chats').click();await p.getByRole('button',{name:/Open conversation with Christopher/}).click();await p.getByRole('textbox',{name:'Message',exact:true}).fill('See you at the workshop.');await p.getByRole('textbox',{name:'Message',exact:true}).press('Enter');await expect(p.getByRole('log',{name:'Messages'}).getByText('See you at the workshop.',{exact:true})).toBeVisible();await c('Send a message from the tablet conversation.');await nav(p,'People').click();await p.getByRole('button',{name:"View Amina's profile",exact:true}).click();await p.getByRole('tab',{name:'About me',exact:true}).click();await expect(p.getByRole('heading',{name:'A little about Amina',exact:true})).toBeVisible();await c('Read a person’s profile and About me section.');
 });

for (const device of ['phone', 'laptop']) {
 await capture('filters', 'Compact navigation and people filters.', device,
  async p => bare(p, 'AppShell'), async (p, c) => {
   const trigger = p.getByRole('button', {name:'Search and filter', exact:true});
   const panel = p.getByRole('dialog', {name:'Filter people', exact:true});
   expect((await p.getByRole('navigation', {name:'Main navigation'}).boundingBox()).height).toBe(49);
   await trigger.click(); await expect(panel).toBeVisible();
   const box=await panel.boundingBox(), button=await trigger.boundingBox();
   expect(box.x).toBe(button.x); expect(box.y+box.height).toBeLessThan(button.y);
   await c('Open the filter overlay above the bottom-left button.');
   await panel.getByRole('tab', {name:'Connected people', exact:true}).click();
   await expect(p.locator('[data-person-id="jonas"]')).toHaveCount(0);
   await panel.getByRole('checkbox', {name:'Design', exact:true}).check();
   await expect(p.locator('[data-person-id="marco"]')).toHaveCount(1);
   await expect(p.locator('[data-person-id="lena"]')).toHaveCount(0);
   await c('Combine connected people with the Design interest.');
   await panel.getByRole('button', {name:'Show results', exact:true}).click();
   await expect(panel).not.toBeVisible(); await expect(trigger).toHaveAttribute('data-active','true');
   await c('Close the overlay and keep the selected filters applied.');
   await trigger.click(); await panel.getByRole('button', {name:'Reset filters', exact:true}).click();
   await expect(p.locator('[data-person-id="jonas"]')).toHaveCount(1);
   await p.keyboard.press('Escape'); await expect(panel).not.toBeVisible();
   await c('Reset filters and dismiss with Escape.');
  });
 await capture('filter-flow', 'Filter and navigate the UI demo.', device,
  async p => { await p.addInitScript(()=>localStorage.setItem('socialhub-media-focus','false')); await p.goto(baseURL+'/#people'); await expect(p.locator('.section-group')).toHaveCount(11); },
  async (p,c) => {
   await p.getByRole('button', {name:'Search and filter', exact:true}).click();
   const panel=p.getByRole('dialog', {name:'Filter people', exact:true});
   await panel.getByRole('tab', {name:'Connected people', exact:true}).click();
   await panel.getByRole('checkbox', {name:'Design', exact:true}).check();
   await panel.getByRole('textbox', {name:'Search people', exact:true}).fill('Marco');
   await expect(p.locator('[data-person-id]')).toHaveCount(1);
   await panel.getByRole('button', {name:'Show results', exact:true}).click();
   await c('Find a connected person by interest and name.');
   await nav(p,'Posts').click(); await p.getByRole('button', {name:'Search and filter', exact:true}).click();
   const posts=p.getByRole('dialog', {name:'Filter posts', exact:true});
   await posts.getByRole('combobox', {name:'Post visibility', exact:true}).selectOption('public');
   await expect.poll(()=>p.locator('#main-content .audience').evaluateAll(items=>items.length>0&&items.every(item=>item.getAttribute('title')==='Public'))).toBe(true);
   await posts.getByRole('button', {name:'Show results', exact:true}).click();
   await c('Use the compact navigation and filter posts by visibility.');
   await nav(p,'Events').click(); await p.getByRole('button', {name:'Search and filter', exact:true}).click();
   const eventPanel=p.getByRole('dialog', {name:'Filter events', exact:true});
   await eventPanel.getByRole('button', {name:'Going', exact:true}).click();
   await eventPanel.getByRole('button', {name:'Show results', exact:true}).click();
   await expect(p.locator('.section-stack')).toHaveAttribute('data-section','events');
   await c('Existing section filters open in the same bottom-left overlay.');
  });
}

}finally{await browser.close();}
if(validationOnly){console.log('Selected proof scenarios validated; no videos or gallery were generated.');process.exit(0);}
const escape=s=>s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;');
const html=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow,noarchive"><title>SocialHub · Interaction proof</title><style>body{margin:0;background:#f8f4ed;color:#24362e;font-family:system-ui,sans-serif;padding:32px 20px}main{max-width:1200px;margin:auto}h1{font-size:2.5rem;letter-spacing:-.06em}p{max-width:740px;line-height:1.6;color:#58635b}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,330px),1fr));gap:24px}article{padding:20px;border:1px solid #d9ddd4;border-radius:22px;background:#fff}h2{font-size:1rem}video{width:100%;max-height:680px;border-radius:12px;background:#e5e9df}a{color:#32624b;font-size:.85rem}small{display:block;margin:12px 0;color:#58635b}</style></head><body><main><h1>SocialHub interaction recordings</h1><p>Real local browser recordings, captured after passing assertions. Toggle captions with the player’s CC control. Frame review is recorded separately; generated media does not automatically claim a visual pass.</p><p><a href="/#people">Open the demo ↗</a> · <a href="manifest.json">Source and evidence manifest</a></p><div class="grid">${manifest.clips.map(clip=>`<article><h2>${escape(clip.title)}</h2><small>${clip.device} · ${clip.viewport.width} × ${clip.viewport.height} · ${clip.duration.toFixed(1)}s</small><video controls preload="metadata"><source src="${clip.video}" type="video/mp4"><track kind="captions" label="English" srclang="en" src="${clip.captions}" default></video><p><a href="${clip.video}">Download MP4</a> · <a href="${clip.captions}">Captions</a></p><small>Assertions passed · visual review pending</small></article>`).join('')}</div></main></body></html>`;
await writeFile(path.join(output,'index.html'),html);console.log(`Proof gallery ready: ${output}/index.html (${manifest.clips.length} clips). Review frames before marking visual pass.`);
