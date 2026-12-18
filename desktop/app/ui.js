'use strict';
const $=s=>document.querySelector(s),esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const t=(en,ru)=>lang==='ru'?ru:en;
const models=['WH-1000XX','MDR-1000X',...[2,3,4,5,6].map(i=>'WH-1000XM'+i),
  'AirPods 1','AirPods 2','AirPods 3','AirPods 4','AirPods 4 ANC','AirPods Pro','AirPods Pro 2','AirPods Max',
  'AirPods Pro 3','AirPods Max 2','AirPods 5','AirPods','Universal'];
const hasCorrection=()=>model>=1&&model<=14;
const labelFor=i=>i===19?t('Other headphones','Другие наушники'):models[i];
const hints='Balance & detail|Deeper lows|Wide soundstage|Upfront voices|Speech & effects|Model correction|Natural tone|Rhythm & attack|Quiet listening|Dark bass|Bright detail|Silky mids|After hours|Analog warmth|Light correction|Gentle highs|Rich & warm|For work|Fast phonk|Deep techno|Sub bass|Hip-hop kicks|Synthwave|Fast attack|Electric guitars|Dance grooves|Background beats|Large venue|Live strings|Epic scale|Near the stage|Intimate jazz|String quartet|Movie dialogue|Gaming & space|Symphony hall'.split('|');
const bands=['31','63','125','250','500','1k','2k','4k','8k','16k'];
let version,checking=false,lang='en',os,catalog,tab=0,sub=0,group=0,bank=0,banks,ears,original=false,sync=false,direct=true,model=5;
let pods={status:'offline'},podList=[],podBusy=false,podScanned=false;
const podProfile=()=>model>=7&&model<=18;
const podOnline=()=>pods.status==='online';
let sony={status:'offline'},clients=[],draft,scanned=false,busy=false,channel=0;
let devices=[],out=-1,input=-1,mode='stopped',file='',duration=0,meter,toastTimer,live=false;
const presets=i=>({index:i,mix:structuredClone(catalog[i].mix),edited:false});
const active=()=>mode!=='stopped',current=()=>banks[bank],online=()=>sony.status==='online';
function say(msg){
  clearTimeout(toastTimer);$('#toast').textContent=msg;$('#toast').hidden=false;
  toastTimer=setTimeout(()=>$('#toast').hidden=true,4200);
}
function report(code){
  const messages={
    scan:t('Check Bluetooth and the BlueZ tools.','Проверьте Bluetooth и утилиты BlueZ.'),
    connect:t('Connection failed. Close other Sony control apps and try again.','Подключиться не удалось. Закройте другие приложения для Sony и повторите.'),
    service:t('Sony service not found. Check sdptool or specify the RFCOMM channel.','Сервис Sony не найден. Проверьте sdptool или задайте канал RFCOMM.'),
    timeout:t('The headphones did not respond.','Наушники не ответили.'),
    offline:t('Headphones disconnected.','Наушники отключены.'),
    unconfirmed:t('The headphones did not confirm the change.','Наушники не подтвердили изменение.'),
    invalid:t('Invalid setting.','Неверное значение.'),
    engine:t('Audio engine unavailable. Restart BlankSound.','Движок недоступен. Перезапустите BlankSound.'),
    device:t('Could not open this device. Refresh the list and check the output.','Не удалось открыть устройство. Обновите список и проверьте выход.'),
    loop:t('Select physical headphones as the output.','Выберите физические наушники для вывода.'),
    decode:t('Cannot read this audio file. Try a WAV, FLAC or MP3.','Не удалось прочитать файл. Попробуйте WAV, FLAC или MP3.'),
    pulse:t('Check pactl and the PulseAudio or PipeWire server.','Проверьте pactl и сервер PulseAudio или PipeWire.')
  };
  say(messages[code]||t('This feature is unavailable.','Эта функция недоступна.'));
}
async function call(cmd,v){
  const r=await window.blank.call(cmd,v);
  if(r.error){report(r.error);throw Error(r.error);}
  return r.data;
}
// The selected output may be renamed or identify only the product family.
function outputModel(name){
  const n=name.toLowerCase();
  if(!n.includes('airpods'))return;
  if(/airpods\s*4.*\banc\b/.test(n))return 11;
  const match=[16,14,15,13,12,17,10,9,8,7].find(i=>n.includes(models[i].toLowerCase()));
  return match??18;
}
function chooseModel(next){
  if(model===next||active()||!Number.isInteger(next)||!models[next])return;
  localStorage['banks.'+model]=JSON.stringify({banks,bank});
  model=next; original=false; bank=0; banks=[presets(0),presets(1)];
  try {
    const saved=JSON.parse(localStorage['banks.'+model]);
    if([0,1].includes(saved.bank)&&Array.isArray(saved.banks)&&saved.banks.length===2&&saved.banks.every(b=>
        catalog[b.index]&&b.mix?.eq?.length===10&&b.mix?.controls?.length===8&&b.mix?.signature?.length===13&&Array.isArray(b.mix?.pro?.filters))){
      banks=saved.banks; bank=saved.bank;
      for(const b of banks)b.mix.signature[11]=b.mix.signature[12]=0;
    }
  }catch{}
  group=Math.floor(current().index/9);
}
function followOutput(){
  if(online()||active()||podOnline()||pods.status==='connecting')return;
  const name=devices.find(d=>d.id===out&&d.type==='out')?.name;
  if(!name)return;
  const saved=localStorage['profile.'+name];
  const namedSony=models.slice(0,7).findIndex(s=>name.toUpperCase().includes(s));
  const next=saved!==undefined?+saved:outputModel(name)??(namedSony>=0?namedSony:19);
  if(next!==undefined&&next!==model){chooseModel(next);apply();}
}
function apply(){
  localStorage.studio=JSON.stringify({banks,bank,model,ears,direct});
  call('mix',{mix:current().mix,model,ears,original,sync,direct}).catch(()=>{});
}
function btn(action,label,cls='',disabled=false){
  return '<button data-action="'+action+'" class="'+cls+'" '+(disabled?'disabled':'')+'>'+label+'</button>';
}
const tabs=(action,labels,which)=>'<div class="tabs">'+labels.map((n,i)=>btn(action+' '+i,n,i===which?'active':'')).join('')+'</div>';
function select(key,entries,selected,disabled=false){
  return '<select aria-label="'+key+'" data-select="'+key+'" '+(disabled?'disabled':'')+'>'+entries.map(([v,n])=>'<option value="'+v+'" '+(selected===v?'selected':'')+'>'+esc(n)+'</option>').join('')+'</select>';
}
const box=(key,title,on)=>'<label class="row">'+
  '<input type="checkbox" data-check="'+key+'" '+(on?'checked':'')+'>'+title+'</label>';
function range(path,title,value,min=0,max=100,unit='%',track=false){
  const input='<input type="range" min="'+min+'" max="'+max+'" value="'+value+'" data-path="'+path+'" data-unit="'+unit+'">';
  const read='<span class="val">'+value+unit+'</span>';
  return track?'<label class="track"><span>'+title+'</span>'+input+read+'</label>':
    '<label class="knob"><span class="spread">'+title+read+'</span>'+input+'</label>';
}
const clock=v=>Math.floor(v/60)+':'+String(Math.floor(v%60)).padStart(2,'0');
function side(){
  const connected=online()||podOnline(),playing=mode==='playing',stream=mode==='stream';
  const status=connected?t('Connected','Подключены'):sony.status==='connecting'?t('Connecting…','Подключение…'):t('Offline','Отключены');
  const device=online()?sony.model:podOnline()?pods.model:model;
  const product=models[device];
  window.headphonePreview?.select(product,lang);
  $('#side').innerHTML=`
    <div class="device">${labelFor(device)}</div>
    <div class="status"><i class="dot ${connected?'on':''}"></i>${model>6&&!connected?t('Studio profile','Профиль Студии'):status}
      ${online()&&sony.codec?'<span class="badge">'+esc(sony.codec)+'</span>':''}
      ${online()&&sony.battery!=null?(sony.charging?'ϟ ':'')+sony.battery+'%':''}</div>
    ${btn('tab 1',connected?t('Controls','Управление'):model>6?t('Choose model','Выбрать модель'):t('Connect headphones','Подключить наушники'),'link')}
    <div class="flex"></div>
    <div class="mini">
      <p>${stream?t('Live audio','Звук приложений'):esc(file||t('Local player','Локальный плеер'))}</p>
      ${duration>0?`<div class="row"><input aria-label="Seek" id="seek" type="range" min="0" max="${Math.max(0,duration-.05)}" step=".05" value="${meter?.[0]||0}"><small id="time">${clock(meter?.[0]||0)}</small></div>`:''}
      <div class="row">${!stream?btn('file',file?t('Open','Открыть'):t('Open file','Открыть файл'),file?'':'primary'):''}
      ${!stream&&file?btn('play',playing?'Ⅱ':'▶','primary'):''}
      ${active()?btn('stop','■'):btn('tab 2',t('Audio','Аудио'))}</div>
    </div>`;
}
function curve(path,labels,values,limit){
  return '<div>'+values.map((v,i)=>range(path+'.'+i,labels[i],v,-limit,limit,'',true)).join('')+'</div>';
}
function presetsView(){
  const b=current();
  return `<div class="spread">${tabs('group',t(['Essentials','Tone','Beats','Space'],['Основа','Тембр','Ритм','Сцена']),group)}
    <small>36 ${t('presets','пресетов')}</small></div>
    <div class="grid">${catalog.slice(group*9,group*9+9).map((p,j)=>{
      const i=group*9+j;
      return btn('preset '+i,'<i class="cover" style="--h:'+((215+i*61)%360)+'"></i><span><b>'+esc(p.name)+'</b><small>'+esc(t(hints[i],p.ru))+'</small></span>','card'+(i===b.index?' active':''));
    }).join('')}</div>
    <section><div class="spread"><h2>${t('Quick mix','Быстрая настройка')}</h2>${btn('sub 2',t('All effects','Все эффекты'),'link')}</div>
    <div class="grid two">${controls(0,4)}</div></section>`;
}
function controls(start,end){
  return t(['AutoEQ','Bass','Stereo width','Clarity','Dynamic EQ','Crossfeed','Loudness','Limiter margin'],
    ['AutoEQ','Бас','Ширина стерео','Чёткость','Динамический EQ','Кроссфид','Тонкомпенсация','Запас лимитера'])
    .map((name,i)=>i===0&&!hasCorrection()?'<label class="knob">AutoEQ · '+t('No measurement','Нет измерений')+'</label>':range('controls.'+i,name,current().mix.controls[i],i===2?60:i===7?1:0,i===2?150:i===7?6:100,i===7?' dB':'%')).slice(start,end).join('');
}
function equalizer(){
  const m=current().mix;
  return `<section><div class="spread"><h2>${t('Graphic EQ','Графический EQ')} · dB</h2>${btn('flat',t('Reset EQ','Сбросить EQ'))}</div>
    ${curve('eq',bands,m.eq,12)}
     ${model>6?'':box('direct',t('Direct EQ · keep graphic bands independent of Sony compensation','Прямой EQ · не ослаблять полосы компенсацией Sony'),direct)}
    ${model>6?'':box('sync',t('Compensate for Sony EQ','Учитывать эквалайзер Sony'),sync)}</section>
    <section><div class="spread"><h2>${t('Parametric EQ','Параметрический EQ')} · ${m.pro.filters.length}/20</h2>
      ${btn('add',t('+ Add filter','+ Фильтр'),'link',m.pro.filters.length>=20)}</div>
      ${m.pro.filters.map((f,i)=>{
        const id='pro.filters.'+i+'.';
        const field=(k,a,z,d=1)=>'<label>'+k+' <input style="width:90px" type="number" min="'+a+'" max="'+z+'" step="'+1/d+'" data-number="'+id+k+'" data-factor="'+d+'" value="'+(f[k]/d)+'"></label>';
        return `<hr><div class="row">${box(id+'enabled','#'+(i+1),f.enabled)}
          ${select(id+'kind',t(['Bell','Low shelf','High shelf'],['Пик','НЧ-полка','ВЧ-полка']).map((s,k)=>[k,s]),f.kind)}
          ${select(id+'scope',[[0,'Stereo'],[1,'Mid'],[2,'Side']],f.scope)}
          <div class="flex"></div>${btn('remove '+i,'×')}</div>
          <div class="row">${field('hz',20,20000)}${field('gain',-12,12,10)}${field('q',.2,10,100)}</div>`;
      }).join('')}</section>`;
}
function effects(){
  const m=current().mix;
  const titles=t(['Adaptive EQ','Exciter','Low compression','Mid compression','High compression','Spatial','Room mix','Room size','Warmth','Leveler','Voice'],
    ['Адаптивный EQ','Эксайтер','Компрессия НЧ','Компрессия СЧ','Компрессия ВЧ','Пространство','Эффект зала','Размер зала','Тепло','Выравнивание','Голос']);
  return `<section><h2>${t('Tone & dynamics','Тембр и динамика')}</h2>
    <div class="grid two">${controls(0,8)}
    ${range('pro.sub',t('Sub bass','Саббас'),m.pro.sub)}
    ${range('pro.punch',t('Attack','Атака'),m.pro.punch,-100)}
    ${range('pro.ess',t('De-esser','Деэссер'),m.pro.ess)}
    ${range('pro.hz',t('De-esser frequency','Частота деэссера'),m.pro.hz,4500,10000,' Hz')}</div></section>
    <section><h2>Signature</h2><div class="grid two">${titles.map((n,i)=>range('signature.'+i,n,m.signature[i],i===10?-100:0,i===7?2:100,i===7?'':'%')).join('')}</div></section>`;
}
const profiles={reference:'',ir:''};
function personal(){
  const names=t(['Bass','Mids','Treble'],['Низкие','Средние','Высокие']);
  return `<section><div class="spread"><h2>${t('Hearing profile','Профиль слуха')} · dB</h2>${btn('reset-ears',t('Reset','Сбросить'))}</div>
    <div class="grid two">${t(['Left','Right'],['Слева','Справа']).map((n,i)=>'<div class="stack"><h3>'+n+'</h3>'+names.map((s,k)=>range('ears.'+(3*i+k),s,ears[3*i+k],-6,6,'')).join('')+'</div>').join('')}</div></section>
    ${['reference','ir'].map((key,i)=>`<section><h2>${i?t('Impulse response','Импульсный отклик'):t('Reference match','Подстройка под трек')}</h2>
      <p class="muted">${i?t('Load a short room impulse to blend it into playback.','Загрузите короткий импульс для имитации акустики помещения.'):t('Use the tonal balance of a favorite recording as a target.','Используйте тональный баланс любимой записи как образец.')}</p>
      <div class="row">${btn(key,t('Choose file','Выбрать файл'),'link')}<small class="ellip">${esc(profiles[key]||t('For this session only','Только для этого сеанса'))}</small></div>
      ${profiles[key]?range('signature.'+(11+i),t('Amount','Интенсивность'),current().mix.signature[11+i]):''}</section>`).join('')}`;
}
function studio(){
  const b=current();
  return `<div class="spread" style="margin-top:0"><h1>${t('Studio','Студия')}</h1>
      <div class="row"><b id="preset">${esc(catalog[b.index].name)}${b.edited?' *':''}</b>
      ${tabs('bank',['A','B'],bank)}${btn('original',t('Original','Оригинал'),original?'primary':'')}</div></div>
    <div class="spread">${tabs('sub',t(['Presets','Equalizer','Effects','Personal'],['Пресеты','Эквалайзер','Эффекты','Профиль']),sub)}
    ${btn('preset '+b.index,t('Restore preset','Вернуть пресет'),'link')}</div>
    ${[presetsView,equalizer,effects,personal][sub]()}`;
}
function podsPanel(icons){
  const linux=os==='linux',linked=podOnline(),pending=pods.status==='connecting';
  const actions=linked||pending?btn('pods-close',pending?t('Cancel','Отмена'):t('Disconnect controls','Отключить управление'),'link'):
    linux?btn('pods-scan',podBusy?t('Searching…','Поиск…'):t('Find AirPods','Найти AirPods'),'primary',podBusy):
      btn('pods-open 0',t('Connect via NTPods','Подключить через NTPods'),'primary');
  const error={
    podService:t('NTPods is unavailable. A running local service with the L2CAP receive pipe is required. Studio works without it.',
                 'Служба NTPods недоступна. Для управления нужна запущенная служба с поддержкой L2CAP. Студия работает и без неё.'),
    podChannel:t('No response on the AirPods control channel. Check Bluetooth and close other AirPods controllers.',
                 'AirPods не ответили. Проверьте Bluetooth и закройте другие программы управления AirPods.'),
    podOffline:t('Connect your AirPods to Windows and NTPods, then try again.',
                 'Подключите AirPods к Windows и NTPods, затем повторите попытку.'),
    unconfirmed:t('Mode not confirmed. Wear both earbuds and check that this mode is enabled.',
                 'Режим не подтверждён. Наденьте оба наушника и проверьте доступность режима.')
  }[pods.error];
  let body='';
  if(linked){
    const labels=t(['','Off','Noise cancelling','Transparency','Adaptive'],['','Выкл.','Шумоподавление','Прозрачность','Адаптивный']);
    const symbols=['',...icons,'<path d="M3 9v6m4-10v14m4-16v18m4-14v10m4-8v6m3-4v2"/>'];
    const levels=[['left',t('Left','Левый')],['right',t('Right','Правый')],['case',t('Case','Кейс')],['headphone',t('Battery','Заряд')]]
      .filter(([key])=>pods.battery[key]!=null).map(([key,title])=>'<span>'+title+' <b>'+pods.battery[key]+'%</b></span>').join('');
    if(levels)body+='<div class="pod-levels">'+levels+'</div>';
    body+=pods.modes.length?'<div class="grid pod-modes">'+pods.modes.map(i=>
      btn('pods-mode '+i,'<svg viewBox="0 0 24 24">'+symbols[i]+'</svg>'+labels[i],
        'noise card'+(i===pods.mode?' active':'')+(i===pods.pending?' awaiting':''))).join('')+'</div>':
      '<p class="muted">'+t('No listening modes reported by this device.','Наушники не сообщили доступные режимы.')+'</p>';
    if(pods.pending)body+='<p class="muted" role="status">'+t('Waiting for confirmation…','Ждём подтверждения…')+'</p>';
    if(model!==pods.model)body+='<p class="muted">'+t('Stop playback to switch AutoEQ profiles.','Остановите воспроизведение для смены профиля AutoEQ.')+'</p>';
  }else if(pending){
    body='<p class="muted" role="status">'+t('Checking the AirPods connection…','Проверяем связь с AirPods…')+'</p>';
  }else if(linux){
    if(!error)body='<p class="muted">'+(podScanned&&!podList.length?
      t('No connected AirPods found. Connect them in Bluetooth settings first.','AirPods не найдены. Сначала подключите их в настройках Bluetooth.'):
      t('Connect AirPods in Bluetooth settings, then select your pair here.','Подключите AirPods по Bluetooth, затем выберите свою пару.'))+'</p>';
    body+=podList.map((name,i)=>'<div class="spread"><b class="ellip">'+esc(name)+'</b>'+btn('pods-open '+i,t('Connect','Подключить'),'link')+'</div>').join('');
  }else if(!error){
    body='<p class="muted">'+t('Mode control requires an existing NTPods service on this PC. BlankSound installs no drivers.',
      'Для режимов нужна уже запущенная служба NTPods на этом ПК. BlankSound не устанавливает драйверы.')+'</p>';
  }
  return '<section class="pod-panel"><div class="spread"><h2 class="ellip">'+(linked?esc(pods.name):'AirPods')+'</h2>'+actions+'</div>'+body+
    (error?'<p role="status" class="muted">'+error+'</p>':'')+'</section>';
}

function headphones(){
  const n=sony.noise,f=sony.features||{},curveValues=draft||sony.bands,ten=curveValues?.length===10;
  const connected=online(),waiting=sony.status==='connecting',podLinked=podOnline()||pods.status==='connecting';
  const names=t(['Off','Noise cancelling','Ambient sound'],['Выкл.','Шумоподавление','Прозрачность']);
  const icons=['<circle cx="12" cy="12" r="9"/><path d="M6 6l12 12"/>','<path d="M2 12h3m3-5v10m4-15v20m4-15v10m3-5h3"/>','<path d="M8 16a5 5 0 1 1 8 0l-2 4a3 3 0 0 1-5-1M5 6q7-8 14 0M11 13q0-3 2-1"/>'];
  return `<h1>${t('Headphones','Наушники')}</h1>
    ${!connected?`<section><div class="spread"><h2>${t('Studio profile','Профиль Студии')}</h2>
      ${select('model',models.map((s,i)=>[i,labelFor(i)]),model,active()||waiting||podLinked)}</div>
      <p class="muted">${model<7?t('Stop playback to change your Studio profile.','Для смены профиля Студии остановите воспроизведение.'):t('Choose the exact model for AutoEQ. Listening modes depend on the headphones.','Выберите точную модель для AutoEQ. Доступные режимы зависят от наушников.')}</p></section>`:''}
   ${podProfile()&&!connected&&!waiting?podsPanel(icons):''}
   ${podLinked?'':`
   ${model>6&&!connected&&!waiting?'<details><summary>'+t('Sony Bluetooth controls','Управление Sony по Bluetooth')+'</summary>':''}
   <section><div class="spread"><h2>${connected||waiting?esc(sony.name):t('Paired Sony devices','Сопряжённые Sony')}</h2>
      ${connected||waiting?btn('disconnect',t('Disconnect','Отключить')):btn('scan',busy?t('Searching…','Поиск…'):t('Refresh','Обновить'),'primary',busy)}</div>
      ${connected?'':waiting?t('Reading settings…','Читаем настройки…'):`
        <p class="muted">${t('Pair in your system Bluetooth settings first. Connect here to read and change headphone settings.','Сначала выполните сопряжение в настройках Bluetooth системы. Для управления наушниками подключите их здесь.')}</p>
        ${clients.map((c,i)=>'<div class="spread"><b class="ellip">'+esc(c.name)+'</b>'+btn('connect '+i,t('Connect','Подключить'),'link')+'</div>').join('')}
        ${scanned&&!clients.length?'<p>'+t('No paired 1000X headphones found.','Сопряжённые наушники 1000X не найдены.')+'</p>':''}
        ${clients.length?'<details><summary>RFCOMM</summary><label class="row">'+t('Channel (0 = automatic)','Канал (0 = авто)')+'<input type="number" min="0" max="30" id="channel" value="'+channel+'"></label></details>':''}`}
      ${sony.status==='error'?'<p>'+t('Connection lost. Try reconnecting.','Связь потеряна. Повторите подключение.')+'</p>':''}
   </section>
   ${model>6&&!connected&&!waiting?'</details>':''}
   `}
   ${connected&&n?`<section><h2>${t('Ambient sound control','Режим окружения')}</h2>
      <div class="grid">${[1,2,0].map(i=>btn('noise '+i,'<svg viewBox="0 0 24 24">'+icons[i]+'</svg>'+names[i],'noise card'+(n.mode===i?' active':''),n.s===1&&i===2)).join('')}</div>
      ${n.mode===2?(sony.max!==1?range('ambient',t('Ambient level','Уровень прозрачности'),n.level,1,sony.max||20,''):'')+(sony.voiceSupported!==false?box('voice',t('Focus on voice','Фокус на голосе'),n.voice):''):''}
   </section>`:''}
   ${connected&&Object.keys(f).length?'<section>'+Object.keys(f).map(key=>box('flag.'+key,({chat:'Speak-to-Chat',pause:t('Pause when removed','Пауза при снятии'),dsee:'DSEE'})[key],f[key])).join('')+'</section>':''}
   ${connected&&curveValues?`<section><h2>${t('Headphone EQ','Эквалайзер наушников')}</h2>
      ${sony.eqBlocked?t('EQ unavailable on this connection.','EQ недоступен при этом подключении.'):`
        ${curve('hw',ten?bands:['Clear Bass','400','1k','2.5k','6.3k','16k'],curveValues,ten?6:10)}
        <div class="spread">${btn('undo',t('Discard','Отменить'),'',!draft)}${btn('send-eq',t('Apply to headphones','Применить в наушниках'),'primary',!draft)}</div>`}
    </section>`:''}
`;
}
function source(){
  const linux=os==='linux';
  const pick=(key,id)=>select(key,devices.filter(d=>d.type===key).map(d=>[d.id,d.name]),id,active());
  return `<h1>${t('Audio','Аудио')}</h1>
    <section><div class="spread"><h2>${t('Output','Выход')}</h2>${btn('list',t('Refresh','Обновить'),'link',active())}</div>
    ${out>=0?pick('out',out):t('No audio outputs detected.','Нет доступных выходов.')}
    <div class="spread"><small>${t('Peak','Пик')} <b id="peak">—</b></small><small>${t('Limiter','Лимитер')} <b id="limit">—</b></small><small>${t('Dynamic EQ','Динамический EQ')} <b id="dynamic">—</b></small></div>
    <canvas id="scope" width="900" height="90"></canvas>
    <div class="spread"><small>${t('Input / output','Вход / выход')} · 48 kHz</small><small>${active()?t('Active','Включено'):t('Stopped','Остановлено')}</small></div></section>
    <section><div class="spread"><h2>${t('Local player','Локальный плеер')}</h2>${btn('file',t('Open file','Открыть файл'),'primary',mode==='stream')}</div>
    <p class="muted ellip">${esc(file||'WAV · MP3 · FLAC')}</p></section>
    <section><div class="spread"><h2>${t('Sound from other apps','Звук других приложений')}</h2>
      ${linux?btn('sink',t('Create virtual output','Создать выход'),'link',active()||input>=0):''}</div>
      <p class="muted">${linux?t('Create the virtual output, then route the source app to BlankSound in your audio settings. Choose your headphones above and start monitoring. Requires pactl and PulseAudio or PipeWire with PulseAudio support.','Создайте виртуальный выход и направьте звук нужной программы в BlankSound в системном микшере. Выберите наушники выше и включите обработку. Нужен pactl и PulseAudio или PipeWire с поддержкой PulseAudio.'):
        t('Requires a separate virtual cable. Route the source app to CABLE Input in the system mixer. Select CABLE Output below and your headphones above.','Понадобится отдельный виртуальный кабель. Направьте звук нужного приложения в CABLE Input в системном микшере. Выберите CABLE Output ниже и наушники выше.')}</p>
      ${input>=0?pick('in',input):'<small class="full">'+t('No virtual input detected.','Виртуальный вход не найден.')+'</small>'}
      <div class="row">${mode==='stream'?btn('stop',t('Stop','Остановить')):btn('stream',t('Start monitoring','Включить обработку'),'primary',active()||input<0||out<0)}</div></section>
    <p>${btn('licenses',t('Third-party notices','Лицензии компонентов'),'link')} <small>BlankSound ${esc(version)}</small></p>`;
}
function draw(){
  const canvas=$('#scope');
  if(canvas){
    const c=canvas.getContext('2d'),colors=getComputedStyle(document.body);
    c.clearRect(0,0,900,90);
    for(let i=0;i<30;i++){
      for(const [x,offset,color] of [[1,34,'--line'],[13,4,'--accent']]){
        const h=Math.max(2,88*(meter?.[i+offset]||0));
        c.fillStyle=colors.getPropertyValue(color);
        c.fillRect(i*30+x,90-h,10,h);
      }
    }
    ['peak','limit','dynamic'].forEach((v,i)=>$('#'+v).textContent=meter?meter[i+1].toFixed(1)+' dB':'—');
  }
  if($('#seek')&&meter){
    if(!$('#seek').matches(':active'))$('#seek').value=meter[0];
    $('#time').textContent=clock(meter[0]);
  }
}
function render(reset=false){
  if(!catalog)return;
  document.documentElement.lang=lang;
  const dark=localStorage.theme==='dark';document.body.classList.toggle('dark',dark);
  $('#head').innerHTML=t(['Studio','Headphones','Audio'],['Студия','Наушники','Аудио']).map((s,i)=>btn('tab '+i,s,i===tab?'active':'')).join('')+
    '<div class="flex"></div>'+btn('updates','↻ '+esc(version))+tabs('lang',['EN','RU'],lang==='ru'?1:0)+btn('theme',dark?'☀':'☾');
  side();$('#view').innerHTML=[studio,headphones,source][tab]();
  if(reset)$('#view').scrollTop=0;
  draw();
}
function edit(id,value){
  let path=id.split('.'),target=current().mix;
  if(path[0]==='hw'){draft??=sony.bands.slice();draft[path[1]]=value;document.querySelectorAll('[data-action="send-eq"],[data-action="undo"]').forEach(b=>b.disabled=false);return;}
  if(path[0]==='ears')ears[path[1]]=value;
  else{
    while(path.length>1)target=target[path.shift()];
    target[path[0]]=value;current().edited=true;
    if(original){original=false;document.querySelector('[data-action="original"]')?.classList.remove("primary");}
    if($('#preset'))$('#preset').textContent=catalog[current().index].name+' *';
  }
  apply();
}
function noise(change){
  const n=sony.noise;
  return call('change',{type:'noise',mode:n.mode,level:Math.min(n.level,sony.max||20),voice:n.voice,...change});
}
function showUpdates(){
  $('#update-title').textContent='BlankSound '+version;
  $('#update-copy').textContent=t('Download signed updates from GitHub on launch and every 12 hours. Restart only after confirmation.','Загружать подписанные обновления с GitHub при запуске и каждые 12 часов. Перезапуск только с вашего согласия.');
  $('#update-auto').checked=localStorage.autoUpdate!=='false';
  $('#update-label').textContent=t('Automatic updates','Автообновления');
  $('#update-check').textContent=t('Check now','Проверить');
  $('#updates').showModal();
}
async function checkUpdates(manual){
  if(checking||(!manual&&localStorage.autoUpdate==='false'))return;
  checking=true;
  const status=$('#update-status');
  status.textContent=t('Checking…','Проверяем…');
  $('#update-check').disabled=true;
  try{
    const code=await call('check-update',{manual,language:lang});
    status.textContent=code==='current'?t('You have the latest version.','Установлена последняя версия.'):
      code==='ready'?t('Update downloaded. Check again to install.','Обновление загружено. Повторите проверку для установки.'):
      code==='installing'?t('Restarting…','Перезапуск…'):t('Could not verify or install. Try again later.','Не удалось проверить или установить. Повторите позже.');
  }finally{checking=false;$('#update-check').disabled=false;}
}
async function action(key,i){
  let reset=false;
  switch(key){
    case 'updates':showUpdates();return;
    case 'check':await checkUpdates(true);return;
    case 'tab':tab=i;reset=true;break;
    case 'sub':sub=i;reset=true;break;
    case 'group':group=i;break;
    case 'lang':localStorage.language=lang=i?'ru':'en';break;
    case 'theme':localStorage.theme=localStorage.theme==='dark'?'light':'dark';break;
    case 'preset':banks[bank]=presets(i);original=false;apply();break;
    case 'bank':bank=i;group=Math.floor(current().index/9);original=false;apply();break;
    case 'original':original=!original;apply();break;
    case 'flat':edit('eq',Array(10).fill(0));break;
    case 'reset-ears':ears.fill(0);apply();break;
    case 'add':case 'remove':{
      const filters=current().mix.pro.filters;
      if(key==='add'&&filters.length<20)filters.push({enabled:true,kind:0,scope:0,hz:1000,gain:0,q:100});
      if(key==='remove')filters.splice(i,1);
      edit('pro.filters',filters);break;
    }
    case 'licenses':$('#dialog pre').textContent=await call(key);$('#dialog').showModal();break;
    case 'pods-scan':
      podBusy=true;podList=[];podScanned=false;render();
      try{podList=await call(key);podScanned=true;}finally{podBusy=false;render();}
      return;
    case 'pods-open':await call(key,{index:i,model});return;
    case 'pods-close':await call(key);return;
    case 'pods-mode':await call(key,i);return;
    case 'scan':busy=true;render();try{clients=await call(key);scanned=true;}finally{busy=false;render();}return;
    case 'connect':draft=null;await call(key,{address:clients[i].address,channel});return;
    case 'noise':await noise({mode:i});return;
    case 'undo':draft=null;break;
    case 'send-eq':await call('change',{type:'eq',bands:draft});draft=null;say(t('EQ confirmed','Наушники подтвердили EQ'));break;
    case 'ir':case 'reference':{
      const chosen=await call(key);if(chosen)profiles[key]=chosen;break;
    }
    case 'file':{
      const chosen=await call('file');if(!chosen)return;file=chosen;side();
      if(out>=0)await call('play',out);else{tab=2;render();report('device');}return;
    }
    case 'play':
      if(mode==='stopped')await call('play',out);
      else if(mode!=='stream')await call('pause',mode==='playing');
      return;
    case 'stream':await call(key,{out,input});return;
    case 'list':case 'sink':case 'stop':case 'disconnect':await call(key);return;
  }
  render(reset);
}
document.addEventListener('click',e=>{
  const el=e.target.closest('button[data-action]');if(!el)return;
  const [key,i]=el.dataset.action.split(' ');
  action(key,+i).catch(()=>render());
});
document.addEventListener('input',e=>{
  const el=e.target,id=el.dataset.path;if(!id)return;
  el.closest('label').querySelector('.val').textContent=el.value+el.dataset.unit;
  if(id!=='ambient')edit(id,+el.value);
});
document.addEventListener('change',e=>{
  const el=e.target,{path,select,number,check,factor}=el.dataset,v=+el.value;
  const done=p=>p.catch(()=>render());
  if(el.id==='seek')done(call('seek',v));
  else if(el.id==='channel'){if(el.validity.valid)channel=v;else el.value=channel;}
  else if(path==='ambient')done(noise({level:v}));
  else if(check==='voice')done(noise({voice:el.checked}));
  else if(check==='auto')localStorage.autoUpdate=String(el.checked);
  else if(check==='direct'){direct=el.checked;apply();}
  else if(check==='sync'){
    sync=el.checked;
    localStorage.sonyCompensation=String(sync);
    apply();
  }
  else if(check?.startsWith('flag.'))done(call('change',{type:'flag',name:check.slice(5),on:el.checked}));
  else if(check)edit(check,el.checked);
  else if(select==='model'&&!active()&&!online()&&!podOnline()&&pods.status!=='connecting'&&models[v]){
    chooseModel(v);
    const name=devices.find(d=>d.id===out&&d.type==='out')?.name;
    if(name)localStorage['profile.'+name]=String(v);
    apply();render();
  }
  else if(select==='out'){
    if(v!==out&&(podOnline()||pods.status==='connecting')){done(call('pods-close'));pods={status:'offline'};}
    out=v;followOutput();render();
  }
  else if(select==='in')input=v;
  else if(select)edit(select,v);
  else if(number){if(el.value&&el.validity.valid)edit(number,Math.round(v*factor));else render();}
});
function event(msg){
  if(msg.error)report(msg.error);
  if(msg.meter){meter=msg.meter;draw();return;}
  if(msg.devices){
    const previous=devices.find(d=>d.id===out&&d.type==='out')?.name;
    devices=msg.devices;
    const outs=devices.filter(d=>d.type==='out');
    out=(outs.find(d=>d.name===previous)||outs.find(d=>d.default)||outs[0])?.id??-1;
    input=devices.find(d=>d.type==='in')?.id??-1;
    followOutput();
  }
  if(msg.mode){
    mode=msg.mode;duration=msg.length??duration;
    if(!active()){duration=0;meter=null;if(podOnline()&&model!==pods.model){chooseModel(pods.model);apply();}if(online()&&model!==sony.model){chooseModel(sony.model);apply();}}
  }
  if(msg.profile){
    edit('signature.'+(msg.profile==='ir'?12:11),40);
    say(t('Loaded · 40%','Загружено · 40%'));
  }
  if(msg.pods){
    pods=msg.pods;
    if(podOnline()&&!active()&&pods.model!==model){chooseModel(pods.model);apply();}
    if(tab!==1){side();return;}
  }
  if(msg.sony){
    sony=msg.sony;
    if(online()&&model!==sony.model){
      if(active())say(t('Stop playback to update AutoEQ.','Остановите звук для обновления AutoEQ.'));
      else chooseModel(sony.model);
    }
    if(!online()){draft=null;followOutput();}
    if(catalog)apply();
    if(tab!==1){if(catalog)side();return;}
  }
  render();
}
async function init(){
  const data=await call('init');os=data.os;catalog=data.catalog;version=data.version;
  lang=localStorage.language||(data.locale.startsWith('ru')?'ru':'en');
  // Beta 1 saved sync=true automatically in every session, even without user input.
  // Only an explicit switch change may enable compensation.
  sync=localStorage.sonyCompensation==='true';
  banks=[presets(0),presets(1)];ears=Array(6).fill(0);
  try{
    const saved=JSON.parse(localStorage.studio);
    if(models[saved?.model]&&[0,1].includes(saved.bank)&&saved?.banks?.length===2&&saved.banks.every(b=>catalog[b.index])){
      for(const b of saved.banks){
        b.mix.signature[11]=b.mix.signature[12]=0;
        await call('mix',{mix:b.mix,model:saved.model,ears:saved.ears,direct:saved.direct,sync,original:false});
      }
      ({banks,bank,ears,model,direct=true}=saved);group=Math.floor(current().index/9);
    }
  }catch{localStorage.removeItem('studio');}
  mode=data.mode;window.blank.listen(event);event({devices:data.devices});apply();await call('list');
  if(!data.qa&&data.version){
    setTimeout(()=>checkUpdates(false),12000);
    setInterval(()=>checkUpdates(false),12*60*60*1000);
  }
  if(data.qa){
    for(let i=0;i<30 && !devices.some(d=>d.type==='out');i++)await new Promise(r=>setTimeout(r,80));
    const click=key=>{
      const button=document.querySelector('[data-action="'+key+'"]');
      if(!button)throw Error('Missing QA button '+key);
      button.click();
    };
    const capture=async name=>{await new Promise(r=>setTimeout(r,300));await call('qa',name);};
    click('lang 0');click('preset 0');await capture('studio');
    click('sub 1');click('add');await capture('eq');click('remove 0');
    click('sub 2');click('lang 1');click('theme');await capture('effects');
    click('sub 3');await capture('personal');click('tab 1');await capture('sony');
    const selectModel=document.querySelector('[data-select="model"]');
    if(selectModel){selectModel.value='11'; selectModel.dispatchEvent(new Event('change',{bubbles:true})); await capture('pods');}
    const previousOS=os;
    os='linux';render();await capture('pods-linux');
    os='win32'; event({pods:{status:'error',error:'podService'}});await capture('pods-windows');
    event({pods:{status:'online',name:'AirPods 4 ANC',model:11,battery:{left:87,right:100,case:54},mode:3,modes:[2,3,4,1]}});
    await capture('pods-connected');click('lang 0');click('theme');await capture('pods-en');
    os=previousOS;event({pods:{status:'offline'}});click('tab 2');await capture('audio');click('updates');await capture('updates');await call('done');
  }
}
init().catch(err=>{console.error(err);report('engine');});
