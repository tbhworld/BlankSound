'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const os=require('node:os');
const net=require('node:net');
const path=require('node:path');
const {randomUUID}=require('node:crypto');
const {once}=require('node:events');
const {setTimeout:wait}=require('node:timers/promises');
const {Pods,pairedPods,parsePacket,framing,modes,identify}=require('../app/pods.cjs');
const mode=n=>Buffer.from([4,0,4,0,9,0,13,n,0,0,0]);
function framed(bytes){
  const prefix=Buffer.alloc(2);
  prefix.writeUInt16LE(bytes.length);
  return Buffer.concat([prefix,bytes]);
}
async function until(predicate){
  for(let i=0;i<200;i++){
    if(predicate())return;
    await wait(10);
  }
  assert.fail('Timed out waiting for IPC');
}

test('Only connected, paired AirPods or renamed AAP devices are offered by BlueZ',async()=>{
  const addresses=['01','02','03','04','05'].map(x=>'22:33:44:55:66:'+x);
  const names=['AirPods Pro','AirPods','AirPods 4','Renamed','Headset'];
  const list=addresses.map((a,i)=>'Device '+a+' '+names[i]).join('\n')+'\nDevice invalid AirPods';
  const run=async(exe,args)=>{
    assert.equal(exe,'bluetoothctl');
    if(args[0]==='devices')return {stdout:list};
    const i=addresses.indexOf(args[1]);assert.ok(i>=0);
    return {stdout:'Paired: '+(i===1?'no':'yes')+'\nConnected: '+(i===2?'no':'yes')+
      (i===3?'\nUUID: 74EC2172-0BAD-4D01-8F77-997B2BE0722A':'')};
  };
  assert.deepEqual((await pairedPods(run)).map(d=>d.name),[names[0],names[3]]);
  assert.throws(()=>new Pods(()=>{}).open('never',{address:'invalid'},'linux'),/device/);
});

test('AAP decoder handles fragmented input and rejects truncated / unrelated reports',()=>{
  const readings=[];
  let failed=false;
  const receive=framing(p=>readings.push(parsePacket(p)),()=>{failed=true;});
  const battery=Buffer.from('04000400040003040153020102015a01010801ff0401','hex');
  const device=Buffer.concat([Buffer.from('040004001d00','hex'),Buffer.from('Имя\0A3055\0Apple\0PRIVATE\0')]);
  const stream=Buffer.concat([framed(mode(3)),framed(battery),framed(device)]);
  for(let i=0;i<stream.length;i+=3)receive(stream.subarray(i,i+3));
  assert.deepEqual(readings,[{mode:3},{battery:{left:83,right:90,case:null}},{model:11}]);
  for(let i=0;i<11;i++)assert.equal(parsePacket(mode(2).subarray(0,i)),undefined);
  assert.equal(parsePacket(mode(9)),undefined);
  assert.equal(parsePacket(battery.subarray(0,-1)),undefined);
  assert.equal(parsePacket(Buffer.from('0400040058001122','hex')),undefined);
  assert.deepEqual(parsePacket(Buffer.from('040004001d000100413330353500','hex')),{model:11});
  assert.equal(identify('A3047'),13);assert.equal(identify('A3454'),16);
  assert.deepEqual(modes(10,2,true),[]);
  assert.deepEqual(modes(14,3,undefined),[2,3,1]);
  assert.deepEqual(modes(11,2,true),[2,3,4,1]);
  assert.deepEqual(modes(13,2,false),[2,3,4]);
  assert.equal(failed,false);receive(Buffer.from([0xff,0xff]));assert.equal(failed,true);
});

test('Last rapid click wins and a wrong reply cannot confirm a requested mode',async()=>{
  const writes=[];
  const hw=new Pods(()=>{},{timeout:120,settle:10});
  hw.identified=true;hw.state.model=11;
  hw.transport={write:n=>writes.push(n),close(){}};
  hw.receive({mode:1});
  assert.throws(()=>hw.change(12),/unsupported/);
  hw.change(2);hw.change(3);hw.change(4);
  assert.equal(hw.state.mode,1);
  assert.deepEqual(writes,[2]);
  hw.receive({mode:2});
  await until(()=>writes.length===2);
  assert.deepEqual(writes,[2,4]);
  hw.receive({mode:4});hw.receive({mode:3});
  await until(()=>hw.state.error==='unconfirmed');
  assert.equal(hw.state.mode,3);
  hw.close();
  assert.throws(()=>hw.change(1),/offline/);
});

test('NTPods local pipes use raw device replies, never optimistic state, and stop on disconnect',async t=>{
  const id='bs-'+randomUUID().slice(0,12), sockets={}, servers=[],commands=[];
  const endpoint=key=>process.platform==='win32'?'\\\\.\\pipe\\'+id+key:path.join(os.tmpdir(),id+key);
  t.after(()=>{Object.values(sockets).forEach(s=>s.destroy());servers.forEach(s=>s.close());});
  for(const key of ['events','cmds','l2cap-rx']){
    const server=net.createServer(s=>{
      sockets[key]=s;
      if(key==='cmds'){
        let lines='';
        s.on('data',data=>{
          lines+=data;const parts=lines.split('\n');lines=parts.pop();
          commands.push(...parts.map(p=>JSON.parse(p)));
        });
      }
    });
    servers.push(server);
    server.listen(endpoint(key));
    await once(server,'listening');
  }
  const snapshots=[];
  const hw=new Pods(data=>snapshots.push(data),{timeout:800,settle:15,connect:pipe=>{
    assert.ok(pipe.startsWith('\\\\.\\pipe\\NTPods-'));
    return net.createConnection(endpoint(pipe.split('NTPods-')[1]));
  }});
  t.after(()=>hw.close());
  hw.open('',{model:18},'win32');
  await until(()=>Object.keys(sockets).length===3&&commands.length>0);
  assert.deepEqual(commands.shift(),{cmd:'get_state'});
  const sendState=extra=>sockets.events.write(JSON.stringify({event:'state',connected:true,
    dev_name:'AirPods Pro',model:'A3047',serial:'PRIVATE',allow_off:false,anc:3,...extra})+'\n');
  sendState({});
  const rx=sockets['l2cap-rx'];
  rx.write(framed(mode(3)));
  await until(()=>hw.state.status==='online');
  assert.equal(hw.state.model,13);
  assert.throws(()=>hw.change(1),/unsupported/);
  hw.change(2);
  await until(()=>commands.length===1);
  assert.deepEqual(commands.shift(),{cmd:'set_anc',mode:2});
  sendState({anc:2});
  await wait(60);
  assert.equal(hw.state.mode,3);assert.equal(hw.state.pending,2);
  rx.write(framed(mode(2)));
  await until(()=>!hw.state.pending);
  assert.equal(hw.state.mode,2);
  sendState({link_stale:true});
  await until(()=>hw.closed);
  assert.equal(snapshots.at(-1).error,'podOffline');
  assert.equal(JSON.stringify(snapshots).includes('PRIVATE'),false);
});
