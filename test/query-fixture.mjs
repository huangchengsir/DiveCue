import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {execFileSync,execFile} from 'node:child_process';
import {join} from 'node:path';
import {executeSteps,querySavedTool} from '../relay/workflow.mjs';

const requests=[];
const server=createServer((req,res)=>{
  requests.push([req.method,req.url,req.headers['x-fixture']]);
  res.writeHead(req.url.startsWith('/denied/')?403:200,{'Content-Type':'application/json'});
  res.end(JSON.stringify({data:{result:req.url==='/orders/A1'?'PKG2':'已发货',private:'never-return'}}));
});
server.listen(0,'127.0.0.1');
await once(server,'listening');
try{
  const dir=process.argv[2];
  const studio=input=>new Promise((resolve,reject)=>{
    const child=execFile(join(dir,'RelayTools.exe'),['--studio'],{windowsHide:true,timeout:10000},(e,out)=>e?reject(e):resolve(JSON.parse(out)));
    child.stdin.end(JSON.stringify(input));
  });
  const versions=execFileSync(join(dir,'Fixture.exe'),[String(server.address().port)],{encoding:'utf8',timeout:10000}).trim().split(/\s+/);
  const run=p=>querySavedTool(p,join(dir,'RelayTools.exe'));
  const progress=[];
  const outcome=await executeSteps([
    {name:'order',tool:'orders',value:'A1'},
    {name:'ship',tool:'shipping',value:'$order'},
    {name:'denied',tool:'denied',value:'A1',onError:'continue'}
  ],versions,run,step=>progress.push(step),()=>true);
  assert.deepEqual(JSON.parse(outcome.data),[['order','ok','PKG2'],['ship','ok','已发货'],['denied','failed']]);
  assert.equal(progress[2].error,'http_403');
  assert.equal((await run({tool:'orders',value:'X',revision:'a'.repeat(64)})).error,'tool_changed');
  assert.deepEqual(requests,['/orders/A1','/shipping/PKG2','/denied/A1'].map(path=>['GET',path,'local']));
  assert.ok(!JSON.stringify(progress).includes('PKG2'));
  const payload={command:'send',name:'demo',url:'http://127.0.0.1:'+server.address().port+'/orders/{value}',headers:'X-Fixture: local',value:'A1',field:'data.result',method:'GET'};
  const tested=await studio(payload);
  assert.ok(tested.ticket);assert.equal(tested.value,'PKG2');
  assert.ok((await studio({command:'save',name:'demo',ticket:'invalid'})).error);
  const saved=await studio({command:'save',name:'demo',ticket:tested.ticket});
  assert.equal(saved.hasHeaders,true);
  const loaded=await studio({command:'load',name:'demo'});
  assert.equal(loaded.revision,saved.revision);assert.equal(loaded.headers,undefined);
  assert.ok((await studio({command:'list'})).names.includes('demo'));
  const reuse={...payload,headers:'',reuse:'yes',revision:saved.revision};
  assert.ok((await studio({...reuse,url:payload.url+'changed'})).error);
  assert.equal((await studio(reuse)).value,'PKG2');
  assert.equal(requests.at(-1)[2],'local');
  assert.ok((await studio({command:'delete',name:'demo',revision:'old'})).error);
  assert.equal((await studio({command:'delete',name:'demo',revision:saved.revision})).deleted,true);
  console.log('Flutter tool IPC: test, protected save, load, guarded reuse and delete OK');
  console.log('Saved GET chain OK, UTF-8 OK, HTTP 403 classified, stale revision blocked');
}finally{server.close();}
