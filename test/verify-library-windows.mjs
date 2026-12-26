// Run with Node 24+, Flutter on PATH and a prepared console/ on Windows.
// Production transport, SQLite and scheduler. No real session or desktop worker.
import {spawn,spawnSync} from 'node:child_process';
import {EventEmitter,once} from 'node:events';
import {PassThrough} from 'node:stream';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {mkdtempSync,readFileSync,writeFileSync,rmSync} from 'node:fs';
import assert from 'node:assert/strict';
import {start} from '../relay/relay.mjs';
import {openHistory} from '../relay/history.mjs';

const root=fileURLToPath(new URL('..',import.meta.url));
const dir=mkdtempSync(join(tmpdir(),'DiveCue IPC '));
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
let service;
try{
  // Replace session discovery ONLY in the throwaway test executable. Fail
  // closed if the source changes. No test endpoint switch in shipped code.
  const source=readFileSync(join(root,'native','RelayClient.cs'),'utf8');
  const fixture=source.replace(/    static void Connect\(\)\{[\s\S]*?\n    \}/,`    static void Connect(){
        var parts=File.ReadAllLines(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"fixture.txt"));
        url=parts[0];key=parts[1];control=parts[2];
    }`).replaceAll('Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)','AppDomain.CurrentDomain.BaseDirectory');
  assert.ok(fixture.includes('fixture.txt')&&!fixture.includes('ProtectedData.Unprotect'));
  writeFileSync(join(dir,'Fixture.cs'),fixture);
  const csc=join(process.env.SystemRoot,'Microsoft.NET','Framework64','v4.0.30319','csc.exe');
  const compiler=spawnSync(csc,['/nologo','/platform:x64','/codepage:65001','/r:System.Security.dll','/r:System.Web.Extensions.dll','/r:System.Windows.Forms.dll','/out:relay.exe','Fixture.cs'],{cwd:dir,stdio:'inherit'});
  assert.equal(compiler.status,0);
  service=await start(worker,undefined,{resident:true,desktop:true,record:openHistory(dir),libraryFile:join(dir,'tasks.sqlite')});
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
}finally{
  service?.close();
  rmSync(dir,{recursive:true,force:true,maxRetries:4});
}
