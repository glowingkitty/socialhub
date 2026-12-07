import init, { crypto_request } from './crypto/socialhub_crypto.js';
await init();
export function crypt(op,args={}) {
  const result=JSON.parse(crypto_request(JSON.stringify({op,...args})));
  if(result.error) throw new Error(result.error);
  return result;
}
const bytes=v=>new TextEncoder().encode(JSON.stringify(v));
export const b64=v=>{let s='';for(const byte of new Uint8Array(v))s+=String.fromCharCode(byte);return btoa(s);};
const unb64=v=>Uint8Array.from(atob(v),c=>c.charCodeAt(0));
const plain=v=>JSON.parse(new TextDecoder().decode(unb64(v)));
const ctx=(purpose,fields={})=>({purpose,...fields});
const id=()=>crypto.randomUUID();
export const digest=v=>Array.from(unb64(crypt('digest',{message:v}).digest),b=>b.toString(16).padStart(2,'0')).join('');

async function database() {
  return new Promise((resolve,reject)=>{
    const request=indexedDB.open('socialhub-device',1);
    request.onupgradeneeded=()=>request.result.createObjectStore('journal');
    request.onsuccess=()=>resolve(request.result);request.onerror=()=>reject(new Error('journal_unavailable'));
  });
}
async function journalGet(key) {
  const db=await database();
  return new Promise((resolve,reject)=>{
    const tx=db.transaction('journal','readonly');const request=tx.objectStore('journal').get(key);
    request.onsuccess=()=>resolve(request.result);request.onerror=()=>reject(new Error('journal_unavailable'));
    tx.oncomplete=()=>db.close();
  });
}
async function journalPut(key,value,expectedRevision) {
  const db=await database();
  return new Promise((resolve,reject)=>{
    const tx=db.transaction('journal','readwrite',{durability:'strict'});
    const store=tx.objectStore('journal'),request=store.get(key);
    request.onsuccess=()=>{
      if((request.result?.revision||0)!==expectedRevision){tx.abort();return;}
      store.put({revision:expectedRevision+1,envelope:value},key);
    };
    tx.oncomplete=()=>{db.close();resolve(expectedRevision+1);};
    tx.onabort=tx.onerror=()=>{db.close();reject(new Error('journal_changed_reload_before_retry'));};
  });
}

export class Client {
  constructor() {
    this.journalRevision=0;this.audienceCache={};this.token=null;this.deviceId=id();this.adapter='openmls';
    this.state={groups:{},history:{},packages:{},cursor:{},outbox:null,peers:{}};
  }
  async call(method,path,data) {
    const headers={'Content-Type':'application/json'};if(this.token)headers.Authorization='Bearer '+this.token;
    const response=await fetch(path,{method,headers,body:data===undefined?undefined:JSON.stringify(data),cache:'no-store'});
    const result=await response.json();if(!response.ok)throw new Error(`${response.status}: ${result.detail||'request_failed'}`);
    return result;
  }
  sign(message,auth=false) {return crypt('sign',{private_key:this.vault[auth?'auth':'signing'].private_key,message}).signature;}
  packet(message,auth=false) {return {message,signature:this.sign(message,auth)};}
  // Same pinning rules as the Rust core (docs/reports/post-quantum.md): classical keys never
  // change; a PQ identity is accepted once its Ed25519 + ML-DSA binding verifies, then kept
  // (a later response without it is filled in from the pin) and never replaced.
  pin(person) {
    const value=Object.fromEntries(['id','auth_public_key','signing_public_key','receiving_public_key'].map(k=>[k,person[k]]));
    const pinned=this.state.peers[person.id];
    const classical=p=>JSON.stringify(Object.fromEntries(['id','auth_public_key','signing_public_key','receiving_public_key'].map(k=>[k,p[k]])));
    if(pinned&&classical(pinned)!==JSON.stringify(value))throw new Error('identity_changed');
    if(pinned?.pq&&person.pq&&JSON.stringify(pinned.pq)!==JSON.stringify(person.pq))throw new Error('identity_changed');
    if(pinned?.pq)value.pq=pinned.pq;
    else if(person.pq){
      try{crypt('pq_verify_identity',{person:{...value,pq:person.pq}});}catch{throw new Error('identity_changed');}
      value.pq=person.pq;
    }
    this.state.peers[person.id]=value;return value.pq?{...person,pq:value.pq}:person;
  }
  // Open a grant sealed to this account: v1 (X25519) or v2 (X-Wing).
  openGrant(grant,context) {
    return crypt('grant_open',{private_key:this.vault.receiving.private_key,...(this.vault.receiving_pq?{pq_private_key:this.vault.receiving_pq.private_key}:{}),grant,context}).key;
  }
  // An audience grant entry: v1/v2 signed grants, or v3 sealed under this reader's link key
  // (the signed link packet comes with it; docs/reports/post-quantum.md §7).
  openAudienceGrant(entry,author,context) {
    const grant=entry.packet.message.grant;
    if(grant.v!==3){crypt('verify',{public_key:author.signing_public_key,...entry.packet});return this.openGrant(grant,context);}
    this.linkKeys??={};
    if(!this.linkKeys[grant.link]) {
      const linkContext=ctx('audience-link',{author_id:author.id,recipient_id:this.account.id,link_id:grant.link});
      if(!entry.link||digest(linkContext)!==digest(entry.link.message.context))throw new Error('wrong_grant');
      crypt('verify',{public_key:author.signing_public_key,...entry.link});
      this.linkKeys[grant.link]=this.openGrant(entry.link.message.grant,linkContext);
    }
    return crypt('open',{key:this.linkKeys[grant.link],envelope:{v:1,nonce:grant.nonce,ciphertext:grant.ciphertext},context}).plaintext;
  }
  async person(identifier) {return this.pin(await this.call('GET','/people/'+identifier));}
  createBundle(password) {
    const account_id=id();this.master=crypt('random_key').key;
    this.vault={v:1,account_id,auth:crypt('signing_keypair'),signing:crypt('signing_keypair'),receiving:crypt('receiving_keypair')};
    this.bundle={v:1,account_id,auth_public_key:this.vault.auth.public_key,signing_public_key:this.vault.signing.public_key,
      receiving_public_key:this.vault.receiving.public_key,prf_wrappers:{},
      master_wrapper:crypt('password_wrap',{password,key:this.master,context:ctx('master',{account_id})}),
      encrypted_vault:crypt('seal',{key:this.master,plaintext:b64(bytes(this.vault)),context:ctx('account-vault',{account_id})})};
    return this.bundle;
  }
  unlock(bundle,password,master=null) {
    this.master=master||crypt('password_unwrap',{password,wrapper:bundle.master_wrapper,context:ctx('master',{account_id:bundle.account_id})}).key;
    this.vault=plain(crypt('open',{key:this.master,envelope:bundle.encrypted_vault,context:ctx('account-vault',{account_id:bundle.account_id})}).plaintext);
    if(this.vault.account_id!==bundle.account_id||['auth','signing','receiving'].some(k=>this.vault[k].public_key!==bundle[k+'_public_key']))throw new Error('vault_identity_mismatch');
    this.bundle=bundle;
  }
  async save() {
    if(!this.account)return;
    const payload={state:this.state,device_id:this.deviceId,adapter:this.adapter};
    const envelope=crypt('seal',{key:this.master,plaintext:b64(bytes(payload)),context:ctx('browser-journal',{account_id:this.account.id})});
    this.journalRevision=await journalPut(this.account.id,envelope,this.journalRevision);
  }
  async load() {
    const record=await journalGet(this.account.id);if(!record)return false;
    const envelope=record.envelope;this.journalRevision=record.revision;
    const result=plain(crypt('open',{key:this.master,envelope,context:ctx('browser-journal',{account_id:this.account.id})}).plaintext);
    this.state=result.state;this.deviceId=result.device_id;this.adapter=result.adapter;return true;
  }
  async signedIn(result,email) {
    this.token=result.token;this.account=result.account;this.revision=result.revision;this.email=email;
    if(!await this.load())await this.publishDevice();
    await this.save();return this.account;
  }
  async signup(email,username,password,verification_id,code) {
    const bundle=this.createBundle(password);
    return this.signedIn(await this.call('POST','/auth/signup',{email,username,bundle,verification_id,code}),email);
  }
  async requestCode(email) {return this.call('POST','/auth/email/request',{email});}
  // A new device gets the key material (password wrapper, vault) only with an emailed code,
  // a passkey or a pairing approval; /auth/challenge returns public keys only.
  async login(email,password,verification_id,code) {
    const response=await this.call('POST','/auth/key-material',{email,verification_id,code});this.unlock(response.bundle,password);
    if(response.challenge.account_id!==this.bundle.account_id||response.challenge.purpose!=='login')throw new Error('wrong_challenge');
    return this.signedIn(await this.call('POST','/auth/finish',{challenge_id:response.challenge.challenge_id,signature:this.sign(response.challenge,true)}),email);
  }
  async contacts() {
    const {records}=await this.call('GET','/records?purpose=contact');
    return records.map(r=>({id:r.id,revision:r.revision,data:plain(crypt('open',{key:this.master,envelope:r.envelope,
      context:ctx('owner-record',{owner_id:this.account.id,record_id:r.id,revision:r.revision,record_purpose:'contact'})}).plaintext)}));
  }
  async addContact(data) {
    const identifier=id();const envelope=crypt('seal',{key:this.master,plaintext:b64(bytes(data)),
      context:ctx('owner-record',{owner_id:this.account.id,record_id:identifier,revision:1,record_purpose:'contact'})});
    return this.call('PUT','/records/'+identifier,{purpose:'contact',expected_revision:0,envelope});
  }
  async requestConnection(recipient_id,expectedFingerprint=null) {
    const recipient=await this.person(recipient_id);
    const fields=Object.fromEntries(['id','auth_public_key','signing_public_key','receiving_public_key'].map(k=>[k,recipient[k]]));
    if(expectedFingerprint&&digest(fields)!==expectedFingerprint)throw new Error('verification_failed');
    const result=await this.call('POST','/connections/request',this.packet({v:1,purpose:'met-request',request_id:id(),sender_id:this.account.id,recipient_id,recipient_key:recipient.receiving_public_key}));
    await this.save();return result;
  }
  async acceptConnection(request_id) {
    const {requests}=await this.call('GET','/connections/requests');const request=requests.find(r=>r.id===request_id);
    const sender=await this.person(request.sender_id);crypt('verify',{public_key:sender.signing_public_key,...request.request});
    if(request.request.message.recipient_key!==this.bundle.receiving_public_key)throw new Error('identity_changed');
    const result=await this.call('POST','/connections/'+request_id+'/accept',this.packet({v:1,purpose:'met-accept',request_id,sender_id:sender.id,recipient_id:this.account.id,request_digest:digest(request.request)}));
    await this.shareAudiences();return result;
  }
  // Hybrid (X-Wing) for anyone with a pinned or verified PQ identity, never X25519-only then.
  grant(key,person,context) {
    const pq=this.state.peers[person.id]?.pq??person.pq;
    const public_key=pq?pq.receiving_public_key:person.receiving_public_key;
    return this.packet({context,grant:crypt('grant_wrap',{key,public_key,context,require_pq:!!pq})});
  }
  ownEpochKey(e) {
    if(this.audienceCache[e.id])return this.audienceCache[e.id];
    crypt('verify',{public_key:this.bundle.signing_public_key,...e.manifest});
    const key=crypt('open',{key:this.master,envelope:e.owner_envelope,context:ctx('audience-owner',{owner_id:this.account.id,epoch_id:e.id,kind:e.kind})}).plaintext;
    this.audienceCache[e.id]=key;return key;
  }
  async shareAudiences() {
    const response=await this.call('GET','/audiences/own');const {connections}=await this.call('GET','/connections');
    for(const kind of ['met','close']) {
      const epochs=response.epochs.filter(e=>e.kind===kind);let current=epochs.sort((a,b)=>a.version-b.version).at(-1);
      const peers=connections.filter(c=>kind==='met'||c.close);
      if(!current||current.version<response.minimum_versions[kind]) {
        const epoch_id=id(),key=crypt('random_key').key,version=(current?.version||0)+1;
        const owner_envelope=crypt('seal',{key:this.master,plaintext:key,context:ctx('audience-owner',{owner_id:this.account.id,epoch_id,kind})});
        const manifest={purpose:'audience-epoch',owner_id:this.account.id,epoch_id,kind,version,owner_envelope};
        const grants=peers.map(c=>this.grant(key,this.pin(c.peer),ctx('audience-grant',{author_id:this.account.id,recipient_id:c.peer.id,epoch_id})));
        await this.call('POST','/audiences',{id:epoch_id,kind,expected_version:version-1,owner_envelope,signature:this.sign(manifest),grants});
        current={id:epoch_id,kind,version,owner_envelope,manifest:this.packet(manifest),granted_recipients:peers.map(c=>c.peer.id)};epochs.push(current);
      }
      for(const e of epochs)for(const c of peers) {
        if(e.version<c[kind==='met'?'min_met_version':'min_close_version']||e.granted_recipients.includes(c.peer.id))continue;
        await this.call('POST','/audiences/'+e.id+'/grants',this.grant(this.ownEpochKey(e),this.pin(c.peer),ctx('audience-grant',{author_id:this.account.id,recipient_id:c.peer.id,epoch_id:e.id})));
      }
    }
    await this.save();return (await this.call('GET','/audiences/own')).epochs;
  }
  async audienceKey(epoch_id,author_id) {
    if(this.audienceCache[epoch_id])return this.audienceCache[epoch_id];
    if(author_id===this.account.id)return this.ownEpochKey((await this.call('GET','/audiences/own')).epochs.find(e=>e.id===epoch_id));
    const entry=(await this.call('GET','/audiences/grants?epoch_ids='+epoch_id)).grants[0];if(!entry)throw new Error('audience_key_unavailable');
    const author=this.pin(entry.author),context=ctx('audience-grant',{author_id,recipient_id:this.account.id,epoch_id});
    if(digest(context)!==digest(entry.packet.message.context))throw new Error('wrong_grant');
    const key=this.openAudienceGrant(entry,author,context);
    this.audienceCache[epoch_id]=key;return key;
  }
  async post(text,audience='public',parent_id=null) {
    const post_id=id();const parent=parent_id?await this.call('GET','/posts/'+parent_id):null;
    if(parent&&parent.body_access!=='available')throw new Error('parent_unreadable');
    let epoch=null,epochKey=null;
    if(parent) {
      // A comment inherits its post's audience: sealed for the post's own audience version.
      const root=parent.root_id===parent.id?parent:await this.call('GET','/posts/'+parent.root_id);
      if(root.header.visibility==='private'){epoch={id:root.header.epoch_id};epochKey=await this.audienceKey(root.header.epoch_id,root.author.id);}
    } else if(audience!=='public'){const result=await this.call('GET','/audiences/current/'+audience);epoch=result.ready?result.epoch:(await this.shareAudiences()).filter(e=>e.kind===audience).sort((a,b)=>b.version-a.version)[0];epochKey=this.ownEpochKey(epoch);}
    const context={v:1,post_id,author_id:this.account.id,parent_id,root_id:parent?.root_id||post_id,visibility:epoch?'private':'public',epoch_id:epoch?.id||null};
    let payload={text},wrapped_key=null;
    if(epoch) {
      const key=crypt('random_key').key;
      payload=crypt('seal',{key,plaintext:b64(bytes({text})),context:ctx('post-body',context)});
      wrapped_key=crypt('seal',{key:epochKey,plaintext:key,context:ctx('post-key',context)});
    }
    const header={...context,payload_digest:digest(payload),key_digest:digest(wrapped_key)};
    const notice={v:1,purpose:'reply-notice',post_id,author_id:this.account.id,parent_id,root_id:context.root_id,header_digest:digest(header)};
    return this.call('POST','/posts',{header,payload,wrapped_key,signature:this.sign(header),notice_signature:this.sign(notice)});
  }
  async readPost(record) {
    if(record.body_access==='restricted') {
      crypt('verify',{public_key:record.signing_public_key,message:record.notice_header,signature:record.signature});
      return {id:record.id,notice:record.author.username+' has replied',created_at:record.created_at};
    }
    const h=record.header;this.pin(record.author);crypt('verify',{public_key:record.author.signing_public_key,message:h,signature:record.signature});
    if(h.payload_digest!==digest(record.payload)||h.key_digest!==digest(record.wrapped_key))throw new Error('payload_binding_failed');
    let body=record.payload;
    if(h.visibility==='private') {
      const {payload_digest,key_digest,...context}=h;
      const key=crypt('open',{key:await this.audienceKey(h.epoch_id,record.audience_owner||h.author_id),envelope:record.wrapped_key,context:ctx('post-key',context)}).plaintext;
      body=plain(crypt('open',{key,envelope:record.payload,context:ctx('post-body',context)}).plaintext);
    }
    return {id:record.id,author:record.author.username,body,created_at:record.created_at};
  }
  async feed() {
    const {posts}=await this.call('GET','/feed');
    const ids=[...new Set(posts.filter(p=>p.header.visibility==='private'&&p.header.author_id!==this.account.id&&!this.audienceCache[p.header.epoch_id]).map(p=>p.header.epoch_id))];
    if(ids.length)for(const entry of (await this.call('GET','/audiences/grants?epoch_ids='+ids.join(','))).grants) {
      const author=this.pin(entry.author),context=ctx('audience-grant',{author_id:author.id,recipient_id:this.account.id,epoch_id:entry.epoch_id});
      if(digest(context)!==digest(entry.packet.message.context))throw new Error('wrong_grant');
      this.audienceCache[entry.epoch_id]=this.openAudienceGrant(entry,author,context);
    }
    return Promise.all(posts.map(p=>this.readPost(p)));
  }
  mls(action,state,args={}) {return crypt('mls',{adapter:this.adapter,action,...(state?{state}:{}),...args});}
  async publishDevice() {
    const result=this.mls('new',null,{identity:this.account.id+':'+this.deviceId});const package_id=id();
    this.state.packages[package_id]=result.state;await this.save();
    return this.call('PUT','/devices/'+this.deviceId+'/key-package',{adapter:this.adapter,
      packet:this.packet({purpose:'mls-key-package',account_id:this.account.id,device_id:this.deviceId,package_id,adapter:this.adapter,key_package:result.key_package})});
  }
  async syncChat(chat_id) {
    let after=this.state.cursor[chat_id]||0;let replenish=false;const info=await this.call("GET","/chats/"+chat_id);
    for(;;) {
      const response=await this.call('GET','/chats/'+chat_id+'/messages?after='+after);
      for(const item of response.messages) {
        const sender=this.pin(item.sender),m=item.packet.message;crypt('verify',{public_key:sender.signing_public_key,...item.packet});
        if(m.conversation_id!==chat_id)throw new Error('wrong_conversation');
        if(m.sender_id===this.account.id&&m.sender_device_id===this.deviceId)continue;
        if(m.kind==='welcome'&&m.destination_device_id!==this.deviceId)continue;
        if(m.kind==='reset'){if(sender.id!==info.owner_id)throw new Error('unauthorized_live_reset');delete this.state.groups[chat_id];continue;}
        const state=this.state.groups[chat_id];
        if(m.kind==='welcome'&&m.destination_id===this.account.id&&!state) {
          let joined=null;
          for(const [package_id,packageState] of Object.entries(this.state.packages)) {
            try {joined=this.mls('join',packageState,{message:m.mls_message,group_id:chat_id});}catch {continue;}
            delete this.state.packages[package_id];break;
          }
          if(!joined)throw new Error('device_enrollment_pending');this.state.groups[chat_id]=joined.state;replenish=true;
        }else if(state&&m.kind!=='welcome'){const received=this.mls('receive',state,{message:m.mls_message});this.state.groups[chat_id]=received.state;if(received.plaintext)this.remember(chat_id,{id:m.message_id,sequence:item.sequence,sender:sender.username,created_at:item.created_at,body:plain(received.plaintext)});}
      }
      after=response.next_cursor;this.state.cursor[chat_id]=after;await this.save();if(!response.has_more)break;
    }
    if(replenish)await this.publishDevice();
    return {sequence:after,live_state:this.state.groups[chat_id]?'ready':'device_enrollment_pending'};
  }
  async archiveKey(chat_id,epoch_id) {
    const entry=(await this.call('GET','/chats/'+chat_id+'/archive-grants')).grants.find(g=>g.epoch_id===epoch_id);
    if(!entry)throw new Error('archive_key_unavailable');const author=this.pin(entry.author);
    const context=ctx('chat-archive-grant',{conversation_id:chat_id,epoch_id,recipient_id:this.account.id,author_id:author.id});
    if(digest(context)!==digest(entry.packet.message.context))throw new Error('wrong_grant');
    crypt('verify',{public_key:author.signing_public_key,...entry.packet});
    return this.openGrant(entry.packet.message.grant,context);
  }
  remember(chat_id,message) {
    this.state.history??={};
    const messages=Object.fromEntries((this.state.history[chat_id]||[]).map(m=>[m.id,m]));
    messages[message.id]=message;this.state.history[chat_id]=Object.values(messages).sort((a,b)=>a.sequence-b.sequence);
  }
  async refreshPendingEpoch(pending) {
    if(!pending.body)throw new Error('pending_message_requires_epoch_recovery');
    if(pending.phase!=='epoch_refresh'){this.state.groups[pending.chat_id]=pending.next_state;pending.phase='epoch_refresh';await this.save();}
    await this.syncChat(pending.chat_id);const info=await this.call('GET','/chats/'+pending.chat_id);
    const state=this.state.groups[pending.chat_id];if(!state)throw new Error('device_enrollment_pending');
    const result=this.mls('send',state,{plaintext:b64(bytes(pending.body))}),message=pending.request.packet.message;
    message.epoch_id=info.epoch_id;message.mls_message=result.message;
    message.archive=crypt('seal',{key:await this.archiveKey(pending.chat_id,info.epoch_id),plaintext:b64(bytes(pending.body)),
      context:ctx('chat-archive-message',{conversation_id:pending.chat_id,message_id:message.message_id,epoch_id:info.epoch_id,sender_id:this.account.id})});
    pending.request.packet.signature=this.sign(message);pending.request.expected_sequence=info.sequence;
    pending.next_state=result.state;delete pending.phase;await this.save();
  }
  async retryOutbox() {
    const pending=this.state.outbox;if(!pending)return null;
    if(pending.phase==='epoch_refresh')await this.refreshPendingEpoch(pending);
    let result;
    try {result=await this.call('POST','/chats/'+pending.chat_id+'/messages',pending.request);}catch(error){
      if(!['409: stale_chat_sequence','409: stale_archive_epoch'].includes(error.message))throw error;
      const info=await this.call('GET','/chats/'+pending.chat_id);
      if(info.epoch_id!==pending.request.packet.message.epoch_id){await this.refreshPendingEpoch(pending);return this.retryOutbox();}
      pending.request.expected_sequence=info.sequence;await this.save();
      result=await this.call('POST','/chats/'+pending.chat_id+'/messages',pending.request);
    }
    this.state.groups[pending.chat_id]=pending.next_state;
    if(pending.body)this.remember(pending.chat_id,{id:pending.request.packet.message.message_id,sequence:result.sequence,sender:this.account.username,created_at:result.created_at,body:pending.body});
    this.state.outbox=null;await this.save();return result;
  }
  async sendChat(chat_id,text) {
    if(this.state.outbox)throw new Error('pending_outbox_requires_retry');
    await this.syncChat(chat_id);const state=this.state.groups[chat_id];if(!state)throw new Error('device_enrollment_pending');
    const info=await this.call('GET','/chats/'+chat_id),message_id=id();
    const result=this.mls('send',state,{plaintext:b64(bytes({text}))});
    const archive=crypt('seal',{key:await this.archiveKey(chat_id,info.epoch_id),plaintext:b64(bytes({text})),
      context:ctx('chat-archive-message',{conversation_id:chat_id,message_id,epoch_id:info.epoch_id,sender_id:this.account.id})});
    const packet=this.packet({v:1,purpose:'chat-message',message_id,conversation_id:chat_id,sender_id:this.account.id,sender_device_id:this.deviceId,destination_device_id:null,kind:'application',epoch_id:info.epoch_id,destination_id:null,mls_message:result.message,archive});
    this.state.outbox={chat_id,body:{text},next_state:result.state,request:{expected_sequence:info.sequence,packet}};
    await this.save();return this.retryOutbox();
  }
  async history(chat_id) {
    let after=0;const result=[],keys={};
    for(;;) {
      const response=await this.call('GET','/chats/'+chat_id+'/messages?after='+after);
      for(const item of response.messages) {
        const m=item.packet.message;if(m.kind!=='application')continue;
        this.pin(item.sender);crypt('verify',{public_key:item.sender.signing_public_key,...item.packet});
        if(!keys[m.epoch_id])keys[m.epoch_id]=await this.archiveKey(chat_id,m.epoch_id);
        const context=ctx('chat-archive-message',{conversation_id:chat_id,message_id:m.message_id,epoch_id:m.epoch_id,sender_id:m.sender_id});
        result.push({id:m.message_id,sequence:item.sequence,sender:item.sender.username,body:plain(crypt('open',{key:keys[m.epoch_id],envelope:m.archive,context}).plaintext)});
      }
      after=response.next_cursor;if(!response.has_more)break;
    }
    const local=Object.fromEntries((this.state.history?.[chat_id]||[]).map(m=>[m.id,m]));
    for(const message of result)local[message.id]=message;
    const merged=Object.values(local).sort((a,b)=>a.sequence-b.sequence);
    this.state.history??={};this.state.history[chat_id]=merged;await this.save();return merged;
  }
  // A link may carry a `sha256:` commitment to an X-Wing pairing key: fetch and check it.
  async resolvePairKey(pair_id,value) {
    if(!value.startsWith('sha256:'))return value;
    const found=await this.call('POST','/pairing/lookup',{pair_id});
    const hash=new Uint8Array(await crypto.subtle.digest('SHA-256',unb64(found.receiving_public_key)));
    const urlsafe=b64(hash).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
    if(found.pair_id!==pair_id||'sha256:'+urlsafe!==value)throw new Error('invalid_pairing');
    return found.receiving_public_key;
  }
  async approvePairing(pair_id,receiving_public_key) {
    receiving_public_key=await this.resolvePairKey(pair_id,receiving_public_key);
    const context=ctx('device-pair-approval',{pair_id,account_id:this.account.id,receiving_public_key});
    const key=b64(bytes({master:this.master,bundle:this.bundle,email:this.email,account_id:this.account.id}));
    return this.call('POST','/pairing/'+pair_id+'/approve',this.packet({context,envelope:crypt('grant_wrap',{public_key:receiving_public_key,key,context,require_pq:receiving_public_key.length>44})}));
  }
  async enrollPasskey() {
    const options=await this.call('POST','/passkeys/register/options');
    const credential=await navigator.credentials.create({publicKey:PublicKeyCredential.parseCreationOptionsFromJSON(options.options)});
    if(!credential)throw new Error('passkey_cancelled');
    const registration=await this.call('POST','/passkeys/register/finish',{challenge_id:options.challenge_id,credential:credential.toJSON()});
    const assertion=await navigator.credentials.get({publicKey:PublicKeyCredential.parseRequestOptionsFromJSON(registration.next.options)});
    const prf=assertion.getClientExtensionResults().prf?.results?.first;if(!prf)throw new Error('passkey_prf_unavailable');
    const wrapper=crypt('prf_wrap',{key:this.master,prf:b64(prf),context:ctx('master',{account_id:this.account.id})});
    const proof={purpose:'passkey-wrapper',account_id:this.account.id,credential_id:registration.credential_id,wrapper};
    return this.call('POST','/passkeys/enroll',{challenge_id:registration.next.challenge_id,credential:assertion.toJSON(),wrapper,signature:this.sign(proof,true)});
  }
  async passkeyLogin(email) {
    // Discoverable (docs/specs/login.md): one assertion finds the account, the second has the PRF salt.
    const start=await this.call('POST','/passkeys/login/options',{});
    const found=await navigator.credentials.get({publicKey:PublicKeyCredential.parseRequestOptionsFromJSON(start.options)});
    if(!found)throw new Error('passkey_cancelled');
    const options=await this.call('POST','/passkeys/login/discover',{challenge_id:start.challenge_id,credential:found.toJSON()});
    const credential=await navigator.credentials.get({publicKey:PublicKeyCredential.parseRequestOptionsFromJSON(options.options)});
    const prf=credential.getClientExtensionResults().prf?.results?.first;if(!prf)throw new Error('passkey_prf_unavailable');
    const result=await this.call('POST','/passkeys/login/finish',{challenge_id:options.challenge_id,credential:credential.toJSON()});
    const master=crypt('prf_unwrap',{prf:b64(prf),wrapper:result.wrapper,context:ctx('master',{account_id:result.account.id})}).key;
    this.unlock(result.bundle,null,master);return this.signedIn(result,email);
  }
}
