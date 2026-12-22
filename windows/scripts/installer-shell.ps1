<#
  NovaOS — remplace l'interface Windows (explorer.exe) par NovaOS pour l'utilisateur courant.
  Usage : clic droit > Exécuter avec PowerShell   (ou : powershell -ExecutionPolicy Bypass -File installer-shell.ps1)
  Retour arrière : desinstaller-shell.ps1, ou Ctrl+Alt+Suppr > Gestionnaire des tâches > Fichier > explorer.exe
#>
$ErrorActionPreference = 'Stop'
$exe = Join-Path $env:LOCALAPPDATA 'Programs\NovaOS\NovaOS.exe'
if (-not (Test-Path -LiteralPath $exe)) {
  # « Copier en tant que chemin d'accès » ajoute des guillemets : on les retire
  $exe = (Read-Host "NovaOS.exe introuvable dans $exe. Indique le chemin complet de NovaOS.exe").Trim().Trim('"')
  if (-not $exe -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) { Write-Host "Fichier introuvable : $exe" -ForegroundColor Red; exit 1 }
}
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
Set-ItemProperty -Path $key -Name 'Shell' -Value "`"$exe`" --shell"
Write-Host "NovaOS sera l'interface de $env:USERNAME à la prochaine ouverture de session." -ForegroundColor Green
# Filet de sécurité : sans lui, NovaOS désinstallé ou abîmé = écran noir à l'ouverture de session
$secours = Join-Path $PSScriptRoot 'secours-shell.ps1'
if (Test-Path -LiteralPath $secours) {
  Write-Host "Windows demande une autorisation : elle sert à rétablir seul l'interface Windows si NovaOS ne démarre plus."
  try {
    $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$secours`" -Installer -Utilisateur `"$env:USERDOMAIN\$env:USERNAME`""
    if ($p.ExitCode -ne 0) { throw "code $($p.ExitCode)" }
  } catch { Write-Warning "Retour automatique non installé ($_). Avant de désinstaller NovaOS, lance desinstaller-shell.ps1." }
}
Write-Host "Secours : Ctrl+Alt+Maj+E dans NovaOS relance l'Explorateur Windows."
$r = Read-Host "Fermer la session maintenant ? (o/n)"
if ($r -eq 'o') { shutdown.exe /l }
