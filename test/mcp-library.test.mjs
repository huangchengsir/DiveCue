import {test} from 'node:test';
import assert from 'node:assert/strict';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js';
import {StdioClientTransport} from '@modelcontextprotocol/sdk/client/stdio.js';
import {fileURLToPath} from 'node:url';
import {createMcp,describeError} from '../relay/mcp.mjs';
import {openLibrary} from '../relay/library.mjs';

const task={name:'本地任务',prompt:'打开计算器',app:'auto'};
const schedule={days:[1,2,3,4,5],start:'09:00',end:'18:00',intervalMinutes:10};
const added=['task_list','task_get','task_create','task_update','task_set_external'];
test('real stdio only exposes management on explicit opt-in',async t=>{
  const client=new Client({name:'test',version:'1'});
  const script=fileURLToPath(new URL('../relay/mcp.mjs',import.meta.url));
  await client.connect(new StdioClientTransport({command:process.execPath,args:[script,'--manage']}));
  t.after(()=>client.close());
  const tools=(await client.listTools()).tools;
  assert.equal(tools.length,9);
  for(const name of added){
    const tool=tools.find(x=>x.name==='relay_'+name);
    assert.equal(tool.annotations.readOnlyHint,['task_list','task_get'].includes(name));
    assert.equal(tool.inputSchema.type,'object');
    assert.equal(tool.inputSchema.additionalProperties,false);
  }
  assert.ok(tools.find(x=>x.name==='relay_task_create').inputSchema.properties.task.properties.nodes);
});

test('managed MCP creates, pages, inspects, updates, authorizes and revokes',async t=>{
  const db=openLibrary(':memory:');
  const server=createMcp(async(method,params)=>{
    const {code,data}=db.handle({op:method,...params});
    if(code!==200)throw Error('http_'+code+' '+data.error);
    return data;
  },{manage:true,approve:async()=>true});
  const client=new Client({name:'test',version:'1'});
  const [a,b]=InMemoryTransport.createLinkedPair();
  await server.connect(b);await client.connect(a);
  t.after(async()=>{await client.close();db.close()});
  const call=(name,args)=>client.callTool({name:'relay_task_'+name,arguments:args});
  const ok=async(name,args)=>{
    const r=await call(name,args);
    assert.ok(!r.isError,r.content[0].text);return r.structuredContent;
  };
  const {id,version,task:initial}=await ok('create',{task:{name:task.name,prompt:task.prompt}});
  assert.deepEqual(initial,{...task,external:false,record:false});
  assert.equal((await call('create',{task:{...task,external:true}})).isError,true);
  assert.equal((await call('update',{id,version,changes:{external:true}})).isError,true);
  assert.equal((await call('update',{id,version,changes:{}})).isError,true);
  assert.equal((await call('update',{id,changes:{name:'missing version'}})).isError,true);
  await ok('create',{task:{...task,name:'本地报告'}});
  const page=await ok('list',{query:'本地',limit:1});
  assert.equal(page.total,2);assert.equal(page.nextOffset,1);
  assert.equal((await ok('list',{offset:1})).nextOffset,null);
  assert.ok(!JSON.stringify(page).includes(task.prompt));
  const edited=await ok('update',{id,version,changes:{name:'编辑',schedule}});
  assert.equal(edited.task.prompt,task.prompt);
  assert.equal(edited.version,2);assert.ok(edited.due);
  assert.equal((await call('update',{id,version,changes:{name:'冲突'}})).structuredContent.error.code,'plan_changed');
  assert.equal((await call('update',{id,version:2,changes:{prompt:'改写'}})).structuredContent.error.code,'active_confirmation_required');
  const enabled=await ok('set_external',{id,version:2,enabled:true});
  assert.equal(enabled.due,edited.due);
  assert.equal((await ok('list',{external:true})).items[0].id,id);
  const updated=await ok('update',{id,version:3,confirmActive:true,changes:{daily:'08:00'}});
  assert.equal(updated.task.schedule,undefined);assert.equal(updated.task.external,true);
  const cleared=await ok('update',{id,version:4,confirmActive:true,changes:{daily:null}});
  assert.equal(cleared.due,null);
  const revoked=await ok('set_external',{id,version:5,enabled:false});
  assert.equal(revoked.task.external,false);
  assert.deepEqual((await ok('get',{id})).task,revoked.task);
  assert.equal((await call('get',{id:'0'.repeat(24)})).structuredContent.error.code,'task_missing');
  assert.match(describeError('task_create',Error('timeout')).message,/勿直接重复写入/);
});

test('task editor uses library checks and cannot silently refresh changed query versions',t=>{
  let revision='v1';
  const db=openLibrary(':memory:',{revision:()=>revision});
  t.after(()=>db.close());
  const nodes=[{id:1,kind:'input',name:'查询',prompt:'123',tool:'orders'}];
  const {id,version}=db.handle({op:'task_create',task:{name:'查询任务',nodes}}).data;
  revision='v2';
  assert.equal(db.handle({op:'task_update',id,version,changes:{name:'改名'}}).data.error,'tool_changed');
  assert.equal(db.handle({op:'task_update',id,version,changes:{prompt:'覆盖'}}).code,400);
  assert.equal(db.handle({op:'task_update',id,version,changes:{nodes:[{...nodes[0],next:1}]}}).code,400);
  assert.equal(db.handle({op:'task_get',id},true).code,400);
  assert.equal(db.handle({op:'task_set_external',id,version,enabled:true},true).code,400);
  assert.equal(db.handle({op:'task_get',id}).data.version,1);
});
