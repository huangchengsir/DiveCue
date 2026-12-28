import {test} from 'node:test';
import assert from 'node:assert/strict';
import {openLibrary,nextTime} from '../relay/library.mjs';

const at=(day,hour,minute)=>+new Date(2026,11,day,hour,minute);
const rule={days:[1],start:'09:00',end:'18:00',intervalMinutes:5};
const task={app:'auto',prompt:'test',name:'interval',record:false,external:false,schedule:rule};
test('inclusive interval, selected weekdays, overnight ownership and >24 slots',()=>{
  for(const step of [1,5,10,30,37,1440]){
    const schedule={...rule,intervalMinutes:step};
    let now=at(21,8,59);
    for(let m=0;m<=540;m+=step){
      now=nextTime(schedule,now);
      assert.equal(now,at(21,9,m));
    }
    assert.equal(nextTime(schedule,now),at(28,9,0));
  }
  const night={...rule,start:'23:50',end:'00:10'};
  assert.equal(nextTime(night,at(21,23,55)),at(22,0,0));
  assert.equal(nextTime(night,at(22,0,5)),at(22,0,10));
  assert.equal(nextTime(night,at(22,0,10)),at(28,23,50));
  assert.equal(nextTime(night,at(21,0,1)),at(21,23,50));
});
test('invalid intervals and graphs cannot replace a saved plan',t=>{
  const db=openLibrary(':memory:',{offline:true});
  t.after(()=>db.close());
  const {id,version}=db.handle({op:'save',task}).data;
  for(const patch of [{days:[]},{days:[1,1]},{start:'24:00'},{end:'09:00'},{intervalMinutes:0},{intervalMinutes:1441},{intervalMinutes:1.5},{times:['09:00']}]){
    assert.equal(db.handle({op:'save',id,version,task:{...task,schedule:{...rule,...patch}}}).data.error,'invalid_schedule');
  }
  assert.equal(db.handle({op:'save',id,version,task:{...task,nodes:[]}}).data.error,'invalid_graph');
  assert.deepEqual(db.handle({op:'list'}).data.items[0].task,task);
});
test('timer claims a slot once, skips missed slots, bounds queue and never overlaps itself',t=>{
  let now=at(21,8,59);
  const calls=[];
  const db=openLibrary(':memory:',{now:()=>now,launch(...a){
    calls.push(a);
    return {code:202,data:{id:a[3],state:'queued'}};
  }});
  t.after(()=>db.close());
  const current=()=>db.handle({op:'list'}).data.items[0];
  db.handle({op:'save',task});
  assert.equal(current().due,at(21,9,0));
  now=at(21,9,0);
  db.tick();db.tick();
  assert.equal(calls.length,1);
  assert.equal(calls[0][5].windowEnd,at(21,18,1));
  now=at(21,9,5);db.tick();
  assert.equal(calls.length,1);
  db.complete({id:current().lastId,state:'verified'});
  now=at(21,9,13);db.tick();
  assert.equal(calls.length,1);
  assert.equal(current().due,at(21,9,15));
  now=at(21,9,15);db.tick();
  assert.equal(calls.length,2);
});

test('only the newest missed slot can catch up, until its deadline or window end',t=>{
 let now=at(21,8,59),ready=false;
 const calls=[];
 const db=openLibrary(':memory:',{now:()=>now,timerReady:()=>ready,launch(...a){
   calls.push(a);return {code:202,data:{id:a[3],state:'queued'}};
 }});
 t.after(()=>db.close());
 db.handle({op:'save',task:{...task,schedule:{...rule,catchUpMinutes:15}}});
 now=at(21,10,12);db.tick(true);assert.equal(calls.length,0);
 ready=true;db.tick();db.tick();assert.equal(calls.length,1);
 assert.equal(calls[0][5].windowEnd,at(21,10,25));
 db.complete({id:calls[0][3],state:'verified'});
 now=at(21,18,2);db.tick();assert.equal(calls.length,1);
});
