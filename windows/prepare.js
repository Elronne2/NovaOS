// Copie l'interface (../shell) et le service (../novad/server.js) dans app/ avant l'empaquetage.
const fs = require('fs'), path = require('path');
const out = path.join(__dirname, 'app');
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(path.join(out, 'novad'), { recursive: true });
fs.cpSync(path.join(__dirname, '..', 'shell'), path.join(out, 'shell'), { recursive: true });
// Tous les fichiers du service : une liste écrite à la main a déjà oublié netcfg.js
for (const f of fs.readdirSync(path.join(__dirname, '..', 'novad')).filter(f => /\.(js|json)$/.test(f) && !/^package/.test(f))) fs.copyFileSync(path.join(__dirname, '..', 'novad', f), path.join(out, 'novad', f));
fs.writeFileSync(path.join(out, 'VERSION'), require('./package.json').version + '\n');
console.log('Fichiers NovaOS copiés dans app/');
