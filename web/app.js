import {Client,digest} from './client.js';
let client=new Client();
const fragment=new URLSearchParams(location.hash.slice(1));
const pairFields=fragment.get('purpose')==='device-pair'?Object.fromEntries(fragment):null;
const metFields=fragment.get('purpose')==='met-request'?Object.fromEntries(fragment):null;
if(location.hash)history.replaceState(null,'',location.pathname);

const $=selector=>document.querySelector(selector),fields=form=>Object.fromEntries(new FormData(form));
const status=text=>$('#status').textContent=text;
function render(items) {
  $('#results').replaceChildren();
  for(const item of Array.isArray(items)?items:[items]) {
    const article=document.createElement('article');
    const content=document.createElement('pre');content.textContent=typeof item==='string'?item:JSON.stringify(item,null,2);article.append(content);
    if(item?.id&&item?.state==='pending'&&item?.recipient_id===client.account.id) {
      const button=document.createElement('button');button.textContent='Accept connection';button.onclick=()=>run(()=>client.acceptConnection(item.id));article.append(button);
    }
    $('#results').append(article);
  }
}
async function run(action) {
  try {return await navigator.locks.request('socialhub-client',async()=>{status('Working…');if(client.account)await client.load();const result=await action();if(result!==undefined)render(result);status(client.account?'Signed in as '+client.account.username:'Ready');return result;});}
  catch(error){status(error.message);}
}
function signedIn() {if(metFields){$('#connect [name=account_id]').value=metFields.account_id;}if(pairFields){$('#pairing').hidden=false;client.resolvePairKey(pairFields.pair_id,pairFields.receiving_public_key).then(key=>{$('#pair-code').textContent=digest({...pairFields,receiving_public_key:key}).slice(0,12);}).catch(e=>status(e.message));}$('#auth').hidden=true;$('#workspace').hidden=false;$('#login').reset();$('#signup').reset();}
$('#login-code').onclick=()=>run(async()=>{const result=await client.requestCode(fields($('#login')).email);$('#login [name=verification_id]').value=result.verification_id;return 'We sent a 6-digit code to your email.';});
$('#login').onsubmit=event=>{event.preventDefault();const f=fields(event.target);run(async()=>{await client.login(f.email,f.password,f.verification_id,f.code);signedIn();});};
$('#passkey-login').onclick=()=>run(async()=>{await client.passkeyLogin(fields($('#login')).email);signedIn();});
$('#email-code').onclick=()=>run(async()=>{const result=await client.call('POST','/auth/email/request',{email:fields($('#signup')).email});$('#signup [name=verification_id]').value=result.verification_id;return result;});
$('#signup').onsubmit=event=>{event.preventDefault();const f=fields(event.target);run(async()=>{await client.signup(f.email,f.username,f.password,f.verification_id,f.code);signedIn();});};
$('#post').onsubmit=event=>{event.preventDefault();const f=fields(event.target);run(()=>client.post(f.text,f.audience,f.parent||null));};
$('#contact').onsubmit=event=>{event.preventDefault();run(()=>client.addContact(fields(event.target)));};
$('#connect').onsubmit=event=>{event.preventDefault();run(()=>client.requestConnection(fields(event.target).account_id,metFields?.account_id===fields(event.target).account_id?metFields.fingerprint:null));};
$('#requests').onclick=()=>run(async()=>(await client.call('GET','/connections/requests')).requests);
$('#share-keys').onclick=()=>run(async()=>(await client.shareAudiences()).map(e=>({kind:e.kind,version:e.version})));
$('#chat').onsubmit=event=>{event.preventDefault();const f=fields(event.target);run(()=>client.sendChat(f.chat_id,f.text));};
$('#history').onclick=()=>run(()=>client.history(fields($('#chat')).chat_id));
$('#retry').onclick=()=>run(()=>client.retryOutbox());
for(const button of document.querySelectorAll('[data-action]'))button.onclick=()=>run(async()=>{
  const action=button.dataset.action;
  if(action==='feed')return client.feed();if(action==='contacts')return client.contacts();
  if(action==='people')return (await client.call('GET','/people?q=')).people;
  if(action==='chats')return (await client.call('GET','/chats')).chats;
  if(action==='events')return (await client.call('GET','/events')).events;
  if(action==='passkey')return client.enrollPasskey();
});
$('#logout').onclick=()=>run(async()=>{await client.call('POST','/auth/logout');client=new Client();$('#auth').hidden=false;$('#workspace').hidden=true;$('#results').replaceChildren();});
fetch('/client-config').then(r=>r.json()).then(config=>{
  $('#mode-note').textContent=config.development_preview?'Local preview: profile validation and public-post moderation are not active.':'Profile validation and public-post moderation are not yet available.';
  $('#preview-entitlement').hidden=!config.development_preview;
});
$('#preview-entitlement').onclick=()=>run(()=>client.call('POST','/development/entitlement'));
$('#approve-pair').onclick=()=>run(async()=>{const result=await client.approvePairing(pairFields.pair_id,pairFields.receiving_public_key);$('#pairing').hidden=true;return result;});
status('Ready');
