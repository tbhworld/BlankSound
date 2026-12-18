'use strict';
const {execFile,spawn}=require('node:child_process');
const net=require('node:net');
const exec=require('node:util').promisify(execFile);

// Indices match the Studio profile picker. Do not select an arbitrary Pro
// generation based on the Bluetooth nickname.
const generations=[
  [7,[1523,1722]],[8,[2031,2032]],[9,[2564,2565]],[10,[3050,3053,3054]],
  [11,[3055,3056,3057]],[12,[2083,2084]],[13,[2698,2699,2931,3047,3048,3049]],
  [14,[2096,3184]],[15,[3063,3064,3065]],[16,[3454]],[17,[3439,3440,3441,3531,3532,3533]]
];
function identify(value){
  const n=String(value).trim().match(/^A(\d{4})$/i);
  return n?generations.find(([,numbers])=>numbers.includes(+n[1]))?.[0]:undefined;
}
const isMode=value=>Number.isInteger(value)&&value>=1&&value<=4;
function modes(model,current,allowOff){
  if(!isMode(current)||[7,8,9,10].includes(model))return [];
  const result=[2,3];
  if([11,13,15,16,17].includes(model)||current===4)result.push(4);
  if(current===1||allowOff===true||(allowOff==null&&[11,12,14].includes(model)))result.push(1);
  return result;
}
const addr=/^(?:[0-9A-F]{2}:){5}[0-9A-F]{2}$/i;
const safeName=value=>String(value||'AirPods').replace(/[\x00-\x1f\x7f]/g,' ').slice(0,76);
async function pairedPods(run=exec){
  const ctl=async args=>(await run('bluetoothctl',args,{timeout:4500,maxBuffer:131072,env:{...process.env,LC_ALL:'C'}})).stdout;
  const result=await ctl(['devices','Connected']).catch(()=> '');
  const list=/^Device /m.test(result)?result:await ctl(['devices']);
  const rows=list.split(/\r?\n/).map(line=>line.match(/^Device (\S+) (.+)$/i)).filter(row=>row&&addr.test(row[1]));
  const found=await Promise.all(rows.slice(0,32).map(async ([,address,name])=>{
    const info=await ctl(['info',address]).catch(()=> '');
    if(!/^\s*Paired: yes\s*$/im.test(info)||!/^\s*Connected: yes\s*$/im.test(info))return;
    if(!/airpods/i.test(name)&&!/74ec2172-0bad-4d01-8f77-997b2be0722a/i.test(info))return;
    return {address,name:safeName(name)};
  }));
  return found.filter(Boolean);
}

// The Linux helper and NTPods L2CAP receive pipe both prefix each complete
// packet with its little-endian length. Never expose raw traffic to the UI.
function framing(accept,failed){
  let rest=Buffer.alloc(0);
  return data=>{
    rest=Buffer.concat([rest,data]);
    while(rest.length>=2){
      const size=rest.readUInt16LE(0);
      if(!size||size>16384){rest=Buffer.alloc(0);failed();return;}
      if(rest.length<size+2)break;
      const frame=rest.subarray(2,2+size);
      rest=rest.subarray(2+size);
      accept(frame);
    }
    if(!rest.length)rest=Buffer.alloc(0);
  };
}
function parsePacket(p){
  if(p.length<6||p.readUInt32LE(0)!==0x00040004||p[5]!==0)return;
  if(p[4]===9&&p.length>=11){
    if(p[6]===13&&isMode(p[7]))return {mode:p[7]};
    if(p[6]===0x34&&[1,2].includes(p[7]))return {allowOff:p[7]===1};
  }
  if(p[4]===0x1d){
    const fields=p.subarray(6,270).toString('utf8').split('\0').filter(Boolean);
    // Some firmware prefixes the name with binary flags, or omits it.
    const model=fields.slice(0,3).map(identify).find(Boolean);
    if(model)return {model};
  }
  if(p[4]===4&&p[6]>=1&&p[6]<=4&&p.length>=7+5*p[6]){
    const battery={};
    for(let i=7;i<7+p[6]*5;i+=5){
      const key=({1:'headphone',2:'right',4:'left',8:'case'})[p[i]];
      if(key)battery[key]=p[i+2]<=100&&p[i+3]!==4?p[i+2]:null;
    }
    if(Object.keys(battery).length)return {battery};
  }
}

function linuxTransport(exe,client,packet,fail){
  const child=spawn(exe,[client.address],{stdio:['pipe','pipe','ignore']});
  child.stdout.on('data',framing(packet,fail));
  child.on('error',fail);child.stdin.on('error',fail);child.stdout.on('error',fail);
  child.on('exit',()=>fail('podChannel'));
  return {write:mode=>child.stdin.write(Buffer.from([mode])),close:()=>child.kill()};
}

// NTPods runs locally and owns its Bluetooth channel. Its normal State.anc
// response is optimistic, so listen for actual mode reports on the RX pipe.
// Do not install drivers, start a service, or use the raw transmit pipe.
function windowsTransport(packet,metadata,fail,connect=path=>net.createConnection(path)){
  const sockets=[];
  const open=suffix=>{
    const socket=connect('\\\\.\\pipe\\NTPods-'+suffix);
    sockets.push(socket);
    socket.on('error',()=>fail('podService'));
    socket.on('close',()=>fail('podService'));
    return socket;
  };
  const commands=open('cmds'),events=open('events'),rx=open('l2cap-rx');
  const request=obj=>commands.write(JSON.stringify(obj)+'\n');
  events.setEncoding('utf8');
  let line='',device;
  events.on('data',text=>{
    line+=text;
    if(line.length>131072){fail('podService');return;}
    let i;
    while((i=line.indexOf('\n'))>=0){
      const msg=line.slice(0,i);line=line.slice(i+1);
      let state;
      try{state=JSON.parse(msg);}catch{fail('podService');return;}
      if(state?.event!=='state')continue;
      if(state.connected!==true||state.link_stale===true){fail('podOffline');return;}
      if(state.dev_name){
        const name=safeName(state.dev_name);
        if(device&&device!==name){fail('podOffline');return;}
        device=name;
      }
      const model=identify(state.model),details={name:device||'AirPods'};
      if(model)details.model=model;
      if(typeof state.allow_off==='boolean')details.allowOff=state.allow_off;
      metadata(details);
    }
  });
  events.once('connect',()=>request({cmd:'get_state'}));
  rx.on('data',framing(packet,()=>fail('podService')));
  return {write:mode=>request({cmd:'set_anc',mode}),close:()=>sockets.forEach(s=>s.destroy())};
}

class Pods {
  constructor(emit,{timeout=3000,settle=320,connect}={}){
    this.connect=connect;
    this.emit=emit;this.timeout=timeout;this.settle=settle;
    this.state={status:'connecting',battery:{},modes:[]};
  }
  publish(){
    if(this.closed)return;
    const s=this.state;
    s.modes=modes(s.model,s.mode,s.allowOff);
    this.emit({...s,battery:{...s.battery}});
  }
  open(exe,client,platform=process.platform){
    if(platform==='linux'&&!addr.test(client?.address))throw Error('device');
    if(!['linux','win32'].includes(platform))throw Error('unsupported');
    this.state.name=client?.name||'AirPods';
    this.state.model=client?.model;
    this.identified=platform==='linux';
    this.publish();
    this.timer=setTimeout(()=>this.close(platform==='linux'?'podChannel':'podService'),9000);
    const fail=reason=>this.close(typeof reason==='string'?reason:'podChannel');
    const onPacket=p=>{const data=parsePacket(p);if(data)this.receive(data);};
    try{
      this.transport=platform==='linux'?linuxTransport(exe,client,onPacket,fail):
        windowsTransport(onPacket,info=>{this.identified=true;this.receive(info);},fail,this.connect);
    }catch{this.close(platform==='linux'?'podChannel':'podService');}
  }
  receive(update){
    if(this.closed)return;
    const s=this.state;
    const {battery,...fields}=update;
    const changed=Object.entries(fields).some(([k,v])=>s[k]!==v)||Object.entries(battery||{}).some(([k,v])=>s.battery[k]!==v);
    Object.assign(s,fields);
    if(battery)Object.assign(s.battery,battery);
    if(update.mode===1&&s.allowOff==null)s.allowOff=true;
    if(this.identified&&s.status!=='online'&&(s.mode||Object.keys(s.battery).length)){
      clearTimeout(this.timer);
      s.status='online';
      this.publish();
    }else if(changed)this.publish();
    if(update.mode&&s.pending){
      clearTimeout(this.stable);
      if(update.mode===s.pending)this.stable=setTimeout(()=>this.finish(true),this.settle);
    }else if(update.mode&&s.error){delete s.error;this.publish();}
  }
  change(mode){
    const s=this.state;
    if(this.closed||s.status!=='online')throw Error('offline');
    if(!isMode(mode)||!s.modes.includes(mode))throw Error('unsupported');
    if(s.pending){this.queued=mode;return;}
    if(s.mode===mode)return;
    delete s.error;
    s.pending=mode;
    this.deadline=setTimeout(()=>this.finish(false),this.timeout);
    this.publish();
    try{this.transport.write(mode);}catch{this.close('podChannel');}
  }
  finish(ok){
    clearTimeout(this.deadline);clearTimeout(this.stable);
    if(this.closed||!this.state.pending)return;
    delete this.state.pending;
    if(!ok)this.state.error='unconfirmed';
    const next=this.queued;this.queued=null;
    this.publish();
    if(next&&this.state.modes.includes(next))this.change(next);
  }
  close(reason){
    if(this.closed)return;
    this.closed=true;
    clearTimeout(this.timer);clearTimeout(this.stable);clearTimeout(this.deadline);
    this.transport?.close();
    this.emit({status:reason?'error':'offline',error:reason,battery:{},modes:[]});
  }
}
module.exports={Pods,pairedPods,framing,parsePacket,modes,windowsTransport,identify};
