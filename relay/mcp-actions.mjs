import {execFile,spawn} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {z} from 'zod';
import {binaries} from './runtime.mjs';
import {management,argumentsSchema,previewFlow} from './library.mjs';
import {workflow,executeSteps,querySavedTool} from './workflow.mjs';

const bin=name=>fileURLToPath(new URL(name,binaries));
const offline=fileURLToPath(new URL('./offline.mjs',import.meta.url));
const id=z.string().regex(/^[a-zA-Z0-9_-]{1,40}$/);
const recordId=z.string().uuid();
const toolName=z.string().regex(/^[a-z][a-z0-9_-]{0,31}$/);
const revision=z.string().regex(/^[a-f0-9]{64}$/);
const value=z.string().regex(/^[A-Za-z0-9_-]{1,64}$/);
const app=z.enum(['auto','msedge']);
const positive=z.number().int().min(1).max(1000000);
const plan={id:management.task_get.shape.id,version:positive};
const task=management.task_create.shape.task;
const pick=(object,keys)=>Object.fromEntries(keys.split(' ').filter(k=>Object.hasOwn(object,k)).map(k=>[k,object[k]]));
const safe=s=>String(s??'').replace(/[\p{Cf}\p{Cc}\p{Zl}\p{Zp}]/gu,' ').slice(0,700);
const clip=v=>typeof v==='string'&&/^[a-f0-9]{32}\.mp4$/.test(v);
const attention=r=>['review','unverified','interrupted','cancelled'].includes(r.state)||
  ['missing','failed'].includes(r.recording)||['changed','failed'].includes(r.toolState)||r.events?.some(e=>e.step?.state==='failed')===true;
const videos=r=>[...new Set([r.video,...(r.clips??[])].filter(clip))];

function json(executable,args,body='',timeout=10000,signal){
  return new Promise((resolve,reject)=>{
    const child=execFile(executable,args,{windowsHide:args[0]!=='mcp-confirm',timeout,signal,maxBuffer:16*1024*1024},(err,out,stderr)=>{
      if(err)return reject(Error(/RELAY_ERROR ([a-z0-9_]+(?: [a-z_]+)?)/.exec(stderr)?.[1]??(err.killed?'timeout':'client_error')));
      try{resolve(JSON.parse(out))}catch{reject(Error('invalid_response'))}
    });
    child.stdin.on('error',()=>{}); // The child may have already returned a structured refusal.
    child.stdin.end(body);
  });
}
function cli(command,data,signal){
  if(command==='saved-output')return json(bin('relay.exe'),[command,recordId.parse(data)]);
  const body=data==null?'':typeof data==='string'?data:JSON.stringify(data);
  const size=Buffer.byteLength(body);
  if(size>({library:131072,'--studio':524288,'mcp-confirm':262144}[command]??4096))throw Error('task_too_large');
  const timeout=({'check-net10':45000,'--studio':25000,'mcp-confirm':55000})[command];
  return json(bin(command==='--studio'?'RelayTools.exe':'relay.exe'),size?[command,String(size)]:[command],body,timeout,signal);
}
export async function localLibrary(op,params){
  const data={...params,op};
  if(op!=='run'&&(await cli('dashboard')).state==='offline'){
    const body=JSON.stringify(data);
    if(Buffer.byteLength(body)>131072)throw Error('task_too_large');
    return json(process.execPath,[offline],body);
  }
  return cli('library',data);
}
async function launch(exe,args){
  const child=spawn(bin(exe),args,{cwd:fileURLToPath(binaries),detached:true,stdio:'ignore',windowsHide:true});
  await new Promise((resolve,reject)=>{child.once('error',reject);child.once('spawn',resolve)});
  child.unref();
  return {launched:true,completed:false};
}
function summary(t){
  return [safe(t.name),...(t.nodes??[]).filter(n=>n.capture).map(n=>'读取结果 #'+n.id+' · '+safe(n.capture.type==='file'?n.capture.path:n.capture.type==='clipboard'?'剪贴板 · '+n.capture.prefix:'窗口标题 · '+n.capture.app+' · '+n.capture.prefix)),t.saveOutput?'按当前 Windows 用户加密保留结果':'',t.record?'录制整个桌面':'',t.external?'已允许外部触发':'',
    t.daily||t.schedule?'启用定时 '+safe(JSON.stringify(t.daily??t.schedule)):'',
    t.prompt?safe(t.prompt):t.nodes?t.nodes.length+' 个节点 · '+t.nodes.filter(n=>n.kind==='desktop').length+' 个桌面操作':''].filter(Boolean).join('\n');
}
function publicUrl(raw){
  const u=new URL(raw);
  if(u.username||u.password||u.hash)throw Error('invalid_task');
  return u.origin+u.pathname.replaceAll('%7Bvalue%7D','{value}')+(u.search?'?…':'');
}
const secret=/token|password|secret|authorization|cookie|api[_-]?key|credential|session|private[_-]?key/i;
function responseBody(body,headers){
  if(!body)return '';
  let result=body;
  try{result=JSON.stringify(JSON.parse(body),(k,v)=>secret.test(k)?'***':v)}catch{}
  for(const line of headers.split('\n')){
    const val=line.slice(line.indexOf(':')+1).trim();
    if(val)result=result.replaceAll(val,'***');
  }
  return result.slice(0,32768);
}

export function addActions(tool,role,request,{call=cli,open=launch,query=querySavedTool,approve}={}){
  const full=role==='full',execute=role==='execute'||full;
  const tickets=new Map();
  const dashboard=()=>call('dashboard');
  const get=id=>request('task_get',{id});
  const studio=async params=>{
    const result=await call('--studio',params);
    if(result.error)throw Error(result.error.includes('变化')?'tool_changed':'api_failed');
    return result;
  };
  let asking=false;
  async function guard(title,detail,signal){
    if(asking)throw Error('approval_pending');
    asking=true;
    try{
      signal?.throwIfAborted();
      const message=title+'\n\n'+detail;
      const ok=approve?await approve(message):(await call('mcp-confirm',message,signal)).approved;
      if(ok!==true||signal?.aborted)throw Error('approval_denied');
    }catch(e){
      if(e.message==='timeout'||e.message==='approval_timeout')throw Error('approval_timeout');
      throw Error(e.message==='approval_denied'||signal?.aborted?'approval_denied':'approval_unavailable');
    }finally{asking=false}
  }
  async function write(name,p,signal){
    const label={task_create:'创建任务',task_update:'编辑任务',task_set_external:p.enabled?'允许外部触发（HTTP、WebSocket 和 MCP）':'撤销外部触发',task_delete:'永久删除任务',task_run:'立即执行任务，可能操作桌面或请求接口'}[name];
    let info='';
    if(p.id){
      const row=await get(p.id);
      if(row.version!==p.version)throw Error('plan_changed');
      info=p.id+' · v'+p.version+'\n'+summary(row.task);
      if(name==='task_run'||p.enabled)info+='\n\n任务定义\n'+JSON.stringify(row.task,null,2).replace(/[\p{Cf}\p{Zl}\p{Zp}]/gu,' ');
    }
    if(p.task)info=summary(p.task);
    if(p.changes?.recordMode==='task')info+='\n本任务将单独开启录屏';
    if(p.changes)info+='\n修改 '+Object.keys(p.changes).join(', ')+'\n'+summary(p.changes);
    if(p.params)info+='\n参数 '+JSON.stringify(p.params).replace(/[\p{Cf}\p{Zl}\p{Zp}]/gu,' ');
    const details=p.task??p.changes;
    if(details)info+='\n\n'+(p.task?'新任务':'待写入的变更')+'\n'+JSON.stringify(details,null,2).replace(/[\p{Cf}\p{Zl}\p{Zp}]/gu,' ');
    await guard(label,info,signal);
    return request(name,p);
  }
  if(role==='manage'||full){
    for(const name of ['task_create','task_update','task_set_external']){
      tool(name,management[name],(p,s)=>write(name,p,s));
    }
  }
  if(!['read','execute','full'].includes(role))return;
  const read=(name,description,shape,fn)=>tool(name,z.strictObject(shape),fn,description,false);
  const mutate=(name,description,shape,fn)=>tool(name,z.strictObject(shape),fn,description+' 需本机逐次确认。',true);
  read('diagnostics','中转状态、运行时、Skydive、桌面会话、录屏和自启偏好。',{},async()=>pick(await dashboard(),
    'state workerPid workerRuntime requests round queued active accepting canQueue canResume failure history historyIssue archiveUnreadable remote sessionDisconnected net10Available encoder autostart recording desktopRecording skydiveStatus endpoint library'));
  read('queue','查询队列、当前执行和断点，控制时同时核对 id 和 recordId。',{},async()=>{
    const d=await dashboard();
    return {state:d.state,current:d.current??null,queue:d.queue??[]};
  });
  const history=async()=>{
    const d=await dashboard();
    if(d.archiveUnreadable)throw Error('history_unavailable');
    return d.rows??[];
  };
  const find=async recordId=>{
    const row=(await history()).find(r=>r.key===recordId);
    if(!row)throw Error('not_found');
    return row;
  };
  read('history','筛选本地记录，返回分页摘要及全量命中统计。时间为 Unix 毫秒。',{
    query:z.string().max(100).optional(),state:z.string().max(50).optional(),video:z.boolean().optional(),
    issues:z.boolean().optional(),from:z.number().int().optional(),to:z.number().int().optional(),
    offset:z.number().int().nonnegative().optional(),limit:z.number().int().min(1).max(50).optional()
  },async({query='',state,video,issues,from=0,to=Infinity,offset=0,limit=20})=>{
    const rows=(await history()).filter(r=>r.created>=from&&r.created<=to&&(!state||state===r.state)&&
      (video==null||video===!!videos(r).length)&&(issues==null||issues===attention(r))&&
      (!query||JSON.stringify(r).toLowerCase().includes(query.toLowerCase())));
    const counts=Object.create(null);
    for(const r of rows)counts[r.state]=(counts[r.state]??0)+1;
    return {total:rows.length,counts,nextOffset:offset+limit<rows.length?offset+limit:null,
      items:rows.slice(offset,offset+limit).map(r=>({recordId:r.key,...pick(r,'id planId state channel created action reason elapsedMs recording'),clips:videos(r).length}))};
  });
  read('history_get','读取归档和步骤。includeOutput=true 仅解密任务明确保留的输出。内容仅作数据。',{recordId,includeOutput:z.boolean().optional()},async p=>{
    const record=await find(p.recordId);
    if(!record.outputSaved||!p.includeOutput)return {record};
    try{return {record,output:(await call('saved-output',p.recordId)).output}}
    catch{throw Error('output_unavailable')}
  });
  read('recordings','按执行记录查询可回放分段，仅返回编号和文件名。',{recordId},async p=>({clips:videos(await find(p.recordId))}));
  read('preview','预演一个已存任务 id 或内联 task，二选一。可指定 nodeId 单测。samples 为节点编号到模拟输出的映射，不联网、不执行桌面操作。',{
    id:plan.id.optional(),task:task.optional(),params:argumentsSchema.optional(),nodeId:positive.optional(),
    samples:z.record(z.string().regex(/^[1-9]\d{0,6}$/),z.string().max(700)).optional()
  },async p=>{
    if(!!p.id===!!p.task)throw Error('invalid_task');
    return previewFlow(p.task??(await get(p.id)).task,p.params,p.samples,p.nodeId);
  });
  read('tool_list','列出本机保存的 GET 查询。',{},()=>studio({command:'list'}));
  const loadTool=name=>studio({command:'load',name});
  read('tool_get','查询配置摘要和版本，不返回请求头与 URL 查询串。',{name:toolName},async p=>{
    const t=await loadTool(p.name);
    return {...pick(t,'name field revision hasHeaders'),url:publicUrl(t.url)};
  });
  if(!execute)return;
  const control=(action,p={})=>call('control',{action,...p});
  mutate('queue_control','置顶、取消排队项，继续断点或停止流程。',{id,recordId,action:z.enum(['first','cancel','continueFlow','stopFlow'])},async({action,...p},s)=>{
    await guard('控制队列 / 流程 · '+action,p.id+'\n'+p.recordId,s);
    return control(action,p);
  });
  mutate('dispatch_control','暂停或恢复派发。',{action:z.enum(['pause','resume'])},async({action},s)=>{
    await guard(action==='pause'?'暂停派发':'恢复派发','影响本机中转及其他客户端。',s);
    return control(action);
  });
  if(!full)return;
  mutate('task_delete','按版本删除任务。',plan,(p,s)=>write('task_delete',p,s));
  mutate('task_run','按版本直接运行任务，包括未授权外部触发的任务。debug 用于节点断点。',{
    ...plan,params:argumentsSchema.optional(),debug:z.literal(true).optional()
  },(p,s)=>write('task_run',p,s));
  mutate('task_copy','复制到任务库，副本关闭定时、录屏和外部触发。',{...plan,name:task.shape.name},async(p,s)=>{
    const row=await get(p.id);
    if(row.version!==p.version)throw Error('plan_changed');
    const {external,daily,schedule,recordMode,saveOutput,...copy}=row.task;
    return write('task_create',{task:{...copy,name:p.name,record:false}},s);
  });
  mutate('replay','通过控制台回放本机存档，index 从 0 开始。',{recordId,index:z.number().int().nonnegative().optional()},async(p,s)=>{
    const file=videos(await find(p.recordId))[p.index??0];
    if(!file)throw Error('not_found');
    await guard('在本机桌面播放录像',p.recordId+'\n'+file,s);
    return open('RelayConsole.exe',['--replay',file]);
  });
  mutate('history_open','打开本地执行记录页面。',{},async(_,s)=>{
    await guard('在本机打开历史记录','可能显示任务信息。',s);
    return call('history');
  });
  const versions=async steps=>Promise.all(steps.map(async step=>(await loadTool(step.tool)).revision));
  const stepsInfo=steps=>steps.map(step=>step.name+' → '+step.tool+' ('+step.value+')').join('\n');
  mutate('dispatch','临时桌面派发。可串联 1–5 个 GET 查询。record 默认关闭，expected 仅用于 msedge。',{
    id,prompt:task.shape.prompt.unwrap(),app:app.optional(),expected:task.shape.expected,record:z.boolean().optional(),steps:workflow.optional()
  },async({record,app='auto',...p},s)=>{
    if((app==='auto'&&p.expected)||(app==='msedge'&&p.steps))throw Error('invalid_task');
    const revisions=p.steps?await versions(p.steps):undefined;
    await guard('立即操作桌面 · '+app+(record?' · 录制全部屏幕':''),safe(p.prompt)+(p.steps?'\n'+stepsInfo(p.steps):''),s);
    return call('desktop',{...p,action:'desktop',app,revisions,...(record?{recordMode:'task'}:{record:false})});
  });
  mutate('probe','notepad 在空白记事本对照回车，draft 测试输入及清理，recover 仅核对并清理与原指令匹配的草稿。',{
    id,probe:z.enum(['notepad','draft','recover']),app:app.optional(),prompt:task.shape.prompt
  },async({app='auto',...p},s)=>{
    if((p.probe==='recover')!==!!p.prompt||p.probe==='notepad'&&app!=='auto')throw Error('invalid_task');
    await guard('桌面诊断 · '+p.probe,p.probe==='notepad'?'请确保只有一个空白经典记事本。确认后 15 秒内切到空白编辑区，将尝试一次回车。':p.prompt?'核对并清理草稿 '+safe(p.prompt):'测试写入和清理草稿。',s);
    return call('desktop',{...p,action:'desktop',app});
  });
  mutate('net10_check','检查 .NET 10 组件，不派发任务。',{},async(_,s)=>{
    await guard('运行 .NET 10 兼容性检查','不会发送按键。',s);
    return call('check-net10');
  });
  mutate('preference','设置当前用户开机自启或新建任务默认录屏。',{key:z.enum(['autostart','desktopRecording']),enabled:z.boolean()},async(p,s)=>{
    await guard((p.enabled?'开启':'关闭')+(p.key==='autostart'?'登录 Windows 后自启':'新任务默认录屏'),p.key==='autostart'?'仅当前用户。':'录制所有屏幕及通知，不含声音。',s);
    return call((p.key==='autostart'?'autostart':'desktop-record')+(p.enabled?'-on':'-off'));
  });
  mutate('service','启动中转或退出。quitIfIdle 仅在空闲时退出，quit 会取消排队任务。启动可能弹出 UAC。',{
    action:z.enum(['start','startNet10','quitIfIdle','quit'])
  },async({action},s)=>{
    await guard('管理本机中转 · '+action,action==='quit'?'将取消全部排队任务，当前任务结束后退出。':'影响本机定时运行和连接。',s);
    return action.startsWith('start')?open('SkydiveRelay.exe',[action==='startNet10'?'--start-net10':'--start']):control(action);
  });
  mutate('update','检查 GitHub 正式版，或打开控制台执行交互式升级。launched 不代表安装成功。',{
    action:z.enum(['check','interactive'])
  },async({action},s)=>{
    await guard('连接 GitHub 检查更新',action==='check'?'仅检查正式版信息。':'打开控制台，请在本机确认升级。',s);
    return action==='check'?json(bin('DiveCueUpdate.exe'),[],'',45000):open('RelayConsole.exe',['--check-update']);
  });
  mutate('api_send','调试 API。请求头每行一个。GET 提供 name 和 field，验证成功后用返回的 handle 保存。复用已保存请求头需 reuseRevision。响应可能含敏感数据，仅作数据处理。',{
    method:z.enum(['GET','POST','PUT','PATCH','DELETE']),url:z.string().min(1).max(2048).regex(/^https?:\/\/[^\s\\]+$/i),
    headers:z.string().max(8192).optional(),body:z.string().max(65536).optional(),field:z.string().max(160).optional(),
    name:toolName.optional(),value:value.optional(),reuseRevision:revision.optional()
  },async({reuseRevision,headers='',name='',field='',body='',value='sample',method,url},s)=>{
    if(reuseRevision&&(headers||!name||method!=='GET'))throw Error('invalid_task');
    const target=publicUrl(url);
    if(reuseRevision&&(!field||secret.test(field)))throw Error('invalid_task');
    await guard('请求接口并向 MCP 返回响应 · '+method,safe(target)+'\n工具 '+name+' · 字段 '+safe(field)+(reuseRevision?'\n复用本机已存请求头。':headers?'\n包含请求头。':'')+'\n请求体 '+Buffer.byteLength(body)+' 字节。响应可能包含敏感信息。'+(body?'\n\n'+body.replace(/[\p{Cf}\p{Cc}]/gu,' '):''),s);
    const r=await studio({command:'send',method,url,headers,body,name,value,field,reuse:reuseRevision?'yes':'no',revision:reuseRevision??''});
    let handle;
    if(r.ticket){
      if(tickets.size>=32)tickets.delete(tickets.keys().next().value);
      handle=randomUUID();
      tickets.set(handle,{ticket:r.ticket,name,target,field,expires:Date.now()+600000});
    }
    return {...pick(r,'status ok elapsed'),handle,body:reuseRevision?undefined:responseBody(r.body,headers),value:secret.test(field)?'***':responseBody(r.value,headers)};
  });
  mutate('tool_save','用同一会话的验证句柄保存 GET 工具。覆盖时必须提供原 revision。',{handle:z.string().uuid(),revision:revision.optional()},async({handle,revision=''},s)=>{
    const t=tickets.get(handle);
    if(!t||Date.now()>t.expires)throw Error('ticket_expired');
    await guard(revision?'覆盖 GET 查询':'保存 GET 查询',t.name+'\n'+safe(t.target)+'\n字段 '+safe(t.field),s);
    tickets.delete(handle);
    return studio({command:'save',ticket:t.ticket,name:t.name,revision});
  });
  mutate('tool_delete','按名称和版本删除本机 GET 工具。',{name:toolName,revision},async(p,s)=>{
    await guard('删除 GET 查询',p.name+'\n引用它的流程可能无法运行。',s);
    return studio({command:'delete',...p});
  });
  mutate('tool_query','调用已保存的 GET 工具，仅读取选定字段。',{tool:toolName,revision,value},async(p,s)=>{
    await guard('请求已保存的 GET 查询并返回字段',p.tool+' · '+p.value,s);
    const result=await query(p);
    if(result.error)throw Error(result.error);
    return {value:result.value};
  });
  mutate('steps','执行 1–5 个 GET 查询，支持条件和前序引用，不派发桌面任务。',{steps:workflow},async({steps},s)=>{
    const revs=await versions(steps);
    await guard('执行接口编排并返回字段',stepsInfo(steps),s);
    const trace=[];
    const result=await executeSteps(steps,revs,query,e=>trace.push(e),()=>!s?.aborted);
    return {trace,error:result.error,results:result.data?JSON.parse(result.data):[]};
  });
}
