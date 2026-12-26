import {McpServer} from '@modelcontextprotocol/sdk/server/mcp.js';
import {StdioServerTransport} from '@modelcontextprotocol/sdk/server/stdio.js';
import {z} from 'zod';
import {execFile} from 'node:child_process';
import {fileURLToPath} from 'node:url';

import {argumentsSchema} from './library.mjs';
import {workflow} from './workflow.mjs';
import {binaries} from './runtime.mjs';
const cli=fileURLToPath(new URL('relay.exe',binaries));
const id=z.string().regex(/^[a-zA-Z0-9_-]{1,40}$/);
const prompt=z.string().min(1).max(500).refine(s=>s.isWellFormed()&&s.trim().length>0&&
  !/[\p{Cc}\p{Cf}]/u.test(s.replace(/[\r\n\t]/g,'')));

// The CLI resolves the active Windows user's session. No key or prompt in argv.
function localRequest(method,params){
  const args=method==='trigger'?['trigger-json']:method==='request'?['request',params.requestId]:method==='submit'?['submit-json']:method==='get'?['get',params.id]:['health'];
  return new Promise((resolve,reject)=>{
    const child=execFile(cli,args,{windowsHide:true,timeout:8000,maxBuffer:65536},(err,out,stderr)=>{
      if(err)return reject(Error(stderr.trim().startsWith('RELAY_ERROR ')?stderr.trim().slice(12):err.killed?'timeout':'client_error'));
      try{resolve(JSON.parse(out));}catch(error){reject(error);}
    });
    child.stdin.on('error',reject);
    child.stdin.end(method==='trigger'?JSON.stringify(params):method==='submit'?JSON.stringify({...params,action:'ask'}):'');
  });
}

const errors={
  trigger_disabled:'该任务未开放外部触发。',
  desktop_busy:'桌面正在执行任务，请稍后再试。',
  offline:'中转未启动或连接已失效，请检查托盘。',
  timeout:'等待中转超时。',
  unauthorized:'本次会话凭据失效，请检查本机中转会话。',
  invalid_params:'请检查已声明的参数、类型和允许值。',
  prompt_too_long:'参数展开后指令超过 700 字。',
  invalid_task:'请检查任务参数、长度及工具名。',
  not_found:'当前会话中没有该回执，可能已过期。',
  id_conflict:'编号已用于另一条任务，请核对原任务。',
  tool_changed:'查询配置已变更，请重新确认。',
  tool_unavailable:'未找到可用的本机查询，请检查配置。',
  skydive_missing:'当前会话未检测到 Skydive，请打开官方客户端并检查 relay_health。',
  skydive_unknown:'暂时无法确认 Skydive 进程状态，请检查托盘后再查询 relay_health。',
  paused:'中转已暂停，请检查后从托盘恢复。',
  draining:'中转正在退出，无法接收新任务。',
  queue_full:'队列已满，请稍后再试。',
  history_write_failed:'执行记录写入失败，请检查磁盘并从托盘恢复。',
  unavailable:'中转尚未就绪，请检查托盘。',
  client_error:'无法确认请求结果，请检查本机客户端。'
};
export function describeError(method,error){
  const [,number,detail]=/^(?:http_)?(\d{3})(?: ([a-z_]+))?$/.exec(error?.message)??[];
  const status=Number(number)||undefined;
  const fallback=({400:'invalid_task',401:'unauthorized',403:'unauthorized',404:'not_found',409:'id_conflict',
    413:'invalid_task',422:'tool_unavailable',429:'queue_full',503:'unavailable'})[status];
  const key=detail??(number?fallback:error?.message);
  const code=Object.hasOwn(errors,key)?key:'client_error';
  const uncertain=['submit','trigger'].includes(method) && ['offline','timeout','client_error'].includes(code);
  return {code,status,stage:method,retryable:['unavailable','queue_full'].includes(code),
    message:errors[code]+(uncertain&&method==='trigger'?' 请用 relay_request 查询请求编号，无编号请核对执行记录，勿重复派发。':uncertain?' 不要重复派发，先用 relay_get 查询原编号。':'')};
}

export function createMcp(request=localRequest){
  const server=new McpServer({name:'divecue',version:'0.3.11'});
  const tool=(method,description,inputSchema)=>{
    server.registerTool('relay_'+method,{description,inputSchema,
      annotations:{readOnlyHint:!['submit','trigger'].includes(method),openWorldHint:['submit','trigger'].includes(method)}},async params=>{
      try{
        const result=await request(method,params);
        return {content:[{type:'text',text:JSON.stringify(result)}],structuredContent:result};
      }catch(error){
        const failure=describeError(method,error);
        return {isError:true,content:[{type:'text',text:failure.message}],structuredContent:{error:failure}};
      }
    });
  };
  tool('health','检查中转和当前会话的 Skydive 进程。accepting 表示可接收任务，不保证登录或网络正常。不会启动服务或触发 UAC。',{});
  if(request!==localRequest)tool('submit','提交文字任务给 Skydive。先确认用户同意使用在线服务和桌面。可同时提供本机已保存的查询名 tool 和参数 value。也可用 steps 串联 1 至 5 个已保存查询，value 用 $步骤名 引用前序值，不能同时用 tool 和 steps。复用唯一 id，用 relay_get 查询。',{id,prompt,steps:workflow.optional(),record:z.literal(false).optional(),
    tool:z.string().regex(/^[a-z][a-z0-9_-]{0,31}$/).optional(),value:z.string().regex(/^[A-Za-z0-9_-]{1,64}$/).optional()});
  tool('request','按请求编号查询已接单的回执，未找到时先核对执行记录。',{requestId:id});
  tool('trigger','按任务库编号运行已开放外部触发的固定任务。可能操作桌面，须先取得用户同意。仅可用 params 填写声明的参数。每次业务操作指定唯一 requestId，超时先用 relay_request 查询。',{params:argumentsSchema.optional(),requestId:id.optional(),id:z.string().regex(/^[a-f0-9]{24}$/)});
  tool('get','按 id 查询任务。review 需要人工核对实际结果。未核验时不要重复提交。',{id});
  return server;
}
if(process.argv[1]===fileURLToPath(import.meta.url)){
  await createMcp().connect(new StdioServerTransport());
}
