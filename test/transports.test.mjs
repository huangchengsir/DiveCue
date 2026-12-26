import {test} from 'node:test';
import assert from 'node:assert/strict';
import {EventEmitter,once} from 'node:events';
import {PassThrough} from 'node:stream';
import {WebSocket} from 'ws';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {StdioClientTransport} from '@modelcontextprotocol/sdk/client/stdio.js';
import {fileURLToPath} from 'node:url';
import {start} from '../relay/relay.mjs';
import {createMcp} from '../relay/mcp.mjs';

async function setup(t){
  const worker=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
  const lines=[];
  worker.stdin.on('data',b=>lines.push(b.toString().trim()));
  const s=await start(worker);
  t.after(()=>s.close());
  worker.stdout.write('UAC_REQUEST\nREADY 12\n');
  const url=s.url.replace('http:','ws:')+'/ws';
  const headers={authorization:'Bearer '+s.key};
  async function open(){
    const ws=new WebSocket(url,{headers});
    const queue=[],wait=[];
    ws.on('message',b=>{
      const event=JSON.parse(b.toString());
      if(wait.length)wait.shift()(event);else queue.push(event);
    });
    await once(ws,'open');
    return {ws,send:o=>ws.send(JSON.stringify(o)),next:()=>queue.length?queue.shift():new Promise(r=>wait.push(r))};
  }
  async function http(method,p){
    const path=method==='health'?'/health':method==='get'?'/tasks/'+p.id:'/tasks';
    const r=await fetch(s.url+path,{method:method==='submit'?'POST':'GET',
      headers:{...headers,'content-type':'application/json'},
      body:method==='submit'?JSON.stringify({...p,action:'ask'}):undefined});
    if(!r.ok)throw Error(String(r.status));
    return r.json();
  }
  function finish(){
    const n=lines.length;
    const token=lines.at(-1).split(' ').at(-1);
    worker.stdout.write('ANSWER '+n+' '+token+' '+Buffer.from('你好').toString('base64')+'\nPASS '+n+' 12 verified 20 True True True True False\n');
  }
  return {url,headers,open,http,finish,lines,worker};
}
const task={action:'ask',id:'hello-01',prompt:'请打个招呼'};
test('WS delivers ordered events, HTTP reads the result, reconnect never replays', {timeout:7000},async t=>{
  const {open,http,finish,lines}=await setup(t);
  const a=await open();
  a.send({type:'task.submit',task});
  const first=await a.next(),second=await a.next();
  assert.deepEqual([first.type,second.type],['task.queued','task.running']);
  assert.deepEqual([first.seq,second.seq],[1,2]);
  assert.equal((await http('get',task)).state,'running');
  a.ws.close();await once(a.ws,'close');
  const b=await open();
  b.send({type:'task.get',id:task.id});
  assert.equal((await b.next()).type,'task.running');
  finish();
  const event=await b.next();
  assert.equal(event.type,'task.verified');assert.equal(event.task.text,'你好');
  assert.deepEqual(await http('get',task),event.task);
  b.send({type:'task.submit',task});assert.equal((await b.next()).type,'task.verified');
  b.send({type:'task.submit',task:{...task,prompt:'different'}});assert.equal((await b.next()).code,409);
  assert.equal(lines.length,1);
});
test('WS requires bearer, exact path, no Origin; bad frames do not dispatch',{timeout:7000},async t=>{
  const {open,url,headers,lines}=await setup(t);
  for(const [target,h,status] of [[url,{},401],[url,{...headers,origin:'https://example.org'},403],[url+'?key=x',headers,404]]){
    const ws=new WebSocket(target,{headers:h});
    const [,r]=await once(ws,'unexpected-response');r.resume();
    assert.equal(r.statusCode,status);
  }
  const b=await open();
  b.ws.send('{');assert.equal((await b.next()).code,400);
  b.send({type:'task.submit',task:{...task,command:'unexpected'}});assert.equal((await b.next()).code,400);
  b.send({type:'task.get',id:'none'});assert.equal((await b.next()).code,404);
  assert.equal(lines.length,0);
});
test('MCP submit, WS subscription, MCP get and validation share one queue',{timeout:7000},async t=>{
  const {open,http,finish,lines}=await setup(t);
  const server=createMcp(http),client=new Client({name:'fixture',version:'1.0.0'});
  const [a,b]=InMemoryTransport.createLinkedPair();
  await server.connect(b);await client.connect(a);
  t.after(()=>client.close());
  const call=(name,args)=>client.callTool({name:'relay_'+name,arguments:args});
  assert.equal((await call('health',{})).structuredContent.requests,1);
  assert.equal((await call('submit',{id:'bad',prompt:''})).isError,true);
  const input={id:task.id,prompt:task.prompt};
  assert.equal((await call('submit',input)).structuredContent.state,'queued');
  const listener=await open();listener.send({type:'task.get',id:task.id});
  assert.equal((await listener.next()).type,'task.running');
  finish();
  assert.equal((await listener.next()).type,'task.verified');
  assert.equal((await call('get',{id:task.id})).structuredContent.text,'你好');
  assert.equal((await call('submit',input)).structuredContent.state,'verified');
  assert.equal(lines.length,1);
});
test('MCP reports a safe stable reason and never leaks CLI output',async t=>{
  const server=createMcp(async(method,p)=>{throw Error(({conflict:'http_409 id_conflict',busy:'http_429 queue_full',down:'offline'})[p.id]??'sensitive');});
  const client=new Client({name:'errors',version:'1'});
  const [a,b]=InMemoryTransport.createLinkedPair();
  await server.connect(b);await client.connect(a);t.after(()=>client.close());
  for(const [id,code] of Object.entries({conflict:'id_conflict',busy:'queue_full',down:'offline',other:'client_error'})){
    const r=await client.callTool({name:'relay_submit',arguments:{id,prompt:'hello',record:false}});
    assert.equal(r.isError,true);assert.equal(r.structuredContent.error.code,code);
    assert.equal(r.structuredContent.error.retryable,id==='busy');
    assert.ok(!JSON.stringify(r).includes('sensitive'));
  }
});
test('real stdio process advertises tools; missing session fails without launch',{timeout:12000},async t=>{
  const client=new Client({name:'fixture',version:'1.0.0'});
  const adapter=new StdioClientTransport({command:process.execPath,
    args:[fileURLToPath(new URL('../relay/mcp.mjs',import.meta.url))],
    env:{LOCALAPPDATA:fileURLToPath(new URL('./missing-session',import.meta.url))}});
  await client.connect(adapter);t.after(()=>client.close());
  assert.deepEqual((await client.listTools()).tools.map(tool=>tool.name).sort(),['relay_get','relay_health','relay_request','relay_trigger']);
  const r=await client.callTool({name:'relay_get',arguments:{id:'missing_fixture_0359'}});
  assert.equal(r.isError,true);
});
