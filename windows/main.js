// NovaOS pour Windows 10 — démarre novad et affiche le bureau en plein écran.
const { app, BrowserWindow, WebContentsView, session, shell, ipcMain, globalShortcut, dialog, screen, Menu } = require('electron');
// L'accélération graphique reste active (Chromium passe seul en rendu logiciel sans carte graphique).
// En cas de souci d'affichage : NovaOS.exe --sans-gpu
if (process.argv.includes('--sans-gpu')) app.disableHardwareAcceleration();
// Une seule instance : une deuxième planterait sur le port de novad déjà pris
if (!app.requestSingleInstanceLock()) { app.exit(0); process.exit(0); }
// Relance de NovaOS : si le bureau a été fermé (navigateur encore ouvert), on le rouvre
app.on('second-instance', () => showDesktop());
const path = require('path');
const net = require('net');
const { spawn } = require('child_process');

const AS_SHELL = process.argv.includes('--shell');           // lancé à la place d'explorer.exe
process.env.NOVA_SHELL_DIR = path.join(__dirname, 'app', 'shell');
// Le service tourne dans le processus principal. Si son port est déjà pris (autre programme, ou NovaOS
// d'un autre utilisateur de ce PC), on prend le suivant : sinon le bureau affichait l'autre programme.
async function startService() {
  const free = port => new Promise(ok => { const s = net.createServer(); s.once('error', () => ok(false)); s.listen(port, process.env.NOVAD_HOST || '127.0.0.1', () => s.close(() => ok(true))); });
  // 300 essais : Windows (Hyper-V, WSL) réserve parfois des plages de 100 ports
  const base = parseInt(process.env.NOVAD_PORT || '7070', 10) || 7070;
  let port = base; while (port < base + 300 && !await free(port)) port++;
  process.env.NOVAD_PORT = String(port);
  require('./app/novad/server.js');
}

let win, started = false, quitting = false;
app.on('before-quit', () => { quitting = true; });
// Taille voulue, sans dépasser l'écran : sinon la barre de titre sort de l'écran sur un portable 1366 × 768
function fitted(width, height) { const a = screen.getPrimaryDisplay().workArea; return { width: Math.min(width, a.width), height: Math.min(height, a.height) }; }
// Raccourcis clavier d'une page ; nom = touche en minuscules, précédée de « ctrl+ » si besoin
function shortcuts(wc, map) {
  wc.on('before-input-event', (e, i) => {
    if (i.type !== 'keyDown' || i.alt || i.meta) return;
    const f = map[(i.control ? 'ctrl+' : '') + i.key.toLowerCase()]; if (f) { e.preventDefault(); f(); }
  });
}
const zoom = wc => { const by = d => () => wc.setZoomLevel(d ? wc.getZoomLevel() + d : 0); return { 'ctrl++': by(.5), 'ctrl+=': by(.5), 'ctrl+-': by(-.5), 'ctrl+0': by(0) }; };
// Bureau NovaOS sur l'écran principal
function fitDesktop() {
  if (!AS_SHELL || !win || win.isDestroyed() || win.isMinimized()) return;
  // Zone de travail moins 1 px : sinon Windows considère la fenêtre comme « plein écran »
  // et la garde au-dessus des autres programmes (PowerShell, Chrome… restaient cachés).
  const a = screen.getPrimaryDisplay().workArea; win.setBounds({ x: a.x, y: a.y, width: a.width, height: a.height - 1 });
}
function showDesktop() {
  if (!started) return;                                      // le service n'a pas encore son port
  if (!win || win.isDestroyed()) return createWindow();
  if (win.isMinimized()) win.restore();
  win.show(); win.focus();
}
let crashes = [];
function createWindow() {
  win = new BrowserWindow({
    // Pas de mode kiosque : il garde NovaOS au-dessus de tout et cache les autres programmes
    ...fitted(1440, 900), frame: !AS_SHELL, skipTaskbar: AS_SHELL,
    backgroundColor: '#000000', title: 'NovaOS', autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: true }
  });
  if (AS_SHELL) {
    fitDesktop(); win.on('restore', fitDesktop);
    win.setAlwaysOnTop(false);
    // Alt+F4 ne doit pas fermer le bureau : il n'y a pas d'Explorateur derrière
    win.on('close', e => { if (!quitting) e.preventDefault(); });
    win.on('closed', () => { if (!quitting) createWindow(); });
  }
  win.loadURL(`http://127.0.0.1:${process.env.NOVAD_PORT}/`);
  const wc = win.webContents, desk = `http://127.0.0.1:${process.env.NOVAD_PORT}`;
  // les liens externes s'ouvrent dans le navigateur par défaut de Windows
  const external = url => { if (/^(https?|mailto):/i.test(url)) { shell.openExternal(url).catch(() => { }); setTimeout(stepBack, 400); } };
  wc.setWindowOpenHandler(({ url }) => { external(url); return { action: 'deny' }; });
  // Un lien ne doit jamais remplacer le bureau par un site (qui aurait alors accès au pont « novaNative »)
  wc.on('will-navigate', (e, url) => { if (new URL(url).origin !== desk) { e.preventDefault(); external(url); } });
  // Rendu planté : on recharge le bureau au lieu de laisser un écran noir ; au 4e plantage en 1 min, on demande
  wc.on('render-process-gone', (_e, d) => {
    if (d.reason === 'clean-exit' || quitting) return;
    crashes = [...crashes.filter(t => Date.now() - t < 60000), Date.now()];
    const reload = () => { if (!wc.isDestroyed()) wc.reload(); };
    if (crashes.length < 4) return void setTimeout(reload, 500);
    crashes = [];
    dialog.showMessageBox({ type: 'error', buttons: ['Réessayer', "Ouvrir l'Explorateur Windows"], defaultId: 0, cancelId: 0, message: "L'affichage de NovaOS s'est arrêté plusieurs fois.", detail: 'Si cela continue, lance NovaOS.exe avec --sans-gpu.' })
      .then(r => { if (r.response === 1) startExe('explorer.exe'); reload(); });
  });
  shortcuts(wc, { ...zoom(wc), ...(AS_SHELL ? {} : { f11: () => win.setFullScreen(!win.isFullScreen()) }) });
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
const tabs = new Map();                                      // page affichée → sa fenêtre
function webSession() {
  if (webSes) return webSes;
  webSes = session.fromPartition('persist:navigateur');
  const labels = { media: 'utiliser le micro ou la caméra', geolocation: 'connaître ta position' };
  const always = ['fullscreen', 'pointerLock', 'clipboard-sanitized-write'];
  webSes.setPermissionRequestHandler(async (wc, perm, cb, d) => {
    if (always.includes(perm)) return cb(true);
    if (!labels[perm]) return cb(false);
    let site = ''; try { site = new URL(d.requestingUrl || wc.getURL()).host; } catch { }
    const o = { type: 'question', buttons: ['Refuser', 'Autoriser'], defaultId: 0, cancelId: 0, message: `${site} veut ${labels[perm]}.` };
    const bw = tabs.get(wc)?.bw;                             // rattachée à sa fenêtre, sinon la question peut passer derrière
    const r = await (bw && !bw.isDestroyed() ? dialog.showMessageBox(bw, o) : dialog.showMessageBox(o));
    cb(r.response === 1);
  });
  // Sans ceci, Electron répond « accordé » à tout ce qu'un site vérifie sans demander (notifications…).
  // Micro, caméra et position restent « possibles » : sinon les sites de visio ne posent même pas la question.
  webSes.setPermissionCheckHandler((_wc, perm) => always.includes(perm) || !!labels[perm]);
  webSes.on('will-download', (_e, item, wc) => {
    const tab = tabs.get(wc), name = item.getFilename();
    // Lien « nouvelle fenêtre » vers un fichier : la fenêtre resterait blanche, on la ferme
    const to = tab && !wc.getURL() && tab.opener ? tab.opener : tab;
    if (tab && to !== tab) setImmediate(() => { if (!tab.bw.isDestroyed()) tab.bw.close(); });
    const say = t => { if (to && !to.bw.isDestroyed()) { to.bw.webContents.send('dl', t); return true; } };
    item.on('updated', (_e2, st) => { const n = item.getTotalBytes(); if (item.getSavePath()) say(st === 'interrupted' ? `${name} : interrompu` : `${name} : ${n ? Math.floor(item.getReceivedBytes() / n * 100) + ' %' : 'en cours'}`); });
    item.once('done', (_e2, st) => {
      if (st === 'cancelled') return say('');
      if (st === 'completed') return say(`${name} : téléchargé`);
      if (!say(`${name} : échec`)) dialog.showMessageBox({ type: 'error', message: `Le téléchargement de ${name} a échoué.` });
    });
  });
  return webSes;
}
// Adresse tapée → URL, ou recherche
const LOCAL = /^(localhost|\d{1,3}(\.\d{1,3}){3}|\[[0-9a-f:]+\]|[\w-]+(?=:\d)|[\w.-]+\.(local|lan|home))(:\d+)?(?=[/?#]|$)/i;
function toUrl(u) {
  u = String(u || '').trim();
  if (/^https?:\/\//i.test(u)) return u;
  return LOCAL.test(u) || (u.includes('.') && !/\s/.test(u)) ? 'https://' + u : 'https://duckduckgo.com/?q=' + encodeURIComponent(u);
}
// Navigateur : vraie fenêtre Chromium (moteur d'Electron) avec barre d'adresse
// guest : page déjà créée par Chromium (lien « nouvelle fenêtre » ou popup), à afficher dans sa propre fenêtre
function openBrowser(url, guest, opener) {
  if (!guest && !/^https?:\/\//i.test(url || '')) url = 'https://duckduckgo.com';
  const bw = new BrowserWindow({ ...fitted(1280, 820), title: 'Navigateur NovaOS', backgroundColor: '#15131f', autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'browser-preload.js'), contextIsolation: true, sandbox: true } });
  bw.loadFile(path.join(__dirname, 'browser.html'));
  // Session séparée du bureau : les sites n'ont accès ni à ses données ni à ses autorisations
  const view = new WebContentsView(guest || { webPreferences: { session: webSession(), contextIsolation: true, sandbox: true } });
  bw.contentView.addChildView(view);
  let bar = 46; const fit = () => { if (bw.isDestroyed()) return; const [w, h] = bw.getContentSize(); view.setBounds({ x: 0, y: bar, width: w, height: h - bar }); };
  for (const ev of ['resize', 'enter-full-screen', 'leave-full-screen']) bw.on(ev, fit);
  fit();
  const wc = view.webContents, tab = { bw, opener }; tabs.set(wc, tab);
  const alive = () => !bw.isDestroyed() && !wc.isDestroyed();
  let error = '', failedUrl = '', tryHttp = '';
  // Box, NAS… sur le réseau local : beaucoup ne parlent que http, on réessaie sans « s » si https échoue
  const load = (u, typed) => {
    if (!alive()) return;
    try { tryHttp = typed && /^https:/i.test(u) && LOCAL.test(u.slice(8)) ? new URL(u).href : ''; } catch { tryHttp = ''; }
    wc.loadURL(u).catch(() => { });
  };
  const sync = () => alive() && bw.webContents.send('nav', { url: failedUrl || wc.getURL() || url, error, title: wc.getTitle(), back: wc.navigationHistory.canGoBack(), fwd: wc.navigationHistory.canGoForward() });
  // on(…) : la page peut encore émettre des événements pendant la fermeture de la fenêtre
  const on = (ev, f) => wc.on(ev, (...a) => { if (alive()) f(...a); });
  const fail = (what, u) => { error = what; failedUrl = u; view.setVisible(false); sync(); };
  // Page introuvable ou pas d'Internet : message clair au lieu d'une page blanche
  on('did-start-navigation', d => { if (d.isMainFrame && !d.isSameDocument) { error = failedUrl = ''; view.setVisible(true); sync(); } });
  on('did-fail-load', (_e, code, desc, u, isMain) => {
    if (!isMain || code === -3) return;
    if (tryHttp && tryHttp === u && /SSL_PROTOCOL|CONNECTION_(REFUSED|RESET|CLOSED|TIMED_OUT)/.test(desc)) return load(u.replace(/^https/i, 'http'));
    fail(desc || String(code), u);
  });
  on('render-process-gone', (_e, d) => { if (d.reason !== 'clean-exit') fail('PAGE_PLANTEE', wc.getURL()); });
  bw.webContents.on('did-finish-load', sync);
  bw.webContents.on('render-process-gone', (_e, d) => { if (d.reason !== 'clean-exit') setTimeout(() => { if (alive()) bw.webContents.reload(); }, 500); });
  on('did-navigate', sync); on('did-navigate-in-page', sync); on('page-title-updated', (e, t) => { bw.setTitle(t + ' — Navigateur NovaOS'); sync(); });
  // Vidéo en plein écran : la barre d'adresse ne doit pas rester au-dessus
  on('enter-html-full-screen', () => { bar = 0; fit(); }); on('leave-html-full-screen', () => { bar = 46; fit(); });
  // Page avec une saisie non enregistrée : sans cette question, Electron bloque la navigation sans rien dire
  on('will-prevent-unload', e => {
    if (dialog.showMessageBoxSync(bw, { type: 'question', buttons: ['Rester', 'Quitter la page'], defaultId: 0, cancelId: 0, message: 'Quitter cette page ?', detail: 'Les modifications non enregistrées seront perdues.' }) === 1) e.preventDefault();
  });
  // Liens « nouvelle fenêtre » : la page d'origine reste ouverte. Sans clic ni touche récents, c'est une popup : refusée
  let lastInput = 0; on('input-event', (_e, i) => { if (/down|touch|tap/i.test(i.type)) lastInput = Date.now(); });
  wc.setWindowOpenHandler(({ url }) => {
    if (!/^(https?:\/\/|about:blank)/i.test(url || 'about:blank') || Date.now() - lastInput > 5000) return { action: 'deny' };
    return { action: 'allow', createWindow: o => openBrowser(url, o, tab) };
  });
  const back = () => alive() && wc.navigationHistory.canGoBack() && wc.navigationHistory.goBack();
  const fwd = () => alive() && wc.navigationHistory.canGoForward() && wc.navigationHistory.goForward();
  const reload = () => { if (alive()) failedUrl ? load(failedUrl) : wc.reload(); };
  bw.webContents.ipc.on('go', (e, u) => { if (String(u || '').trim()) load(toUrl(u), true); });
  bw.webContents.ipc.on('back', back); bw.webContents.ipc.on('fwd', fwd); bw.webContents.ipc.on('reload', reload);
  const keys = { f5: reload, 'ctrl+r': reload, 'ctrl+w': () => bw.close(), f11: () => bw.setFullScreen(!bw.isFullScreen()), ...zoom(wc) };
  shortcuts(wc, keys); shortcuts(bw.webContents, keys);
  wc.once('destroyed', () => { tabs.delete(wc); if (!bw.isDestroyed()) bw.close(); });   // window.close() depuis la page
  bw.on('closed', () => { if (!wc.isDestroyed()) wc.close(); });   // coupe aussi le son de la page
  if (!guest) load(url, true);
  stepBack(); bw.focus();
  return wc;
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

app.whenReady().then(async () => {
  // Pas de menu Electron : ses raccourcis cachés fermaient (Ctrl+W) ou rechargeaient (Ctrl+R) tout le bureau
  Menu.setApplicationMenu(null);
  await startService(); started = true;
  createWindow();
  // Résolution changée, écran branché ou débranché, « deuxième écran uniquement »…
  for (const ev of ['display-metrics-changed', 'display-added', 'display-removed']) screen.on(ev, fitDesktop);
  // issue de secours : Ctrl+Alt+Maj+E relance l'Explorateur Windows classique
  globalShortcut.register('Control+Alt+Shift+E', () => startExe('explorer.exe'));
  // Ctrl+Alt+N : faire revenir le bureau NovaOS au premier plan
  globalShortcut.register('Control+Alt+N', showDesktop);
});
app.on('window-all-closed', () => { if (!AS_SHELL) app.quit(); });
