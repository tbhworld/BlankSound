const {contextBridge,ipcRenderer}=require('electron');
contextBridge.exposeInMainWorld('blank',{
  call:(cmd,value)=>ipcRenderer.invoke('blank',cmd,value),
  listen:fn=>ipcRenderer.on('state',(_,state)=>fn(state))
});
