// Run with Node 24+, Flutter on PATH and a prepared console/ on Windows.
// Production transport, SQLite and scheduler. No real session or desktop worker.
import {createServer} from 'node:http';
import {spawn,spawnSync} from 'node:child_process';
import {EventEmitter,once} from 'node:events';
import {PassThrough} from 'node:stream';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {Client} from '@modelcontextprotocol/sdk/client/index.js';
import {StdioClientTransport} from '@modelcontextprotocol/sdk/client/stdio.js';
import {mkdirSync,copyFileSync,mkdtempSync,readFileSync,writeFileSync,rmSync} from 'node:fs';
import assert from 'node:assert/strict';
import {start} from '../relay/relay.mjs';
import {openHistory} from '../relay/history.mjs';

const root=fileURLToPath(new URL('..',import.meta.url));
mkdirSync(join(root,'build'),{recursive:true});
const dir=mkdtempSync(join(root,'build','DiveCue IPC '));
const worker=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
const emit=line=>worker.stdout.write(line+'\n');
let count=0;
worker.stdin.on('data',data=>{
  const line=String(data).trim();
  if(line.startsWith('CONNECT ')){
    writeFileSync(join(dir,'fixture.txt'),line.split(' ').slice(1).join('\n'));
    return;
  }
  const id=++count;
  setTimeout(()=>emit('FAIL '+id+' 222 finished_unverified 410 True True True False False'),50);
});
let service,api;
try{
  // Replace session discovery and Windows confirmation ONLY in the throwaway test executable. Fail
  // closed if the source changes. No test endpoint switch in shipped code.
  const source=readFileSync(join(root,'native','RelayClient.cs'),'utf8');
  const fixture=source.replace(/    static bool ConfirmMcp\(string message\)\{[\s\S]*?\n    \}/,
    '    static bool ConfirmMcp(string message){return File.Exists(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"approved.flag"));}').replace(/    static void Connect\(\)\{[\s\S]*?\n    \}/,`    static void Connect(){
        var parts=File.ReadAllLines(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"fixture.txt"));
        url=parts[0];key=parts[1];control=parts[2];
    }`).replaceAll('Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)','AppDomain.CurrentDomain.BaseDirectory');
  assert.ok(fixture.includes('approved.flag')&&!fixture.includes('dialog.ShowDialog()')&&fixture.includes('fixture.txt')&&!fixture.replace('ProtectedData.Unprotect(File.ReadAllBytes(file),OutputPurpose,DataProtectionScope.CurrentUser)','').includes('ProtectedData.Unprotect'));
  writeFileSync(join(dir,'Fixture.cs'),fixture);
  const csc=join(process.env.SystemRoot,'Microsoft.NET','Framework64','v4.0.30319','csc.exe');
  const compiler=spawnSync(csc,['/nologo','/platform:x64','/codepage:65001','/r:System.Security.dll','/r:System.Web.Extensions.dll','/r:System.Windows.Forms.dll','/out:relay.exe','Fixture.cs'],{cwd:dir,stdio:'inherit'});
  assert.equal(compiler.status,0);
  const tools=spawnSync(csc,['/nologo','/platform:x64','/codepage:65001','/define:TOOL_UI;RECORD_FIXTURE','/r:System.Security.dll','/r:System.Drawing.dll','/r:System.Web.Extensions.dll','/r:System.Windows.Forms.dll','/target:winexe','/main:SkydiveBridge.ApiTool','/out:RelayTools.exe','Fixture.cs',join(root,'native','ApiTool.cs')],{cwd:dir,stdio:'inherit'});
  assert.equal(tools.status,0);
  service=await start(worker,undefined,{resident:true,desktop:true,record:openHistory(join(dir,'SkydiveRelay','history'),200,{seal(key,output){
    const input=Buffer.from(JSON.stringify({key,output}));
    const r=spawnSync(join(dir,'relay.exe'),['seal-output',String(input.length)],{input});
    assert.equal(r.status,0);return r.stdout;
  }}),libraryFile:join(dir,'tasks.sqlite')});
  emit('SKYDIVE running');emit('READY 222');
  setInterval(()=>emit('SKYDIVE running'),2000).unref();
  function cli(args,input,expected){
    const r=spawnSync(join(dir,'relay.exe'),args,{cwd:dir,input,encoding:'utf8',timeout:5000});
    assert.equal(r.status,1);
    assert.ok(r.stderr.includes(expected));
  }
  // Framing errors must fail locally before a request reaches the server.
  cli(['library','20'],'{}','stdin_truncated');
  cli(['library','2'],Buffer.from([0xff,0xff]),'invalid_utf8');
  cli(['library','131073'],'{}','http_413');
  const proc=spawn(process.env.ComSpec,['/d','/c','flutter.bat --no-version-check test --no-pub --reporter expanded test/library_transport_test.dart'],
    {cwd:join(root,'console'),env:{...process.env,DIVECUE_TEST_PIPE:dir},stdio:'inherit',windowsHide:true});
  const [code]=await once(proc,'exit');
  assert.equal(code,0);
  assert.equal(count,1,'save and run must dispatch exactly once');
  // Exercise the real stdio adapter with the packaged layout. Only the
  // throwaway CLI knows the mock session. No call can reach a live desktop.
  for(const name of ['mcp.mjs','mcp-actions.mjs','library.mjs','workflow.mjs']){
    copyFileSync(join(root,'relay',name),join(dir,name));
  }
  writeFileSync(join(dir,'runtime.mjs'),"export const binaries=new URL('./',import.meta.url);");
  const client=new Client({name:'Windows-test',version:'1'});
  const call=async(name,args={},error)=>{
    const result=await client.callTool({name:'relay_'+name,arguments:args});
    if(error)assert.equal(result.structuredContent?.error.code,error);
    else assert.ok(!result.isError,result.content[0].text);
    return result.structuredContent;
  };
  try{
    await client.connect(new StdioClientTransport({command:process.execPath,args:[join(dir,'mcp.mjs'),'--full']}));
    const nodes=[{kind:'input',id:1,name:'输入数据',prompt:'中'.repeat(600),next:2},
      {kind:'output',id:2,name:'输出',prompt:'{{#1}}'}];
    const before=(await call('task_list')).total;
    await call('task_create',{task:{name:'拒绝',nodes}},'approval_denied');
    assert.equal((await call('task_list')).total,before);
    writeFileSync(join(dir,'approved.flag'),'');
    const {id,version}=await call('task_create',{task:{name:'MCP测试',nodes,saveOutput:true}});
    assert.equal((await call('task_list',{query:'MCP测试'})).total,1);
    assert.deepEqual((await call('task_get',{id})).task.nodes,nodes);
    nodes[0].prompt='{{订单号}}';
    const changes={nodes,parameters:[{name:'订单号',type:'text',required:true,max:32}]};
    const updated=await call('task_update',{id,version,changes});
    await call('task_update',{id,version,changes},'plan_changed');
    const request={id,requestId:'mcp-cn',params:{订单号:'本地测试-1'}};
    await call('trigger',request,'trigger_disabled');
    const allowed=await call('task_set_external',{id,version:updated.version,enabled:true});
    const result=await call('trigger',request);
    assert.equal((await call('trigger',request)).id,result.id);
    assert.equal((await call('request',{requestId:request.requestId})).id,result.id);
    const receipt=await call('get',{id:result.id});
    assert.equal(receipt.state,'verified');
    assert.equal(receipt.output.value,'本地测试-1');
    const revoked=await call('task_set_external',{id,version:allowed.version,enabled:false});
    await call('trigger',{...request,requestId:'denied'},'trigger_disabled');
    assert.equal(count,1);
    console.log('MCP stdio -> relay.exe -> isolated library -> local flow & receipt -> revoke OK');
    assert.equal((await call('diagnostics')).state,'ready');
    assert.equal((await call('preview',{id,params:request.params})).output.value,'本地测试-1');
    const copy=await call('task_copy',{id,version:revoked.version,name:'副本'});
    assert.equal(copy.task.external,false);
    const info=await call('history',{query:result.id});
    assert.ok(info.total);
    const recordId=info.items[0].recordId;
 assert.equal((await call('history_get',{recordId,includeOutput:true})).output.value,'本地测试-1');
 assert.ok(!readFileSync(join(dir,'SkydiveRelay','history','history.json'),'utf8').includes('本地测试-1'));
    assert.equal((await call('history_get',{recordId})).record.id,result.id);
    assert.deepEqual((await call('recordings',{recordId})).clips,[]);
    await call('replay',{recordId},'not_found');
    const edit=await call('task_update',{id:copy.id,version:copy.version,changes:{nodes:[{...nodes[0],breakpoint:true},nodes[1]]}});
    const run=await call('task_run',{id:copy.id,version:edit.version,params:request.params,debug:true});
    const active=(await call('queue')).current;
    assert.ok(active.breakpoint);
    const waiting=await call('task_create',{task:{name:'排队测试',nodes:[{id:1,name:'输出',kind:'output',prompt:'隔离数据'}],
      policy:{busy:'wait',timeout:120,priority:1}}});
    const pending=await call('task_run',{id:waiting.id,version:waiting.version});
    const queued=(await call('queue')).queue.find(r=>r.id===pending.id);
    assert.ok(queued?.recordId);
    for(const action of ['first','cancel']){
      await call('queue_control',{action,id:pending.id,recordId:queued.recordId});
    }
    assert.equal((await call('get',{id:pending.id})).state,'cancelled');
    await call('queue_control',{action:'continueFlow',id:run.id,recordId:active.recordId});
    await new Promise(r=>setTimeout(r,450));
    assert.equal((await call('get',{id:run.id})).state,'verified');
    await call('task_delete',{id:copy.id,version:edit.version});
    await call('task_get',{id:copy.id},'task_missing');
    assert.equal((await call('dispatch_control',{action:'pause'})).state,'paused');
    assert.equal((await call('dispatch_control',{action:'resume'})).state,'ready');
    await call('preference',{key:'desktopRecording',enabled:true});
    assert.equal((await call('diagnostics')).desktopRecording,true);
    await call('preference',{key:'desktopRecording',enabled:false});
    console.log('MCP deny -> no mutation, history, preview, debug, resume, delete OK');
    api=createServer((req,res)=>{
      res.setHeader('Content-Type','application/json');
      res.end(JSON.stringify({data:{status:'ok'},token:'fixture-secret'}));
    });
    api.listen(0,'127.0.0.1');await once(api,'listening');
    const name='orders';
    const send={method:'GET',name,field:'data.status',url:'http://127.0.0.1:'+api.address().port+'/orders/{value}',value:'abc'};
    const reply=await call('api_send',send);
    assert.ok(reply.handle&&!reply.ticket&&!JSON.stringify(reply).includes('fixture-secret'));
    const {revision}=await call('tool_save',{handle:reply.handle});
    await call('tool_save',{handle:reply.handle},'ticket_expired');
    assert.deepEqual((await call('tool_list')).names,[name]);
    assert.equal((await call('tool_get',{name})).revision,revision);
    assert.equal((await call('tool_query',{tool:name,value:'abc',revision})).value,'ok');
    const steps=[{name:'first',tool:name,value:'abc'},{name:'second',tool:name,value:'$first'}];
    assert.equal((await call('steps',{steps})).results[1][2],'ok');
    const second=await call('api_send',{...send,reuseRevision:revision});
    const replaced=await call('tool_save',{handle:second.handle,revision});
    await call('tool_delete',{name,revision:replaced.revision});
    assert.deepEqual((await call('tool_list')).names,[]);
    console.log('MCP loopback HTTP -> encrypted tool -> query -> two steps -> replace/delete OK');
    await call('dispatch',{id:'isolated-mcp',prompt:'隔离模拟工作进程',record:false});
    await new Promise(r=>setTimeout(r,200));
    assert.equal(count,2);
    assert.equal((await call('get',{id:'isolated-mcp'})).state,'review');
    console.log('Temporary dispatch exactly once to fixture worker; no real desktop input OK');
  }finally{await client.close()}
}finally{
  api?.close();service?.close();
  rmSync(dir,{recursive:true,force:true,maxRetries:4});
}
