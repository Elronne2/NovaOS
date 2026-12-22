// Lance le vrai NovaOS.exe emballé et vérifie ce qui a déjà cassé : navigateur, programmes cachés derrière le bureau.
// Usage : node test/smoke.mjs dist/win-unpacked/NovaOS.exe
import { spawn, execFileSync } from 'node:child_process';
import { appendFileSync } from 'node:fs';
import http from 'node:http';
import { chromium } from 'playwright-core';

const exe = process.argv[2], WIN = process.platform === 'win32';
const wait = ms => new Promise(r => setTimeout(r, ms));
const res = []; let ko = 0;
const check = (name, ok, info = '', blocking = true) => { res.push([ok ? '✅' : blocking ? '❌' : '⚠️', name, String(info)]); if (!ok && blocking) ko++; console.log(ok ? 'OK ' : 'KO ', name, info); };

const site = http.createServer((q, r) => r.end('<title>Page de test</title><h1>ok</h1>')).listen(7998, '127.0.0.1');
const app = spawn(exe, ['--shell', '--remote-debugging-port=9334', ...(WIN ? [] : ['--no-sandbox'])], { env: { ...process.env, NOVAD_PORT: '7413' }, stdio: 'ignore' });
let b;
try {
  for (let i = 0; i < 40 && !b; i++) { await wait(1000); b = await chromium.connectOverCDP('http://127.0.0.1:9334').catch(() => null); }
  check('NovaOS démarre', !!b);
  const pages = () => b.contexts().flatMap(c => c.pages());
  const find = async f => { for (let i = 0; i < 20; i++) { const p = pages().find(f); if (p) return p; await wait(500); } };
  const desk = await find(p => p.url().includes(':7413'));
  check('Bureau chargé', !!desk && await desk.evaluate('typeof openApp') === 'function');
  check('Pont Windows présent', await desk.evaluate('!!window.novaNative'));

  await desk.evaluate("novaNative.openBrowser('http://127.0.0.1:7998/')");
  const bar = await find(p => p.url().endsWith('browser.html'));
  check("Navigateur : barre d'adresse", !!bar);
  if (bar) {
    await wait(2500);
    check('Navigateur : page affichée', await bar.evaluate("document.getElementById('u').value") === 'http://127.0.0.1:7998/' && pages().some(p => p.url() === 'http://127.0.0.1:7998/'));
    await bar.fill('#u', 'http://127.0.0.1:7997/'); await bar.press('#u', 'Enter'); await wait(4000);
    check("Navigateur : message d'erreur au lieu d'une page blanche", await bar.evaluate("getComputedStyle(document.getElementById('err')).display") === 'flex');
  }
  if (WIN) {
    await desk.evaluate("novaNative.launch('notepad')"); await wait(5000);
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
} catch (e) { check('Test interrompu', false, e.message); }
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Test de NovaOS.exe\n\n| | Vérification | Détail |\n|---|---|---|\n${res.map(r => `| ${r[0]} | ${r[1]} | ${r[2].replace(/\|/g, '/').slice(0, 400)} |`).join('\n')}\n`);
if (WIN) { try { execFileSync('taskkill', ['/F', '/T', '/PID', String(app.pid)], { stdio: 'ignore' }); } catch { } } else app.kill('SIGKILL');
site.close(); process.exit(ko ? 1 : 0);
