import {test} from 'node:test';
import assert from 'node:assert/strict';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {createMcp} from '../relay/mcp.mjs';

async function session(t,role,overrides={}){
  const effects=[];
  const request=async(method,p)=>{effects.push([method,p]);return {ok:true}};
  const server=createMcp(request,{role,approve:async()=>false,call:request,open:request,...overrides});
  const client=new Client({name:'policy-test',version:'1'});
  const [a,b]=InMemoryTransport.createLinkedPair();
  await server.connect(b);await client.connect(a);
  t.after(()=>client.close());
  const tools=(await client.listTools()).tools;
  return {effects,tools,call:(name,args={})=>client.callTool({name:'relay_'+name,arguments:args})};
}

test('read and execute enforce distinct capabilities even for direct calls',async t=>{
  assert.throws(()=>createMcp(undefined,{role:'typo'}),/invalid_role/);
  const read=await session(t,'read');
  assert.ok(read.tools.every(t=>t.annotations.readOnlyHint));
  const id='a'.repeat(24);
  for(const [name,p] of [['trigger',{id}],['task_delete',{id,version:1}],['service',{action:'start'}]]){
    assert.ok((await read.call(name,p)).isError);
  }
  assert.equal(read.effects.length,0);
  const execute=await session(t,'execute');
  assert.ok(!(await execute.call('trigger',{id})).isError);
  for(const [name,p] of [['task_run',{id,version:1}],['task_set_external',{id,version:1,enabled:true}],
    ['dispatch',{id:'one',prompt:'open'}],['api_send',{method:'GET',url:'https://example.com'}]]){
    assert.ok((await execute.call(name,p)).isError);
  }
  assert.equal(execute.effects.length,1);
  assert.equal((await execute.call('dispatch_control',{action:'resume'})).structuredContent.error.code,'approval_denied');
  assert.equal(execute.effects.length,1);
});

test('no supplied confirmation, path, or arbitrary command can replace a local decision',async t=>{
  const {call,effects}=await session(t,'full');
  for(const [name,p] of [
    ['dispatch',{id:'one',prompt:'中文测试',record:true}],
    ['preference',{key:'autostart',enabled:true}],['service',{action:'startNet10'}],
    ['api_send',{method:'POST',url:'https://example.com/',body:'private'}],
    ['task_create',{task:{name:'测试',prompt:'测试',daily:'09:00'}}],
    ['probe',{id:'test',probe:'recover',prompt:'original'}],['update',{action:'interactive'}]
  ]){
    assert.equal((await call(name,p)).structuredContent.error.code,'approval_denied');
    assert.equal((await call(name,{...p,approved:true})).isError,true);
  }
  for(const [name,p] of [['service',{action:'cmd.exe'}],['replay',{file:'C:/foreign.mp4'}],
    ['dispatch_control',{action:'quit'}],['api_send',{method:'GET',url:'file:///secret'}]]){
    assert.equal((await call(name,p)).isError,true);
  }
  assert.deepEqual(effects,[]);
});

test('only indexed recordings launch, diagnostic fields are allowlisted, approval cannot race',async t=>{
  const recordId='122e4567-e89b-42d3-a456-426614174000';
  const video='1'.repeat(32)+'.mp4';
  let resolve,started;
  const ready=new Promise(r=>started=r);
  const {call,effects}=await session(t,'full',{call:async()=>({state:'ready',key:'secret',rows:[{key:recordId,video,clips:['../other.mp4']}]}),
    approve:()=>new Promise(r=>{resolve=r;started()})});
  assert.deepEqual((await call('diagnostics')).structuredContent,{state:'ready'});
  assert.deepEqual((await call('recordings',{recordId})).structuredContent.clips,[video]);
  const pending=call('replay',{recordId});
  await ready;
  assert.equal((await call('service',{action:'quit'})).structuredContent.error.code,'approval_pending');
  resolve(true);
  await pending;
  assert.deepEqual(effects,[['RelayConsole.exe',['--replay',video]]]);
});

test('offline preview uses samples and real branching, skipping timers, query and desktop',async t=>{
  const {call,effects}=await session(t,'read');
  const task={name:'预演',nodes:[
    {id:1,name:'输入',kind:'input',prompt:'abc',tool:'orders',next:2},
    {id:2,name:'判定',kind:'condition',rules:[{source:1,op:'equals',value:'ok'}],next:3,otherwise:6},
    {id:3,name:'等待',kind:'wait',prompt:'300',next:4},
    {id:4,name:'桌面',kind:'desktop',prompt:'测试 {{#1}}',next:5},
    {id:5,name:'输出',kind:'output',prompt:'{{#1}}'},
    {id:6,name:'其他',kind:'output',prompt:'no'}
  ]};
  const preview=async(samples,nodeId)=>(await call('preview',{task,samples,nodeId})).structuredContent;
  const pass=await preview({1:'ok'});
  assert.equal(pass.output.value,'ok');assert.equal(pass.desktop.length,1);
  assert.equal((await preview({1:'other'})).output.value,'no');
  assert.equal((await preview({1:'ok'},2)).trace.length,1);
  assert.equal((await preview({},2)).error.code,'missing_sample');
  assert.deepEqual(effects,[]);
});

test('approval timeout is distinct from uncertain delivery',async t=>{
 const {effects,call}=await session(t,'full',{approve:async()=>{throw Error('timeout')}});
 const {error}= (await call('dispatch_control',{action:'resume'})).structuredContent;
 assert.equal(error.code,'approval_timeout');
 assert.equal(error.submitted,false);assert.equal(error.stage,'approval');
 assert.equal(effects.length,0);
});
