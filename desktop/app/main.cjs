const {app,BrowserWindow,dialog,ipcMain,Menu,session}=require('electron');
const {spawn,execFile}=require('node:child_process');
const exec=require('node:util').promisify(execFile);
const path=require('node:path'),fs=require('node:fs'),readline=require('node:readline');
const {pathToFileURL}=require('node:url');
const {Headphones,scan}=require('./sony.cjs');
const {Pods,pairedPods}=require('./pods.cjs');
let pods, podList=[];
const {num,commands}=require('./mixer.cjs');
const win=process.platform==='win32';
const bin=name=>path.join(__dirname,'bin',name+(win?'.exe':''));
const checkUpdate=require('./updates.cjs').updater({app,dialog,executable:bin('update'),getWindow:()=>window});
const start=pathToFileURL(path.join(__dirname,'index.html')).href;
const qa=!app.isPackaged&&!!process.env.BLANK_QA;
if(qa)app.setPath('userData',process.env.BLANK_QA);
let failed=false;
let window,audio,link,clients=[],devices=[],selected,virtualID,mode='stopped',closing=false;
const send=data=>{if(window&&!window.isDestroyed())window.webContents.send('state',data);};
const write=line=>{if(audio?.stdin.writable)audio.stdin.write(line+'\n');};
function boot(){
  audio=spawn(bin('audio'),[],{windowsHide:true,stdio:['pipe','pipe','ignore']});
  audio.stdin.on('error',()=>{});
  audio.once('error',()=>{failed=true;send({error:'engine'});});
  audio.once('exit',()=>{failed=true;mode='stopped';send({mode,error:'engine'});});
  readline.createInterface({input:audio.stdout}).on('line',line=>{
    const [tag,a,b,c,...tail]=line.split(' ');
    if(tag==='begin')devices=[];
    else if(tag==='out'||tag==='in')devices.push({id:+a,default:b==='1',name:Buffer.from(c,'hex').toString('utf8'),type:tag});
    else if(tag==='listed')send({devices});
    else if(tag==='meter')send({meter:[a,b,c,...tail].map(Number)});
    else if(tag==='active'){mode=+a?'playing':'stream';send({mode,length:+b});}
    else if(tag==='paused'){mode=+a?'paused':'playing';send({mode});}
    else if(tag==='ended'||tag==='stopped'){mode='stopped';send({mode});}
    else if(tag==='error'){if(a!=='decode'||mode==='starting')mode='stopped';send({mode,error:a});}
    else if(tag==='reference'||tag==='ir')send({profile:tag});
  });
  setInterval(()=>{if(mode==='playing'||mode==='stream')write('meter');},55).unref();
}
async function handle(command,v){
  if(failed&&['play','stream','list','mix'].includes(command))throw Error('engine');
  switch(command){
    case 'check-update':return checkUpdate(v?.manual===true,v?.language);
    case 'product':
      if (typeof v!=='string'||!/^(MDR-1000X|WH-1000X(M[2-6]|X)|AirPods( [1-5]| 4 ANC| Pro( [23])?| Max( 2)?)?|Universal)$/.test(v)) throw Error('invalid');
      return JSON.parse(await fs.promises.readFile(path.join(__dirname,'Models',v+'.json'),'utf8'));
    case 'init':
      write('list');return {version:require('./package.json').displayVersion,os:process.platform,locale:app.getLocale(),catalog:require('./catalog.json'),qa,mode,devices};
    case 'list':if(mode==='stopped')write('list');break;
    case 'mix':write(commands(v,link?.state?.status==='online'&&link.state.preset&&!link.state.eqBlocked?link.state.bands:[]));break;
    case 'file':case 'ir':case 'reference':{
      const answer=await dialog.showOpenDialog(window,{properties:['openFile'],filters:[{name:'Audio',extensions:['wav','mp3','flac']}]});
      if(answer.canceled)return;
      const file=answer.filePaths[0];
      if(!file||/[\r\n]/.test(file)||!file.match(/\.(wav|mp3|flac)$/i)||!fs.statSync(file).isFile())throw Error('decode');
      if(command==='file'){if(mode!=='stopped')write('stop');mode='stopped';selected=file;}
      else write(command+' '+file);
      return path.basename(file);
    }
    case 'play':
      if(mode!=='stopped'||!num(v,0,255)||!selected)throw Error('device');
      mode='starting';write('play '+v+' '+selected);break;
    case 'stream':
      if(mode!=='stopped'||!num(v.out,0,255)||!num(v.input,0,255))throw Error('device');
      mode='starting';write('stream '+v.out+' '+v.input);break;
    case 'pause':write('pause '+(v?1:0));break;
    case 'seek':if(Number.isFinite(v)&&v>=0)write('seek '+v);break;
    case 'stop':write('stop');break;
    case 'sink':
      if(process.platform!=='linux'||mode!=='stopped')throw Error('pulse');
      if(!virtualID){
        const {stdout}=await exec('pactl',['load-module','module-null-sink','sink_name=blanksound_studio','sink_properties=device.description=BlankSound','rate=48000','channels=2'],{timeout:5000});
        if(!/^\d+$/.test(stdout.trim()))throw Error('pulse');
        virtualID=stdout.trim();
      }
      write('list');break;
    case 'pods-scan':
      if(process.platform!=='linux')throw Error('unsupported');
      podList=[];
      try{podList=await pairedPods();}catch{throw Error('scan');}
      return podList.map(({name})=>name);
    case 'pods-open':{
      const client=win?{name:'AirPods'}:podList[v?.index];
      if(!client||!num(v?.model,7,18)||(!win&&!num(v.index,0,podList.length-1)))throw Error('device');
      if(link?.state.status==='online'||link?.state.status==='connecting')throw Error('unsupported');
      pods?.close();
      const session=pods=new Pods(state=>{if(pods===session)send({pods:state});});
      session.open(bin('pods'),{...client,model:v.model});
      break;
    }
    case 'pods-close':pods?.close();pods=null;break;
    case 'pods-mode':
      if(!pods)throw Error('offline');
      pods.change(v);break;
    case 'scan':clients=await scan(bin('control'));return clients;
    case 'connect':{
      const client=clients.find(c=>c.address===v.address);
      if(!client||!num(v.channel,0,30))throw Error('device');
      pods?.close();pods=null;
      link?.close();const hw=link=new Headphones(bin('control'),client,sony=>send({sony}));
      try{await hw.open(v.channel);}catch(e){hw.close('error');throw e;}
      break;
    }
    case 'disconnect':link?.close();link=null;break;
    case 'change':if(!link)throw Error('offline');await link.change(v);break;
    case 'licenses':return fs.readFileSync(path.join(__dirname,'Notices.txt'),'utf8');
    case 'qa':
      if(qa&&/^[a-z0-9-]+$/.test(v)){
        const pic=await window.webContents.capturePage();
        fs.writeFileSync(path.join(process.env.BLANK_QA,v+'.png'),pic.toPNG());
      }
      break;
    case 'done':if(qa)app.quit();break;
    default:throw Error('invalid');
  }
}
ipcMain.handle('blank',async(event,cmd,value)=>{
  if(event.senderFrame?.url!==start||event.sender!==window.webContents)throw Error('origin');
  try{return {data:await handle(cmd,value)};}
  catch(e){return {error:['engine','invalid','timeout','scan','service','unconfirmed','unsupported','offline','decode','device','pulse'].includes(e.message)?e.message:cmd==='sink'?'pulse':cmd==='scan'?'scan':'connect'};}
});
if(!app.requestSingleInstanceLock())app.quit();
else{
  app.on('second-instance',()=>{window?.restore();window?.focus();});
  app.whenReady().then(()=>{
    Menu.setApplicationMenu(null);
    session.defaultSession.setPermissionRequestHandler((wc,p,cb)=>cb(false));
    window=new BrowserWindow({title:'BlankSound',width:1120,height:770,minWidth:970,minHeight:705,useContentSize:true,
      show:!qa,backgroundColor:'#F7F8FC',icon:path.join(__dirname,'icon.png'),
      webPreferences:{sandbox:true,contextIsolation:true,nodeIntegration:false,preload:path.join(__dirname,'preload.cjs')}});
    window.webContents.setWindowOpenHandler(()=>({action:'deny'}));
    window.webContents.on('will-navigate',e=>e.preventDefault());
    window.webContents.on('before-input-event',(event,key)=>{if(key.key==='F5'||(key.control&&key.key==='r'))event.preventDefault();});
    window.webContents.on('render-process-gone',()=>app.quit());
    boot();window.loadURL(start);
  });
  app.on('window-all-closed',()=>app.quit());
  app.on('before-quit',e=>{
    if(closing)return;
    closing=true;link?.close();pods?.close();audio?.stdin.end('quit\n');
    if(virtualID){
      e.preventDefault();exec('pactl',['unload-module',virtualID],{timeout:2500}).catch(()=>{}).finally(()=>app.quit());
    }
  });
}
