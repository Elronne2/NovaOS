<#
  Fabrique Windows10-NovaOS.iso sur un PC Windows à partir de TON ISO officiel.
  Prérequis : Windows ADK « Outils de déploiement » (fournit oscdimg.exe).
  Usage : powershell -ExecutionPolicy Bypass -File build-iso-windows.ps1 -Source C:\ISO\Win10.iso
  L'installeur NovaOS et Google Chrome sont téléchargés et intégrés, comme avec build-iso-windows.sh.
    -Output C:\ISO\sortie.iso              fichier produit (défaut : à côté de la source)
    -Setup NovaOS-x.y.z-x64-nsis.exe        installeur NovaOS déjà téléchargé
    -Chrome chrome.msi                      Chrome déjà téléchargé
    -SansInstalleur  -SansChrome            ne pas les intégrer
  L'ISO produit contient des fichiers Microsoft : garde-le pour ton usage, ne le publie pas.
#>
param([Parameter(Mandatory)][string]$Source, [string]$Output, [string]$Setup, [string]$Chrome, [switch]$SansInstalleur, [switch]$SansChrome)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # la barre de progression de PowerShell 5.1 ralentit énormément les téléchargements
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$here = $PSScriptRoot
$depot = 'https://api.github.com/repos/Elronne2/NovaOS/releases?per_page=30'
$chromeUrl = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'

# Chemins complets, et vérifications avant les étapes longues
$Source = (Resolve-Path -LiteralPath $Source).ProviderPath
if (-not $Output) { $Output = Join-Path (Split-Path $Source) 'Windows10-NovaOS.iso' }
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
if ($Output -eq $Source) { throw "La sortie écraserait ton ISO d'origine : choisis un autre nom avec -Output." }
if (-not (Test-Path -LiteralPath (Split-Path $Output))) { throw "Dossier de sortie introuvable : $(Split-Path $Output)" }
if ($Setup) {
  $Setup = (Resolve-Path -LiteralPath $Setup).ProviderPath
  if ($Setup -match 'portable[^\\/]*$') { throw "Prends l'installeur « nsis », pas la version portable." }
}
if ($Chrome) { $Chrome = (Resolve-Path -LiteralPath $Chrome).ProviderPath }
$oscdimg = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools" -Recurse -Filter oscdimg.exe -ErrorAction SilentlyContinue | Where-Object FullName -match 'amd64' | Select-Object -First 1
if (-not $oscdimg) { throw "oscdimg.exe introuvable : installe Windows ADK (Outils de déploiement)." }

$work = Join-Path ([IO.Path]::GetTempPath()) ('novaos-iso-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
# Place : une copie de l'ISO dans le dossier temporaire, une autre pour la sortie
$go = (Get-Item -LiteralPath $Source).Length / 1GB + 0.5
$dispo = { param($chemin) (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($chemin))).AvailableFreeSpace / 1GB }
if ($Output -notlike '\\*') {   # dossier réseau : place libre inconnue
  $memeDisque = [IO.Path]::GetPathRoot($work) -eq [IO.Path]::GetPathRoot($Output)
  if ((& $dispo $Output) -lt $go) { throw "Pas assez de place pour l'ISO produit : il faut $([math]::Ceiling($go)) Go libres." }
} else { $memeDisque = $false }
$besoin = $go; if ($memeDisque) { $besoin = 2 * $go }
if ((& $dispo $work) -lt $besoin) { throw "Pas assez de place dans le dossier temporaire $env:TEMP : il faut $([math]::Ceiling($besoin)) Go libres." }

$partiel = "$Output.partiel"
$monte = $false
try {
  New-Item -ItemType Directory "$work\iso", "$work\ajouts" | Out-Null

  # --- Téléchargements, avant les étapes longues
  if ($Setup) {
    $nom = Split-Path $Setup -Leaf
    if ($nom -notlike 'NovaOS-*-nsis.exe') { $nom = 'NovaOS-fourni-nsis.exe' }   # nom attendu par install-novaos.ps1
    Copy-Item -LiteralPath $Setup "$work\ajouts\$nom"
  } elseif ($SansInstalleur) {
    Write-Warning "ISO sans NovaOS (-SansInstalleur) : il sera à installer après Windows."
  } else {
    Write-Host "> Téléchargement de l'installeur NovaOS (dernière Release GitHub qui le contient)"
    $asset = $null
    $aide = "Télécharge-le et relance avec -Setup chemin, ou -SansInstalleur."
    try { $versions = Invoke-RestMethod $depot -UseBasicParsing } catch { throw "GitHub ne répond pas ($_). $aide" }
    foreach ($v in $versions) {
      if ($v.draft -or $v.prerelease) { continue }
      $asset = $v.assets | Where-Object name -match '^NovaOS-[^\\/]*-nsis\.exe$' | Select-Object -First 1
      if ($asset) { break }
    }
    if (-not $asset) { throw "Aucune Release avec installeur NovaOS. $aide" }
    $f = "$work\ajouts\$($asset.name)"
    Invoke-WebRequest $asset.browser_download_url -OutFile $f -UseBasicParsing
    if ((Get-Item -LiteralPath $f).Length -ne $asset.size) { throw "$($asset.name) est incomplet : relance le script." }
    if ($asset.digest -like 'sha256:*') {
      if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $asset.digest.Substring(7)) { throw "L'empreinte SHA-256 de $($asset.name) ne correspond pas à celle de GitHub." }
      Write-Host "  Empreinte SHA-256 vérifiée : $($asset.name)"
    } else { Write-Warning "GitHub ne donne pas d'empreinte pour $($asset.name) : seule sa taille est vérifiée." }
  }
  if (-not $SansChrome) {
    $msi = "$work\ajouts\GoogleChrome.msi"
    try {
      if ($Chrome) { Copy-Item -LiteralPath $Chrome $msi }
      else {
        Write-Host "> Téléchargement de Google Chrome (installeur entreprise hors ligne)"
        Invoke-WebRequest $chromeUrl -OutFile $msi -UseBasicParsing
      }
      $sig = Get-AuthenticodeSignature -LiteralPath $msi
      if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Google LLC') { throw "signature Google non valide ($($sig.Status))" }
    } catch {
      if ($Chrome) { throw }
      Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue
      Write-Warning "Chrome non intégré : $_. Il sera installé par winget au premier démarrage s'il y a Internet."
    }
  }

  # --- Copie de l'ISO
  Write-Host "> Extraction de $Source"
  $img = Mount-DiskImage -ImagePath $Source -PassThru; $monte = $true
  $lettre = ($img | Get-Volume).DriveLetter
  if (-not $lettre) { throw "Windows n'a pas donné de lettre de lecteur à l'ISO : ferme les autres lecteurs virtuels et réessaie." }
  $iso = "$work\iso"   # doit exister avant la copie, sinon le premier dossier de l'ISO prend sa place
  Copy-Item "${lettre}:\*" $iso -Recurse -Force
  Dismount-DiskImage -ImagePath $Source | Out-Null; $monte = $false
  attrib.exe -r "$iso\*" /s /d | Out-Null
  if (-not (Get-ChildItem "$iso\sources" -Filter 'install.*' -ErrorAction SilentlyContinue | Where-Object Extension -in '.wim', '.esd', '.swm')) {
    if (Test-Path "$iso\x64\sources") { throw "Cet ISO regroupe les versions 32 et 64 bits : prends un ISO « 64 bits (x64) » seul." }
    throw "Ce n'est pas un ISO d'installation Windows."
  }
  if (-not (Test-Path "$iso\efi\boot\bootx64.efi")) { throw "Cet ISO n'est pas en 64 bits : NovaOS et le démarrage UEFI demandent la version x64." }
  foreach ($b in 'boot\etfsboot.com', 'efi\microsoft\boot\efisys.bin', 'sources\boot.wim') { if (-not (Test-Path "$iso\$b")) { throw "$b absent : l'ISO est incomplet." } }

  # --- Ajout de NovaOS
  Write-Host "> Ajout de l'installation automatique NovaOS"
  $xml = [IO.File]::ReadAllText("$here\autounattend.xml")
  # L'ISO n'est pas en français : langue d'affichage de l'ISO, clavier et formats français conservés
  if (Test-Path "$iso\sources\lang.ini") {
    $section = ''; $langues = @()
    foreach ($l in Get-Content "$iso\sources\lang.ini") {
      if ($l -match '^\s*\[(.+)\]') { $section = $Matches[1] }
      elseif ($section -eq 'Available UI Languages' -and $l -match '^\s*([A-Za-z0-9-]+)\s*=') { $langues += $Matches[1] }
    }
    if ($langues -and $langues -notcontains 'fr-fr') {
      Write-Warning "Cet ISO n'est pas en français. Windows sera affiché en « $($langues[0]) »."
      $xml = $xml.Replace('<UILanguage>fr-FR</UILanguage>', "<UILanguage>$($langues[0])</UILanguage>")
    }
  }
  $oem = "$iso\sources\`$OEM`$\`$`$"; $dest = "$oem\Setup\NovaOS"
  New-Item -ItemType Directory -Force $dest, "$oem\Panther" | Out-Null
  # Deux fois le même fichier : sinon Rufus propose « Personnaliser l'installation de Windows », coché par défaut,
  # et son propre fichier remplace le nôtre (ni compte « nova », ni NovaOS)
  foreach ($x in "$iso\autounattend.xml", "$oem\Panther\unattend.xml") { [IO.File]::WriteAllText($x, $xml, (New-Object Text.UTF8Encoding $false)) }
  Copy-Item "$here\setup\*" $dest
  Copy-Item "$here\..\scripts\secours-shell.ps1" $dest
  Copy-Item "$here\branding\novaos-logo.bmp" $dest -ErrorAction SilentlyContinue
  # Fond d'écran NovaOS dans boot.wim : seulement avec build-iso-windows.sh (cosmétique)
  Copy-Item "$work\ajouts\*" $dest
  # Empreintes relues au premier démarrage : une clé USB fatiguée abîme parfois les fichiers
  $empreintes = @(Get-ChildItem $dest -File | Where-Object Extension -in '.exe', '.msi' | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower() + '  ' + $_.Name })
  [IO.File]::WriteAllLines("$dest\empreintes.txt", [string[]]$empreintes)

  Write-Host "> Création de $Output (démarrage BIOS + UEFI)"
  & $oscdimg.FullName -m -o -u2 -udfver102 -lWIN10_NOVAOS "-bootdata:2#p0,e,b$iso\boot\etfsboot.com#pEF,e,b$iso\efi\microsoft\boot\efisys.bin" $iso $partiel
  if ($LASTEXITCODE -ne 0) { throw "oscdimg a échoué (code $LASTEXITCODE) : aucun ISO n'a été produit." }
  Move-Item -LiteralPath $partiel $Output -Force
  Write-Host "ISO prêt : $Output" -ForegroundColor Green
  Write-Host "Clé USB avec Rufus : schéma GPT, système de destination UEFI. Si Rufus propose « Personnaliser l'installation de Windows », décoche tout : ses réglages remplaceraient ceux de NovaOS."
} finally {
  if ($monte) { Dismount-DiskImage -ImagePath $Source -ErrorAction SilentlyContinue | Out-Null }
  Remove-Item -LiteralPath $partiel -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
