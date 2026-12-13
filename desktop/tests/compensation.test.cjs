const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const catalog=require('../app/catalog.json');
const {commands}=require('../app/mixer.cjs');
const renderer=fs.readFileSync(require.resolve('../app/ui.js'),'utf8');

// Run the actual renderer event handlers without an audio device or a display.
async function openStudio(os,localStorage){
  const handlers={},fields={'#head':{},'#side':{},'#view':{}},mixes=[];
  const document={
    documentElement:{},body:{classList:{toggle(){}}},
    querySelector:key=>fields[key],
    addEventListener:(name,handler)=>{handlers[name]=handler;}
  };
  const blank={
    listen:fn=>{handlers.state=fn;},
    async call(type,data){
      if(type==='init')return {data:{catalog,os,locale:'en',devices:[],mode:'stopped'}};
      if(type==='mix'){
        const lines=commands(data,[0,0,4,0,0,0]).split('\n');
        mixes.push(lines.find(line=>line.startsWith('set 14 ')));
      }
      return {};
    }
  };
  const context=vm.createContext({document,window:{blank},localStorage,structuredClone,console});
  await vm.runInContext(renderer,context);
  const click=action=>handlers.click({target:{closest:()=>({dataset:{action}})}});
  const toggle=checked=>handlers.change({target:{dataset:{check:'sync'},checked}});
  const report=()=>handlers.state({sony:{status:'online',model:5,bands:[0,0,4,0,0,0],preset:17}});
  return {click,toggle,report,mixes};
}
for(const os of ['win32','linux']){
  test(os+': only an explicit opt-in enables Sony compensation',async()=>{
    const store={removeItem(key){delete this[key];}};
    const first=await openStudio(os,store);
    assert.deepEqual(first.mixes,['set 14 0']);
    const old=JSON.parse(store.studio);
    old.sync=true;
    old.bank=1;
    old.banks[1].mix.eq[4]=-5;
    store.studio=JSON.stringify(old);
    let ui=await openStudio(os,store);
    assert.equal(JSON.parse(store.studio).banks[1].mix.eq[4],-5);
    assert.ok(!('sync' in JSON.parse(store.studio)));
    assert.deepEqual(ui.mixes,['set 14 0','set 14 0','set 14 0']);
    for(const enabled of [false,true,false]){
      ui.mixes.length=0;
      if(store.sonyCompensation!==undefined || enabled)ui.toggle(enabled);
      for(let i=0;i<catalog.length;i++){
        ui.click('bank '+(i%2));
        ui.click('preset '+i);
        ui.report();
      }
      const expected='set 14 '+Number(enabled);
      assert.ok(ui.mixes.length>=catalog.length*3);
      assert.ok(ui.mixes.every(line=>line===expected));
      ui=await openStudio(os,store);
      assert.deepEqual(ui.mixes,[expected,expected,expected]);
    }
  });
}
