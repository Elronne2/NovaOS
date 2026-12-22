<#
  NovaOS — filet de sécurité : si NovaOS.exe manque ou ne démarre plus, l'interface Windows revient toute seule.
  Sans lui, une session dont l'interface (Winlogon\Shell) a disparu n'affiche qu'un écran noir.
  Lancé à chaque ouverture de session par la tâche planifiée « NovaOS-Secours ».
    -Installer  copie ce script hors du dossier de NovaOS et crée la tâche (administrateur)
    -Retirer    supprime la tâche (administrateur)
#>
param([switch]$Installer, [switch]$Retirer, [string]$Utilisateur = "$env:USERDOMAIN\$env:USERNAME")
$tache = 'NovaOS-Secours-' + ($Utilisateur -split '\\')[-1]
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'

if ($Retirer) {
  Unregister-ScheduledTask -TaskName $tache -Confirm:$false -ErrorAction SilentlyContinue
  exit 0
}
if ($Installer) {
  $ErrorActionPreference = 'Stop'
  # Hors du dossier de NovaOS : le script doit survivre à sa désinstallation
  $dossier = Join-Path $env:ProgramData 'NovaOS'
  $cible = Join-Path $dossier 'secours-shell.ps1'
  New-Item -ItemType Directory -Force $dossier | Out-Null
  if ($PSCommandPath -ne $cible) { Copy-Item -LiteralPath $PSCommandPath $cible -Force }
  $t = @{
    TaskName  = $tache
    Action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$cible`""
    Trigger   = New-ScheduledTaskTrigger -AtLogOn -User $Utilisateur
    Principal = New-ScheduledTaskPrincipal -UserId $Utilisateur -LogonType Interactive -RunLevel Limited
    # Par défaut une tâche ne démarre pas sur batterie : il la faut aussi sur un portable
    Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
  }
  Register-ScheduledTask @t -Force | Out-Null
  exit 0
}

# --- À l'ouverture de session
function Get-Interface { (Get-ItemProperty -Path $key -Name 'Shell' -ErrorAction SilentlyContinue).Shell }
function Test-Lance([string]$exe) {
  $session = (Get-Process -Id $PID).SessionId
  $nom = [IO.Path]::GetFileNameWithoutExtension($exe)
  [bool](Get-Process -Name $nom -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
}
$valeur = Get-Interface
if (-not $valeur -or $valeur -notmatch '--shell') { exit 0 }
if ($valeur -match '^\s*"([^"]+)"') { $exe = $Matches[1] } else { $exe = ($valeur -split '\s+--')[0].Trim() }

if (-not (Test-Path -LiteralPath $exe)) {
  # NovaOS désinstallé, déplacé ou mis en quarantaine : retour définitif à Windows
  Remove-ItemProperty -Path $key -Name 'Shell' -ErrorAction SilentlyContinue
  Start-Process explorer.exe
  exit 0
}
Start-Sleep -Seconds 60
if (Test-Lance $exe) { exit 0 }
Start-Process -FilePath $exe -ArgumentList '--shell' -ErrorAction SilentlyContinue
Start-Sleep -Seconds 20
if (Test-Lance $exe) { exit 0 }
# NovaOS plante au démarrage : bureau Windows pour cette session, nouvel essai à la prochaine.
# L'Explorateur n'affiche le bureau et la barre des tâches que s'il est l'interface déclarée : on lève la valeur un instant.
if (-not (Get-Interface)) { exit 0 }
Remove-ItemProperty -Path $key -Name 'Shell' -ErrorAction SilentlyContinue
Start-Process explorer.exe
Start-Sleep -Seconds 10
Set-ItemProperty -Path $key -Name 'Shell' -Value $valeur
