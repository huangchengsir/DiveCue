import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {PassThrough} from 'node:stream';
import {start} from '../relay/relay.mjs';

const ask=(id,prompt='将两行合并\n今天有雨 ☔')=>({id,action:'ask',prompt});
async function setup(t) {
  const worker=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const lines=[];
  worker.stdin.on('data',b=>lines.push(String(b).trim()));
  const s=await start(worker,undefined,{resident:true});
  t.after(()=>s.close());
  assert.equal(lines.shift(),'CONNECT '+s.url+' '+s.key);
  const emit=line=>worker.stdout.write(line+'\n');
  emit('UAC_REQUEST');emit('READY 12');
  async function request(path,body,status=200,headers={}){
    const r=await fetch(s.url+path,{method:body?'POST':'GET',
      headers:{authorization:'Bearer '+s.key,'content-type':'application/json; charset=utf-8',...headers},
      body:body&&JSON.stringify(body)});
    assert.equal(r.status,status);
    return r.json();
  }
  function finish(round,answer='晴天，18°C。\r\nOK!'){
    const [cmd,text,token]=lines[round-1].split(' ');
    assert.equal(cmd,'ask');
    assert.equal(Buffer.from(text,'base64').toString(),ask('a').prompt);
    emit('ANSWER '+round+' '+token+' '+Buffer.from(answer).toString('base64'));
    emit('PASS '+round+' 12 verified 101 True True True True False');
  }
  return {request,emit,lines,finish,post:(body,status=202)=>request('/tasks',body,status)};
}
test('resident processes more than three jobs and evicts only old terminal receipts',async t=>{
  const {request,post,finish}=await setup(t);
  for(let i=1;i<=258;i++){
    await post(ask('q'+i));finish(i);
  }
  const h=await request('/health');
  assert.equal(h.state,'ready');assert.equal(h.round,258);assert.equal(h.requests,1);
  await request('/tasks/q2',null,404);
  assert.equal((await request('/tasks/q3')).text,'晴天，18°C。\r\nOK!');
  assert.equal((await post(ask('q258'),200)).state,'verified');
});
test('pause preserves queue, failure cancels pending, explicit resume never repeats a send',async t=>{
  const {request,emit,post,lines,finish}=await setup(t);
  await post(ask('a'));await post(ask('b'));
  emit('PAUSE');finish(1);
  assert.equal(lines.length,1);
  await post(ask('c'),503);
  assert.equal((await request('/health')).state,'paused');
  emit('RESUME');await post(ask('c'));
  emit('FAIL 2 12 timeout 100 True True True False True');
  assert.equal((await request('/tasks/b')).state,'unverified');
  assert.equal((await request('/tasks/c')).state,'cancelled');
  assert.equal((await request('/health')).state,'paused');
  emit('RESUME');await post(ask('d'));finish(3);
  assert.equal(lines.length,3);
  emit('QUIT');assert.equal(lines.at(-1),'end');
  await post(ask('e'),503);
});
test('reject malformed requests, cross-origin and invalid keys before dispatch',async t=>{
  const {request,post,lines}=await setup(t);
  for(const text of ['','   ','a\0b','\ud800','\u202eabc','x'.repeat(501)])await post(ask('a',text),400);
  await post({...ask('a'),cmd:'echo hi'},400);
  await request('/tasks',ask('a'),403,{origin:'https://example.org'});
  await request('/tasks',ask('a'),401,{authorization:'Bearer wrong'});
  assert.equal(lines.length,0);
  for(let i=0;i<=24;i++)await post(ask('q'+i));
  await post(ask('over'),429);
});
