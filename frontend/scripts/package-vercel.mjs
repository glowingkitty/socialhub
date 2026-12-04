import { cp, mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
const root=fileURLToPath(new URL('../',import.meta.url));
const build=root+'build';
await readFile(build+'/index.html');
const robots=await readFile(build+'/robots.txt','utf8');
if(!robots.includes('Disallow: /'))throw new Error('Testing deployment requires robots exclusion.');
const output=root+'.vercel/output';
await rm(output,{recursive:true,force:true});await mkdir(output,{recursive:true});
await cp(build,output+'/static',{recursive:true});
const association = '/.well-known/apple-app-site-association';
const associationJson = association + '.json';
let hasAssociation = true;
try {
  await rename(output + '/static' + association, output + '/static' + associationJson);
} catch (error) {
  if (error.code !== 'ENOENT') throw error;
  hasAssociation = false;
}
await writeFile(output + '/config.json', JSON.stringify({
  version: 3,
  routes: [
    { src: '/(.*)', headers: { 'X-Robots-Tag': 'noindex, nofollow, noarchive' }, continue: true },
    ...(hasAssociation ? [{ src: '/\\.well-known/apple-app-site-association$', dest: associationJson, headers: { 'Content-Type': 'application/json' } }] : []),
    { handle: 'filesystem' },
    { src: '/.*', dest: '/index.html' },
  ],
}, null, 2) + '\n');
console.log('Packaged local static build. Deploy with --prebuilt; no Vercel build VM is needed.');
