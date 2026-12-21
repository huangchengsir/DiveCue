import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {PassThrough} from 'node:stream';
import {start} from '../relay/relay.mjs';

const word={id:'word',action:'write',word:'rainbow'};
const note={id:'note',action:'brief',feature:'search',passed:23,failed:4};
const base64=s=>Buffer.from(s).toString('base64');
const pass=n=>'PASS '+n+' 321 verified 123 True True True True False\n';
async function setup(t){
  const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const lines=[];
  w.stdin.on('data',b=>lines.push(String(b).trim()));
  const s=await start(w);
  t.after(()=>s.close());
  const emit=msg=>w.stdout.write(msg);
  emit('UAC_REQUEST\nREADY 321\n');
  async function request(path,body,expected=200) {
    const r=await fetch(s.url+path,{method:body?'POST':'GET',
      headers:{authorization:'Bearer '+s.key,'content-type':'application/json'},
      body:body&&JSON.stringify(body)});
    assert.equal(r.status,expected);
    return r.json();
  }
  return {emit,lines,post:(body,status=202)=>request('/tasks',body,status),get:id=>request('/tasks/'+id)};
}

test('text is only returned after matching window and bridge receipts',async t=>{
  const {emit,lines,post,get}=await setup(t);
  await post(word);await post(note);await post(word,200);
  await post({...word,word:'tree'},409);
  assert.equal(lines.length,1);
  assert.match(lines[0],/^write rainbow [0-9a-f]{24}$/);
  const first=lines[0].split(' ').at(-1);
  emit('ANSWER 1 '+first+' '+base64('彩虹')+'\n');
  assert.equal((await get(word.id)).text,undefined);
  emit(pass(1));
  assert.equal((await get(word.id)).text,'彩虹');
  assert.match(lines[1],/^brief search 23 4 [0-9a-f]{24}$/);
  const second=lines[1].split(' ').at(-1);
  assert.notEqual(second,first);
  const text='搜索模块通过23项，4项未通过。';
  emit('ANSWER 2 '+second+' '+base64(text)+'\n'+pass(2));
  const r=await get(note.id);
  assert.equal(r.text,text);assert.equal(r.state,'verified');assert.equal(r.source,'window');
});

for(const fault of ['wrong-token','wrong-round','wrong-action','bad-content','missing','duplicate','wrong-worker']){
  test('fail closed on '+fault,async t=>{
    const {emit,lines,post,get}=await setup(t);
    await post(word);await post(note);
    const token=fault==='wrong-token'?'stale':lines[0].split(' ').at(-1);
    const frame='ANSWER '+(fault==='wrong-round'?2:1)+' '+token+' '+base64(fault==='bad-content'?'abc\nend':'彩虹')+'\n';
    if(fault==='wrong-action')emit('MATCH 1 123456\n');
    else if(fault!=='missing')emit(frame);
    if(fault==='duplicate')emit(frame);
    emit(fault==='wrong-worker'?pass(1).replace('321','456'):pass(1));
    const r=await get(word.id);
    assert.equal(r.state,'unverified');assert.equal(r.text,undefined);
    assert.equal((await get(note.id)).state,'cancelled');assert.equal(lines.length,1);
  });
}

test('rejects prompt and parameter injection without dispatch',async t=>{
  const {post,lines}=await setup(t);
  for(const o of [{...word,word:'abc\nend'},{...word,word:'two words'},{...word,word:['hello']},
    {...word,action:'reply'},{...word,prompt:'foo'},{...note,feature:'other'},
    {...note,passed:0},{...note,failed:1.1},{...note,failed:100}])await post(o,400);
  assert.equal(lines.length,0);
});
