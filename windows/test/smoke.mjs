// Lance le vrai NovaOS.exe emballé et vérifie ce qui a déjà cassé : navigateur, programmes cachés derrière le bureau.
// Usage : node test/smoke.mjs dist/win-unpacked/NovaOS.exe
import { spawn, execFileSync } from 'node:child_process';
import { appendFileSync, mkdtempSync, readFileSync, readdirSync, existsSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { chromium } from 'playwright-core';

const exe = process.argv[2], WIN = process.platform === 'win32';
const wait = ms => new Promise(r => setTimeout(r, ms));
const res = []; let ko = 0;
const check = (name, ok, info = '', blocking = true) => { res.push([ok ? '✅' : blocking ? '❌' : '⚠️', name, String(info)]); if (!ok && blocking) ko++; console.log(ok ? 'OK ' : 'KO ', name, info); };

// attend qu'une condition soit vraie (machine de test lente) et rend sa dernière valeur
const until = async (f, ms = 15000) => { let v; for (const end = Date.now() + ms; ;) { v = await Promise.resolve().then(f).catch(() => undefined); if (v || Date.now() > end) return v; await wait(250); } };

const page = (r, title, body = '') => { r.setHeader('content-type', 'text/html; charset=utf-8'); r.end(`<title>${title}</title><h1>ok</h1>${body}`); };
const site = http.createServer((q, r) => {
  if (q.url === '/fichier') { r.writeHead(200, { 'content-type': 'application/octet-stream', 'content-disposition': 'attachment; filename="essai.bin"' }); return r.end('nova'); }
  if (q.url === '/coupe') { r.writeHead(200, { 'content-type': 'application/octet-stream', 'content-disposition': 'attachment; filename="coupe.bin"', 'content-length': 9e6 }); r.write('x'.repeat(1e5)); return setTimeout(() => r.destroy(), 800); }
  if (q.url === '/liens') return page(r, 'Liens', '<a id="neuf" target="_blank" href="/deux">1</a> <a id="ici" href="/deux">2</a> <a id="fic" target="_blank" href="/fichier">3</a> <a id="coupe" href="/coupe">4</a> <button id="popup" onclick="window.W=window.open(\'about:blank\');if(W)W.location=\'/deux\'">5</button>');
  if (q.url === '/ferme') return page(r, 'Ferme', '<button id="x" onclick="window.close()">x</button>');
  if (q.url === '/saisie') return page(r, 'Saisie', "<input id='i'><script>onbeforeunload=e=>{e.preventDefault();e.returnValue='x'}</script>");
  if (q.url === '/titre') return page(r, 'Titre', "<script>let i=0;setInterval(()=>document.title='t'+i++,1)</script>");
  page(r, 'Page de test');
}).listen(7998, '127.0.0.1');
const SITE = 'http://127.0.0.1:7998';
// Un autre programme occupe déjà le port de NovaOS
const intrus = http.createServer((q, r) => r.end('<title>Intrus</title>')); await new Promise(r => intrus.listen(7413, '127.0.0.1', r));

const launch = (...args) => spawn(exe, [...args, '--remote-debugging-port=9334', '--inspect=127.0.0.1:9335', ...(WIN ? [] : ['--no-sandbox'])], { env: { ...process.env, NOVAD_PORT: '7413' }, stdio: 'ignore' });
const kill = async a => { const gone = new Promise(r => a.once('exit', r)); if (WIN) { try { execFileSync('taskkill', ['/F', '/T', '/PID', String(a.pid)], { stdio: 'ignore' }); } catch { } } else a.kill('SIGKILL'); await Promise.race([gone, wait(5000)]); };
let app = launch('--shell');
let b, ws, seq = 0; const waiting = {};
// Exécute du code dans le processus principal de NovaOS (fenêtres, écrans, boîtes de dialogue)
async function main(code) {
  if (!ws) {
    const [t] = await (await fetch('http://127.0.0.1:9335/json')).json(); const s = new WebSocket(t.webSocketDebuggerUrl);
    await new Promise((ok, ko) => { s.onopen = ok; s.onerror = () => ko(new Error('inspecteur injoignable')); });
    s.onmessage = m => { const d = JSON.parse(m.data); waiting[d.id]?.(d); delete waiting[d.id]; }; ws = s;
  }
  // une page plantée peut ne jamais répondre : 10 s au plus
  const d = await new Promise((ok, ko) => { waiting[++seq] = ok; setTimeout(ko, 10000, new Error('pas de réponse de NovaOS')); ws.send(JSON.stringify({ id: seq, method: 'Runtime.evaluate', params: { awaitPromise: true, returnByValue: true, expression: `(async()=>{const {app,BrowserWindow,dialog,session,screen,Menu,shell}=process.mainModule.require('electron');const navs=()=>BrowserWindow.getAllWindows().filter(w=>w.webContents.getURL().endsWith('browser.html')),bureau=()=>BrowserWindow.getAllWindows().find(w=>/^http:/.test(w.webContents.getURL())),vue=w=>w.contentView.children[0].webContents;${code}})()` } })); });
  if (d.error || d.result.exceptionDetails) throw new Error(d.error?.message || d.result.exceptionDetails.exception.description);
  return d.result.result.value;
}
try {
  for (let i = 0; i < 40 && !b; i++) { await wait(1000); b = await chromium.connectOverCDP('http://127.0.0.1:9334').catch(() => null); }
  check('NovaOS démarre', !!b);
  const pages = () => b.contexts().flatMap(c => c.pages());
  const find = f => until(() => pages().find(f));
  const isDesk = p => /^http:\/\/127\.0\.0\.1:74\d\d\//.test(p.url());
  const desk = await find(isDesk);
  check('Port déjà pris : NovaOS en prend un autre', !!desk && !desk.url().includes(':7413'), desk?.url());
  check('Bureau chargé', await until(() => desk.evaluate('typeof openApp')) === 'function');
  check('Pont Windows présent', await desk.evaluate('!!window.novaNative'));

  // Les boîtes de dialogue sont simulées (personne pour cliquer) et les erreurs internes relevées
  await until(() => main('return true'));
  await main(`globalThis.ERR=[];globalThis.DLG=[];globalThis.EXT=[];globalThis.REP=0;process.on('uncaughtException',e=>ERR.push(e.stack.split('\\n').slice(0,2).join(' ')));
    const note=a=>DLG.push((a.at(-1)||{}).message);dialog.showMessageBox=async(...a)=>{note(a);return{response:REP}};dialog.showMessageBoxSync=(...a)=>{note(a);return REP};shell.openExternal=async u=>{EXT.push(u)}`);

  // Fichiers oubliés dans build.files ou prepare.js
  const base = new URL(desk.url()).origin, root = path.join(import.meta.dirname, '..'), repo = path.join(root, '..', 'novad');
  const vendor = await Promise.all(['xterm.js', 'xterm.css', 'addon-fit.js'].map(async f => (await fetch(`${base}/vendor/${f}`)).status));
  check('Fichiers : console SSH (xterm)', vendor.every(c => c === 200), vendor.join(' '));
  const wanted = ['app/VERSION', ...(existsSync(repo) ? [...readdirSync(repo).filter(f => f.endsWith('.js')).map(f => 'app/novad/' + f), ...[...readFileSync(path.join(root, 'main.js'), 'utf8').matchAll(/__dirname, '([\w-]+\.\w+)'/g)].map(m => m[1])] : [])];
  const missing = await main(`const fs=process.mainModule.require('fs'),path=process.mainModule.require('path');process.mainModule.require('ws');process.mainModule.require('ssh2');return ${JSON.stringify(wanted)}.filter(f=>!fs.existsSync(path.join(app.getAppPath(),f)))`);
  check('Fichiers : rien d\'oublié dans le paquet', !missing.length, missing.join(' ') || wanted.length + ' vérifiés');

  // ---------- navigateur ----------
  const nav = async (u, f = p => p.url() === SITE + u) => {      // ouvre une seule fenêtre et rend [page, barre]
    await main('for(const w of navs())w.close()'); await until(() => !pages().some(p => p.url().startsWith(SITE) || p.url().endsWith('browser.html')));
    await desk.evaluate(x => novaNative.openBrowser(x), SITE + u); const p = await find(f), bar = await find(x => x.url().endsWith('browser.html')); await wait(800); return [p, bar];
  };
  const url = bar => bar.evaluate("document.getElementById('u').value"), err = bar => bar.evaluate("getComputedStyle(document.getElementById('err')).display");
  const type = async (bar, t) => { await bar.fill('#u', t); await bar.press('#u', 'Enter'); };
  const windows = () => main('return BrowserWindow.getAllWindows().length');   // bureau compris
  let [p, bar] = await nav('/');
  check("Navigateur : barre d'adresse", !!bar);
  check('Navigateur : page affichée', !!p && await until(async () => await url(bar) === SITE + '/'));
  await type(bar, 'http://127.0.0.1:7997/');
  check("Navigateur : message d'erreur au lieu d'une page blanche", await until(async () => await err(bar) === 'flex'));
  await type(bar, '127.0.0.1:7998/liens');
  check('Navigateur : adresse locale sans « http:// »', !!await find(x => x.url() === SITE + '/liens') && await err(bar) === 'none');

  p = await find(x => x.url() === SITE + '/liens'); await p.click('#ici');
  check("Navigateur : la barre suit la page après une saisie", await until(async () => await url(bar) === SITE + '/deux', 6000), await url(bar));

  // petit écran simulé : la fenêtre ne doit pas dépasser
  await main('globalThis.vrai=screen.getPrimaryDisplay;screen.getPrimaryDisplay=()=>({workArea:{x:0,y:0,width:1000,height:600}})'); await nav('/');
  const size = await main('screen.getPrimaryDisplay=vrai;return navs()[0].getBounds()');
  check("Navigateur : fenêtre pas plus grande que l'écran", size.width <= 1000 && size.height <= 600, `${size.width} × ${size.height} sur 1000 × 600`);

  await main("navs()[0].webContents.send('nav',{url:'https://exemple.lan/',error:'ERR_CERT_AUTHORITY_INVALID'})");
  check('Navigateur : certificat refusé expliqué', await until(async () => /certificat/i.test(await pages().find(x => x.url().endsWith('browser.html')).evaluate("document.getElementById('err').innerText"))));

  [p, bar] = await nav('/liens'); await p.click('#neuf');
  check('Navigateur : lien _blank dans une nouvelle fenêtre', !!await find(x => x.url() === SITE + '/deux') && pages().some(x => x.url() === SITE + '/liens') && await windows() === 3);
  [p] = await nav('/liens'); await p.click('#popup');
  check('Navigateur : popup ouverte par un clic', !!await find(x => x.url() === SITE + '/deux') && await p.evaluate('!!window.W'));
  [p] = await nav('/'); await wait(1000); await p.evaluate("void window.open('/deux')"); await wait(1500);
  check('Navigateur : popup sans clic refusée', await windows() === 2 && p.url() === SITE + '/');
  [p] = await nav('/ferme'); await p.click('#x').catch(() => { });
  check('Navigateur : page qui se ferme, fenêtre fermée', await until(async () => await windows() === 1));
  for (let i = 0; i < 4; i++) { await desk.evaluate(x => novaNative.openBrowser(x), SITE + '/titre'); await wait(900 + i * 37); await main('for(const w of navs())w.close()'); }
  await wait(500); const e1 = await main('return ERR.splice(0)');
  check('Navigateur : fermeture pendant le chargement sans erreur', !e1.length, e1[0]);

  [p, bar] = await nav('/saisie'); await p.click('#i'); await p.keyboard.type('abc'); await type(bar, SITE + '/apres'); await until(() => main('return DLG.length'));
  const asked = await main('return DLG.splice(0)'); await main('REP=1'); await type(bar, SITE + '/apres');
  check('Navigateur : page avec saisie, question puis départ', asked.length === 1 && !!await find(x => x.url() === SITE + '/apres'), asked[0]); await main('REP=0');

  [p, bar] = await nav('/');
  const perms = await p.evaluate("Promise.all(['notifications','clipboard-read','midi','camera'].map(n=>navigator.permissions.query({name:n}).then(x=>x.state,()=>'?'))).then(l=>[Notification.permission,...l].join(' '))");
  check('Navigateur : autorisations refusées par défaut, caméra demandable', /^denied denied denied denied granted$/.test(perms), perms);
  await main("await vue(navs()[0]).executeJavaScript('document.documentElement.requestFullscreen().then(()=>1)',true)");
  const full = () => main('const w=navs()[0],v=w.contentView.children[0].getBounds(),[,h]=w.getContentSize();return JSON.stringify([v.y,v.height-h])');
  check("Navigateur : plein écran sans barre d'adresse", await until(async () => await full() === '[0,0]', 6000), await full());
  await p.evaluate('document.exitFullscreen()'); check("Navigateur : barre revenue après le plein écran", await until(async () => await full() === '[46,-46]', 6000), await full());
  await main('vue(navs()[0]).forcefullyCrashRenderer()');
  check('Navigateur : page plantée signalée', await until(async () => await err(bar) === 'flex'));
  await bar.click('#rt'); check('Navigateur : page plantée rechargée', !!await until(async () => await err(bar) === 'none' && await main("return vue(navs()[0]).getTitle()==='Page de test'")));

  // téléchargements : enregistrés sans boîte de dialogue pour le test
  const dir = mkdtempSync(path.join(os.tmpdir(), 'nova-test-'));
  await main(`session.fromPartition('persist:navigateur').on('will-download',(e,i)=>i.setSavePath(process.mainModule.require('path').join(${JSON.stringify(dir)},i.getFilename())))`);
  const said = b2 => b2.evaluate("document.getElementById('dl').textContent");
  [p, bar] = await nav('/liens'); await p.click('#fic');
  check('Téléchargement : terminé et annoncé', await until(async () => /téléchargé/.test(await said(bar))) && existsSync(path.join(dir, 'essai.bin')), await said(bar));
  check('Téléchargement : pas de fenêtre blanche oubliée', await until(async () => await windows() === 2));
  await p.click('#coupe'); check('Téléchargement : coupure annoncée', await until(async () => /interrompu|échec/.test(await said(bar))), await said(bar));

  // ---------- bureau (mode --shell) ----------
  await desk.evaluate(u => { const a = document.createElement('a'); a.href = u; document.body.append(a); a.click(); }, SITE + '/pirate'); await wait(1500);
  check('Bureau : un lien ne le remplace pas', isDesk(desk) && (await main('return EXT')).includes(SITE + '/pirate'), desk.url());
  await desk.evaluate('window.MARQUE=1');
  for (const k of ['R', 'W']) await main(`const w=bureau();w.focus();for(const type of ['keyDown','keyUp'])w.webContents.sendInputEvent({type,keyCode:'${k}',modifiers:['control']})`);
  await wait(1500); check('Bureau : Ctrl+R et Ctrl+W sans effet', await main('return !Menu.getApplicationMenu()') && await desk.evaluate('window.MARQUE').catch(() => 0) === 1);
  await main('bureau().close()'); await wait(1000);              // même chemin qu'Alt+F4
  check('Bureau : Alt+F4 ne le ferme pas', await main('return !!bureau()') && await desk.evaluate('window.MARQUE').catch(() => 0) === 1);
  const fit = await main(`const real=screen.getPrimaryDisplay,out=[];
    for(const ev of ['display-metrics-changed','display-added','display-removed']){const h=500+out.length*20;screen.getPrimaryDisplay=()=>({workArea:{x:0,y:0,width:900,height:h}});screen.emit(ev,{},{},[]);await new Promise(r=>setTimeout(r,400));const g=bureau().getBounds();out.push(g.width===900&&g.height===h-1)}
    screen.getPrimaryDisplay=real;screen.emit('display-metrics-changed',{},{},[]);return out`);
  check("Bureau : suit la résolution et les écrans branchés ou débranchés", fit.every(Boolean), fit.join(' '));
  await main('bureau().webContents.forcefullyCrashRenderer()');
  check('Bureau : rechargé après un plantage du rendu', await until(() => main("return !bureau().webContents.isCrashed()&&await bureau().webContents.executeJavaScript('typeof openApp')==='function'")));
  const e2 = await main('return ERR'); check('Aucune erreur interne', !e2.length, e2[0]);
  if (WIN) {
    // par le processus principal : la page du bureau vient d'être rechargée
    await main("await bureau().webContents.executeJavaScript(\"novaNative.launch('notepad')\")"); await wait(5000);
    // ordre d'empilement des fenêtres visibles, de la plus haute à la plus basse
    const ps = `Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;using System.Collections.Generic;
public class W{[DllImport("user32.dll")]static extern bool EnumWindows(P p,IntPtr l);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);delegate bool P(IntPtr h,IntPtr l);
public static List<uint> L(){var r=new List<uint>();EnumWindows((h,l)=>{if(IsWindowVisible(h)){uint p;GetWindowThreadProcessId(h,out p);r.Add(p);}return true;},IntPtr.Zero);return r;}}
"@
([W]::L() | ForEach-Object { (Get-Process -Id $_ -ErrorAction SilentlyContinue).ProcessName }) -join ' > '`;
    const order = execFileSync('powershell', ['-NoProfile', '-Command', ps], { encoding: 'utf8' }).trim();
    const names = order.toLowerCase().split(' > '), n = names.indexOf('notepad'), d = names.lastIndexOf('novaos');
    check('Programme lancé depuis NovaOS', n >= 0, order);
    check('Programme visible devant le bureau', n >= 0 && n < d, order, false);
  }
  // ---------- application normale (sans --shell) ----------
  await b.close().catch(() => { }); await kill(app); ws = null; await wait(1000); app = launch();
  await until(() => main("return !!bureau()"), 40000);
  await main(`await bureau().webContents.executeJavaScript("novaNative.openBrowser('${SITE}/')")`); await until(() => main('return navs().length'));
  await main('bureau().close()'); await until(() => main('return !bureau()'));
  const second = launch(); await Promise.race([new Promise(r => second.once('exit', r)), wait(15000)]);
  check('Relance : le bureau fermé se rouvre', await until(() => main('return !!bureau()'))); if (second.exitCode === null) await kill(second);
} catch (e) { check('Test interrompu', false, e.message); }
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Test de NovaOS.exe\n\n| | Vérification | Détail |\n|---|---|---|\n${res.map(r => `| ${r[0]} | ${r[1]} | ${r[2].replace(/\|/g, '/').slice(0, 400)} |`).join('\n')}\n`);
await kill(app);
site.close(); intrus.close(); process.exit(ko ? 1 : 0);
