import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter,once} from 'node:events';
import {PassThrough} from 'node:stream';
import {setTimeout as wait} from 'node:timers/promises';
import {WebSocket} from 'ws';
import {start} from '../relay/relay.mjs';
import {workflow} from '../relay/workflow.mjs';
import {createMcp} from '../relay/mcp.mjs';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';

const first={name:'order',tool:'orders',value:'A1024'};
const next={name:'ship',tool:'shipping',value:'$order'};
const job={id:'test',action:'ask',steps:[first,next],prompt:'总结物流',record:false};
const rev='a'.repeat(64);

async function fixture(t,queryTool){
  const worker=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const commands=[],archive=[];
  worker.stdin.on('data',b=>commands.push(String(b).trim()));
  const service=await start(worker,undefined,{resident:true,queryTool,resolveTool:()=>rev,
    record:row=>archive.push(structuredClone(row))});
  t.after(()=>service.close());
  const emit=line=>worker.stdout.write(line+'\n');
  emit('READY 18');commands.shift();
  const headers={authorization:'Bearer '+service.key,'content-type':'application/json'};
  async function post(body,channel){
    return fetch(service.url+'/tasks',{method:'POST',headers:{...headers,'x-relay-client':channel??'mcp'},body:JSON.stringify(body)});
  }
  async function get(id='test'){
    return (await fetch(service.url+'/tasks/'+id,{headers})).json();
  }
  return {service,headers,commands,emit,archive,post,get};
}
test('only prior steps, saved tools and bounded scalar inputs are accepted',()=>{
  for(const steps of [[],[next],[first,first],[{...first,url:'https://example.com'}],
    [{...first,value:'$order'}],[{...first,when:{step:'none',equals:'x'}}],
    [first,{...next,value:'../'}],Array.from({length:6},(_,i)=>({...first,name:'x'+i}))])
    assert.equal(workflow.safeParse(steps).success,false);
});
test('WS step events, HTTP receipts and desktop answer share a single id and omit data from history',{timeout:6000},async t=>{
  const calls=[];
  const {service,headers,commands,emit,archive,post,get}=await fixture(t,async p=>{
    calls.push(p);return {value:calls.length===1?'PRIVATE_CODE':'已发货'};
  });
  const ws=new WebSocket(service.url.replace('http:','ws:')+'/ws',{headers});
  t.after(()=>ws.terminate());
  const events=[];
  ws.on('message',b=>events.push(JSON.parse(b)));
  await once(ws,'open');
  const task={...job,steps:[first,{...next,when:{step:'order',equals:'PRIVATE_CODE'}},
    {name:'last',tool:'other',value:'x',when:{step:'ship',equals:'取消'}}]};
  ws.send(JSON.stringify({type:'task.submit',task}));
  while(events.length<5)await wait(10);
  assert.deepEqual(events.map(e=>e.type),['task.queued','task.running','task.step','task.step','task.step']);
  assert.deepEqual(calls,[{tool:'orders',value:'A1024',revision:rev},{tool:'shipping',value:'PRIVATE_CODE',revision:rev}]);
  assert.equal((await post(task)).status,200);
  assert.equal((await post(job)).status,409);
  assert.equal(commands.length,1);
  const [privacy,action,text,data,token]=commands[0].split(' ');
  assert.equal(privacy,'NO_VIDEO');assert.equal(action,'context');
  assert.equal(Buffer.from(text,'base64').toString(),task.prompt);
  assert.deepEqual(JSON.parse(Buffer.from(data,'base64').toString()),[['order','ok','PRIVATE_CODE'],['ship','ok','已发货'],['last','skipped']]);
  emit('ANSWER 1 '+token+' '+Buffer.from('快递已发出').toString('base64'));
  emit('VIDEO 1 off');emit('PASS 1 18 verified 88 True True True True False');
  const receipt=await get();
  assert.equal(receipt.text,'快递已发出');
  assert.equal(receipt.steps[2].state,'skipped');
  assert.ok(!JSON.stringify([archive,events,receipt]).includes('PRIVATE_CODE'));
});
test('workflow blocks stale revisions, stops failed queries and respects explicit continuation',async t=>{
  let calls=0;
  const {post,get,commands}=await fixture(t,async p=>{
    calls++;return p.tool==='orders'?{error:'http_403'}:{value:'fallback'};
  });
  assert.equal((await post({...job,revisions:[rev,'b'.repeat(64)]},'ui')).status,409);
  assert.equal((await post(job)).status,202);
  const r=await get();
  assert.equal(r.reason,'http_403');assert.equal(r.submitted,false);assert.equal(calls,1);
  assert.equal(commands.length,0);
  await post({...job,id:'b',steps:[{...first,onError:'continue'},{...next,value:'B'}]});
  assert.equal((await get('b')).steps[1].state,'ok');
  assert.equal(commands.length,1);
});
test('quit during a pending API call never starts another query or touches Skydive',async t=>{
  let finish;
  const {post,get,emit,commands}=await fixture(t,()=>new Promise(resolve=>{finish=resolve;}));
  await post(job);emit('QUIT');finish({value:'A1'});
  const r=await get();
  assert.equal(r.state,'cancelled');assert.equal(r.submitted,false);
  assert.deepEqual(commands,['end']);
});
test('MCP accepts typed workflow and rejects invalid forward references',async t=>{
  const server=createMcp(async(method,p)=>({count:p.steps.length}));
  const client=new Client({name:'flow',version:'1'});
  const [a,b]=InMemoryTransport.createLinkedPair();
  await server.connect(b);await client.connect(a);t.after(()=>client.close());
  const call=steps=>client.callTool({name:'relay_submit',arguments:{id:'demo',prompt:'hello',steps}});
  assert.equal((await call(job.steps)).structuredContent.count,2);
  assert.equal((await call([next])).isError,true);
});
