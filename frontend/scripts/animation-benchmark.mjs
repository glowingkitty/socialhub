import {chromium} from '@playwright/test';
import {createServer} from 'node:http';
import {readFile,stat,mkdir,writeFile,readdir} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// Production-only, no video/screenshots. Usage: node scripts/animation-benchmark.mjs [label]
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const build=path.join(root,'build'), label=process.argv[2]||'local';
const mime={'.js':'text/javascript','.css':'text/css','.html':'text/html','.json':'application/json','.svg':'image/svg+xml','.jpg':'image/jpeg','.png':'image/png','.woff2':'font/woff2','.webp':'image/webp'};
const server=createServer(async(req,res)=>{try{let file=path.join(build,decodeURIComponent(new URL(req.url,'http://localhost').pathname));if(!file.startsWith(build+path.sep))file=path.join(build,'index.html');try{if(!(await stat(file)).isFile())throw Error();}catch{file=path.join(build,'index.html');}res.setHeader('Content-Type',mime[path.extname(file)]||'application/octet-stream');res.end(await readFile(file));}catch{res.statusCode=500;res.end();}});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
const base=`http://127.0.0.1:${server.address().port}`;
async function hashTree(dir){const hash=createHash('sha256');async function walk(p){for(const name of (await readdir(p)).sort()){const file=path.join(p,name);if((await stat(file)).isDirectory())await walk(file);else{hash.update(path.relative(dir,file));hash.update(await readFile(file));}}}await walk(dir);return hash.digest('hex');}
const result={label,createdAt:new Date().toISOString(),buildHash:await hashTree(build),browser:'',method:'Headless Chromium production build; no CPU/network throttling or recording; 900ms windows; CDP tracing adds profiling overhead. rAF gaps are a proxy, not presented frame counts.',samples:[]};
const browser=await chromium.launch();result.browser=browser.version();
try{
for(const viewport of [{width:390,height:844},{width:1440,height:900}]){
 const context=await browser.newContext({viewport,reducedMotion:'no-preference'}),page=await context.newPage(),cdp=await context.newCDPSession(page);
 await cdp.send('Performance.enable');
 await page.goto(base+'/people');await page.locator('.profile-card').first().waitFor();await page.evaluate(()=>document.fonts.ready);await page.waitForTimeout(1200);
 async function sample(name,action,iteration){
  const events=[];const listener=e=>events.push(...e.value);cdp.on('Tracing.dataCollected',listener);
  await cdp.send('Tracing.start',{categories:'devtools.timeline',transferMode:'ReportEvents'});
  const before=(await cdp.send('Performance.getMetrics')).metrics;
  await page.evaluate(()=>{window.__bench={frames:[],longtasks:[],running:true,last:performance.now()};const b=window.__bench;b.observer=new PerformanceObserver(list=>b.longtasks.push(...list.getEntries().map(e=>e.duration)));b.observer.observe({type:'longtask',buffered:false});function frame(t){if(!b.running)return;b.frames.push(t-b.last);b.last=t;requestAnimationFrame(frame);}requestAnimationFrame(frame);});
  await action();await page.waitForTimeout(900);
  const timing=await page.evaluate(()=>{const b=window.__bench;b.running=false;b.observer.disconnect();return{frames:b.frames,longtasks:b.longtasks};});
  const after=(await cdp.send('Performance.getMetrics')).metrics;
  const complete=new Promise(resolve=>cdp.once('Tracing.tracingComplete',resolve));await cdp.send('Tracing.end');await complete;cdp.off('Tracing.dataCollected',listener);
  const sorted=timing.frames.slice(1).sort((a,b)=>a-b),metrics={};for(const key of ['LayoutCount','RecalcStyleCount','LayoutDuration','RecalcStyleDuration','ScriptDuration','TaskDuration']){metrics[key]=(after.find(x=>x.name===key)?.value||0)-(before.find(x=>x.name===key)?.value||0);if(key.endsWith('Duration'))metrics[key]*=1000;}
  const trace={};for(const name of ['Layout','UpdateLayoutTree','Paint','PrePaint','FunctionCall']){const entries=events.filter(e=>e.name===name&&e.ph==='X');trace[name]={count:entries.length,ms:entries.reduce((s,e)=>s+(e.dur||0)/1000,0)};}
  const sample={viewport,iteration,name,raf:{count:sorted.length,p95ms:sorted[Math.floor(sorted.length*.95)]||0,maxms:sorted.at(-1)||0,over25ms:sorted.filter(x=>x>25).length},longtasks:timing.longtasks,metrics,trace};result.samples.push(sample);console.log(JSON.stringify(sample));
 }
 for(let iteration=1;iteration<=3;iteration++){
  // Circle order varies per visit. Time an already visible card, rather than
  // Playwright scrolling to a named person thousands of pixels down the list.
  await page.evaluate(()=>window.scrollTo({top:0,behavior:'instant'}));await page.waitForTimeout(250);
  const firstProfile=page.locator('.people-grid > [data-person-id]').first().getByRole('button');
  await firstProfile.scrollIntoViewIfNeeded();await page.waitForTimeout(200);
  await sample('profile-open',()=>firstProfile.click(),iteration);
  await sample('profile-close',()=>page.locator('#context-pane').getByRole('button',{name:'Back to people',exact:true}).click(),iteration);
  await sample('share-open',()=>page.getByRole('button',{name:'Share your profile',exact:true}).click(),iteration);
  await sample('share-close',()=>page.getByRole('button',{name:'Close share profile',exact:true}).click(),iteration);
  await sample('section-switch',()=>page.getByRole('navigation',{name:'Main navigation',exact:true}).getByRole('link',{name:'Posts',exact:true}).click(),iteration);
  await sample('scroll',()=>page.evaluate(()=>{const start=performance.now(),from=scrollY;return new Promise(resolve=>{function step(t){const progress=Math.min(1,(t-start)/550);window.scrollTo(0,from+progress*600);if(progress<1)requestAnimationFrame(step);else resolve();}requestAnimationFrame(step);});}),iteration);
  await page.goto(base+'/people');await page.locator('.profile-card').first().waitFor();await page.waitForTimeout(650);
 }
 await context.close();
}
const out=path.join(root,'test-results','animation-benchmark');await mkdir(out,{recursive:true});await writeFile(path.join(out,`${label}.json`),JSON.stringify(result,null,2)+'\n');console.log(`Saved ${out}/${label}.json`);
}finally{await browser.close();server.close();}
