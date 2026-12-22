// NovaOS pour Windows 10 — démarre novad et affiche le bureau en plein écran.
const { app, BrowserWindow, WebContentsView, session, shell, ipcMain, globalShortcut, dialog } = require('electron');
// L'accélération graphique reste active (Chromium passe seul en rendu logiciel sans carte graphique).
// En cas de souci d'affichage : NovaOS.exe --sans-gpu
if (process.argv.includes('--sans-gpu')) app.disableHardwareAcceleration();
// Une seule instance : une deuxième planterait sur le port de novad déjà pris
if (!app.requestSingleInstanceLock()) { app.exit(0); process.exit(0); }
app.on('second-instance', () => { if (win && !win.isDestroyed()) { if (win.isMinimized()) win.restore(); win.focus(); } });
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
    // Zone de travail moins 1 px : sinon Windows considère la fenêtre comme « plein écran »
    // et la garde au-dessus des autres programmes (PowerShell, Chrome… restaient cachés).
    const fit = () => { const a = screen.getPrimaryDisplay().workArea; win.setBounds({ x: a.x, y: a.y, width: a.width, height: a.height - 1 }); };
    fit(); screen.on('display-metrics-changed', fit);
    win.setAlwaysOnTop(false);
  }
  win.loadURL(`http://127.0.0.1:${process.env.NOVAD_PORT}/`);
  // les liens externes s'ouvrent dans le navigateur par défaut de Windows
  win.webContents.setWindowOpenHandler(({ url }) => { shell.openExternal(url); return { action: 'deny' }; });
}

// En mode bureau, NovaOS passe derrière le programme qu'il vient d'ouvrir
function stepBack() { if (AS_SHELL && win && !win.isDestroyed()) { win.setAlwaysOnTop(false); win.blur(); } }
// Lance un exécutable comme le ferait l'Explorateur (« start » ouvre une vraie fenêtre au premier plan)
function startExe(exe, args = []) {
  spawn('cmd.exe', ['/d', '/c', 'start', '""', exe, ...args], { detached: true, stdio: 'ignore', windowsHide: true, windowsVerbatimArguments: true }).unref();
  setTimeout(stepBack, 400);
}

// Pont « natif » : lancer des programmes Windows depuis NovaOS
ipcMain.handle('nova:open-external', async (_e, url) => {
  if (!(/^https?:\/\//.test(url) || url === 'ms-windows-store://home')) return false;
  await shell.openExternal(url); setTimeout(stepBack, 400); return true;
});
// « Afficher les fenêtres » : NovaOS se réduit ; Ctrl+Alt+N le fait revenir
ipcMain.handle('nova:show-windows', () => { if (win && !win.isDestroyed()) win.minimize(); return true; });
// Autorisations des sites : micro, caméra et position sont demandées, le reste est refusé
let webSes;
function webSession() {
  if (webSes) return webSes;
  webSes = session.fromPartition('persist:navigateur');
  const labels = { media: 'utiliser le micro ou la caméra', geolocation: 'connaître ta position' };
  webSes.setPermissionRequestHandler(async (wc, perm, cb) => {
    if (['fullscreen', 'pointerLock', 'clipboard-sanitized-write'].includes(perm)) return cb(true);
    if (!labels[perm]) return cb(false);
    let site = ''; try { site = new URL(wc.getURL()).host; } catch { }
    const r = await dialog.showMessageBox({ type: 'question', buttons: ['Refuser', 'Autoriser'], defaultId: 0, cancelId: 0, message: `${site} veut ${labels[perm]}.` });
    cb(r.response === 1);
  });
  return webSes;
}
// Navigateur : vraie fenêtre Chromium (moteur d'Electron) avec barre d'adresse
function openBrowser(url) {
  if (!/^https?:\/\//.test(url || '')) url = 'https://duckduckgo.com';
  const bw = new BrowserWindow({ width: 1280, height: 820, title: 'Navigateur NovaOS', backgroundColor: '#15131f', autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'browser-preload.js'), contextIsolation: true, sandbox: true } });
  bw.loadFile(path.join(__dirname, 'browser.html'));
  // Session séparée du bureau : les sites n'ont accès ni à ses données ni à ses autorisations
  const view = new WebContentsView({ webPreferences: { session: webSession(), contextIsolation: true, sandbox: true } });
  bw.contentView.addChildView(view);
  const BAR = 46; const fit = () => { const [w, h] = bw.getContentSize(); view.setBounds({ x: 0, y: BAR, width: w, height: h - BAR }); };
  bw.on('resize', fit); fit();
  const wc = view.webContents; const load = u => wc.loadURL(u).catch(() => { });
  let error = '', failedUrl = '';
  const sync = () => !bw.isDestroyed() && bw.webContents.send('nav', { url: failedUrl || wc.getURL() || url, error, title: wc.getTitle(), back: wc.navigationHistory.canGoBack(), fwd: wc.navigationHistory.canGoForward() });
  // Page introuvable ou pas d'Internet : message clair au lieu d'une page blanche
  wc.on('did-start-navigation', d => { if (d.isMainFrame && !d.isSameDocument) { error = failedUrl = ''; view.setVisible(true); sync(); } });
  wc.on('did-fail-load', (_e, code, desc, u, isMain) => { if (!isMain || code === -3) return; error = desc || String(code); failedUrl = u; view.setVisible(false); sync(); });
  bw.webContents.on('did-finish-load', sync);
  wc.on('did-navigate', sync); wc.on('did-navigate-in-page', sync); wc.on('page-title-updated', (e, t) => { bw.setTitle(t + ' — Navigateur NovaOS'); sync(); });
  wc.setWindowOpenHandler(({ url }) => { if (/^https?:\/\//.test(url)) load(url); return { action: 'deny' }; });
  bw.webContents.ipc.on('go', (e, u) => { if (!/^https?:\/\//.test(u)) u = u.includes('.') && !u.includes(' ') ? 'https://' + u : 'https://duckduckgo.com/?q=' + encodeURIComponent(u); load(u); });
  bw.webContents.ipc.on('back', () => wc.navigationHistory.canGoBack() && wc.navigationHistory.goBack());
  bw.webContents.ipc.on('fwd', () => wc.navigationHistory.canGoForward() && wc.navigationHistory.goForward());
  bw.webContents.ipc.on('reload', () => failedUrl ? load(failedUrl) : wc.reload());
  bw.on('closed', () => { if (!wc.isDestroyed()) wc.close(); });   // coupe aussi le son de la page
  load(url);
  stepBack(); bw.focus();
}
ipcMain.handle('nova:browser', (_e, url) => { openBrowser(url); return true; });
ipcMain.handle('nova:launch', (_e, target) => {
  const allowed = { explorer: 'explorer.exe', taskmgr: 'taskmgr.exe', cmd: 'cmd.exe', powershell: 'powershell.exe', control: 'control.exe', notepad: 'notepad.exe' };
  const exe = allowed[target]; if (!exe) return false;
  // spawn détaché sans console ne créait aucune fenêtre visible : on passe par « start »
  startExe(exe); return true;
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
  globalShortcut.register('Control+Alt+E', () => startExe('explorer.exe'));
  // Ctrl+Alt+N : faire revenir le bureau NovaOS au premier plan
  globalShortcut.register('Control+Alt+N', () => { if (win && !win.isDestroyed()) { win.restore(); win.show(); win.focus(); } });
});
app.on('window-all-closed', () => { if (!AS_SHELL) app.quit(); else createWindow(); });
