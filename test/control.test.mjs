import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {PassThrough} from 'node:stream';
import {start} from '../relay/relay.mjs';
import {WebSocket} from 'ws';
import {once} from 'node:events';
import {createMcp} from '../relay/mcp.mjs';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {openHistory} from '../relay/history.mjs';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

async function setup(t,{initial='running',ready='READY 222',...options}={}){
 const dir=mkdtempSync(join(tmpdir(),'relay-desktop-'));
 const history=openHistory(dir);
 let fail=false;
 const checked=()=>{if(fail)throw Object.assign(Error('full'),{code:'ENOSPC'})};
 const record=Object.assign((...args)=>{checked();history(...args);},{flush:()=>{checked();history.flush()},snapshot:history.snapshot,close:history.close});
 const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
 const lines=[];
 w.stdin.on('data',b=>lines.push(String(b).trim()));
 const s=await start(w,undefined,{resident:true,desktop:true,record,...options});
 t.after(()=>{s.close();rmSync(dir,{recursive:true,force:true,maxRetries:4});});
 const control=lines.shift().split(' ')[3];
 const emit=l=>w.stdout.write(l+'\n');
 emit('UAC_REQUEST');if(initial)emit('SKYDIVE '+initial);emit(ready);
 async function req(path,body,status=200,admin=true){
  const res=await fetch(s.url+path,{method:body?'POST':'GET',headers:{authorization:'Bearer '+s.key,'content-type':'application/json',...(admin?{'x-relay-control':control}:{})},body:body?JSON.stringify(body):undefined});
  assert.equal(res.status,status);return res.json();
 }
 return {s,req,emit,lines,dir,down:v=>{fail=v},submit:(id,code=123456,status=202)=>req('/tasks',{id,action:'fill',code},status,false),
  pass:(n,code=123456)=>{emit('MATCH '+n+' '+code);emit('PASS '+n+' 222 verified 100 True True True True False');}};
}
test('net10 is bound to the ready worker and copied to a failed Notepad receipt',async t=>{
 const {req,emit,lines}=await setup(t,{ready:'READY 222 net10'});
 emit('READY 333 framework');
 const job={id:'runtime-note',action:'desktop',app:'auto',probe:'notepad'};
 await req('/desktop',{...job,workerRuntime:'net10'},400);
 await req('/desktop',job,202);
 emit('FAIL 1 222 enter_failed_0_0_vk 105 False False False False False');
 const d=await req('/dashboard');
 assert.equal(d.workerRuntime,'net10');
 assert.equal(d.rows[0].workerRuntime,'net10');
 assert.equal(d.failure,'notepad_enter_failed');
 assert.equal(d.rows[0].input.inserted,0);
 assert.equal(d.rows[0].submitted,false);
 assert.equal(d.state,'paused');
 assert.deepEqual(lines,['desktop notepad -']);
});
test('notepad control uses the same worker, verifies newline and never submits or records',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={id:'note',action:'desktop',app:'auto',probe:'notepad'};
 await req('/desktop',job,403,false);
 await req('/desktop',{...job,app:'msedge'},400);
 await req('/desktop',{...job,prompt:'other'},400);
 await req('/desktop',job,202);
 assert.deepEqual(lines,['desktop notepad -']);
 emit('DELIVERY 1 222 1 worker 222 12288 1 0');
 emit('DELIVERY 1 222 1 skydive 444 8448 0 1');
 emit('DELIVERY 1 222 2 notepad 333 8192 0 0');
 emit('DELIVERY 1 222 3 sender 222 12288 1 0');
 emit('DELIVERY 1 222 4 enter_vk 2 0');
 emit('PASS 1 222 notepad_verified 600 False False False True False');
 const receipt=await req('/tasks/note');
 assert.equal(receipt.source,'notepad');assert.equal(receipt.verified,true);
 assert.equal(receipt.recording,'off');assert.equal(receipt.submitted,false);
 const row=(await req('/dashboard')).rows[0];
 assert.equal(row.inputProbe,true);assert.equal(row.workerPid,222);
 assert.equal(row.processInfo.sender.workerPidMatch,true);
 assert.equal(row.processInfo.notepad.integrityLevel,'Medium');
 assert.equal(row.processInfo.skydive.integrityLevel,'Medium+');
 assert.equal(row.delivery[0].inserted,2);
});
test('process diagnostics preserve unknown flags, mismatches and both zero counts without prompt text',async t=>{
 const {req,emit}=await setup(t);
 await req('/desktop',{id:'enter',action:'desktop',app:'auto',prompt:'private'},202);
 emit('DELIVERY 1 222 0 worker 222 12288 1 0');
 emit('DELIVERY 1 222 1 skydive 333 -1 -1 1');
 emit('DELIVERY 1 222 2 sender 777 8192 0 0');
 emit('DELIVERY 1 222 3 enter_vk 0 0');
 emit('DELIVERY 1 222 4 enter_scan 0 0');
 emit('DELIVERY 2 222 5 sender 222 12288 1 0');
 emit('DELIVERY 1 333 6 sender 222 12288 1 0');
 emit('DELIVERY 1 222 7 sender 222 12288 1 0 private');
 emit('FAIL 1 222 enter_failed_0_0_scan 890 True False False False False');
 const row=(await req('/dashboard')).rows[0],p=row.processInfo;
 assert.equal(p.sender.workerPidMatch,false);assert.equal(p.worker.tokenElevation,true);
 assert.equal(p.skydive.tokenElevation,null);assert.equal(p.skydive.tokenUIAccess,true);
 assert.equal(p.skydive.integrityRid,null);assert.equal(row.delivery.length,2);
 assert.ok(!JSON.stringify(row).includes('private'));
});
test('manual Enter is one-shot, never stored or accepted externally, and waits for observed work',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 const task={name:'check',app:'auto',prompt:'demo',record:false,external:true};
 const {id,version}=await req('/library',{op:'save',task});
 await req('/trigger',{id,manualEnter:true},400,false);
 await req('/library',{op:'save',task:{...task,manualEnter:true}},400);
 await req('/library',{op:'run',id,version,manualEnter:true},202);
 const cmd='desktop '+Buffer.from('demo').toString('base64')+' -';
 assert.deepEqual(lines,['NO_VIDEO MANUAL '+cmd]);
 emit('STAGE 1 222 manual_wait');
 const current=(await req('/dashboard')).current;
 assert.equal(current.waitingForEnter,true);assert.ok(!current.submitted);
 emit('STAGE 1 222 sent');emit('STAGE 1 222 working');
 assert.equal((await req('/dashboard')).current.working,true);
 emit('DELIVERY 1 222 123 manual_wait');
 emit('DELIVERY 1 222 450 manual_observed');
 emit('FAIL 1 222 finished_unverified 950 True True True False False');
 const row=(await req('/dashboard')).rows[0];
 assert.equal(row.state,'review');assert.equal(row.manualEnter,true);
 assert.equal(row.delivery[1].stage,'manual_observed');
 await req('/trigger',{id},202,false);
 assert.equal(lines[1],'NO_VIDEO '+cmd);
});
test('manual timeout is unverified, paused, and never retries',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 const {id,version}=await req('/library',{op:'save',task:{name:'check',app:'auto',prompt:'demo',record:false,external:false}});
 const run=await req('/library',{op:'run',id,version,manualEnter:true},202);
 emit('STAGE 1 222 manual_wait');
 emit('FAIL 1 222 manual_timeout 60500 False False False False False');
 const receipt=await req('/tasks/'+run.id);
 assert.equal(receipt.submitted,false);assert.equal(receipt.state,'unverified');
 assert.ok(!receipt.waitingForEnter);assert.equal((await req('/health')).state,'paused');
 assert.equal(lines.length,1);
});
test('composer probe has a fixed command and never counts as a submitted task',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={id:'selftest',action:'desktop',app:'msedge',probe:'draft'};
 await req('/desktop',job,403,false);
 await req('/desktop',{...job,prompt:'anything'},400);
 await req('/tasks',job,400);
 await req('/desktop',job,202);
 assert.deepEqual(lines,['edge probe -']);
 emit('VIDEO 1 failed');
 emit('PASS 1 222 draft_cleaned 800 False False False True False');
 const receipt=await req('/tasks/selftest');
 assert.equal(receipt.verified,true);assert.equal(receipt.submitted,false);
 assert.equal(receipt.source,'composer');
 assert.equal(receipt.recording,'off');
 assert.equal((await req('/health')).state,'ready');
});
test('only a control client can recover a known draft, and recovery never submits',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={id:'restore',action:'desktop',app:'msedge',prompt:'本地测试草稿',probe:'recover'};
 await req('/desktop',job,403,false);
 await req('/tasks',job,400);
 for(const patch of [{prompt:''},{expected:'ok'},{app:'other'},{probe:'discard'}]){
   await req('/desktop',{...job,...patch},400);
 }
 await req('/desktop',job,202);
 assert.deepEqual(lines,['edge '+Buffer.from(job.prompt).toString('base64')+' recover']);
 emit('PASS 1 222 draft_recovered 400 False False False True False');
 const receipt=await req('/tasks/restore');
 assert.equal(receipt.verified,true);
 assert.equal(receipt.attempted,false);
 assert.equal(receipt.submitted,false);
 assert.equal(receipt.source,'composer');
 assert.equal(JSON.stringify(receipt).includes(job.prompt),false);
 assert.equal((await req('/health')).state,'ready');
});
test('a submitted task receipt cannot stand in for cleanup',async t=>{
 const {req,emit}=await setup(t);
 await req('/desktop',{id:'badreceipt',action:'desktop',app:'msedge',probe:'draft'},202);
 emit('FAIL 1 222 finished_unverified 400 True True True False False');
 const receipt=await req('/tasks/badreceipt');
 assert.equal(receipt.state,'unverified');
 assert.equal(receipt.verified,false);
 assert.equal((await req('/health')).state,'paused');
});
test('draft mismatch pauses dispatch and does not cause a resend',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={id:'mismatch',action:'desktop',app:'msedge',prompt:'测试',probe:'recover'};
 await req('/desktop',job,202);
 emit('FAIL 1 222 draft_mismatch 400 False False False False False');
 const receipt=await req('/desktop',job);
 assert.equal(receipt.verified,false);
 assert.equal(receipt.submitted,false);
 assert.equal((await req('/health')).state,'paused');
 assert.equal(lines.length,1);
});
test('desktop recordings follow the correct round, including failed verification',async t=>{
 const {dir,req,emit,lines}=await setup(t);
 const job={action:'desktop',id:'screen',prompt:'计算'};
 const video='a'.repeat(32)+'.mp4';
 writeFileSync(join(dir,video),'test');
 assert.equal((await req('/dashboard')).desktopVideo,true);
 await req('/desktop',job,202);
 emit('VIDEO 1 '+video);
 emit('VIDEO 2 off');
 emit('FAIL 1 222 finished_unverified 100 True True True False False');
 assert.equal((await req('/tasks/screen')).recording,video);
 assert.equal((await req('/dashboard')).rows[0].video,video);
 await req('/desktop',{...job,id:'screen2',app:'msedge',expected:'42'},202);
 emit('VIDEO 2 failed');
 emit('PASS 2 222 verified 101 True True True True False');
 const row=(await req('/dashboard')).rows[0];
 assert.equal(row.recording,'failed');
 assert.equal(row.state,'verified');
 await req('/desktop',{...job,id:'screen3'},202);
 emit('VIDEO 3 '+video);
 emit('FAIL 3 222 timeout 120001 True True True False True');
 const last=(await req('/dashboard')).rows[0];
 assert.equal(last.state,'unverified');
 assert.equal(last.video,video);
 assert.equal(lines.length,3);
});
for(const [inserted,win32,mode] of [[0,5,'vk'],[0,0,'scan'],[1,0,'vk']]){
 test('desktop input failure keeps diagnostic and pauses without redispatch '+[inserted,win32,mode],async t=>{
  const {req,emit,lines}=await setup(t);
  const job={id:'key-test',action:'desktop',app:'auto',prompt:'计算'};
  await req('/desktop',job,202);
  emit('DELIVERY 2 222 250 written');
  emit('DELIVERY 1 111 350 written');
  emit('DELIVERY 1 222 360 private_text');
  emit('DELIVERY 1 222 380 written');
  if(mode==='scan')emit('DELIVERY 1 222 700 enter_vk 0 0');
  emit('DELIVERY 1 222 800 enter_'+mode+' '+inserted+' '+win32);
  emit('FAIL 1 222 enter_failed_'+inserted+'_'+win32+'_'+mode+' 850 True False False False False');
  const receipt=await req('/tasks/key-test');
  assert.equal(receipt.bridgeState,'enter_failed');
  assert.equal(receipt.state,'unverified');
  assert.deepEqual(receipt.input,{inserted,win32,mode});
  const d=await req('/dashboard');
  assert.equal(d.state,'paused');
  assert.equal(d.failure,'enter_failed');
  assert.deepEqual(d.rows[0].input,receipt.input);
  assert.deepEqual(d.rows[0].delivery,[{ms:380,stage:'written'},...(mode==='scan'?[{ms:700,stage:'enter_vk',inserted:0,win32:0}]:[]),{ms:800,stage:'enter_'+mode,inserted,win32}]);
  assert.equal(d.rows[0].reason,'enter_failed');
  await req('/desktop',job,200);
  assert.equal(lines.length,1);
 });
}
test('desktop delivery distinguishes acceptance, send and observed work for the same round',async t=>{
 const {req,emit,lines}=await setup(t);
 await req('/desktop',{action:'desktop',id:'one',prompt:'计算'},202);
 const current=async()=>(await req('/dashboard')).current;
 emit('STAGE 2 222 sent');emit('STAGE 1 333 sent');emit('STAGE 1 222 working');
 assert.equal((await current()).attempted,undefined);
 assert.equal((await current()).working,undefined);
 emit('STAGE 1 222 sent');
 assert.equal((await current()).attempted,true);
 assert.equal((await current()).working,undefined);
 emit('STAGE 1 222 working');
 assert.equal((await current()).working,true);
 emit('FAIL 1 222 finished_unverified 410 True True True False False');
 await req('/desktop',{action:'desktop',id:'two',prompt:'另一次计算'},202);
 emit('STAGE 2 222 sent');
 emit('FAIL 2 222 draft_retained 120000 True True False False False');
 const d=await req('/dashboard');
 assert.equal(d.state,'paused');assert.equal(d.rows[0].attempted,true);
 assert.equal(d.rows[0].working,false);assert.equal(d.rows[1].working,true);
 assert.equal(d.rows[0].reason,'draft_retained');assert.equal(lines.length,2);
});
test('individual capture is local-only, persists, and is never inferred for old tasks',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 assert.equal((await req('/dashboard')).taskVideo,true);
 const job={id:'capture',action:'desktop',app:'auto',prompt:'计算',recordMode:'task'};
 await req('/desktop',job,403,false);
 await req('/desktop',{...job,record:false},400);
 await req('/desktop',{...job,probe:'recover'},400);
 await req('/desktop',job,202);
 await req('/desktop',{...job,recordMode:undefined},409);
 const finish=n=>emit('FAIL '+n+' 222 finished_unverified 410 True True True False False');
 finish(1);
 const task={name:'demo',prompt:'计算',app:'auto',record:true,external:true};
 const old=await req('/library',{op:'save',task});
 await req('/trigger',{id:old.id,recordMode:'task'},400,false);
 await req('/trigger',{id:old.id},202,false);
 finish(2);
 await req('/library',{op:'save',task:{...task,recordMode:'task',record:false}},400);
 const plan=await req('/library',{op:'save',task:{...task,recordMode:'task'}});
 await req('/trigger',{id:plan.id},202,false);
 finish(3);
 const graph=await req('/library',{op:'save',task:{name:'graph',record:true,external:false,recordMode:'task',nodes:[{kind:'desktop',prompt:'计算',name:'end',id:1}]}});
 await req('/library',{op:'run',id:graph.id,version:graph.version},202);
 await new Promise(resolve=>setImmediate(resolve));
 const line='desktop '+Buffer.from('计算').toString('base64')+' -';
 assert.deepEqual(lines,['TASK_VIDEO '+line,line,'TASK_VIDEO '+line,'TASK_VIDEO '+line]);
 finish(4);
});
test('desktop opt-out cannot be overridden, including by a stale video receipt',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={action:'desktop',id:'private',app:'msedge',prompt:'测试'};
 await req('/desktop',{...job,record:true},400);
 await req('/desktop',{...job,record:false},202);
 await req('/desktop',job,409);
 assert.match(lines[0],/^NO_VIDEO edge /);
 emit('VIDEO 1 '+ 'f'.repeat(32)+'.mp4');
 emit('FAIL 1 222 finished_unverified 100 True True True False False');
 assert.equal((await req('/dashboard')).rows[0].recording,'off');
 assert.equal(lines.length,1);
});
test('automatic desktop delegates app choice, requires control and reports review',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={action:'desktop',id:'auto1',prompt:'用计算器计算，在记事本写下结果'};
 await req('/desktop',job,403,false);
 await req('/tasks',job,400);
 for(const patch of [{expected:'42'},{app:'auto',expected:'42'},{app:null},{app:'cmd'},{record:true}]){
   await req('/desktop',{...job,...patch},400);
 }
 await req('/desktop',job,202);
 assert.equal((await req('/desktop',{...job,app:'auto'})).app,'auto');
 await req('/desktop',{...job,app:'msedge'},409);
 assert.deepEqual(lines,['desktop '+Buffer.from(job.prompt).toString('base64')+' -']);
 emit('FAIL 1 222 finished_unverified 100 True True True False False');
 const receipt=await req('/tasks/auto1');
 assert.equal(receipt.state,'review');
 assert.equal(receipt.verified,false);
 assert.equal(receipt.recording,'off');
 await req('/desktop',{...job,app:'auto',probe:'recover',id:'auto2'},202);
 assert.equal(lines[1],'desktop '+Buffer.from(job.prompt).toString('base64')+' recover');
 emit('PASS 2 222 draft_recovered 102 False False False True False');
 assert.equal((await req('/tasks/auto2')).submitted,false);
 await req('/desktop',{action:'desktop',id:'auto3',probe:'draft'},202);
 assert.equal(lines[2],'desktop probe -');
});
test('Edge requires control credentials, validates the target and excludes ordinary tasks',async t=>{
 const {req,lines,submit,pass}=await setup(t);
 const job={action:'desktop',id:'edge1',app:'msedge',prompt:'打开项目主页'};
 await req('/desktop',job,403,false);
 await req('/tasks',job,400);
 for(const patch of [{app:'cmd'},{prompt:'a\nb'},{expected:''},{expected:'a'.repeat(161)},{prompt:'x'.repeat(701)},{record:true},{steps:[]},{id:'\n'},{action:'ask'}]){
   await req('/desktop',{...job,...patch},400);
 }
 assert.equal(lines.length,0);
 await submit('regular');
 assert.equal((await req('/desktop',job,409)).error,'desktop_busy');
 pass(1);
 await req('/desktop',job,202);
 assert.equal(lines[1],'edge '+Buffer.from(job.prompt).toString('base64')+' -');
 assert.equal((await submit('other',123456,409)).error,'desktop_busy');
 assert.equal((await req('/desktop',job)).state,'running');
 await req('/desktop',{...job,expected:'Hi'},409);
 assert.equal(lines.length,2);
});
test('one UAC across two Edge runs; observed completion is distinct from a match',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={action:'desktop',id:'edge2',app:'msedge',prompt:'打开项目主页'};
 await req('/desktop',job,202);
 emit('FAIL 1 222 finished_unverified 100 True True True False False');
 const review=await req('/tasks/edge2');
 assert.equal(review.state,'review');assert.equal(review.verified,false);
 assert.equal(review.recording,'off');
 assert.equal((await req('/health')).state,'ready');
 await req('/desktop',{...job,id:'edge3',expected:'项目名称'},202);
 emit('PASS 2 222 verified 103 True True True True False');
 const checked=await req('/tasks/edge3');
 assert.equal(checked.verified,true);assert.equal(checked.source,'window_text');
 assert.equal((await req('/health')).requests,1);
 assert.equal(lines.length,2);
 const dashboard=await req('/dashboard');
 assert.deepEqual(dashboard.desktopApps,['auto','msedge']);
 assert.equal(dashboard.rows[1].state,'review');
 assert.ok(!JSON.stringify(dashboard).includes(job.prompt));
});
test('missing Edge receipt pauses instead of replaying',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={action:'desktop',id:'edge4',app:'msedge',prompt:'打开项目主页',expected:'项目名称'};
 await req('/desktop',job,202);
 emit('FAIL 1 222 finished_unverified 100 True True True False False');
 assert.equal((await req('/desktop',job)).state,'unverified');
 assert.equal((await req('/health')).state,'paused');
 assert.equal(lines.length,1);
});
test('desktop requires a recent session heartbeat and never auto-resumes a manual pause',async t=>{
 const {req,emit,submit,lines}=await setup(t,{initial:null});
 const initial=await req('/health');
 assert.equal(initial.skydiveStatus,'unknown');
 assert.equal(initial.accepting,false);
 assert.equal((await submit('cold',123456,503)).error,'skydive_unknown');
 emit('SKYDIVE missing');
 const h=await req('/health');
 assert.equal(h.state,'paused');assert.equal(h.skydive,false);
 assert.equal(h.canResume,false);assert.equal(h.failure,'skydive_missing');
 assert.equal((await submit('no',123456,503)).error,'skydive_missing');
 await req('/control',{action:'resume'},409);
 assert.equal((await req('/dashboard')).rows.length,0);
 emit('SKYDIVE running');
 assert.equal((await req('/health')).accepting,true);
 await req('/control',{action:'pause'});
 emit('SKYDIVE missing');emit('SKYDIVE running');
 assert.equal((await req('/health')).state,'paused');
 await req('/control',{action:'resume'});
 assert.equal(lines.length,0);
 const now=performance.now();
 t.mock.method(performance,'now',()=>now+6100);
 assert.equal((await req('/health')).skydiveStatus,'unknown');
 assert.equal((await submit('stale',123456,503)).error,'skydive_unknown');
 emit('SKYDIVE running');
 assert.equal((await req('/health')).accepting,true);
});

test('process loss keeps pending work and old receipts, waits for explicit resume',async t=>{
 const {req,emit,submit,pass,lines}=await setup(t);
 await submit('a');await submit('b');
 emit('SKYDIVE missing');
 assert.equal((await submit('a',123456,200)).state,'running');
 assert.equal((await submit('c',123456,503)).error,'skydive_missing');
 emit('SKYDIVE running');
 assert.equal((await req('/health')).canResume,false);
 await req('/control',{action:'resume'},409);
 pass(1);
 const after=await req('/health');
 assert.equal(after.state,'paused');assert.equal(after.queued,1);
 assert.equal(after.canResume,true);assert.equal(lines.length,1);
 assert.equal((await req('/tasks/a')).state,'verified');
 await req('/control',{action:'resume'});
 assert.equal(lines.length,2);pass(2);
 assert.equal((await req('/health')).requests,1);
});

test('loss while the worker is finishing cannot replay the failed task',async t=>{
 const {req,emit,submit,lines}=await setup(t);
 await submit('sent');await submit('next',234567);
 emit('SKYDIVE missing');
 emit('FAIL 1 222 timeout 100 True True False False False');
 assert.equal((await req('/tasks/sent')).state,'unverified');
 assert.equal((await req('/tasks/next')).state,'queued');
 emit('SKYDIVE running');
 assert.equal(lines.length,1);
 await req('/control',{action:'resume'});
 assert.deepEqual(lines,['fill 123456','fill 234567']);
});

test('loss during workflow stops further queries and desktop dispatch even after rapid recovery',async t=>{
 const pending=Promise.withResolvers();
 let count=0;
 const {req,emit,lines}=await setup(t,{resolveTool:()=>'a'.repeat(64),queryTool:()=>{count++;return pending.promise}});
 const steps=['one','two'].map(name=>({name,tool:'orders',value:'A'}));
 await req('/tasks',{action:'ask',id:'flow',prompt:'check',steps},202);
 assert.equal(count,1);
 emit('SKYDIVE missing');emit('SKYDIVE running');
 pending.resolve({value:'ok'});
 await new Promise(resolve=>setImmediate(resolve));
 const r=await req('/tasks/flow');
 assert.equal(r.state,'cancelled');assert.equal(r.reason,'skydive_missing');
 assert.equal(r.submitted,false);assert.equal(count,1);assert.equal(lines.length,0);
});

test('WS can query health and MCP reports the same offline refusal',async t=>{
 const {s,emit,lines}=await setup(t);
 emit('SKYDIVE missing');
 const ws=new WebSocket(s.url.replace('http:','ws:')+'/ws',{headers:{authorization:'Bearer '+s.key}});
 t.after(()=>ws.terminate());
 await once(ws,'open');
 async function message(command){
   const reply=once(ws,'message');ws.send(JSON.stringify(command));
   return JSON.parse((await reply)[0]);
 }
 assert.equal((await message({type:'health.get'})).health.skydiveStatus,'missing');
 const refusal=await message({type:'task.submit',task:{action:'ask',id:'ws',prompt:'hi'}});
 assert.equal(refusal.error,'skydive_missing');assert.equal(refusal.code,503);
 const client=new Client({name:'presence',version:'1'});
 const server=createMcp(async(method,params)=>{
   const post=method==='submit';
   const reply=await fetch(s.url+(post?'/tasks':'/health'),{
     method:post?'POST':'GET',headers:{'content-type':'application/json','x-relay-client':'mcp',authorization:'Bearer '+s.key},
     body:post?JSON.stringify({...params,action:'ask'}):undefined
   });
   const result=await reply.json();
   if(!reply.ok)throw Error('http_'+reply.status+' '+result.error);
   return result;
 });
 const [a,b]=InMemoryTransport.createLinkedPair();
 await server.connect(a);await client.connect(b);
 t.after(()=>client.close());
 assert.equal((await client.callTool({name:'relay_health',arguments:{}})).structuredContent.accepting,false);
 const response=await client.callTool({name:'relay_submit',arguments:{id:'mcp',prompt:'hi'}});
 assert.equal(response.isError,true);assert.equal(response.structuredContent.error.code,'skydive_missing');
 assert.equal(lines.length,0);
});

test('only desktop controls reorder, cancel and resume pending jobs',async t=>{
 const {req,submit,emit,lines,pass}=await setup(t);
 await req('/dashboard',null,403,false);
 await req('/control',{action:'quit'},403,false);
 await submit('a');const b=await submit('b');const c=await submit('c',333333);
 const act=(action,row={},status)=>req('/control',{action,id:row.id,recordId:row.recordId},status);
 await act('pause');pass(1);
 await act('first',c);
 assert.deepEqual((await req('/dashboard')).queue.map(x=>x.id),['c','b']);
 await act('cancel',{...b,recordId:'old'},409);
 await act('cancel',b);await act('cancel',b,409);
 assert.equal((await req('/tasks/b')).submitted,false);
 await act('resume');assert.deepEqual(lines,['fill 123456','fill 333333']);
 emit('PAUSE');assert.equal((await req('/dashboard')).state,'paused');
 emit('RESUME');await act('quit');
 assert.equal((await req('/health')).state,'draining');
 pass(2,333333);assert.equal(lines.at(-1),'end');
});
test('dashboard exposes safe disk error, requires durable recovery and does not replay',async t=>{
 const {req,submit,down,lines}=await setup(t);
 down(true);await submit('a',123456,503);
 assert.equal((await req('/dashboard')).historyIssue,'ENOSPC');
 await req('/control',{action:'resume'},503);
 assert.equal(lines.length,0);
 down(false);await req('/control',{action:'resume'});
 assert.equal((await req('/dashboard')).history,'ready');
 assert.equal(lines.length,0);
});
test('WS and MCP share desktop queue while UI reads history at handoff',{timeout:8000},async t=>{
 const {s,req,lines,emit}=await setup(t);
 const ws=new WebSocket(s.url.replace('http:','ws:')+'/ws',{headers:{authorization:'Bearer '+s.key}});
 t.after(()=>ws.terminate());
 await once(ws,'open');
 const client=new Client({name:'queue-check',version:'1'});
 const server=createMcp(async(method,params)=>{
   const post=method==='submit';
   const reply=await fetch(s.url+(post?'/tasks':'/tasks/'+params.id),{
     method:post?'POST':'GET',headers:{'content-type':'application/json','x-relay-client':'mcp',authorization:'Bearer '+s.key},
     body:post?JSON.stringify({...params,action:'ask'}):undefined
   });
   assert.equal(reply.ok,true);
   return reply.json();
 });
 const [a,b]=InMemoryTransport.createLinkedPair();
 await server.connect(a);await client.connect(b);
 t.after(()=>client.close());
 const events=[];
 ws.on('message',m=>events.push(JSON.parse(m)));
 ws.send(JSON.stringify({type:'task.submit',task:{action:'ask',id:'ws1',prompt:'one'}}));
 await once(ws,'message');
 const submit=await client.callTool({name:'relay_submit',arguments:{id:'mcp2',prompt:'two'}});
 assert.equal(submit.structuredContent.state,'queued');
 const finish=(n,answer)=>{
   const token=lines[n-1].split(' ').at(-1);
   emit('ANSWER '+n+' '+token+' '+Buffer.from(answer).toString('base64'));
   emit('PASS '+n+' 222 verified 30 True True True True False');
 };
 const reads=Array.from({length:8},()=>req('/dashboard'));
 finish(1,'第一条');
 await Promise.all(reads);
 const current=await req('/dashboard');
 assert.equal(current.active,'mcp2');
 assert.equal(current.history,'ready');
 assert.equal(events.at(-1).task.text,'第一条');
 finish(2,'第二条');
 const result=await client.callTool({name:'relay_get',arguments:{id:'mcp2'}});
 assert.equal(result.structuredContent.text,'第二条');
 const after=await req('/dashboard');
 assert.deepEqual(after.rows.map(x=>[x.channel,x.state]),[['MCP','verified'],['WebSocket','verified']]);
 assert.equal(after.requests,1);assert.equal(lines.length,2);
 assert.ok(!JSON.stringify(after).includes('第二条'));
});
test('20 consecutive queued jobs remain ordered and use one worker',async t=>{
 const {req,submit,pass,lines}=await setup(t);
 for(let i=1;i<=20;i++)await submit('demo'+i,111111+i);
 for(let i=1;i<=20;i++){
   const h=await req('/dashboard');
   assert.equal(h.requests,1);assert.equal(h.workerPid,222);
   assert.equal(h.active,'demo'+i);assert.equal(h.queued,20-i);
   assert.equal(lines.length,i);pass(i,111111+i);
 }
 const result=await req('/dashboard');
 assert.equal(result.rows.filter(r=>r.state==='verified').length,20);
 assert.equal(result.state,'ready');assert.equal(result.queued,0);
});


test('resident library dispatches desktop only, protects edits and supports opt-in HTTP/WS/MCP',async t=>{
 const {req,lines,s,emit}=await setup(t,{libraryFile:':memory:'});
 const task={name:'daily',app:'auto',prompt:'打开计算器',external:false,record:false};
 const save=body=>req('/library',{op:'save',...body});
 await req('/library',{op:'list'},403,false);
 const {id,version}=await save({task});
 await req('/trigger',{id},403,false);
 await req('/tasks',{id:'fixture',prompt:'hello',action:'ask'},403,false);
 await req('/library',{op:'save',id,version,task:{...task,probe:'draft'}},400);
 const next=await save({id,version,task:{...task,external:true}});
 await req('/library',{op:'delete',id,version},409);
 await req('/trigger',{id,prompt:'override'},400,false);
 const first=await req('/trigger',{id},202,false);
 const line='NO_VIDEO desktop '+Buffer.from(task.prompt).toString('base64')+' -';
 assert.deepEqual(lines,[line]);
 await req('/trigger',{id},409,false);
 const finish=n=>emit('FAIL '+n+' 222 finished_unverified 410 True True True False False');
 finish(1);
 assert.equal((await req('/tasks/'+first.id)).state,'review');
 const ws=new WebSocket(s.url.replace('http','ws')+'/ws',{headers:{authorization:'Bearer '+s.key}});
 await once(ws,'open');
 ws.send(JSON.stringify({type:'task.trigger',task:{id}}));
 const receipt=JSON.parse((await once(ws,'message'))[0]).task;
 assert.notEqual(receipt.id,first.id);ws.close();finish(2);
 const server=createMcp((method,p)=>req('/trigger',p,202,false));
 const client=new Client({name:'library',version:'1.0.0'});
 const [a,b]=InMemoryTransport.createLinkedPair();await server.connect(a);await client.connect(b);
 const result=await client.callTool({name:'relay_trigger',arguments:{id}});
 assert.equal(result.structuredContent.action,'desktop');
 assert.deepEqual(lines,[line,line,line]);finish(3);
 await client.close();await server.close();
 assert.equal((await req('/library',{op:'list'})).items[0].lastState,'review');
 await req('/library',{op:'delete',id,version:next.version});
 assert.equal((await req('/library',{op:'list'})).items.length,0);
});
test('graph uses a pinned API result to select a fixed desktop command without any form',async t=>{
 const {req,lines}=await setup(t,{libraryFile:':memory:',resolveTool:()=> 'a'.repeat(64),queryTool:async()=>({value:'21'})});
 const nodes=[
  {kind:'input',id:1,name:'订单',tool:'orders',prompt:'A1',next:2},
  {kind:'condition',id:2,name:'金额',rules:[{source:1,op:'min',value:'20'}],next:3,otherwise:4},
  {kind:'desktop',id:3,name:'yes',prompt:'打开计算器'},
  {kind:'desktop',id:4,name:'no',prompt:'打开记事本'}];
 const task={nodes,name:'graph',record:false,external:false};
 const {id,version}=await req('/library',{op:'save',task});
 await req('/library',{op:'run',id,version},202);
 assert.deepEqual(lines,['NO_VIDEO desktop '+Buffer.from(nodes[2].prompt).toString('base64')+' -']);
 nodes[1].otherwise=1;
 await req('/library',{op:'save',task},400);
});
test('desktop Studio runs steps without sending a panel command',async t=>{
 const {req,lines}=await setup(t,{libraryFile:':memory:',resolveTool:()=> 'a'.repeat(64),queryTool:async()=>({value:'ready'})});
 await req('/desktop',{action:'desktop',id:'studio',app:'auto',prompt:'打开订单',record:false,steps:[{name:'one',tool:'orders',value:'1'}],revisions:['a'.repeat(64)]},202);
 assert.match(lines[0],/^NO_VIDEO desktop /);
 assert.match(Buffer.from(lines[0].split(' ')[2],'base64').toString(),/ready/);
});
test('daily schedule survives reopen, claims only once, skips missed slots',async t=>{
 const {openLibrary}=await import('../relay/library.mjs');
 const dir=mkdtempSync(join(tmpdir(),'library-'));
 const path=join(dir,'plans.db');
 let current=+new Date(2026,11,22,8,59),runs=0;
 const open=()=>openLibrary(path,{now:()=>current,launch:()=>{runs++;return {code:202}}});
 let db=open();
 t.after(()=>{db.close();rmSync(dir,{recursive:true,force:true,maxRetries:4})});
 const result=db.handle({op:'save',task:{daily:'09:00',app:'auto',name:'morning',prompt:'hello',record:false,external:false}});
 assert.equal(result.code,200);db.close();db=open();db.tick();assert.equal(runs,0);
 current+=60000;db.tick();db.tick();assert.equal(runs,1);db.close();db=open();db.tick();
 assert.equal(db.handle({op:'list'}).data.items[0].lastState,'interrupted');
 current+=86400000+120000;db.tick();assert.equal(runs,1);
 assert.equal(db.handle({op:'list'}).data.items[0].lastState,'missed');
});

test('paused relay permits only exact draft recovery and stays paused',async t=>{
 const {req,emit,lines}=await setup(t);
 const job={id:'zero',action:'desktop',app:'auto',prompt:'test'};
 await req('/desktop',job,202);
 emit('DELIVERY 1 222 120 enter_vk 0 0');
 emit('DELIVERY 1 222 660 enter_scan 0 0');
 emit('DELIVERY 1 222 900 draft_removed');
 emit('FAIL 1 222 enter_failed_0_0_scan 950 True False False False False');
 const failed=await req('/tasks/zero');
 assert.equal(failed.delivery.at(-1).stage,'draft_removed');
 assert.equal(failed.submitted,false);
 const clean={...job,id:'clean',probe:'recover'};
 await req('/desktop',clean,403,false);
 await req('/desktop',{...clean,probe:'draft'},400);
 await req('/desktop',clean,202);
 assert.equal(lines[1],'desktop '+Buffer.from(job.prompt).toString('base64')+' recover');
 emit('PASS 2 222 draft_recovered 400 False False False True False');
 assert.equal((await req('/health')).state,'paused');
 await req('/desktop',{...job,id:'next'},503);
 assert.equal(lines.length,2);
});
test('weekly canvas plan runs each time once, skips weekends and survives restart',async t=>{
 const {openLibrary}=await import('../relay/library.mjs');
 const dir=mkdtempSync(join(tmpdir(),'weekly-'));
 const at=(day,h,m=0)=>+new Date(2026,11,day,h,m);
 let current=at(18,8),db;
 const runs=[];
 const open=()=>openLibrary(join(dir,'test.db'),{now:()=>current,launch:(task,v,channel,id)=>{
   runs.push({id,channel});return {code:202};
 }});
 db=open();
 t.after(()=>{db.close();rmSync(dir,{recursive:true,force:true,maxRetries:4})});
 const task={name:'flow',nodes:[{kind:'desktop',name:'A',prompt:'test',id:1}],external:true,record:false};
 const save=(schedule,extra={})=>db.handle({op:'save',task:{...task,schedule,...extra}});
 const days=[1,2,3,4,5],times=['17:30','09:00'];
 for(const bad of [{days:[],times},{days:[0],times},{days:[1,1],times},{days,times:['24:00']},
    {days,times:[]},{days,times:['01:00','01:00']}])assert.equal(save(bad).code,400);
 assert.equal(save({days,times},{daily:'05:00'}).code,400);
 const saved=save({days,times}).data;
 assert.equal(saved.due,at(18,9));
 const row=()=>db.handle({op:'list'}).data.items[0];
 current=at(18,9);db.tick();db.tick();
 assert.equal(runs.length,1);assert.equal(row().due,at(18,17,30));
 db.complete({...runs[0],state:'verified'});db.close();db=open();
 current=at(18,17,30);db.tick();db.tick();
 assert.equal(runs.length,2);assert.equal(row().due,at(21,9));
 db.complete({...runs[1],state:'verified'});
 current=at(21,9,2);db.tick();assert.equal(row().lastState,'missed');
 assert.equal(row().due,at(21,17,30));
 db.handle({id:saved.id},true);
 assert.deepEqual(runs.map(r=>r.channel),['timer','timer','external']);
});
