const test=require('node:test');
const assert=require('node:assert/strict');
const {encode,Parser,noise,writeNoise,parseDevices,service,Headphones}=require('../app/sony.cjs');
const {commands}=require('../app/mixer.cjs');
const catalog=require('../app/catalog.json');

test('Only paired over-ear 1000X devices, ignoring LE aliases',()=>{
  const text=['WH-1000XM5','WH-1000XM6','LE_WH-1000XM4','MDR-1000X','WH-1000XX','WF-1000XM5','WH-1000XM3'].map((name,i)=>'Device 00:01:02:03:04:0'+i+' '+name).join('\n');
  assert.deepEqual(parseDevices(text).map(d=>d.model),[5,6,1,0,3]);
});
test('SDP channel must belong to a Sony service',()=>{
  const other='Service RecHandle: 0x1234\nChannel: 21\n';
  const sony='Service Name: Serial\nService RecHandle: 0x100\n UUID 128: 956C7B26-D49A-4BA8-B03F-B17D393CB6E2\n Channel: 9';
  assert.deepEqual(service(other+sony),{channel:9,family:2});
  assert.equal(service(other),null);
});
test('Sony framing matches Swift, fragmented packets, bad checksum and resync',()=>{
  const frames=[],p=new Parser((...args)=>frames.push(args));
  assert.deepEqual([...encode(12,0,[0,0])],[62,12,0,0,0,0,2,0,0,14,60]);
  const b=encode(12,1,[60,61,62]);
  const broken=Buffer.from(b);broken[1]^=1;p.push(broken);
  for(const x of b)p.push([x]);
  assert.deepEqual(frames,[[12,1,[60,61,62]]]);
});
test('V1 and V2 ANC preserve variant bytes and reject invalid levels',()=>{
  const old=noise([103,2,17,9,0,4,0,8]);
  assert.deepEqual(writeNoise(old,{mode:1,voice:false,level:8}),[104,2,17,9,2,4,0,0]);
  for(const p of [[103,23,1,1,1,0,13],[103,25,1,1,1,0,13,7,9],[103,21,1,1,1,8,0,13]]){
    const state=noise(p);
    assert.deepEqual(writeNoise(state,state),[104,...p.slice(1)]);
    assert.throws(()=>writeNoise(state,{...state,level:21}));
  }
});
test('36 exported presets, Direct EQ and graphic bands reach the audio process',()=>{
  assert.equal(catalog.length,36);
  for(const {mix} of catalog){
    const args={mix:structuredClone(mix),model:5,ears:Array(6).fill(0),sync:true};
    const lines=commands(args,[0,0,4,0,0,0]).split('\n');
    assert.ok(lines.includes('direct 1')&&lines.includes('set 14 1')&&lines.includes('sony 2 6 4'));
    assert.equal(lines.filter(l=>l.startsWith('band ')).length,20);
    assert.equal(lines.filter(l=>l.startsWith('set ')).length,34);
    args.mix.eq[5]=6;
    assert.ok(commands({...args,direct:false}).includes('eq 5 6\n'));
    args.mix.eq[0]=13;assert.throws(()=>commands(args));
  }
});
test('Protocol ACK and response work in either order',async()=>{
  for(const ackFirst of [true,false]){
    const link=new Headphones('',{model:5},()=>{});
    const writes=[];link.child={stdin:{write:b=>writes.push(b)}};
    const promise=link.request([0,0]);
    const incoming=[encode(1,1),encode(12,0,[1,0,1,0])];
    if(!ackFirst)incoming.reverse();
    link.parser.push(Buffer.concat(incoming));
    assert.deepEqual(await promise,[1,0,1,0]);
    assert.deepEqual(writes,[encode(12,0,[0,0]),encode(1,1)]);
  }
});
test('Hardware EQ requires actual readback, not a stale local copy',async()=>{
  const link=new Headphones('',{model:5},()=>{}),bands=[2,0,1,2,2,1];
  Object.assign(link.state,{status:'online',preset:160,bands});
  link.es=0;const writes=[];
  let valid=false;
  link.request=async data=>{
    writes.push(data);
    return data[0]===86&&valid?[87,0,160,6,12,10,11,12,12,11]:[87,0,0,0];
  };
  await assert.rejects(link.change({type:'eq',bands}),/unconfirmed/);
  valid=true;await link.change({type:'eq',bands});
  assert.deepEqual(writes.at(-2),[88,0,160,6,12,10,11,12,12,11]);
  assert.deepEqual(writes.at(-1),[86,0]);
});
