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
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

async function setup(t){
 const dir=mkdtempSync(join(tmpdir(),'relay-desktop-'));
 const history=openHistory(dir);
 let fail=false;
 const checked=()=>{if(fail)throw Object.assign(Error('full'),{code:'ENOSPC'})};
 const record=Object.assign((...args)=>{checked();history(...args);},{flush:()=>{checked();history.flush()},snapshot:history.snapshot,close:history.close});
 const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
 const lines=[];
 w.stdin.on('data',b=>lines.push(String(b).trim()));
 const s=await start(w,undefined,{resident:true,desktop:true,record});
 t.after(()=>{s.close();rmSync(dir,{recursive:true,force:true,maxRetries:4});});
 const control=lines.shift().split(' ')[3];
 const emit=l=>w.stdout.write(l+'\n');
 emit('UAC_REQUEST');emit('READY 222');
 async function req(path,body,status=200,admin=true){
  const res=await fetch(s.url+path,{method:body?'POST':'GET',headers:{authorization:'Bearer '+s.key,'content-type':'application/json',...(admin?{'x-relay-control':control}:{})},body:body?JSON.stringify(body):undefined});
  assert.equal(res.status,status);return res.json();
 }
 return {s,req,emit,lines,down:v=>{fail=v},submit:(id,code=123456,status=202)=>req('/tasks',{id,action:'fill',code},status,false),
  pass:(n,code=123456)=>{emit('MATCH '+n+' '+code);emit('PASS '+n+' 222 verified 100 True True True True False');}};
}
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
