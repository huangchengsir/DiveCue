import {readFileSync,writeFileSync,mkdirSync,existsSync,renameSync,unlinkSync,statSync} from 'node:fs';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {binaries} from './runtime.mjs';

// Keep only explicitly selected outputs. The key binds a protected blob to its record.
function sealOutput(key,output){
  const input=Buffer.from(JSON.stringify({key,output}));
  const sealed=execFileSync(fileURLToPath(new URL('relay.exe',binaries)),['seal-output',String(input.length)],
    {input,windowsHide:true,timeout:5000,stdio:['pipe','pipe','ignore']});
  if(!sealed.length||sealed.length>65536)throw Error('output_storage_failed');
  return sealed;
}
const protectedName=key=>/^([a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12})$/.test(key)?'output-'+key+'.bin':null;
import {randomUUID} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';

const clip=/^[0-9a-f]{32}\.mp4$/;
// A Windows reader can briefly deny replacement of an open index. Retry only
// the atomic rename, never the event append or the task that triggered it.
const delayBuffer=new Int32Array(new SharedArrayBuffer(4));
const retryDelays=[10,25,50,100];
export function publishIndex(file,replace=renameSync){
  for(let attempt=0;;attempt++){
    try{return replace(file+'.new',file);}
    catch(error){
      if(attempt>=retryDelays.length || !['EBUSY','EPERM','EACCES'].includes(error.code))throw error;
      Atomics.wait(delayBuffer,0,0,retryDelays[attempt]);
    }
  }
}
export function renderHistory(rows,demo=false){
  const data=JSON.stringify({rows,demo}).replaceAll('<','\\u003c');
  return readFileSync(new URL('history.html',import.meta.url),'utf8').replace('/*DATA*/null',()=>data);
}

export function openHistory(root,limit=200,policy={}){
  mkdirSync(root,{recursive:true});
  // SQLite releases the exclusive writer lease even if the host crashes.
  const lease=new DatabaseSync(join(root,'writer.sqlite'),{timeout:0});
  try{
    lease.exec('BEGIN IMMEDIATE');
    let closed=false;
    const write=createWriter(root,limit,policy);
    const record=(...args)=>{
      if(closed)throw Error('history_closed');
      return write(...args);
    };
    record.snapshot=()=>write.snapshot();
    record.flush=()=>{if(closed)throw Error('history_closed');write.flush();};
    record.close=()=>{if(!closed){lease.close();closed=true;}};
    return record;
  }catch(e){
    lease.close();
    if(e.errcode===5)throw Error('history_busy');
    throw e;
  }
}
function createWriter(root,limit,{maxAgeMs=30*86400000,maxBytes=1024**3,seal=sealOutput}){
  if(!Number.isSafeInteger(maxBytes)||maxBytes<0||!Number.isSafeInteger(maxAgeMs)||maxAgeMs<0)throw Error('invalid_retention');
  const json=join(root,'history.json');
  const index=join(root,'index.html');
  const rows=existsSync(json)?JSON.parse(readFileSync(json,'utf8')):[];
  for(const row of rows){
    if(row.state==='running'||row.state==='queued'){
      if(row.state==='queued')row.submitted=false;
      row.state='interrupted';
      row.events.push({state:'interrupted',at:Date.now()});
    }
    if(row.video&&(!clip.test(row.video)||!existsSync(join(root,row.video)))){
      delete row.video;row.recording='missing';
    }
  }
  function save(file,content){
    writeFileSync(file+'.new',content);
    publishIndex(file);
  }
  const removed=[];
  const clips=row=>[...new Set([row.video,...(row.clips??[])].filter(v=>clip.test(v)))];
  function flush(){
    for(const r of rows.splice(limit)){
      for(const video of clips(r))removed.push({video});
      if(r.outputSaved&&protectedName(r.key))removed.push({output:r.key});
    }
    let remaining=maxBytes;
    const cutoff=Date.now()-maxAgeMs;
    // Newest first. Only files explicitly owned by indexed jobs are eligible.
    for(const row of rows){
      const kept=[];
      for(const video of clips(row)){
      let size;
      try{size=statSync(join(root,video)).size;}
      catch(e){
        if(e.code!=='ENOENT')throw e;
        row.recording='missing';continue;
      }
      if(row.created<cutoff || size>remaining){
        removed.push({video});row.recording='expired';
      }else {remaining-=size;kept.push(video)}
      }
      if(kept.length)row.video=kept[0];else delete row.video;
      if(kept.length>1)row.clips=kept;else delete row.clips;
    }
    save(json,JSON.stringify(rows));
    save(index,renderHistory(rows));
    for(let i=removed.length-1;i>=0;i--){
      const row=removed[i];
      if(row.output){
        try{unlinkSync(join(root,protectedName(row.output)))}catch(e){if(e.code!=='ENOENT')continue}
        removed.splice(i,1);continue;
      }
      if(clip.test(row.video)&&!rows.some(r=>clips(r).includes(row.video))){
        try{unlinkSync(join(root,row.video));}catch(e){if(e.code!=='ENOENT')continue;}
      }
      removed.splice(i,1);
    }
  }
  flush();
  function record(result,channel){
    const at=Date.now();
    let row;
    if(result.state==='queued'){
      result.recordId=randomUUID();
      row={key:result.recordId,id:result.id,action:result.action,channel,created:at,events:[]};
      if(result.planId){row.planId=result.planId;row.planVersion=result.planVersion;}
      rows.unshift(row);
    }else row=rows.find(r=>r.key===result.recordId);
    if(!row)throw Error('history_record_missing');
    if(result.state!=='tool' && result.state!=='step')row.state=result.state;
    if(result.stepCount)row.stepCount=result.stepCount;
    if(result.tool)row.tool=result.tool;
    if(result.toolState)row.toolState=result.toolState;
    if(result.toolError)row.toolError=result.toolError;
    if(result.toolMs!==undefined)row.toolMs=result.toolMs;
    row.events.push({state:result.state,at,...(result.step?{step:result.step}:{}),...(result.state==='tool'?{outcome:result.toolState}:{})});
    for(const field of ['attempted','submitted','working','manualEnter','inputProbe']){
      if(typeof result[field]==='boolean')row[field]=result[field];
    }
    if(result.input)row.input=result.input;
    if(result.delivery)row.delivery=result.delivery;
    if(result.processInfo)row.processInfo=result.processInfo;
    if(['framework','net10'].includes(result.workerRuntime))row.workerRuntime=result.workerRuntime;
    if(result.workerPid)row.workerPid=result.workerPid;
    if(result.source)row.source=result.source;
    if(result.unverifiedNodes)row.unverifiedNodes=result.unverifiedNodes;
    if(result.saveOutput&&result.output&&!row.outputSaved&&['verified','review','unverified'].includes(result.state)){
      try{
        const data=seal(row.key,result.output);
        save(join(root,protectedName(row.key)),data);
        row.outputSaved=result.outputSaved=true;
      }catch{
        row.outputError=result.outputError='output_storage_failed';
      }
    }
    row.elapsedMs=result.elapsedMs;
    row.reason=result.reason??result.bridgeState;
    if(clip.test(result.recording)){
      if(existsSync(join(root,result.recording))){
        if(row.video&&row.video!==result.recording)row.clips=[...new Set([result.recording,...clips(row)])];
        row.video=result.recording;
      }
      else row.recording='missing';
    }
    else if(result.recording==='failed'||result.recording==='off')row.recording=result.recording;
    flush();
  }
  record.snapshot=()=>rows;
  record.flush=flush;
  return record;
}
