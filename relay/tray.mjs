import {querySavedTool} from './workflow.mjs';
import {spawn} from 'node:child_process';
import {path,start} from './relay.mjs';
import {openHistory} from './history.mjs';
import {join} from 'node:path';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';

const root=join(process.env.LOCALAPPDATA,'SkydiveRelay');
let record;
try{record=openHistory(join(root,'history'));}
catch(error){
  const busy=error.message==='history_busy';
  console.error(busy?'History already in use':'Cannot open execution history');
  process.exit(busy?20:21);
}
function resolveTool(name){
  const bytes=readFileSync(join(root,'tools','tool-'+name+'.bin'));
  return createHash('sha256').update(bytes).digest('hex');
}
const worker=spawn(path,[process.argv[2]==='--net10'?'--tray-net10':'--tray'],{stdio:['pipe','pipe','inherit'],windowsHide:true});
let service;
try{
  service=await start(worker,undefined,{resident:true,desktop:true,libraryFile:join(root,'tasks.sqlite'),record,resolveTool,queryTool:querySavedTool});
}catch{
  worker.stdin.end();
  record.close();
  console.error('Cannot start task service');
  process.exit(21);
}
const close=()=>service.close();
process.once('SIGINT',close);
process.once('SIGTERM',close);
const [code]=await service.done;
close();
process.exitCode=code??1;
