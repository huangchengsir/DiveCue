import {DatabaseSync} from 'node:sqlite';
import {randomBytes} from 'node:crypto';
import {z} from 'zod';

const id=z.string().regex(/^[a-f0-9]{24}$/);
const text=n=>z.string().max(n).refine(s=>s.isWellFormed()&&s.trim()&&!/[\p{Cf}\p{Cc}]/u.test(s));
const key=z.number().int().positive().max(1000000);
const tool=z.string().regex(/^[a-z][a-z0-9_-]{0,31}$/);
const argument=z.string().regex(/^[A-Za-z0-9_-]{1,64}$/);
const compare={
  equals:(a,b)=>a===b,differs:(a,b)=>a!==b,contains:(a,b)=>a.includes(b),excludes:(a,b)=>!a.includes(b),
  starts:(a,b)=>a.startsWith(b),ends:(a,b)=>a.endsWith(b),empty:a=>!a,present:a=>!!a,
  above:(a,b)=>a>b,min:(a,b)=>a>=b,below:(a,b)=>a<b,max:(a,b)=>a<=b
};
const numeric=op=>['above','min','below','max'].includes(op);
const validNumber=s=>/^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(s.trim())&&Number.isFinite(Number(s));
const rule=z.strictObject({source:key,op:z.enum(Object.keys(compare)),value:z.string().max(500)})
  .refine(r=>['empty','present'].includes(r.op)||(!!r.value.trim()&&(!numeric(r.op)||validNumber(r.value))));
const node=z.strictObject({
  id:key,kind:z.enum(['input','condition','desktop']),name:z.string().max(100),
  prompt:z.string().max(700).optional(),tool:tool.optional(),input:key.optional(),next:key.optional(),otherwise:key.optional(),
  all:z.boolean().optional(),exact:z.boolean().optional(),rules:z.array(rule).min(1).max(8).optional(),
  x:z.number().finite().optional(),y:z.number().finite().optional()
});
function validGraph(nodes){
  const byId=new Map(nodes.map(n=>[n.id,n]));
  if(byId.size!==nodes.length||nodes[0].kind==='condition')return false;
  const reach=(from,skip)=>{
    const seen=new Set(),todo=[from];
    while(todo.length){
      const i=todo.pop();
      if(i===skip||seen.has(i))continue;
      seen.add(i);
      const n=byId.get(i);
      if(n?.next)todo.push(n.next);
      if(n?.otherwise)todo.push(n.otherwise);
    }
    return seen;
  };
  const entry=nodes[0].id,visited=reach(entry);
  for(const n of nodes){
    if(!visited.has(n.id))return false;
    for(const target of [n.next,n.otherwise]){
      if(target&&(!byId.has(target)||reach(target).has(n.id)))return false;
    }
    const upstream=i=>i!==n.id&&byId.get(i)?.kind==='input'&&!reach(entry,i).has(n.id);
    if(n.kind==='condition'){
      if(n.tool||n.input||!n.rules||!(n.next||n.otherwise)||!n.rules.every(r=>upstream(r.source)))return false;
    }else{
      if(n.otherwise||n.rules||!text(700).safeParse(n.prompt).success)return false;
      if(n.kind==='desktop'&&(n.tool||n.next||n.input))return false;
      if(n.input&&(!n.tool||!upstream(n.input)))return false;
      if(n.tool&&!n.input&&!argument.safeParse(n.prompt).success)return false;
    }
  }
  return true;
}
const graph=z.array(node).min(1).max(24).refine(validGraph);
const clock=z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
const unique=items=>new Set(items).size===items.length;
const schedule=z.strictObject({
  days:z.array(z.number().int().min(1).max(7)).min(1).max(7).refine(unique),
  times:z.array(clock).min(1).max(24).refine(unique)
});
const definition=z.strictObject({
  name:text(60),record:z.boolean(),recordMode:z.literal("task").optional(),external:z.boolean(),daily:clock.optional(),schedule:schedule.optional(),
  prompt:text(700).optional(),app:z.enum(['auto','msedge']).optional(),expected:text(160).optional(),nodes:graph.optional()
}).refine(d=>!d.recordMode || d.record)
  .refine(d=>!d.daily||!d.schedule)
  .refine(d=>d.nodes?!d.prompt&&!d.app&&!d.expected:!!d.prompt&&!!d.app&&(!d.expected||d.app==='msedge'));
const command=z.discriminatedUnion('op',[
  z.strictObject({op:z.literal('save'),id:id.optional(),version:key.optional(),task:definition}),
  z.strictObject({op:z.literal('delete'),id,version:key}),
  z.strictObject({op:z.literal('run'),id,version:key,manualEnter:z.literal(true).optional()}),
  z.strictObject({op:z.literal('list')}),
]);
export const trigger=z.strictObject({id});
export function nextTime(rule,now){
  if(!rule)return null;
  const {days,times}=typeof rule==='string'?{days:null,times:[rule]}:rule;
  const slots=[...times].sort().map(time=>time.split(':').map(Number));
  const d=new Date(now);
  // Local calendar days, not 24h offsets. Skip a missing DST hour and
  // schedule only the first occurrence of a repeated wall-clock minute.
  for(let offset=0;offset<=14;offset++){
    for(const [hour,minute] of slots){
      const at=new Date(d.getFullYear(),d.getMonth(),d.getDate()+offset,hour,minute);
      if(+at>now && (!days||days.includes(at.getDay()||7)) &&
          at.getHours()===hour && at.getMinutes()===minute)return +at;
    }
  }
  return null;
}
function timing(row){
  const parsed=definition.safeParse(JSON.parse(row.body));
  return parsed.success?(parsed.data.schedule??parsed.data.daily):null;
}
export async function resolveGraph(nodes,versions,query,progress,allowed){
  const values=new Map();
  let at=nodes[0].id;
  while(at){
    if(!allowed())return {error:'cancelled'};
    const n=nodes.find(v=>v.id===at);
    const report=(state,error)=>progress({name:'#'+n.id,state,error,tool:n.tool});
    if(n.kind==='desktop'){
      report('selected');
      return {prompt:n.prompt};
    }
    if(n.kind==='condition'){
      const norm=s=>n.exact?s.trim():s.trim().toLowerCase();
      const matches=[];
      for(const r of n.rules){
        const a=norm(values.get(r.source)),b=norm(r.value);
        if(numeric(r.op)&&(!validNumber(a)||!validNumber(b))){
          report('failed','invalid_number');return {error:'invalid_number'};
        }
        matches.push(numeric(r.op)?compare[r.op](Number(a),Number(b)):compare[r.op](a,b));
      }
      const pass=n.all!==false?matches.every(Boolean):matches.some(Boolean);
      report(pass?'matched':'unmatched');
      at=pass?n.next:n.otherwise;
      continue;
    }
    let value=n.prompt;
    if(n.tool){
      const param=n.input?values.get(n.input):n.prompt;
      const result=argument.safeParse(param).success?
        await query({tool:n.tool,value:param,revision:versions[n.tool]}):{};
      if(!text(240).safeParse(result?.value).success){
        report('failed','query_failed');return {error:'query_failed'};
      }
      value=result.value;
    }
    values.set(at,value);
    report('ok');
    at=n.next;
  }
  return {local:true};
}

export function openLibrary(file,{revision,launch,now=Date.now}){
  const db=new DatabaseSync(file);
  db.exec('PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS plans(id TEXT PRIMARY KEY,version INTEGER,body TEXT,versions TEXT,due INTEGER,updated INTEGER,lastId TEXT,lastState TEXT,lastAt INTEGER);');
  db.exec("UPDATE plans SET lastState='interrupted' WHERE lastState IN ('running','queued')");
  const get=k=>db.prepare('SELECT * FROM plans WHERE id=?').get(k);
  const summary=row=>({id:row.id,version:row.version,task:JSON.parse(row.body),due:row.due,lastId:row.lastId,lastState:row.lastState,lastAt:row.lastAt});
  const bad=(code,error)=>({code,data:{error}});
  function complete(r){
    db.prepare('UPDATE plans SET lastState=? WHERE lastId=?').run(r.state,r.id);
  }
  function run(row,channel,manualEnter=false){
    const parsed=definition.safeParse(JSON.parse(row.body));
    if(!parsed.success)return bad(400,'invalid_task');
    const task=parsed.data,versions=JSON.parse(row.versions);
    if(channel==='external'&&!task.external)return bad(403,'trigger_disabled');
    if(['queued','running'].includes(row.lastState))return bad(409,'desktop_busy');
    if(Object.entries(versions).some(([k,v])=>revision(k)!==v))return bad(409,'tool_changed');
    const runId='run-'+randomBytes(12).toString('hex');
    db.prepare("UPDATE plans SET lastId=?,lastState='queued',lastAt=? WHERE id=?").run(runId,now(),row.id);
    const result=launch(task,versions,channel,runId,manualEnter);
    if(result.code>=400)db.prepare('UPDATE plans SET lastId=NULL,lastState=? WHERE id=?').run(result.data?.error??'failed',row.id);
    return result;
  }
  function handle(body,external=false){
    const parsed=(external?trigger:command).safeParse(body);
    if(!parsed.success)return bad(400,'invalid_task');
    const {id:k,version,task,op}=parsed.data;
    if(op==='list')return {code:200,data:{items:db.prepare('SELECT * FROM plans ORDER BY updated DESC,rowid DESC').all().map(summary)}};
    const row=k&&get(k);
    if(k&&!row)return bad(404,'not_found');
    if(external)return run(row,'external');
    if(k&&row.version!==version)return bad(409,'plan_changed');
    if(op==='run')return run(row,'manual',parsed.data.manualEnter);
    if(row&&['queued','running'].includes(row.lastState))return bad(409,'desktop_busy');
    if(op==='delete'){
      db.prepare('DELETE FROM plans WHERE id=?').run(k);
      return {code:200,data:{deleted:true}};
    }
    const versions=Object.create(null);
    for(const n of task.nodes??[]){
      if(n.tool&&!(versions[n.tool]=revision(n.tool)))return bad(422,'tool_unavailable');
    }
    const planId=k??randomBytes(12).toString('hex');
    db.prepare('INSERT INTO plans(id,version,body,versions,due,updated) VALUES(?,1,?,?,?,?) ON CONFLICT(id) DO UPDATE SET version=version+1,body=excluded.body,versions=excluded.versions,due=excluded.due,updated=excluded.updated')
      .run(planId,JSON.stringify(task),JSON.stringify(versions),nextTime(task.schedule??task.daily,now()),now());
    return {code:200,data:summary(get(planId))};
  }
  function tick(){
    const current=now();
    for(const row of db.prepare('SELECT * FROM plans WHERE due<=? ORDER BY due').all(current)){
      const rule=timing(row);
      // Claim the slot before any input. Never replay a missed desktop action.
      const due=nextTime(rule,current);
      if(!db.prepare('UPDATE plans SET due=? WHERE id=? AND due=?').run(due,row.id,row.due).changes)continue;
      if(['queued','running'].includes(row.lastState))continue;
      if(current-row.due>=60000||nextTime(rule,row.due-1)!==row.due){
        db.prepare("UPDATE plans SET lastId=NULL,lastState='missed',lastAt=? WHERE id=?").run(current,row.id);
      }else{
        const result=run(row,'timer');
        if(result.code>=400)db.prepare('UPDATE plans SET lastId=NULL,lastState=?,lastAt=? WHERE id=?').run(result.data.error??'failed',current,row.id);
      }
    }
  }
  // A stale timer from a previous session must not fire on startup.
  for(const row of db.prepare('SELECT * FROM plans WHERE due<=?').all(now())){
    db.prepare("UPDATE plans SET due=?,lastState='missed',lastId=NULL,lastAt=? WHERE id=?").run(nextTime(timing(row),now()),now(),row.id);
  }
  const timer=setInterval(()=>{try{tick()}catch{console.error('Task schedule unavailable')}},5000).unref();
  return {handle,tick,complete,close(){clearInterval(timer);db.close()}};
}
