import {test} from 'node:test';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync,mkdtempSync,existsSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {PassThrough} from 'node:stream';
import {EventEmitter} from 'node:events';
import {start} from '../relay/relay.mjs';
import {openHistory,renderHistory,publishIndex} from '../relay/history.mjs';

test('offline history searches workflow metadata and distinguishes query and recording errors',()=>{
  const markup=renderHistory([
    {id:'first',state:'verified',created:1,channel:'HTTP',stepCount:1,events:[
      {at:2,state:'step',step:{name:'parcel',tool:'shipping',state:'failed',error:'timeout',elapsedMs:5}}
    ]},
    {id:'second',state:'verified',created:3,channel:'MCP',recording:'failed',events:[]}
  ]);
  const elements=new Map();
  const select=selector=>{
    if(selector==='video')return null;
    if(!elements.has(selector))elements.set(selector,{});
    return elements.get(selector);
  };
  const script=markup.match(/<script>([\s\S]*?)<\/script>/)[1];
  runInNewContext(script,{document:{querySelector:select,querySelectorAll:()=>[]}},{timeout:2000});
  const search=value=>{
    select('#search').oninput({target:{value}});
    return select('#list').innerHTML;
  };
  for(const q of ['SHIPPING','parcel','timeout']){
    assert.match(search(q),/first/);
    assert.match(search(q),/查询异常/);
    assert.doesNotMatch(search(q),/录像异常|second/);
  }
  assert.match(search('mcp'),/录像异常/);
  assert.match(search('null'),/没有匹配的任务/);
});

test('index publication retries only transient sharing errors and never loops on persistent failure',()=>{
  let attempts=0;
  publishIndex('history.json',(src,dest)=>{
    assert.equal(src,'history.json.new');assert.equal(dest,'history.json');
    if(++attempts===1)throw Object.assign(Error('busy'),{code:'EPERM'});
  });
  assert.equal(attempts,2);
  for(const [code,count] of [['EBUSY',5],['ENOSPC',1]]){
    attempts=0;
    assert.throws(()=>publishIndex('index.html',()=>{
      attempts++;throw Object.assign(Error(code),{code});
    }),{code});
    assert.equal(attempts,count);
  }
});

function history(t){
  const root=mkdtempSync(join(tmpdir(),'relay-test-'));
  t.after(()=>rmSync(root,{recursive:true,force:true}));
  const file=join(root,'history.json');
  return {root,read:()=>JSON.parse(readFileSync(file,'utf8')),html:()=>readFileSync(join(root,'index.html'),'utf8')};
}
const name='c'.repeat(32)+'.mp4';
test('second writer cannot restore an active task or overwrite its record',t=>{
  const {root,read}=history(t);
  const a=openHistory(root);
  try{
    const task={id:'in-flight',state:'queued'};
    a(task,'HTTP');a({...task,state:'running'});
    assert.throws(()=>openHistory(root),/history_busy/);
    assert.equal(read()[0].state,'running');
    a({...task,state:'verified',recording:'failed'});
  }finally{a.close();}
  assert.throws(()=>a({state:'queued'}),/history_closed/);
  const next=openHistory(root);
  try{
    assert.equal(read()[0].state,'verified');
    assert.equal(read()[0].recording,'failed');
    assert.deepEqual(read()[0].events.map(e=>e.state),['queued','running','verified']);
  }finally{next.close();}
});

async function harness(t,opts){
  const worker=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const lines=[];
  worker.stdin.on('data',b=>lines.push(String(b).trim()));
  const relay=await start(worker,undefined,{resident:true,...opts});
  t.after(()=>relay.close());
  const emit=line=>worker.stdout.write(line+'\n');
  emit('UAC_REQUEST');emit('READY 321');
  const request=(path,body)=>fetch(relay.url+path,{
    method:body?'POST':'GET',body:body&&JSON.stringify(body),
    headers:{authorization:'Bearer '+relay.key,'content-type':'application/json','x-relay-client':'ui'}
  });
  return {close:relay.close,lines,emit,post:body=>request('/tasks',body),get:async path=>(await request(path)).json()};
}
test('tray exit drains the live task including video and refuses new work',async t=>{
  const {root,read}=history(t);
  const {emit,lines,post,get,close}=await harness(t,{record:openHistory(root)});
  try{
  await post(simple('a'));await post(simple('b'));
  emit('MATCH 1 123456');emit('QUIT');emit('RESUME');
  assert.equal((await get('/health')).state,'draining');
  assert.equal((await get('/tasks/b')).state,'cancelled');
  assert.equal((await post(simple('c'))).status,503);
  assert.deepEqual(lines.slice(1),['fill 123456']);
  writeFileSync(join(root,name),'clip');
  emit('VIDEO 1 '+name);emit('PASS 1 321 verified 11 True True True True False');
  assert.equal((await get('/tasks/a')).state,'verified');
  assert.equal(read()[1].video,name);assert.equal(lines.at(-1),'end');
  }finally{close();}
});
test('per-task privacy cannot be undone by duplicate submissions',async t=>{
  const {lines,post}=await harness(t);
  assert.equal((await post({...simple('a'),record:true})).status,400);
  assert.equal((await post({...simple('a'),record:false})).status,202);
  assert.equal((await post(simple('a'))).status,409);
  assert.deepEqual(lines.slice(1),['NO_VIDEO fill 123456']);
});
test('retention prunes oldest video by bytes and age while preserving history and unrelated files',t=>{
  const {root,read}=history(t);
  const other='a'.repeat(32)+'.mp4',external='b'.repeat(32)+'.mp4';
  writeFileSync(join(root,external),'outside');
  const rec=openHistory(root,200,{maxBytes:4});
  for(const file of [name,other]){
    const row={state:'queued',id:'sample'};rec(row);
    writeFileSync(join(root,file),'clip');
    rec({...row,state:'verified',recording:file});
  }
  rec.close();
  assert.equal(read()[1].recording,'expired');assert.equal(existsSync(join(root,name)),false);
  assert.equal(read()[0].video,other);
  const rows=read();rows[0].created=1;writeFileSync(join(root,'history.json'),JSON.stringify(rows));
  openHistory(root).close();
  assert.equal(read()[0].recording,'expired');assert.equal(existsSync(join(root,other)),false);
  assert.ok(existsSync(join(root,external)));
});
const simple=id=>({id,action:'fill',code:123456});
test('changed tool is refused before enqueue and cancelled before send, duplicate id stays stable',async t=>{
  let revision='a'.repeat(64);
  const {emit,lines,post,get}=await harness(t,{resolveTool:()=>revision});
  const job={action:'ask',tool:'orders',value:'A1',prompt:'查询状态',id:'query'};
  assert.equal((await post({...job,toolRevision:'b'.repeat(64)})).status,409);
  await post(simple('first'));
  assert.equal((await post({...job,toolRevision:revision})).status,202);
  await post(simple('third'));
  revision='b'.repeat(64);
  emit('MATCH 1 123456');emit('PASS 1 321 verified 10 True True True True False');
  const result=await get('/tasks/query');
  assert.equal(result.state,'cancelled');assert.equal(result.reason,'tool_changed');assert.equal(result.submitted,false);
  assert.deepEqual(lines.slice(1),['fill 123456','fill 123456']);
  assert.deepEqual(await (await post(job)).json(),result);
  assert.equal((await get('/health')).round,2);
  revision=null;
  assert.equal((await post({...job,id:'missing'})).status,422);
});
test('failed history write pauses before dispatch and only recovers on successful flush',async t=>{
  let unavailable=true;
  const check=()=>{if(unavailable)throw Error('disk unavailable');};
  const {emit,lines,post,get}=await harness(t,{record:Object.assign(check,{flush:check})});
  assert.equal((await post(simple('first'))).status,503);
  assert.equal((await get('/health')).history,'error');
  emit('RESUME');
  assert.equal((await get('/health')).state,'paused');
  assert.deepEqual(lines.slice(1),['HISTORY_FAILED','HISTORY_FAILED']);
  unavailable=false;emit('RESUME');
  assert.equal((await get('/health')).history,'ready');
  assert.equal((await post(simple('next'))).status,202);
  assert.equal(lines.at(-1),'fill 123456');
});
test('successful work keeps its receipt when storage fails and never runs twice',async t=>{
  let down=false;
  const record=()=>{if(down)throw Error('full');};
  record.flush=record;
  const {emit,lines,post,get}=await harness(t,{record});
  await post(simple('a'));await post(simple('b'));down=true;
  emit('MATCH 1 123456');emit('VIDEO 1 failed');emit('PASS 1 321 verified 11 True True True True False');
  const r=await get('/tasks/a');
  assert.equal(r.historyError,true);assert.equal(r.recording,'failed');assert.equal(r.state,'verified');
  assert.equal((await get('/health')).queued,1);
  assert.equal((await get('/health')).failure,'history_write_failed');
  assert.deepEqual(lines.slice(1),['fill 123456','HISTORY_FAILED']);
  down=false;emit('RESUME');
  assert.equal((await get('/health')).active,'b');
  assert.equal((await post(simple('a'))).status,200);
  assert.equal(lines.filter(l=>l==='fill 123456').length,2);
});
test('recording index survives restart and rotates only owned clips',t=>{
  const {root,read,html}=history(t);
  const rec=openHistory(root,2);
  const row={id:'first',state:'queued',action:'ask',text:'PRIVATE'};
  rec(row,'MCP');rec({...row,state:'running'});
  writeFileSync(join(root,name),'fixture');
  rec({...row,state:'verified',recording:name});
  assert.equal(read()[0].video,name);assert.equal(html().includes('PRIVATE'),false);
  rec({id:'second',state:'queued'},'HTTP');
  rec.close();
  const next=openHistory(root,2);
  assert.equal(read()[0].state,'interrupted');
  next({id:'third',state:'queued'},'WebSocket');
  assert.equal(read().length,2);assert.equal(existsSync(join(root,name)),false);
  next.close();
  assert.ok(!renderHistory([{id:'</script><img>'}]).includes('</script><img>'));
});
test('a tool-enabled job is correlated, tracked and not stored as plaintext',async t=>{
  const {root,read,html}=history(t);
  const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const lines=[];
  w.stdin.on('data',b=>lines.push(String(b).trim()));
  const relay=await start(w,undefined,{resident:true,record:openHistory(root),resolveTool:()=> 'b'.repeat(64)});
  t.after(()=>relay.close());
  const headers={authorization:'Bearer '+relay.key,'content-type':'application/json','x-relay-client':'mcp'};
  const post=body=>fetch(relay.url+'/tasks',{method:'POST',headers,body:JSON.stringify(body)});
  const job={id:'order-1',action:'ask',prompt:'PRIVATE_PROMPT',tool:'orders',value:'UNIQUE_PRIVATE_ARG_9174'};
  w.stdout.write('UAC_REQUEST\nREADY 321\n');
  for(const input of [{...job,tool:'../secrets'},{...job,value:'foo?x=1'},{...job,url:'http://localhost'},{...job,value:undefined}])
    assert.equal((await post(input)).status,400);
  assert.equal((await post(job)).status,202);
  assert.equal((await post({...job,value:'X'})).status,409);
  assert.match(lines[1],/^ask \S+ orders UNIQUE_PRIVATE_ARG_9174 b{64} [a-f0-9]{24}$/);
  writeFileSync(join(root,name),'fixture');
  w.stdout.write('TOOL 1 ok\nANSWER 1 '+lines[1].split(' ').at(-1)+' '+Buffer.from('PRIVATE_ANSWER').toString('base64')+'\nVIDEO 1 '+name+'\nPASS 1 321 verified 7000 True True True True False\n');
  const r=await (await fetch(relay.url+'/tasks/order-1',{headers})).json();
  assert.equal(r.state,'verified');assert.equal(r.recording,name);
  const [record]=read();
  assert.equal(record.video,name);assert.equal(record.channel,'MCP');
  assert.equal(record.key,r.recordId);assert.equal(record.toolState,'ok');
  assert.deepEqual(record.events.map(e=>e.state),['queued','running','tool','verified']);
  assert.ok(!html().includes('PRIVATE_')&&!html().includes('UNIQUE_PRIVATE_ARG_9174')&&!html().includes(relay.key));
  await post({...job,id:'order-2'});
  w.stdout.write('TOOL 2 failed\nVIDEO 2 off\nFAIL 2 321 timeout 120000 True True True False True\n');
  assert.equal(read()[0].state,'unverified');assert.equal(read()[0].recording,'off');
  relay.close();
});

test('result retention is opt-in, survives reopen and expires with its record',t=>{
 const dir=mkdtempSync(join(tmpdir(),'dc14-output-'));
 t.after(()=>rmSync(dir,{recursive:true,force:true,maxRetries:4}));
 let record=openHistory(dir,1,{seal:()=>Buffer.from('sealed')});
 const add=(id,saveOutput)=>{
   const r={id,state:'queued',action:'desktop',saveOutput};
   record(r,'test');
   Object.assign(r,{state:'review',output:{name:'demo',value:'private-value'}});
   record(r);
   return r;
 };
 const r=add('one',true);
 const file=join(dir,'output-'+r.recordId+'.bin');
 assert.equal(readFileSync(file,'utf8'),'sealed');
 record.close();
 record=openHistory(dir,1);
 try{
   assert.equal(record.snapshot()[0].outputSaved,true);
   const no=add('two',false);
   assert.ok(!no.outputSaved&&!no.outputError&&!existsSync(file));
   for(const name of ['history.json','index.html'])assert.doesNotMatch(readFileSync(join(dir,name),'utf8'),/private-value/);
 }finally{record.close()}
});
