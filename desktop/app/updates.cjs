'use strict';
const {execFile}=require('node:child_process');
const execute=require('node:util').promisify(execFile);

// The renderer cannot choose a URL, a filesystem target or a release version.
function updater({app,dialog,executable,getWindow}){
  let busy=false;
  return async function check(manual,language){
    if(busy)return 'busy';
    busy=true;
    const t=(en,ru)=>language==='ru'?ru:en;
    try{
      const response=await execute(executable,['check'],{timeout:960000,windowsHide:true});
      const status=response.stdout.trim();
      if(status==='current')return 'current';
      const match=status.match(/^ready ([0-9]+[.][0-9]+(?:[.][0-9]+)?)$/);
      if(!match)return 'error';
      const version=match[1];
      const win=getWindow();
      if(!win||win.isDestroyed())return 'error';
      const answer=await dialog.showMessageBox(win,{
        type:'info',title:'BlankSound',message:t('Update ready · ','Готово обновление до ')+version,
        detail:t('Signature verified. Playback will stop when BlankSound restarts.','Подпись проверена. Воспроизведение остановится при перезапуске приложения.'),
        buttons:[t('Update and restart','Обновить и перезапустить'),t('Later','Позже')],defaultId:1,cancelId:1
      });
      if(answer.response!==0)return 'ready';
      const result=await execute(executable,['install',version,String(process.pid)],{timeout:120000,windowsHide:true});
      if(result.stdout.trim()!=='installing')return 'error';
      app.quit();return 'installing';
    }catch{return 'error';}
    finally{busy=false;}
  };
}
module.exports={updater};
