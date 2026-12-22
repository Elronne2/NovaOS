const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('nav', {
  go: u => ipcRenderer.send('go', u), back: () => ipcRenderer.send('back'), fwd: () => ipcRenderer.send('fwd'), reload: () => ipcRenderer.send('reload'),
  on: fn => ipcRenderer.on('nav', (_e, d) => fn(d)), onDl: fn => ipcRenderer.on('dl', (_e, t) => fn(t))
});
