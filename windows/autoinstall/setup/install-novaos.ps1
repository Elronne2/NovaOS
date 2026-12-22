# NovaOS — exécuté automatiquement à la première ouverture de session de Windows (droits administrateur).
# Installe NovaOS, en fait l'interface de l'utilisateur, ajoute Chrome et des outils, puis redémarre.
# Codes de sortie : 0 = NovaOS est l'interface ; 1 = l'interface Windows est conservée.
param([switch]$Reprise)   # relance automatique après une coupure
$ErrorActionPreference = 'Continue'
$dir = $PSScriptRoot
$exe = Join-Path $env:LOCALAPPDATA 'Programs\NovaOS\NovaOS.exe'
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
$wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$tacheReprise = 'NovaOS-Installation'

# Relancé à la main sans droits administrateur : on les demande
function Test-Admin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
if (-not (Test-Admin)) {
  Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  exit 0
}
Start-Transcript -Path (Join-Path $dir 'install.log') -Append | Out-Null

# --- Outils
# Lance un programme et rend son code de sortie ; -1 s'il ne démarre pas ou dépasse le délai
function Invoke-Programme([string]$Fichier, [string]$Arguments, [int]$Secondes) {
  try { $p = Start-Process -FilePath $Fichier -ArgumentList $Arguments -PassThru -ErrorAction Stop } catch { Write-Warning "$Fichier : $_"; return -1 }
  $null = $p.Handle   # sans cette lecture, Windows PowerShell 5.1 perd le code de sortie
  if (-not $p.WaitForExit($Secondes * 1000)) {
    Write-Warning "$Fichier : arrêté après $Secondes secondes."
    try { $p.Kill() } catch { }
    return -1
  }
  return $p.ExitCode
}
# Compare un fichier à l'empreinte calculée pendant la fabrication de l'ISO (copie sur la clé USB abîmée)
function Test-Empreinte([string]$Fichier) {
  $liste = Join-Path $dir 'empreintes.txt'
  if (-not (Test-Path -LiteralPath $liste)) { return $true }
  $nom = Split-Path $Fichier -Leaf
  foreach ($l in Get-Content -LiteralPath $liste -Encoding UTF8) {
    if ($l -match '^([0-9a-fA-F]{64})\s+\*?(.+)$' -and $Matches[2] -eq $nom) {
      if ((Get-FileHash -LiteralPath $Fichier -Algorithm SHA256).Hash -eq $Matches[1]) { return $true }
      Write-Warning "$nom est abîmé (empreinte différente) : refais la clé USB."
      return $false
    }
  }
  return $true   # fichier ajouté à la main après coup
}
# Connexion automatique avec le mot de passe d'origine : confort, pas une protection (voir LISEZMOI)
function Set-OuvertureAuto([bool]$Active) {
  if ($env:USERNAME -ne 'nova') { return }
  if ($Active) {
    Set-ItemProperty $wl -Name AutoAdminLogon -Value '1'
    Set-ItemProperty $wl -Name DefaultUserName -Value $env:USERNAME
    Set-ItemProperty $wl -Name DefaultDomainName -Value $env:COMPUTERNAME
    Set-ItemProperty $wl -Name DefaultPassword -Value 'nova'
    Remove-ItemProperty $wl -Name AutoLogonCount -ErrorAction SilentlyContinue
  } else {
    Set-ItemProperty $wl -Name AutoAdminLogon -Value '0'
    Remove-ItemProperty $wl -Name DefaultPassword -ErrorAction SilentlyContinue
  }
}
function Set-Registre([string]$Cle, [string]$Nom, $Valeur, [string]$Type = 'String') {
  if (-not (Test-Path $Cle)) { New-Item $Cle -Force | Out-Null }   # -Force sur une clé existante l'effacerait
  Set-ItemProperty $Cle -Name $Nom -Value $Valeur -Type $Type
}
function Stop-Reprise { Unregister-ScheduledTask -TaskName $tacheReprise -Confirm:$false -ErrorAction SilentlyContinue }

# --- 1. Notice sur le bureau (elle donne le mot de passe), même si la suite échoue
$bureau = [Environment]::GetFolderPath('Desktop')
if (-not $bureau) { $bureau = Join-Path $env:USERPROFILE 'Desktop' }
New-Item -ItemType Directory -Force $bureau | Out-Null
Copy-Item (Join-Path $dir 'LISEZMOI-NovaOS.txt') $bureau -ErrorAction SilentlyContinue
$echec = Join-Path $bureau 'NovaOS non installé.txt'

# --- 2. Reprise après une coupure : Windows ne lance ce script qu'une seule fois
if (-not $Reprise) {
  try {
    $t = @{
      TaskName  = $tacheReprise
      Action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Reprise"
      Trigger   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
      Principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
      Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    }
    Register-ScheduledTask @t -Force -ErrorAction Stop | Out-Null
  } catch { Write-Warning "Reprise automatique indisponible : $_" }
}
Set-OuvertureAuto $true

# --- 3. NovaOS
$valeur = "`"$exe`" --shell"
$fait = $Reprise -and (Test-Path -LiteralPath $exe) -and ((Get-ItemProperty $key -Name Shell -ErrorAction SilentlyContinue).Shell -eq $valeur)
$ok = $fait
if (-not $fait) {
  $setup = Get-ChildItem $dir -Filter 'NovaOS*.exe' | Where-Object Name -notmatch 'portable' |
    Sort-Object @{ e = { $_.Name -like '*-nsis.exe' }; Descending = $true }, @{ e = 'LastWriteTime'; Descending = $true } | Select-Object -First 1
  if (-not $setup) {
    Write-Warning "Installeur NovaOS introuvable dans $dir"
    $ok = Test-Path -LiteralPath $exe
  } elseif (Test-Empreinte $setup.FullName) {
    foreach ($essai in 1, 2) {
      Write-Host "Installation de $($setup.Name)… (essai $essai)"
      $code = Invoke-Programme $setup.FullName '/S /currentuser' 900
      Write-Host "Installeur NovaOS : code $code"
      $ok = ($code -eq 0) -and (Test-Path -LiteralPath $exe)
      if ($ok) { break }
      Start-Sleep -Seconds 5
    }
  }
  if ($ok) {
    if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name 'Shell' -Value $valeur
    $ok = (Get-ItemProperty $key -Name Shell -ErrorAction SilentlyContinue).Shell -eq $valeur
  }
}
if ($ok) {
  Remove-Item -LiteralPath $echec -ErrorAction SilentlyContinue
  # Si NovaOS disparaît ou plante, l'interface Windows revient seule
  $secours = Join-Path $dir 'secours-shell.ps1'
  if (Test-Path -LiteralPath $secours) {
    $code = Invoke-Programme 'powershell.exe' "-NoProfile -ExecutionPolicy Bypass -File `"$secours`" -Installer" 120
    if ($code -ne 0) { Write-Warning "Retour automatique à Windows non installé (code $code)." }
  }
  # Informations système NovaOS (Paramètres > Système > À propos)
  $oem = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation'
  Set-Registre $oem 'Manufacturer' 'NovaOS'
  Set-Registre $oem 'Model' 'NovaOS « Orion »'
  Set-Registre $oem 'SupportURL' 'https://github.com/Elronne2/NovaOS'
  $logo = Join-Path $dir 'novaos-logo.bmp'
  if (Test-Path -LiteralPath $logo) { Set-Registre $oem 'Logo' $logo }
  # Pas d'écran de verrouillage Windows avant NovaOS
  Set-Registre 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' 'NoLockScreen' 1 'DWord'
  Write-Host 'NovaOS est maintenant l''interface de cet utilisateur.'
} else {
  Write-Warning "NovaOS n'est pas installé : l'interface Windows est conservée."
  Set-OuvertureAuto $false
  Set-Content -LiteralPath $echec -Encoding UTF8 -Value @"
Windows est installé, mais pas NovaOS.
Mot de passe Windows du compte « nova » : nova (à changer : Ctrl+Alt+Suppr > Modifier un mot de passe).

Pour ajouter NovaOS :
1. Connecte le PC à Internet.
2. Télécharge l'installeur NovaOS-…-nsis.exe : https://github.com/Elronne2/NovaOS/releases
3. Lance-le, puis ouvre le dossier %LOCALAPPDATA%\Programs\NovaOS\resources\scripts :
   clic droit sur installer-shell.ps1 > Exécuter avec PowerShell.

Détails de l'échec : $dir\install.log
"@
}

# --- 4. Google Chrome (MSI fourni dans l'ISO, sans Internet)
$chrome = Join-Path $dir 'GoogleChrome.msi'
$chromeExe = Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'
if ((Test-Path -LiteralPath $chrome) -and -not (Test-Path -LiteralPath $chromeExe) -and (Test-Empreinte $chrome)) {
  $sig = Get-AuthenticodeSignature -LiteralPath $chrome
  if ($sig.Status -in 'NotSigned', 'HashMismatch' -or $sig.SignerCertificate.Subject -notmatch 'O=Google LLC') {
    Write-Warning "GoogleChrome.msi n'est pas signé par Google ($($sig.Status)) : non installé."
  } else {
    foreach ($essai in 1..3) {
      Write-Host 'Installation de Google Chrome…'
      $code = Invoke-Programme 'msiexec.exe' "/i `"$chrome`" /qn /norestart" 900
      Write-Host "Google Chrome : code $code"
      if ($code -ne 1618) { break }   # 1618 : une autre installation est en cours
      Start-Sleep -Seconds 60
    }
  }
}
if (Test-Path -LiteralPath $chromeExe) { Remove-Item -LiteralPath $chrome -ErrorAction SilentlyContinue }   # environ 130 Mo
Stop-Reprise   # l'essentiel est fait : une coupure pendant la suite est sans gravité

# --- 5. Outils recommandés, seulement avec winget et Internet, 20 minutes au plus en tout
$internet = $false
try { $internet = (Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 10).Content -match 'Microsoft Connect Test' } catch { }
if (-not $internet) { Write-Host "Pas d'Internet : outils recommandés non installés." }
elseif (Get-Command winget -ErrorAction SilentlyContinue) {
  $fin = (Get-Date).AddMinutes(20)
  $apps = 'Microsoft.VisualStudioCode', 'KDE.Kdenlive'
  if (-not (Test-Path -LiteralPath $chromeExe)) { $apps = @('Google.Chrome') + $apps }
  foreach ($id in $apps) {
    $reste = [int]($fin - (Get-Date)).TotalSeconds
    if ($reste -lt 30) { Write-Host "Délai atteint : $id non installé."; continue }
    Write-Host "Installation de $id…"
    $code = Invoke-Programme 'winget' "install --id $id -e --silent --accept-package-agreements --accept-source-agreements" $reste
    Write-Host "$id : code $code"
  }
}

# --- 6. Redémarrage sur NovaOS (pas après une reprise où NovaOS tournait déjà)
if ($ok -and -not $fait) {
  Write-Host 'Redémarrage…'
  Stop-Transcript | Out-Null
  shutdown.exe /r /t 5
  if ($LASTEXITCODE -ne 0) { Restart-Computer -Force }
  exit 0
}
Stop-Transcript | Out-Null
if ($ok) { exit 0 } else { exit 1 }
