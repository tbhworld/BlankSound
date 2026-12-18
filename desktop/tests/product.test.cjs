const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const os = require('node:os');
const {execFileSync} = require('node:child_process');
const {createHash} = require('node:crypto');

const renderer = fs.readFileSync(require.resolve('../app/product.js'),'utf8');
const models = ['MDR-1000X', ...[2,3,4,5,6].map(n=>'WH-1000XM'+n), 'WH-1000XX'];

function preview(load, store) {
  let pixels;
  const context = {
    createImageData:(w,h)=>({data:new Uint8ClampedArray(w*h*4)}),
    clearRect(){},
    putImageData:image=>{pixels=image.data;}
  };
  const blank = ()=>({dataset:{},setAttribute(key,v){this[key]=String(v);},style:{setProperty(){}}});
  const canvas = {...blank(),width:256,getContext:()=>context,setPointerCapture(){}};
  const swatches = {...blank(),replaceChildren(...buttons){this.children=buttons;}};
  const document = {querySelector:id=>id==='#product'?canvas:swatches,createElement:blank};
  const window = {blank:{call:async (cmd,name)=>{
    assert.equal(cmd,'product');
    return {data:await load(name)};
  }}};
  const localStorage = {getItem:k=>store.get(k),setItem:(k,v)=>store.set(k,v)};
  const frames=[];
  vm.runInNewContext(renderer,{window,document,atob,localStorage,requestAnimationFrame:cb=>frames.push(cb)});
  return {canvas,swatches,show:window.headphonePreview.select,draw(){
    while(frames.length)frames.shift()();
    assert.ok(pixels.some(v=>v>0));
    return createHash('sha256').update(pixels).digest('hex');
  }};
}

test('Shared 3D meshes, interactive rotation and per-model finishes',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'blanksound-mesh-'));
  t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
  execFileSync('python3',[path.resolve(__dirname,'../../artwork/build.py'),dir]);
  const load=name=>JSON.parse(fs.readFileSync(path.join(dir,name+'.json'),'utf8'));
  const store=new Map();
  const ui=preview(load,store), defaults=new Set();
  for (const name of models) {
    await ui.show(name,'en');
    const before=ui.draw();
    defaults.add(before);
    const buttons=ui.swatches.children;
    assert.ok(buttons.length>=2);
    assert.equal(buttons[0]['aria-pressed'],'true');
    const colors=new Set([before]);
    for (const choice of buttons.slice(1)) {
      choice.onclick();
      assert.equal(choice['aria-pressed'],'true');
      colors.add(ui.draw());
    }
    assert.equal(colors.size,buttons.length);
    assert.equal(store.get('product.finish.'+name),buttons.at(-1).dataset.finish);
  }
  assert.equal(defaults.size,7);
  const families=new Set();
  for(const name of ['AirPods 1','AirPods 4 ANC','AirPods Pro 2','AirPods Max','Universal']){
    await ui.show(name,'en');
    families.add(ui.draw());
    assert.match(ui.canvas['aria-label'],new RegExp(name));
  }
  assert.equal(families.size,5);
  const reopened=preview(load,store);
  await reopened.show('WH-1000XM3','ru');
  assert.equal(reopened.swatches.children.at(-1)['aria-pressed'],'true');
  assert.match(reopened.canvas['aria-label'],/Платиновый/);
  const saved=reopened.draw();
  reopened.canvas.onpointerdown({button:0,pointerId:1,clientX:0,clientY:20});
  reopened.canvas.onpointermove({pointerId:1,clientX:70,clientY:60});
  assert.notEqual(reopened.draw(),saved);
  reopened.canvas.ondblclick();
  assert.equal(reopened.draw(),saved);
  await reopened.show('WH-1000XM6','ru');
  assert.equal(reopened.swatches.children.at(-1)['aria-pressed'],'true');
  let done;
  const slow=preview(name=>name===models[2]?new Promise(resolve=>{done=resolve;}):load(name),store);
  const first=slow.show(models[2],'en');
  await slow.show(models[5],'en');
  const current=slow.draw();
  done(load(models[2]));
  await first;
  assert.equal(slow.draw(),current);
});
