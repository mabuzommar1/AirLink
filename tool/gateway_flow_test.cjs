// Exercises the shipped browser JavaScript against a real, certificate-pinned
// Dart TLS server. The DOM/Worker adapters are simulated; this is not a claim
// of a real Chrome/Safari UI or browser permission test.
const fs = require('node:fs'), vm = require('node:vm'), https = require('node:https');
const crypto = require('node:crypto'), assert = require('node:assert/strict');
const fixture = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const html = fs.readFileSync('assets/gateway.html', 'utf8');
const script = html.slice(html.indexOf('<script>') + 8, html.indexOf('</script>'));
const objects = new Map();let nextObject = 0, anchor, pauseAfterChunk = true;
const puts = [], offeredStates = [];
class Element {
  constructor(){this.style={};this.dataset={};this.files=[];this.children=[];this.value='';this.textContent='';this.disabled=false}
  replaceChildren(){this.children=[]}append(...children){this.children.push(...children)}
  click(){if(this.href)anchor=this.href;return this.onclick?.()}
}
const elements = new Map();const get = id => {if(!elements.has(id))elements.set(id,new Element());return elements.get(id)};
const document = {documentElement:{},getElementById:get,querySelectorAll:()=>[],createElement:()=>new Element()};
const agent = new https.Agent({ca:fixture.certificate,checkServerIdentity:(_,cert)=>
  crypto.createHash('sha256').update(cert.raw).digest('hex')===fixture.fingerprint?undefined:Error('TLS pin mismatch')});
async function fetchPinned(path,options={}) {
  const url = new URL(path,fixture.url);assert.equal(url.origin,fixture.url);
  let body=options.body;if(body instanceof Blob)body=Buffer.from(await body.arrayBuffer());
  const result=await new Promise((resolve,reject)=>{
    const req=https.request(url,{method:options.method||'GET',headers:options.headers,agent,signal:options.signal},res=>{
      const chunks=[];res.on('data',c=>chunks.push(c));res.on('end',()=>{const data=Buffer.concat(chunks);resolve({ok:res.statusCode>=200&&res.statusCode<300,status:res.statusCode,json:async()=>JSON.parse(data),bytes:data})})});
    req.on('error',reject);if(body!==undefined)req.write(body);req.end();
  });
  if((options.method||'GET')==='PUT'){puts.push(path);if(pauseAfterChunk){pauseAfterChunk=false;get('pause').onclick()}}
  if(path==='/v1/uploads'&&result.ok)offeredStates.push(await result.json());
  return result;
}
class WorkerAdapter {
  constructor(url){this.source=objects.get(url).text();this.terminated=false}
  postMessage(file){this.source.then(async source=>{
    const inner={Uint8Array,Uint32Array,DataView,Math,Array,self:{postMessage:data=>{if(!this.terminated)this.onmessage?.({data})}}};
    vm.createContext(inner);vm.runInContext(source,inner);await inner.self.onmessage({data:file});
  }).catch(error=>this.onerror?.({message:error.message}))}
  terminate(){this.terminated=true}
}
const storage = new Map();
const context={document,Blob,File,Uint8Array,Uint32Array,DataView,Math,Array,Map,Set,Error,JSON,Promise,AbortController,setTimeout,clearTimeout,performance,
  URL:{createObjectURL:b=>{const id=String(++nextObject);objects.set(id,b);return id},revokeObjectURL:id=>objects.delete(id)},
  Worker:WorkerAdapter,fetch:fetchPinned,localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v)}};
vm.createContext(context);vm.runInContext(script,context);
(async()=>{
  get('code').value=fixture.code;await get('connect').onclick();
  assert.equal(get('paired').style.display,'block',get('status').textContent);assert.equal(get('catalog').children.length,1);
  const bytes=crypto.randomBytes(6*1024*1024+19);get('files').files=[new File([bytes],'browser-upload.bin')];
  await get('send').onclick();assert.match(get('status').textContent,/Paused/);
  assert.ok(puts.length>0&&puts.length<4);
  await get('send').onclick();assert.match(get('status').textContent,/sent and verified/);
  assert.ok(offeredStates[1].completed.length>0,'server retained committed chunks');
  assert.equal(puts.length,4,'committed chunks were not sent again');
  assert.equal(crypto.createHash('sha256').update(fs.readFileSync(fixture.received+'/browser-upload.bin')).digest('hex'),crypto.createHash('sha256').update(bytes).digest('hex'));
  await get('catalog').children[0].children[1].onclick();assert.ok(anchor.includes('ticket='));
  const downloaded=await fetchPinned(anchor);assert.equal(downloaded.status,200);
  assert.equal(crypto.createHash('sha256').update(downloaded.bytes).digest('hex'),fixture.shared.sha256);
  assert.equal((await fetchPinned(anchor)).status,401,'download tickets are one-use');
  get('language').onclick();assert.equal(document.documentElement.lang,'ar');assert.equal(document.documentElement.dir,'rtl');assert.equal(get('language').textContent,'English');
  console.log('PASS: shipped browser client pairing, multi-chunk upload, pause/restart resume, SHA-256 verification, file listing, one-use browser download and Arabic toggle against a real pinned TLS server (simulated DOM/Worker).');
})().catch(e=>{console.error(e);process.exitCode=1}).finally(()=>agent.destroy());
