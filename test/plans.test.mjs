import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {PassThrough} from 'node:stream';
import {start} from '../relay/relay.mjs';
import {WebSocket} from 'ws';
import {once} from 'node:events';
import {readResult} from '../relay/results.mjs';
import {openLibrary,previewFlow} from '../relay/library.mjs';
import {createMcp} from '../relay/mcp.mjs';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {openHistory} from '../relay/history.mjs';
import {existsSync,mkdtempSync,realpathSync,rmSync,writeFileSync} from 'node:fs';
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

const base={app:'auto',prompt:'test',name:'PLAN',record:false,external:true};
const wait=(priority=1,timeout=60)=>({busy:'wait',priority,timeout});
const save=(req,extra={})=>req('/library',{op:'save',task:{...base,...extra}});
const finish=(emit,n)=>emit('FAIL '+n+' 222 finished_unverified 410 True True True False False');
test('resident queue advertises real capacity, promotes, cancels and expires before dispatch',async t=>{
 let time=Date.now();
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:',now:()=>time});
 const add=async(policy)=>{const {id}=await save(req,{policy});return req('/trigger',{id},202,false)};
 await add();
 const h=await req('/health');assert.equal(h.accepting,false);assert.equal(h.canQueue,true);
 const a=await add(wait(0)),b=await add(wait(2)),c=await add(wait(2,1)),d=await add(wait(1));
 const queue=async()=>(await req('/dashboard')).queue.map(j=>j.id);
 assert.deepEqual(await queue(),[b.id,c.id,d.id,a.id]);
 await req('/control',{action:'first',id:a.id,recordId:a.recordId});
 await req('/control',{action:'cancel',id:d.id,recordId:d.recordId});
 assert.deepEqual(await queue(),[a.id,b.id,c.id]);time+=1100;
 finish(emit,1);assert.equal((await req('/health')).active,a.id);
 assert.equal((await req('/tasks/'+c.id)).reason,'queue_expired');
 finish(emit,2);finish(emit,3);assert.equal(lines.length,3);
 assert.equal((await req('/health')).accepting,true);
});
test('durable request IDs unify HTTP, WS and MCP, including after restart',async t=>{
 const dir=mkdtempSync(join(tmpdir(),'dc-req-'));
 const libraryFile=join(dir,'x.sqlite');
 const {req,emit,lines,s}=await setup(t,{libraryFile});
 const a=await save(req),b=await save(req);
 const args={id:a.id,requestId:'sample-101'};
 const r=await req('/trigger',args,202,false);
 assert.equal((await req('/trigger',args,200,false)).id,r.id);
 await req('/trigger',{...args,id:b.id},409,false);
 const ws=new WebSocket(s.url.replace('http','ws')+'/ws',{headers:{authorization:'Bearer '+s.key}});
 await once(ws,'open');
 ws.send(JSON.stringify({type:'request.get',requestId:args.requestId}));
 assert.equal(JSON.parse((await once(ws,'message'))[0]).task.id,r.id);ws.close();
 finish(emit,1);assert.equal(lines.length,1);
 assert.equal((await req('/requests/'+args.requestId,undefined,200,false)).state,'review');
 s.close();
 const server=await setup(t,{libraryFile});t.after(()=>rmSync(dir,{recursive:true,force:true,maxRetries:4}));
 const mcp=createMcp((method,p)=>method==='trigger'?server.req('/trigger',p):server.req('/requests/'+p.requestId));
 const client=new Client({name:'checks',version:'1.0.0'});
 const [x,y]=InMemoryTransport.createLinkedPair();await mcp.connect(x);await client.connect(y);
 for(const [name,arg] of [['relay_request',{requestId:args.requestId}],['relay_trigger',args]]){
   const result=await client.callTool({name,arguments:arg});assert.equal(result.structuredContent.id,r.id);
 }
 assert.equal(server.lines.length,0);await client.close();await mcp.close();
});
test('offline editing cannot launch, recover active jobs or lose concurrent edits, slots recorded',t=>{
 const dir=mkdtempSync(join(tmpdir(),'dc-plans-')),file=join(dir,'p.sqlite');
 let now=+new Date(2026,11,21,8,59),i=0;
 const editor=openLibrary(file,{offline:true,now:()=>now});
 const task={...base,schedule:{days:[1],times:['09:00','09:01']}};
 const add=priority=>editor.handle({op:'save',task:{...task,policy:wait(priority)}}).data;
 const a=add(0),b=add(2);
 const db=openLibrary(file,{now:()=>now,launch:(plan)=>{i++;assert.equal(plan.policy.priority,i===1?2:0);return {code:202}}});
 t.after(()=>{editor.close();db.close();rmSync(dir,{recursive:true,force:true})});
 assert.equal(editor.handle({op:'run',id:a.id,version:1}).code,503);
 now+=60000;db.tick();db.tick();assert.equal(i,2);
 now+=60000;db.tick();
 for(const item of editor.handle({op:'list'}).data.items){
   assert.equal(item.lastState,'queued');
   assert.deepEqual(item.slots.map(v=>v.outcome),['desktop_busy','accepted']);
   db.complete({id:item.lastId,state:'verified'});
 }
 const change={op:'save',id:b.id,version:1,task};
 assert.equal(editor.handle(change).code,200);assert.equal(db.handle(change).code,409);
 assert.equal(editor.handle({op:'delete',id:a.id,version:1}).code,200);
});
test('verify new file, unchanged file and checked GET, never auto-retry',async t=>{
 const {req,emit,lines,dir}=await setup(t,{libraryFile:':memory:',resolveTool:()=> 'f'.repeat(64),queryTool:async()=>({value:'ok'})});
 const path=join(dir,'local.txt');
 const run=async(verify)=>{const {id}=await save(req,{verify});return req('/trigger',{id},202,false)};
 const api=await run({type:'api',tool:'probe',value:'1',equals:'ok'});finish(emit,1);
 assert.equal((await req('/tasks/'+api.id)).state,'verified');
 if(process.platform!=='win32')return;
 const check={type:'file',path};
 const file=await run(check);writeFileSync(path,'ok');finish(emit,2);
 assert.equal((await req('/tasks/'+file.id)).state,'verified');
 const stale=await run(check);finish(emit,3);
 assert.equal((await req('/tasks/'+stale.id)).bridgeState,'verification_failed');
 assert.equal((await req('/health')).state,'paused');assert.equal(lines.length,3);
});

const graphTask=(nodes,extra={})=>({op:'save',task:{name:'flow',nodes,external:true,record:false,...extra}});
const node=(id,kind,prompt,next,more={})=>({id,kind,prompt,next,name:'n'+id,...more});
const variable={name:'联系人',type:'choice',choices:['Alpha','Beta'],required:true,max:8};
const getState=async(req,id,match)=>{
 for(let i=0;i<80;i++){
   const r=await req('/tasks/'+id);
   if(match(r))return r;
   await new Promise(done=>setTimeout(done,25));
 }
 assert.fail('receipt timeout');
};
test('typed inputs in WS, HTTP and MCP, dedup compares parameters, output stays out of history',async t=>{
 const {s,req,lines}=await setup(t,{libraryFile:':memory:'});
 const nodes=[node(1,'input','{{联系人}}',2),node(2,'transform','{{#1}}',3,{transform:'upper'}),node(3,'output','{{#2}}-{{数量}}')];
 const parameters=[variable,{name:'数量',type:'number',max:4,default:'12',required:true}];
 const {id}=await req('/library',graphTask(nodes,{parameters}));
 await req('/library',graphTask(nodes,{parameters,daily:'08:30'}),400);
 for(const params of [{},{联系人:'Bad'},{联系人:'Alpha',数量:'Infinity'},{联系人:'Alpha',额外:'a'},{联系人:'Alpha',数量:12345}])
   await req('/trigger',{id,params},400,false);
 const args={id,params:{联系人:'Alpha',数量:2},requestId:'ord-1'};
 const ws=new WebSocket(s.url.replace('http','ws')+'/ws',{headers:{authorization:'Bearer '+s.key}});
 await once(ws,'open');ws.send(JSON.stringify({type:'task.trigger',task:args}));
 const run=JSON.parse((await once(ws,'message'))[0]).task;ws.close();
 const r=await getState(req,run.id,x=>x.state==='verified');assert.equal(r.output.value,'ALPHA-2');
 await req('/trigger',{...args,params:{联系人:'Beta'}},409,false);
 assert.equal((await req('/trigger',args,200,false)).id,r.id);
 const mcp=createMcp((method,p)=>req('/trigger',p,202,false)),client=new Client({name:'params',version:'1.0.0'});
 const [x,y]=InMemoryTransport.createLinkedPair();await mcp.connect(x);await client.connect(y);
 const result=await client.callTool({name:'relay_trigger',arguments:{id,params:{联系人:'Beta'},requestId:'ord-2'}});
 await client.close();await mcp.close();
 assert.equal((await getState(req,result.structuredContent.id,x=>x.output)).output.value,'BETA-12');
 assert.doesNotMatch(JSON.stringify((await req('/dashboard')).rows),/alpha|beta/i);assert.equal(lines.length,0);
});
test('multiple desktop rounds require separate receipts and post-action verification',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:',resolveTool:()=> 'd'.repeat(64),queryTool:async()=>({value:'ok'})});
 const nodes=[node(1,'desktop','read {{联系人}}',2),node(2,'desktop','check',3),node(3,'input','1',4,{tool:'probe'}),
 node(4,'verify',undefined,5,{rules:[{source:3,op:'equals',value:'ok'}]}),node(5,'output','done {{#3}}')];
 const {id}=await req('/library',graphTask(nodes,{parameters:[variable]}));
 const run=await req('/trigger',{id,params:{联系人:'Alpha'}},202,false);
 assert.equal(lines.length,1);
 assert.ok(lines[0].split(' ').some(v=>Buffer.from(v,'base64').toString().includes('Alpha')));
 finish(emit,1);await getState(req,run.id,r=>r.steps.some(v=>v.name==='#2'));assert.equal(lines.length,2);
 finish(emit,2);
 const r=await getState(req,run.id,r=>r.state==='review');
 assert.deepEqual(r.unverifiedNodes,[1]);
 assert.equal(r.elapsedMs,820);assert.equal(r.output.value,'done ok');assert.equal(r.submitted,true);
 assert.equal(r.steps.filter(step=>step.state==='review').length,2);
 assert.equal(lines.length,2);
});
test('a failed Enter never runs subsequent nodes or retries',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 const {id}=await req('/library',graphTask([node(1,'desktop','one',2),node(2,'desktop','two')]));
 const run=await req('/trigger',{id},202,false);
 emit('FAIL 1 222 enter_failed 100 True False False False False');
 assert.equal((await req('/tasks/'+run.id)).state,'unverified');
 assert.equal(lines.length,1);assert.equal((await req('/health')).state,'paused');
});
test('only operator-controlled debug can pause, continue or cancel a wait',async t=>{
 const {req,lines}=await setup(t,{libraryFile:':memory:'});
 const {id,version}=await req('/library',graphTask([node(1,'wait','5',2,{breakpoint:true}),node(2,'desktop','no')]));
 await req('/trigger',{id,debug:true},400,false);
 const r=await req('/library',{op:'run',id,version,debug:true},202);
 await getState(req,r.id,v=>v.breakpoint===1);
 const ctrl={id:r.id,recordId:r.recordId,action:'continueFlow'};
 await req('/control',ctrl,403,false);
 await req('/control',{...ctrl,recordId:'bad'},409);
 await req('/control',ctrl);await getState(req,r.id,v=>v.steps.at(-1)?.state==='waiting');
 await req('/control',{...ctrl,action:'stopFlow'});
 assert.equal((await getState(req,r.id,v=>v.state==='cancelled')).reason,'user_cancelled');assert.equal(lines.length,0);
});
test('query fallback, JSON path, unreachable source and failed assertion',async t=>{
 const {req,lines}=await setup(t,{libraryFile:':memory:',resolveTool:()=> 'a'.repeat(64),queryTool:async()=>({error:'offline'})});
 const nodes=[node(1,'input','v',2,{tool:'probe',otherwise:3}),node(2,'output','ok'),node(3,'transform','{"a":{"b":6}}',4,{transform:'json',field:'a.b'}),
 node(4,'verify',undefined,5,{otherwise:6,rules:[{source:3,op:'above',value:'7'}]}),node(5,'output','yes'),node(6,'output','no {{#3}}')];
 await req('/library',graphTask([...nodes.slice(0,1),node(2,'output','{{#3}}'),...nodes.slice(2)]),400);
 const {id}=await req('/library',graphTask(nodes));
 const r=await req('/trigger',{id},202,false);
 const done=await getState(req,r.id,v=>v.state==='unverified');
 assert.equal(done.output.value,'no 6');assert.equal(done.bridgeState,'verification_failed');assert.equal(lines.length,0);
});

test('all desktop recordings remain playable and retention removes each indexed clip',t=>{
 const dir=mkdtempSync(join(tmpdir(),'dc-clips-'));
 const record=openHistory(dir,1);
 t.after(()=>{record.close();rmSync(dir,{recursive:true,force:true})});
 const run={id:'one',state:'queued'};record(run,'local');
 const clips=['a','b'].map(c=>c.repeat(32)+'.mp4');
 for(const recording of clips){
   writeFileSync(join(dir,recording),'sample');
   record({...run,state:'step',recording,step:{state:'review'}});
 }
 assert.deepEqual(record.snapshot()[0].clips,[...clips].reverse());
 record({id:'two',state:'queued'},'local');
 for(const video of clips)assert.equal(existsSync(join(dir,video)),false);
});

test('update shutdown does not interrupt running or queued work',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 const a=await save(req,{});
 await req('/trigger',{id:a.id},202,false);
 await req('/control',{action:'quitIfIdle'},409);
 const b=await save(req,{policy:wait()});
 await req('/trigger',{id:b.id},202,false);
 await req('/control',{action:'quitIfIdle'},409);
 assert.equal((await req('/health')).queued,1);
 finish(emit,1);finish(emit,2);
 assert.equal(lines.length,2);
 assert.equal((await req('/health')).accepting,true);
 await req('/control',{action:'quitIfIdle'});
});

test('manual pause lets the current flow finish and preserves the queue',async t=>{
 const {req,emit,lines}=await setup(t,{libraryFile:':memory:'});
 const {id}=await req('/library',graphTask([node(1,'desktop','action',2),node(2,'wait','1',3),node(3,'output','done')]));
 const r=await req('/trigger',{id},202,false);
 finish(emit,1);
 const next=await save(req,{policy:wait()});
 const b=await req('/trigger',{id:next.id},202,false);
 await req('/control',{action:'pause'});
 await new Promise(r=>setTimeout(r,1250));
 assert.equal((await req('/tasks/'+r.id)).state,'review');
 assert.equal((await req('/tasks/'+b.id)).state,'queued');
 await req('/control',{action:'resume'});
 assert.equal(lines.length,2);
 finish(emit,2);
});

test('changed result file feeds verification and output, stale file never advances',async t=>{
 const {req,emit,lines,dir}=await setup(t,{libraryFile:':memory:'});
 // Windows runners may expose TEMP via a short name or junction. Use the actual directory for this positive case.
 const path=join(realpathSync.native(dir),'reply.json');
 const nodes=[node(1,'desktop','generate',2,{capture:{type:'file',path}}),
   node(2,'verify',undefined,3,{rules:[{source:1,op:'contains',value:'code'}]}),
   node(3,'transform','{{#1}}',4,{transform:'json',field:'code'}),node(4,'output','{{#3}}')];
 const {id}=await req('/library',graphTask(nodes));
 const first=await req('/trigger',{id},202,false);
 assert.equal(lines.length,1,'file baseline must succeed before simulating a desktop reply');
 const code=Math.floor(100000+Math.random()*900000);
 writeFileSync(path,JSON.stringify({code}));
 finish(emit,1);
 const r=await getState(req,first.id,x=>x.state==='verified');
 assert.equal(r.output.value,String(code));
 const next=await req('/trigger',{id},202,false);
 finish(emit,2);
 assert.equal((await getState(req,next.id,x=>x.state==='unverified')).bridgeState,'capture_unchanged');
 assert.equal(lines.length,2);
});
test('clipboard is manual only, preview only consumes samples, window must change',async t=>{
 const {req}=await setup(t,{libraryFile:':memory:'});
 const capture={type:'clipboard',prefix:'Result-'};
 const nodes=[node(1,'desktop','calculate',2,{capture}),node(2,'output','{{#1}}')];
 await req('/library',graphTask(nodes),400);
 await req('/library',graphTask(nodes,{external:false,daily:'09:00'}),400);
 const task=graphTask(nodes,{external:false}).task;
 const row=await req('/library',{op:'save',task});
 await req('/library',{op:'task_set_external',id:row.id,version:row.version,enabled:true},400);
 await assert.rejects(previewFlow(task),/missing_sample/);
 assert.equal((await previewFlow(task,{},{1:'321'})).output.value,'321');
 const w={type:'window',app:'msedge',prefix:'Result-'};
 assert.equal(readResult(w,{value:'old'},()=>({value:'old'})).error,'capture_unchanged');
 assert.equal(readResult(w,{value:'old'},()=>({value:'new'})).value,'new');
 assert.equal(readResult(capture,{stamp:'3'},p=>({value:p.before})).value,'3');
});
