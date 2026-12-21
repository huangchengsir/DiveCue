import { fork } from 'node:child_process';
import { randomInt } from 'node:crypto';
import { once } from 'node:events';
import { setTimeout as wait } from 'node:timers/promises';
import { PassThrough } from 'node:stream';
import { EventEmitter } from 'node:events';
import assert from 'node:assert/strict';
import { start } from '../relay/relay.mjs';
import { createWriteStream, mkdirSync } from 'node:fs';
import { finished } from 'node:stream/promises';

const live=process.argv[2]==='--live';
const textMode=process.argv[2]==='--text';
const saveLog=process.argv[3]==='--save-log' && process.argv.length===4;
if((process.argv.length!==3 && !saveLog) || (!live && !textMode && process.argv[2]!=='--offline'))throw Error('Use (--offline, --text or --live) [--save-log]');
if(saveLog){
  const name=process.argv[2].slice(2)+'-manual-'+new Date().toISOString().replace(/[:.]/g,'-')+'.log';
  const logs=new URL('../build/logs/',import.meta.url);
  mkdirSync(logs,{recursive:true});
  const file=createWriteStream(new URL(name,logs),{flags:'wx'});
  await once(file,'open');
  console.log('Test log:',name);
  const run=fork(new URL(import.meta.url),[process.argv[2]],{stdio:['ignore','pipe','pipe','ipc']});
  for(const stream of [run.stdout,run.stderr]){
    stream.pipe(process.stdout,{end:false});
    stream.pipe(file,{end:false});
  }
  const [result]=await once(run,'close');
  file.end();
  await finished(file);
  process.exitCode=result??1;
}else await verify();

async function verify(){
let child,exit,relay,mode='offline';
const log = (...a)=>console.log(new Date().toISOString(),...a);
async function launch(){
  if(live||textMode){
    mode=textMode?'text':'live';
    child=fork(new URL('../relay/relay.mjs',import.meta.url),[],{stdio:['ignore','inherit','inherit','ipc']});
    exit=once(child,'exit');
    const [result]=await once(child,'message',{signal:AbortSignal.timeout(12000)});
    return result;
  }
  const mock=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  let seq=0;
  mock.stdin.on('data',chunk=>{
    const [action,a,b]=String(chunk).trim().split(' ');
    if(action==='end')return;
    const value=action==='add'?Number(a)+Number(b):Number(a);
    const n=++seq;
    setTimeout(()=>mock.stdout.write('MATCH '+n+' '+value+'\nPASS '+n+' 555 verified 123 True True True True False\n'),250);
  });
  const session=await start(mock);
  mock.stdout.write('UAC_REQUEST\nREADY 555\n');
  return session;
}
try {
  relay=await launch();
  async function request(path,status=200,body,key=relay.key){
    const r=await fetch(relay.url+path,{method:body?'POST':'GET',redirect:'error',signal:AbortSignal.timeout(4000),
      headers:{'Content-Type':'application/json','Authorization':'Bearer '+key},body:body?JSON.stringify(body):undefined});
    const data=await r.json();
    assert.equal(r.status,status,path+' '+JSON.stringify(data));
    return data;
  }
  async function poll(path,until,ms=75000){
    const end=Date.now()+ms;
    let prev;
    while(Date.now()<end){
      const r=await request(path);
      if(prev!==r.state){log('HTTP GET',path,JSON.stringify(r));prev=r.state;}
      if(until(r))return r;
      await wait(child?350:35);
    }
    throw Error('Timeout: '+path);
  }
  const ready=await poll('/health',s=>s.state!=='starting',145000);
  if(ready.state!=='ready')throw Error('Relay startup failed: '+(ready.failure??ready.state));
  assert.equal(ready.requests,1);
  await request('/health',401,undefined,'invalid');
  await request('/tasks',400,{action:'shell',id:'bad'});
  await request('/tasks',400,{action:'fill',id:'bad',code:123456,task:'unexpected'});
  await request('/tasks/unknown',404);
  const accept=async o=>{
    log('CLIENT POST',JSON.stringify(o));
    const r=await request('/tasks',202,o);
    assert.equal(r.state,'queued');
  };
  const check=async (o)=>{
    const r=await poll('/tasks/'+o.id,s=>!['queued','running'].includes(s.state),130000);
    if(r.state!=='verified'){
      const health=await request('/health');
      const pending=o.id==='job1'?await request('/tasks/job2'):undefined;
      log('CHECK_FAILED',JSON.stringify({result:r,health,pending}));
      throw Error(o.id+' '+(r.bridgeState??r.reason??r.state)+'; submitted='+(r.submitted??'unknown'));
    }
    if(textMode){
      assert.equal(r.source,'window');
      if(o.action==='brief'){
        assert.ok(r.text.includes({sync:'同步',search:'搜索',export:'导出'}[o.feature]));
        assert.deepEqual(r.text.match(/[0-9]+/g),[String(o.passed),String(o.failed)]);
      }else assert.equal(r.text,{sunrise:'日出',moonlight:'月光',rainbow:'彩虹'}[o.word]);
    }else assert.equal(r.value,o.code??(o.a+o.b));
    assert.equal(r.workerPid,ready.workerPid);
    assert.ok(r.clicked && r.submitted && r.working && r.verified);
    return r;
  };
  const one=textMode?{id:'job1',action:'write',word:'rainbow'}:{id:'job1',action:'fill',code:randomInt(100000,200000)};
  await accept(one);
  const two=textMode?{id:'job2',action:'brief',feature:'search',passed:23,failed:4}:{id:'job2',action:'add',a:randomInt(110000,170000),b:randomInt(110000,170000)};
  await accept(two);
  const queued=await request('/health');
  log('QUEUE',JSON.stringify(queued));
  assert.equal(queued.queued,1);
  await request('/tasks',200,one);
  await request('/tasks',409,textMode?{...one,word:'moonlight'}:{...one,code:one.code+1});
  const a=await check(one),b=await check(two);
  log('IDLE before generating job3');
  await wait(child?5000:40);
  const three=textMode?{id:'job3',action:'brief',feature:'export',passed:randomInt(40,95),failed:randomInt(2,9)}:{id:'job3',action:'fill',code:randomInt(500000,1000000)};
  await accept(three);
  const c=await check(three);
  const final=await request('/health');
  assert.equal(final.requests,1);assert.equal(final.round,3);
  assert.equal(final.queued,0);
  assert.deepEqual(await request('/tasks/job1'),a);
  log('PASS',mode,JSON.stringify({final,results:[a,b,c]}));
} finally {
  if(child){
    if(child.connected)child.send('end');
    const [code]=await exit;
    log('RELAY_EXIT',code);
    if(code!==0)process.exitCode=1;
  } else relay?.close();
}
}
