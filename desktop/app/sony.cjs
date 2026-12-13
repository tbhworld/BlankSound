'use strict';
const {spawn,execFile}=require('node:child_process');
const {promisify}=require('node:util');
const exec=promisify(execFile);
const v1='96cc203e-5068-46ad-b32d-e316f5e069ba',v2='956c7b26-d49a-4ba8-b03f-b17d393cb6e2';
const win=process.platform==='win32';
function parseDevices(text){
  const found=new Map();
  for(const [,address,name] of text.matchAll(/Device ((?:[0-9A-F]{2}:){5}[0-9A-F]{2}) ([^\r\n]+)/gi)){
    const match=name.match(/(?:WH-?1000X(M[2-6]|X|-THE-COLLEXION)|MDR-?1000X)\b/i);
    if(!/^LE[_ -]/i.test(name)&&match){
      const model=match[1]?Number(match[1].slice(1))||0:1;
      found.set(address,{address,name:name.trim().slice(0,75),model});
    }
  }
  return [...found.values()];
}
async function scan(exe){
  const opts={timeout:7000,windowsHide:true};
  if(win)return parseDevices((await exec(exe,['list'],opts)).stdout);
  if(process.platform!=='linux')return [];
  const first=await exec('bluetoothctl',['devices','Paired'],opts).catch(()=>({stdout:''}));
  return parseDevices(first.stdout.includes('Device ')?first.stdout:(await exec('bluetoothctl',['paired-devices'],opts)).stdout);
}
function service(text){
  for(const block of text.toLowerCase().split(/service rec(?:ord)?handle|service rec(?:ord)? handle|service name:/)){
    const family=block.includes(v2)?2:block.includes(v1)?1:0;
    const channel=Number(block.match(/channel:\s*(\d+)/)?.[1]);
    if(family&&channel>0&&channel<=30)return {family,channel};
  }
  return null;
}
function encode(type,seq,payload=[]){
  const b=[type,seq,0,0,payload.length>>8,payload.length&255,...payload];
  b.push(b.reduce((a,x)=>(a+x)&255,0));
  const packet=[62];
  for(const x of b)if(x>=60&&x<=62)packet.push(61,x-16);else packet.push(x);
  packet.push(60);return Buffer.from(packet);
}
class Parser{
  constructor(onFrame){this.onFrame=onFrame;this.buf=null;}
  push(bytes){
    for(const x of bytes){
      if(x===62){this.buf=[];this.escape=false;continue;}
      if(!this.buf)continue;
      if(x===60){
        const b=this.buf;this.buf=null;
        if(this.escape||b.length<7||b[1]>1||b[2]||b[3]||(b[4]*256+b[5])!==b.length-7)continue;
        if(b.slice(0,-1).reduce((a,c)=>(a+c)&255,0)===b.at(-1))this.onFrame(b[0],b[1],b.slice(6,-1));
      }else if(this.buf.length>=8192)this.buf=null;
      else if(this.escape){this.escape=false;if(x<44||x>46)this.buf=null;else this.buf.push(x+16);}
      else if(x===61)this.escape=true;
      else this.buf.push(x);
    }
  }
}
function noise(p,previous){
  const s=p[1],on=p[2];
  if(s===1&&p.length>=4)return {s,mode:on?1:0,level:1,voice:false,extra:p.slice(3)};
  if(s===2 && p.length===8 && p[4]<=2&&p[6]<=1&&p[7]<=20)
    return {s,mode:!on?0:p[4]?1:2,level:p[7]||previous?.level||1,voice:!!p[6],extra:[p[3],p[5],p[4]]};
  const n=({23:7,25:9,21:8})[s];if(!n||!(p.length===n||p.length===n-1))return;
  const i=p.length===n?3:2,j=i+(s===21?3:2);
  if(p[i]>1||p[i+1]>1||p[j]>1||p[j+1]>20)return;
  return {s,mode:!p[i]?0:p[i+1]?2:1,level:p[j+1]||1,voice:!!p[j],extra:s===25?p.slice(-2):s===21?[p[i+2]]:[]};
}
function writeNoise(old,{mode,level,voice}){
  if(!old||![0,1,2].includes(mode)||!Number.isInteger(level)||level<1||level>20||typeof voice!=='boolean')throw Error('invalid');
  const {s,extra}=old,amb=mode===2?1:0,on=mode?1:0;
  if(s===1){if(amb)throw Error('unsupported');return [104,1,on,...extra];}
  if(s===2){
    const type=!on?extra[2]:amb?0:2;
    return [104,2,on?(old.mode?17:1):0,extra[0],type,extra[1],+voice,type===0?level:0];
  }
  return [104,s,1,on,amb,...(s===21?extra:[]),+voice,level,...(s===25?extra:[])];
}
class Headphones {
  constructor(exe,client,send){
    this.exe=exe;this.client=client;this.send=send;
    this.state={...client,status:'connecting',features:{}};
    this.seq=0;this.closed=false;this.jobs=Promise.resolve();
    this.parser=new Parser((...args)=>this.frame(...args));
  }
  emit(){this.send(structuredClone(this.state));}
  close(reason='offline'){
    if(this.closed)return;
    this.closed=true;clearInterval(this.timer);this.child?.kill();this.pending?.fail(Error(reason));
    this.state={status:reason};this.emit();
  }
  async open(channel=0){
    this.emit();
    let family=this.client.model>=5||!this.client.model?2:1;
    if(!win&&!channel){
      const data=await exec('sdptool',['browse',this.client.address],{timeout:10000}).catch(()=>{throw Error('service');});
      const match=service(data.stdout);if(!match)throw Error('service');
      family=match.family;channel=match.channel;
    }
    if(this.closed)return;
    this.legacy=family===1;
    await new Promise((ok,fail)=>{
      const p=this.child=spawn(this.exe,[this.client.address,String(family),String(channel)],{windowsHide:true});
      const t=setTimeout(()=>{fail(Error('timeout'));this.close('error');},14000);
      p.stderr.once('data',()=>{clearTimeout(t);ok();});
      p.stdout.on('data',data=>this.parser.push(data));
      const lost=()=>{clearTimeout(t);fail(Error('disconnected'));this.close('error');};
      p.once('exit',lost);p.once('error',lost);p.stdin.on('error',lost);
    });
    const version=await this.request([0,0]);
    if(version.length<(this.legacy?4:8)||(!this.legacy&&version[6]!==0))throw Error('version');
    const f=await this.request([6,0]);
    if(!f[2]||f.length!==3+f[2]*(this.legacy?1:2))throw Error('capabilities');
    const caps=f.slice(3).filter((_,i)=>this.legacy||!(i%2)),has=n=>caps.includes(n);
    this.ns=this.legacy?(has(98)?2:has(97)?1:0):(has(109)?25:has(107)?23:has(104)?21:0);
    this.es=this.legacy?(has(81)?1:3):has(87)&&[0,6].includes(this.client.model)?4:0;
    this.bat=this.legacy?[16,0]:[34,has(40)&&!has(32)?8:0];
    const reads=[this.bat];
    if(this.ns){
      if(this.ns===2)reads.push([96,2]);
      reads.push([102,this.ns]);
    }
    if(this.legacy?has(81)||has(83):has(80)||has(87)||this.client.model===5)
      reads.push([82,this.es],[86,this.es]);
    if(has(this.legacy?19:18))reads.push(this.legacy?[24,0]:[18,2]);
    this.flags={};
    for(const [name,cap,op,sel] of (this.legacy?
      [['dsee',226,230,2],['pause',243,246,3],['chat',245,246,5]]:
      [['dsee',226,230,1],['pause',241,246,1],['chat',252,246,12]])){
      if(has(cap)){this.flags[name]=[op,sel];reads.push([op,sel]);}
    }
    for(const r of reads)await this.request(r,true);
    if(!this.legacy&&[0,6].includes(this.state.model)&&!this.state.bands&&(has(80)||has(87))){
      this.es=this.es===4?0:4;await this.request([86,this.es],true);
    }
    if(!this.state.noise&&!this.state.bands&&this.state.battery==null&&!Object.keys(this.state.features).length)throw Error('unsupported');
    this.state.status='online';this.emit();
    this.timer=setInterval(()=>{if(!this.pending&&!this.closed)this.run(async()=>this.request(this.bat,true)).catch(()=>{});},45000);
    this.timer.unref();
  }
  frame(type,seq,p){
    if(this.closed)return;
    const job=this.pending;
    if(type===1){
      if(job&&seq===1-this.seq&&!job.ack){job.ack=true;this.seq=seq;job.finish();}
      return;
    }
    this.child.stdin.write(encode(1,1-seq));
    if(type!==12||p.length<2)return;
    const [op,s,v]=p,st=this.state;
    if(this.bat&&[this.bat[0]+1,this.bat[0]+3].includes(op)&&p.length>=4&&s===this.bat[1]&&v<=100){
      st.battery=v;st.charging=p[3]===1;
    }
    if(op===97&&s===2&&p.length>=6+2*p[5]){
      st.max=1;st.voiceSupported=false;
      for(let j=6;j<6+2*p[5];j+=2){
        if(p[j]===1)st.voiceSupported=true;
        if(p[4]===1)st.max=Math.min(20,Math.max(st.max,p[j+1]));
      }
    }
    if([103,105].includes(op)&&s===this.ns)st.noise=noise(p,st.noise)||st.noise;
    if([83,85].includes(op)&&this.es===s)st.eqBlocked=v!==0;
    if([87,89].includes(op)&&s===this.es&&p.length===4+p[3]){
      const size=[0,6].includes(st.model)?10:6,center=size===10?6:10;
      if((!p[3]||p[3]===size)&&p.slice(4).every(n=>n<=center*2)){
        st.preset=v;st.bands=p[3]?p.slice(4).map(n=>n-center):Array(size).fill(0);
      }
    }
    if((this.legacy?[25,27]:[19,21]).includes(op))st.codec=({1:'SBC',2:'AAC',16:'LDAC',32:'aptX',33:'aptX HD',48:'LC3'})[v];
    for(const [name,[cmd,sel]] of Object.entries(this.flags||{}))if((op===cmd+1||op===cmd+3)&&s===sel){
      if(this.legacy && p.length>=4 && p[3]<=1)st.features[name]=!!p[3];
      else if(!this.legacy && v<=1)st.features[name]=name==='dsee'?!!v:!v;
    }
    if(st.status==='online')this.emit();
    if(job&&job.expected===op&&s===job.sel){job.reply=p;job.finish();}
  }
  request(bytes,optional=false,write=false){
    if(this.closed||this.pending)return Promise.reject(Error('offline'));
    return new Promise((resolve,reject)=>{
      const done=(err,reply)=>{clearTimeout(timer);this.pending=null;err?reject(err):resolve(reply);};
      const job=this.pending={sel:bytes[1],expected:write?-1:bytes[0]+1,ack:false,
        fail:err=>done(err),finish:()=>{if(job.ack&&(write||job.reply))done(null,job.reply);}};
      const timer=setTimeout(()=>{
        if(!job.ack){this.close('error');return;}
        if(optional)done(null,[]);else done(Error('timeout'));
      },2100);
      this.child.stdin.write(encode(12,this.seq,bytes));
    });
  }
  run(fn){
    const p=this.jobs.then(()=>{if(this.closed||this.state.status!=='online')throw Error('offline');return fn();});
    this.jobs=p.catch(()=>{});return p;
  }
  change(action){
    return this.run(async()=>{
      let bytes,read,confirm;
      const st=this.state;
      if(action.type==='noise'){
        if(action.level>(st.max||20))throw Error('invalid');
        bytes=writeNoise(st.noise,action);read=[102,this.ns];
        confirm=reply=>{
          const actual=noise(reply);
          return actual?.mode===action.mode&&(action.mode!==2||(actual.level===action.level&&actual.voice===action.voice));
        };
      }else if(action.type==='eq'){
        const bands=action.bands,center=st.bands?.length===10?6:10;
        if(!st.bands||st.eqBlocked||!Array.isArray(bands)||bands.length!==st.bands.length||bands.some(n=>!Number.isInteger(n)||Math.abs(n)>center))throw Error('invalid');
        read=[86,this.es];
        if(this.legacy&&st.preset!==160){
          await this.request([88,this.es,160,0],false,true);
          await this.request(read);if(st.preset!==160)throw Error('unconfirmed');
        }
        bytes=[88,this.es,this.legacy?255:160,bands.length,...bands.map(x=>x+center)];
        confirm=reply=>reply.length===bands.length+4&&(this.legacy||reply[2]===160)&&reply[3]===bands.length&&
          bands.every((n,i)=>n+center===reply[i+4]);
      }else if(action.type==='flag'&&Object.hasOwn(st.features,action.name)&&typeof action.on==='boolean'){
        read=this.flags[action.name];const [op,s]=read,v=+action.on;
        bytes=this.legacy?[op+2,s,action.name==='chat'?1:0,v]:action.name==='dsee'?[232,1,v]:[248,s,1-v,...(s===12?[1]:[])];
        confirm=reply=>this.legacy?reply.length===4&&reply[3]===v:reply.length>=3&&reply[2]===(action.name==='dsee'?v:1-v);
      }else throw Error('unsupported');
      await this.request(bytes,false,true);
      await new Promise(r=>setTimeout(r,175));
      if(!confirm(await this.request(read))){
        await new Promise(r=>setTimeout(r,450));
        if(!confirm(await this.request(read)))throw Error('unconfirmed');
      }
    });
  }
}
module.exports={parseDevices,scan,service,Parser,encode,noise,writeNoise,Headphones};
