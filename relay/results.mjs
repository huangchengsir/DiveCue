import {execFileSync} from 'node:child_process';
import {closeSync,fstatSync,lstatSync,openSync,readSync,realpathSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {resolve,dirname} from 'node:path';
import {binaries} from './runtime.mjs';

function nativeRead(spec){
  const input=Buffer.from(JSON.stringify(spec));
  const data=execFileSync(fileURLToPath(new URL('relay.exe',binaries)),['read-result',String(input.length)],
    {input,windowsHide:true,timeout:3500,maxBuffer:16384,stdio:['pipe','pipe','ignore']});
  return JSON.parse(data);
}
const signature=s=>[s.dev,s.ino,s.size,s.mtimeNs,s.ctimeNs].join('-');
function fileRead(path,before){
  const exact=p=>realpathSync.native(p).toLowerCase()===resolve(p).toLowerCase();
  if(!exact(dirname(path)))return {error:'capture_invalid'};
  const stat=lstatSync(path,{bigint:true,throwIfNoEntry:false});
  if(!stat)return before?{error:'capture_missing'}:{stamp:'absent'};
  if(!stat.isFile()||stat.nlink!==1n||!exact(path)||stat.size>65536n)return {error:'capture_invalid'};
  const stamp=signature(stat);
  if(!before)return {stamp};
  if(before.stamp===stamp)return {error:'capture_unchanged'};
  const fd=openSync(path,'r');
  try{
    const buffer=Buffer.alloc(Number(stat.size)+1);
    if(signature(fstatSync(fd,{bigint:true}))!==stamp||readSync(fd,buffer)!==buffer.length-1||
        signature(fstatSync(fd,{bigint:true}))!==stamp)return {error:'capture_unavailable'};
    let value=new TextDecoder('utf-8',{fatal:true}).decode(buffer.subarray(0,-1)).trim();
    if(/\.json$/i.test(path))value=JSON.stringify(JSON.parse(value));
    return {value};
  }finally{closeSync(fd)}
}

// Baseline and readback are scoped to one desktop node. Never monitor the desktop.
export function readResult(spec,before,read=nativeRead){
  try{
    const r=spec.type==='file'?fileRead(spec.path,before):
      read(before&&spec.type==='clipboard'?{...spec,before:before.stamp}:spec);
    if(r.error)return r;
    // Edge appends a live tab count before the profile separator. Normalize
    // both reads so changing the number of tabs never counts as a new result.
    if(spec.type==='window'&&spec.app.toLowerCase()==='msedge'&&typeof r.value==='string'){
      r.value=r.value.replace(/\s+(?:和另外\s*[1-9][0-9]*\s*个页面|and\s+[1-9][0-9]*\s+more\s+(?:pages?|tabs?))$/iu,'');
    }
    if(!before)return r;
    if(!r.value)return {error:'capture_missing'};
    if(spec.type==='window'&&r.value===before.value)return {error:'capture_unchanged'};
    if(typeof r.value!=='string'||!r.value.isWellFormed()||r.value.length>700||/[\p{Cc}\p{Cf}]/u.test(r.value))
      return {error:'capture_invalid'};
    return {value:r.value};
  }catch{return {error:'capture_unavailable'}}
}
