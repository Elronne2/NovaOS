# NovaOS — exécuté automatiquement à la première ouverture de session de Windows.
# Installe NovaOS, en fait l'interface de l'utilisateur, puis ferme la session.
$ErrorActionPreference = 'Continue'
$dir = 'C:\Windows\Setup\NovaOS'
Start-Transcript -Path "$dir\install.log" -Append | Out-Null
$setup = Get-ChildItem $dir -Filter 'NovaOS-*-nsis.exe' | Select-Object -First 1
if (-not $setup) { $setup = Get-ChildItem $dir -Filter 'NovaOS*.exe' | Where-Object Name -notmatch 'portable' | Select-Object -First 1 }
if ($setup) {
  Write-Host "Installation de $($setup.Name)…"
  Start-Process $setup.FullName -ArgumentList '/S' -Wait
} else { Write-Warning "Installeur NovaOS introuvable dans $dir" }
# Google Chrome préinstallé (MSI fourni dans l'ISO, sans Internet)
$chrome = Join-Path $dir 'GoogleChrome.msi'
if (Test-Path $chrome) { Start-Process msiexec.exe -ArgumentList '/i', "`"$chrome`"", '/qn', '/norestart' -Wait }
# Outils recommandés (si winget et Internet sont disponibles)
if (Get-Command winget -ErrorAction SilentlyContinue) {
  $apps = 'Microsoft.VisualStudioCode','KDE.Kdenlive'
  if (-not (Test-Path "$env:ProgramFiles\Google\Chrome\Application\chrome.exe")) { $apps = @('Google.Chrome') + $apps }
  foreach ($id in $apps) {
    Write-Host "Installation de $id…"
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
  }
}
$exe = Join-Path $env:LOCALAPPDATA 'Programs\NovaOS\NovaOS.exe'
if (Test-Path $exe) {
  $key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
  Set-ItemProperty -Path $key -Name 'Shell' -Value "`"$exe`" --shell"
  New-Item -ItemType Directory -Force "$env:USERPROFILE\Desktop" | Out-Null
  Copy-Item "$dir\LISEZMOI-NovaOS.txt" "$env:USERPROFILE\Desktop\" -ErrorAction SilentlyContinue
  # Windows ouvre directement la session et arrive sur l'écran de verrouillage NovaOS (confort, pas une protection : voir LISEZMOI)
  $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
  Set-ItemProperty $wl -Name AutoAdminLogon -Value '1'
  Set-ItemProperty $wl -Name DefaultUserName -Value $env:USERNAME
  Set-ItemProperty $wl -Name DefaultDomainName -Value $env:COMPUTERNAME
  Set-ItemProperty $wl -Name DefaultPassword -Value 'nova'
  Remove-ItemProperty $wl -Name AutoLogonCount -ErrorAction SilentlyContinue
  # Informations système NovaOS (Paramètres > Système > À propos)
  $oem = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation'
  New-Item $oem -Force | Out-Null
  Set-ItemProperty $oem -Name Manufacturer -Value 'NovaOS'
  Set-ItemProperty $oem -Name Model -Value 'NovaOS « Orion »'
  Set-ItemProperty $oem -Name SupportURL -Value 'https://github.com/Elronne2/NovaOS'
  if (Test-Path "$dir\novaos-logo.bmp") { Set-ItemProperty $oem -Name Logo -Value "$dir\novaos-logo.bmp" }
  # Pas d'écran de verrouillage Windows avant NovaOS
  $pol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
  New-Item $pol -Force | Out-Null
  Set-ItemProperty $pol -Name NoLockScreen -Value 1 -Type DWord
  Write-Host 'NovaOS est maintenant l''interface de cet utilisateur.'
  Stop-Transcript | Out-Null
  shutdown.exe /r /t 5
} else { Write-Warning "NovaOS.exe absent : l'interface Windows est conservée."; Stop-Transcript | Out-Null }
