import {test} from 'node:test';
import {strict as assert} from 'node:assert';
import {EventEmitter} from 'node:events';
import {PassThrough} from 'node:stream';
import {setImmediate as tick} from 'node:timers/promises';
import {start} from '../relay/relay.mjs';

for (const reason of ['disconnect','timeout','wrong-code','wrong-worker','wrong-round','stop-sent']){
  test(reason+' stops the queue and never replays',async ()=>{
    const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
    const lines=[];
    w.stdin.on('data',b=>lines.push(String(b).trim()));
    const s=await start(w);
    async function request(path,body){
      const r=await fetch(s.url+path,{method:body?'POST':'GET',headers:{authorization:'Bearer '+s.key,'content-type':'application/json'},body:body&&JSON.stringify(body)});
      return [r.status,await r.json()];
    }
    const task=id=>({id,action:'fill',code:543210});
    try{
      w.stdout.write('UAC_REQUEST\nREADY 321\n');
      for(const id of ['a','b'])assert.equal((await request('/tasks',task(id)))[0],202);
      if(reason==='disconnect')w.emit('exit',9);
      else if(reason==='timeout')w.stdout.write('FAIL 1 321 timeout 45000 True True True False True\n');
      else {
        w.stdout.write('MATCH 1 '+(reason==='wrong-code'?123456:543210)+'\n');
        w.stdout.write('PASS '+(reason==='wrong-round'?2:1)+' '+(reason==='wrong-worker'?987:321)+' verified 123 True True True True '+(reason==='stop-sent'?'True':'False')+'\n');
      }
      await tick();
      assert.equal((await request('/tasks/a'))[1].state,'unverified');
      assert.equal((await request('/tasks/b'))[1].state,'cancelled');
      assert.equal((await request('/tasks',task('a')))[0],200);
      assert.equal((await request('/tasks',task('c')))[0],503);
      assert.deepEqual(lines,['fill 543210']);
    }finally{s.close();}
  });
}

for(const failure of ['win32_1223','startup_failed','preflight_composer_not_open']){
  test(failure+' is visible over HTTP after exit',async()=>{
    const w=Object.assign(new EventEmitter(),{stdin:new PassThrough(),stdout:new PassThrough()});
    const s=await start(w);
    try{
      if(failure==='startup_failed')w.emit('error',new Error('missing binary'));
      else if(failure==='preflight_composer_not_open')w.stdout.write('PREFLIGHT composer_not_open\nERROR Preflight composer_not_open\n');
      else w.stdout.write('UAC_REQUEST\nERROR Win32 1223\n');
      w.emit('exit',1);
      assert.deepEqual(await s.done,[1]);
      const r=await fetch(s.url+'/health',{headers:{authorization:'Bearer '+s.key}});
      const h=await r.json();
      assert.equal(h.state,'stopped');
      assert.equal(h.failure,failure);
      assert.equal(h.requests,failure==='win32_1223'?1:0);
      assert.equal(h.round,0);
    }finally{s.close();}
  });
}
