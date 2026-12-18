// NovaOS pour Windows 10 — démarre novad et affiche le bureau en plein écran.
const { app, BrowserWindow, WebContentsView, shell, ipcMain, globalShortcut, dialog } = require('electron');
// VM / pas de GPU : rendu logiciel, sinon fenêtres blanches
app.disableHardwareAcceleration();
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-gpu-compositing');
const path = require('path');
const { spawn } = require('child_process');

const AS_SHELL = process.argv.includes('--shell');           // lancé à la place d'explorer.exe
process.env.NOVA_SHELL_DIR = path.join(__dirname, 'app', 'shell');
process.env.NOVAD_PORT = process.env.NOVAD_PORT || '7070';
require('./app/novad/server.js');                             // le service tourne dans le processus principal

let win;
function createWindow() {
  win = new BrowserWindow({
    // Pas de mode kiosque : il garde NovaOS au-dessus de tout et cache les autres programmes
    width: 1440, height: 900, frame: !AS_SHELL, skipTaskbar: AS_SHELL,
    backgroundColor: '#000000', title: 'NovaOS', autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: true }
  });
  if (AS_SHELL) {
    const { screen } = require('electron');
    const fit = () => win.setBounds(screen.getPrimaryDisplay().bounds);
    fit(); screen.on('display-metrics-changed', fit);
    win.setAlwaysOnTop(false);
  }
  win.loadURL(`http://127.0.0.1:${process.env.NOVAD_PORT}/`);
  // les liens externes s'ouvrent dans le navigateur par défaut de Windows
  win.webContents.setWindowOpenHandler(({ url }) => { shell.openExternal(url); return { action: 'deny' }; });
}

// Pont « natif » : lancer des programmes Windows depuis NovaOS
ipcMain.handle('nova:open-external', (_e, url) => (/^https?:\/\//.test(url) || url === 'ms-windows-store://home') && shell.openExternal(url));
// Navigateur : vraie fenêtre Chromium (moteur d'Electron) avec barre d'adresse
function openBrowser(url) {
  if (!/^https?:\/\//.test(url || '')) url = 'https://duckduckgo.com';
  const bw = new BrowserWindow({ width: 1280, height: 820, title: 'Navigateur NovaOS', backgroundColor: '#15131f', autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'browser-preload.js'), contextIsolation: true, sandbox: true } });
  bw.loadFile(path.join(__dirname, 'browser.html'));
  const view = new WebContentsView(); bw.contentView.addChildView(view);
  const BAR = 46; const fit = () => { const [w, h] = bw.getContentSize(); view.setBounds({ x: 0, y: BAR, width: w, height: h - BAR }); };
  bw.on('resize', fit); fit();
  const wc = view.webContents; wc.loadURL(url);
  const sync = () => !bw.isDestroyed() && bw.webContents.send('nav', { url: wc.getURL(), title: wc.getTitle(), back: wc.navigationHistory.canGoBack(), fwd: wc.navigationHistory.canGoForward() });
  wc.on('did-navigate', sync); wc.on('did-navigate-in-page', sync); wc.on('page-title-updated', (e, t) => { bw.setTitle(t + ' — Navigateur NovaOS'); sync(); });
  wc.setWindowOpenHandler(({ url }) => { wc.loadURL(url); return { action: 'deny' }; });
  bw.webContents.ipc.on('go', (e, u) => { if (!/^https?:\/\//.test(u)) u = u.includes('.') && !u.includes(' ') ? 'https://' + u : 'https://duckduckgo.com/?q=' + encodeURIComponent(u); wc.loadURL(u); });
  bw.webContents.ipc.on('back', () => wc.navigationHistory.canGoBack() && wc.navigationHistory.goBack());
  bw.webContents.ipc.on('fwd', () => wc.navigationHistory.canGoForward() && wc.navigationHistory.goForward());
  bw.webContents.ipc.on('reload', () => wc.reload());
}
ipcMain.handle('nova:browser', (_e, url) => { openBrowser(url); return true; });
ipcMain.handle('nova:launch', (_e, target) => {
  const allowed = { explorer: 'explorer.exe', taskmgr: 'taskmgr.exe', cmd: 'cmd.exe', powershell: 'powershell.exe', control: 'control.exe', notepad: 'notepad.exe' };
  const exe = allowed[target]; if (!exe) return false;
  spawn(exe, [], { detached: true, stdio: 'ignore' }).unref(); return true;
});
ipcMain.handle('nova:power', async (_e, action) => {
  const args = { shutdown: ['/s', '/t', '0'], restart: ['/r', '/t', '0'], logoff: ['/l'] }[action];
  if (!args) return false;
  const r = await dialog.showMessageBox(win, { type: 'question', buttons: ['Annuler', 'Confirmer'], defaultId: 0, message: `Confirmer : ${action === 'shutdown' ? 'éteindre' : action === 'restart' ? 'redémarrer' : 'fermer la session'} ?` });
  if (r.response === 1) spawn('shutdown.exe', args, { detached: true, stdio: 'ignore' }).unref();
  return true;
});

app.whenReady().then(() => {
  setTimeout(createWindow, 300);
  // issue de secours : Ctrl+Alt+E relance l'Explorateur Windows classique
  globalShortcut.register('Control+Alt+E', () => spawn('explorer.exe', [], { detached: true, stdio: 'ignore' }).unref());
});
app.on('window-all-closed', () => { if (!AS_SHELL) app.quit(); else createWindow(); });
