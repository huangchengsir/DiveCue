import {z} from 'zod';
import {execFile} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {binaries} from './runtime.mjs';

const name=z.string().regex(/^[a-z][a-z0-9_-]{0,31}$/);
const arg=/^[A-Za-z0-9_-]{1,64}$/;
export const workflow=z.array(z.strictObject({
  name,tool:name,
  value:z.string().regex(/^(?:[A-Za-z0-9_-]{1,64}|\$[a-z][a-z0-9_-]{0,31})$/),
  when:z.strictObject({step:name,equals:z.string().min(1).max(240).regex(/^[^\p{Cc}\p{Cf}]+$/u)}).optional(),
  onError:z.enum(['stop','continue']).optional()
})).min(1).max(5).refine(steps=>{
  const prior=new Set();
  for(const s of steps){
    if(prior.has(s.name)||s.when&&!prior.has(s.when.step)||s.value.startsWith('$')&&!prior.has(s.value.slice(1)))return false;
    prior.add(s.name);
  }
  return true;
},'步骤名不能重复，只能引用前面已定义的步骤。');

// Keep credentials and full HTTP responses in the unprivileged tool process.
export function querySavedTool(params,executable=fileURLToPath(new URL('RelayTools.exe',binaries))){
  return new Promise(resolve=>{
    const child=execFile(executable,['--query'],
      {windowsHide:true,timeout:15000,maxBuffer:8192},(error,out)=>{
        if(error)return resolve({error:error.killed?'timeout':'query_failed'});
        try{resolve(JSON.parse(out));}catch{resolve({error:'query_failed'});}
      });
    child.stdin.on('error',()=>resolve({error:'query_failed'}));
    child.stdin.end(JSON.stringify(params));
  });
}
export async function executeSteps(steps,versions,query,progress,allowed){
  const values=new Map();
  const data=[];
  for(const [i,step] of steps.entries()){
    if(!allowed())return {error:'cancelled'};
    const {name,tool,when}=step;
    const start=Date.now();
    const report=(state,error)=>progress({name,tool,state,error,elapsedMs:Date.now()-start});
    if(when && values.get(when.step)!==when.equals){
      report('skipped');data.push([name,'skipped']);continue;
    }
    const value=step.value.startsWith('$')?values.get(step.value.slice(1)):step.value;
    let result;
    if(typeof value!=='string'||!arg.test(value))result={error:'invalid_argument'};
    else{
      try{result=await query({tool,value,revision:versions[i]});}catch{result={error:'query_failed'};}
    }
    if(!allowed())return {error:'cancelled'};
    if(typeof result?.value!=='string'||!result.value.length||result.value.length>240||/[\p{Cc}\p{Cf}]/u.test(result.value)){
      const error=/^(?:http_[1-5]\d\d|invalid_argument|timeout|network|field_missing|tool_changed|invalid_config)$/.test(result?.error)?result.error:'query_failed';
      report('failed',error);
      if(error==='tool_changed'||step.onError!=='continue')return {error};
      data.push([name,'failed']);continue;
    }
    values.set(name,result.value);
    data.push([name,'ok',result.value]);
    report('ok');
  }
  if(!values.size)return {error:'no_data'};
  return {data:JSON.stringify(data)};
}
