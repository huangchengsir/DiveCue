import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readResult} from '../relay/results.mjs';
import {resolveGraph} from '../relay/library.mjs';

const edge={type:'window',app:'msedge',prefix:'DC14RUN-'};
const title=(value,before,spec=edge)=>readResult(spec,before,()=>({value}));
test('Edge multi-page suffix cannot cause invalid_number or fake a changed result',async()=>{
  const before=title('183134 和另外 2 个页面');
  assert.equal(before.value,'183134');
  assert.equal(title('183134 和另外 4 个页面',before).error,'capture_unchanged');
  assert.equal(title('183134 and 1 more page',before).error,'capture_unchanged');
  const {value}=title('287787 和另外 4 个页面',before);
  assert.equal(value,'287787');
  const nodes=[
    {kind:'desktop',name:'生成',id:1,next:2,prompt:'generate',capture:edge},
    {kind:'verify',id:2,rules:[{source:1,op:'min',value:'100000'},{source:1,op:'max',value:'999999'}],next:3},
    {kind:'output',name:'结果',id:3,prompt:'{{#1}}'}
  ];
  const ctx={pending:new Set([1])};
  const run=()=>resolveGraph(nodes,{},null,()=>{},()=>true,ctx);
  await run();ctx.values.set(1,value);ctx.evidence.add(1);
  assert.equal((await run()).output.value,value);
  assert.equal(ctx.validated,true);
  assert.equal(ctx.pending.size,0);
});
test('preserve other applications and actual text, never extract arbitrary digits',()=>{
  const raw='287787 和另外 4 个页面';
  assert.equal(title(raw,{}, {...edge,app:'notepad'}).value,raw);
  assert.equal(title(raw+' 待处理',{}).value,raw+' 待处理');
  assert.equal(title('订单 42 待核对 和另外 5 个页面',{}).value,'订单 42 待核对');
  assert.equal(title('421001 and 2 more tabs',{}).value,'421001');
  assert.equal(title('34.10',{}).value,'34.10');
});
