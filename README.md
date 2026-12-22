# ✦ NovaOS

**NovaOS** est un bureau (barre de menus, Dock, fenêtres, Lanceur, recherche rapide) pensé pour les **administrateurs de serveurs**. Il réunit des outils Proxmox, serveurs dédiés, VPS, SSH et réseau, ainsi que **Nova**, un assistant propulsé par **Gemini**.

Le nom, le logo, les icônes, les couleurs et les fonds d'écran sont propres à NovaOS.

**[Site et téléchargements](https://elronne2.github.io/NovaOS/)** · [Toutes les versions](https://github.com/Elronne2/NovaOS/releases)

| Édition | Ce que c'est | Fichier |
|---|---|---|
| **Linux 64 bits** | Système complet à démarrer depuis une clé (Debian 12 + bureau NovaOS en plein écran, Google Chrome inclus) | `NovaOS-x.y.z-amd64.iso`, parfois en plusieurs parties |
| **Linux 32 bits** | Le même bureau pour les PC anciens | Dépôt [NovaOS-i686](https://github.com/Elronne2/NovaOS-i686) |
| **Windows 10** (64 bits) | Une application qui peut remplacer le bureau de Windows | `NovaOS-x.y.z-x64-nsis.exe` (installeur) ou `-portable.exe` |
| **Windows 10 sur clé USB** | Windows et NovaOS installés ensemble, à partir de ton propre ISO de Windows | À fabriquer avec `windows/autoinstall/` |
| **Serveur** | L'interface servie par `novad`, à ouvrir dans un navigateur | `deploy/install-serveur.sh` |

> **Pourquoi pas d'ISO Windows à télécharger ?** Windows appartient à Microsoft et sa licence interdit de redistribuer un ISO modifié. Le script l'assemble chez toi, à partir de ton ISO officiel. Il faut ta propre licence Windows.

---

## Fonctionnalités

**Bureau**
- Écran de démarrage, écran de connexion avec horloge, verrouillage (Ctrl+L)
- Barre de menus, centre de contrôle, état des serveurs, Dock avec grossissement et masquage automatique
- Fenêtres déplaçables et redimensionnables, réduction, agrandissement
- Lanceur (F4), recherche rapide (Alt+Espace) : applications, serveurs, calculs, fichiers de l'espace NovaOS
- Mode clair ou sombre, 5 fonds d'écran, 7 couleurs d'accentuation

**Applications**
- **Navigateur** : sur Windows, une fenêtre basée sur Chromium avec barre d'adresse, précédent, suivant et actualiser. Ses sites sont séparés des données du bureau, et micro, caméra et position sont demandés. Sur l'ISO Linux, il ouvre Google Chrome.
- **Réseau** : cartes, Wi-Fi, IP automatique (DHCP) ou fixe, passerelle et DNS (NetworkManager sur Linux, outils de Windows avec confirmation administrateur sur Windows)
- **Boutique** : VS Code, Kdenlive, OBS Studio, GIMP, Blender, VLC, LibreOffice… installés avec winget sur Windows et depuis Flathub sur Linux
- **Mode Jeux / Travail** : Jeux coupe les animations et les flous de NovaOS et demande au système ses performances maximales (avec le Mode Jeu sur Windows) ; Travail revient aux réglages équilibrés. L'effet dépend du matériel, il est souvent nul dans une VM.
- **Notes, Calculatrice, Moniteur, Réglages**
- **Fichiers** et **Terminal** (novash) travaillent dans un espace propre à NovaOS, pas sur le disque de la machine. Pour un vrai terminal, utilise la Console SSH, ou PowerShell depuis le menu NovaOS sur Windows.

**Outils serveur**
- **Proxmox** : nœuds, VM, conteneurs LXC et stockage via l'API Proxmox VE (jeton API). Démarrer, arrêter et redémarrer les invités, sur un ou plusieurs datacenters
- **Serveurs** : inventaire des dédiés, VPS et hyperviseurs. Le port SSH de chacun est testé chaque minute tant que NovaOS est ouvert, avec une alerte s'il ne répond plus
- **Console SSH** : vrai terminal (xterm.js + ssh2), par mot de passe ou clé privée
- **Outils réseau** : ping TCP, test de port, DNS (A, AAAA, MX, TXT, NS, CNAME, SOA, PTR), calcul de sous-réseau, test des ports courants

**Nova, l'assistant (Gemini)**
- S'ouvre avec Ctrl+Espace ou l'orbe de la barre de menus
- Peut agir : ouvrir des applications, lire l'état de la machine, lister et piloter les VM Proxmox, tester un port, résoudre un nom DNS
- Il faut ta propre clé API, créée sur [Google AI Studio](https://aistudio.google.com), à coller dans Réglages › Assistant Nova
- Lecture à voix haute si une voix française est installée sur le système (les ISO Linux n'en ajoutent pas). La dictée dépend du navigateur et n'est pas disponible dans NovaOS pour Windows

---

## Installer

### Linux 64 bits
1. Télécharge `NovaOS-x.y.z-amd64.iso` depuis les [Releases](https://github.com/Elronne2/NovaOS/releases).
   GitHub limite chaque fichier à 2 Go. Si l'ISO est publié en parties, mets-les toutes dans le même dossier et assemble-les :
   ```bash
   cat NovaOS-x.y.z-amd64.iso.part* > NovaOS-x.y.z-amd64.iso      # Linux, macOS
   copy /b NovaOS-x.y.z-amd64.iso.part00+NovaOS-x.y.z-amd64.iso.part01 NovaOS-x.y.z-amd64.iso   & rem Windows, invite de commandes
   ```
   L'empreinte `.sha256` est celle de l'ISO assemblé.
2. Écris-le sur une clé USB (Rufus, balenaEtcher, Ventoy) ou monte-le comme CD dans une VM.
3. Démarre dessus : NovaOS s'ouvre en session live, sans toucher au disque, et te fait choisir le mot de passe de son écran de verrouillage.
4. Pour l'installer, double-clique sur « Installer NovaOS » sur le bureau, ou choisis l'installation dans le menu de démarrage. Sauvegarde tes fichiers avant.

Sans installation, la session utilise le compte `nova`, mot de passe `nova`. Ce compte n'est pas copié sur le disque : une fois installé, NovaOS utilise le compte que tu crées dans l'assistant. Le mot de passe de l'écran de verrouillage NovaOS est distinct.

> **⚠️ Installé avec la version 1.5.0 ou plus ancienne ?** Le compte administrateur `nova`, au mot de passe connu de tous, est resté sur ton disque. Ctrl+Alt+F2, connecte-toi avec `nova`, tape `passwd`, puis reviens avec Ctrl+Alt+F1.

### Windows 10
1. Installe `NovaOS-x.y.z-x64-nsis.exe`, ou lance la version portable pour essayer. NovaOS s'ouvre dans une fenêtre. L'installeur n'est pas signé : SmartScreen peut prévenir que l'éditeur est inconnu.
2. Pour remplacer le bureau de Windows, lance ceci dans PowerShell, puis ferme ta session :
   ```powershell
   powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\NovaOS\resources\scripts\installer-shell.ps1"
   ```
3. Pour revenir en arrière, lance `desinstaller-shell.ps1` dans le même dossier. **Fais-le avant de désinstaller NovaOS**, sinon ta session peut s'ouvrir sans bureau.

Raccourcis : Ctrl+Alt+Maj+E ouvre l'Explorateur classique, Ctrl+Alt+N fait revenir NovaOS. En secours : Ctrl+Alt+Suppr › Gestionnaire des tâches › Fichier › `explorer.exe`. En cas de souci d'affichage, lance `NovaOS.exe --sans-gpu`.

### Windows 10 + NovaOS sur clé USB
Pour installer un PC de zéro avec ton propre ISO de Windows 10 (64 bits).

1. Fabrique l'ISO sur une machine Debian ou Proxmox, en root :
   ```bash
   apt install -y git
   git clone https://github.com/Elronne2/NovaOS
   bash NovaOS/windows/autoinstall/build-iso-windows.sh Win10.iso
   ```
   Tu obtiens `Windows10-NovaOS.iso` à côté de l'original. Le script y ajoute l'installeur NovaOS de la dernière Release et Google Chrome.
   Sur Windows, `build-iso-windows.ps1 -Source Win10.iso -Setup NovaOS-x.y.z-x64-nsis.exe` fait de même avec l'ADK de Windows (Outils de déploiement), sans intégrer Chrome.
2. Écris-le sur une clé avec Rufus : schéma de partition GPT, système de destination UEFI. Si Rufus propose de personnaliser l'installation de Windows, décoche tout : ses réglages remplaceraient ceux de NovaOS.
3. Installe Windows : tu choisis l'édition et le disque. À la première ouverture de session, NovaOS et Chrome s'installent tout seuls, puis VS Code et Kdenlive si winget et Internet sont disponibles. NovaOS devient le bureau et le PC redémarre.

Cet ISO contient des fichiers Microsoft : garde-le pour ton usage, ne le publie pas.

> **⚠️ Change le mot de passe du compte Windows.** L'installation crée un compte administrateur `nova` avec le mot de passe `nova`, connu de tous, et Windows ouvre cette session tout seul au démarrage. L'écran NovaOS évite les regards indiscrets mais ne protège pas le PC. Fais Ctrl+Alt+Suppr › « Modifier un mot de passe » : Windows le demandera ensuite au démarrage.

### Serveur ou conteneur LXC
En root, sur Debian ou Ubuntu :
```bash
curl -fsSL https://raw.githubusercontent.com/Elronne2/NovaOS/main/deploy/install-serveur.sh | bash
```
NovaOS répond ensuite sur le port 7070, par défaut en **mode démo** (`NOVA_DEMO=1`) : SSH, réglages et actions Proxmox sont coupés. Garde-le malgré tout sur un réseau de confiance.

Avec `NOVA_DEMO=0`, les outils réels sont actifs. Ne l'expose que derrière un VPN ou un reverse proxy authentifié, et ouvre-le tout de suite : le premier visiteur choisit le mot de passe.

---

## Architecture

```
shell/            Interface (HTML/CSS/JS, sans framework)
novad/            Service local Node.js : sert l'interface et fournit l'API
  server.js       système, serveurs, Proxmox, SSH, Nova, Boutique, performances
  netcfg.js       Wi-Fi, Ethernet et adresse IP
windows/          NovaOS pour Windows 10 (Electron), navigateur et scripts de remplacement du bureau
  autoinstall/    Fabrication de l'ISO Windows 10 + NovaOS
iso/              Configuration live-build de l'ISO (Debian 12, cage + Chromium en kiosque)
deploy/           Installation sur un serveur ou un conteneur LXC
site/             Site de téléchargement (GitHub Pages)
```

Les secrets (clé Gemini, jetons Proxmox, mots de passe SSH enregistrés) restent sur la machine, dans le dossier `.novaos` de l'utilisateur. Ils n'y sont pas chiffrés : sur Linux, seul ce compte peut lire les fichiers (droits 600). Ils ne sont jamais renvoyés à l'interface.

Quand tu utilises Nova, Google reçoit tes messages et ce que Nova consulte pour y répondre : état de la machine, inventaire des serveurs, liste des VM. Les mots de passe et les jetons n'en font pas partie.

## Développer

```bash
cd novad && npm install && npm start      # http://127.0.0.1:7070
cd windows && npm install && npm start    # version Windows en fenêtre
sudo bash iso/build.sh                    # ISO (Debian/Ubuntu, root)
```

## Publier une version
Crée un tag `vX.Y.Z` : GitHub Actions construit l'ISO et l'installeur Windows, puis les joint à la Release. Si l'ISO atteint 2 Go, il est découpé en parties. Une modification de `site/` sur `main` republie le site.

## Licence
[MIT](LICENSE)
