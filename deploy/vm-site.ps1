#Requires -RunAsAdministrator
# NovaOS : IP publique de la VM + site de téléchargement sur le port 80.
# Lancer dans PowerShell (administrateur). Exemples :
#   .\vm-site.ps1 -IP 203.0.113.10 -GW 203.0.113.1   -> IP fixe
#   .\vm-site.ps1 -SansReseau        -> ne touche pas au réseau
param(
  [string]$IP,
  [int]$Prefix = 24,
  [string]$GW,
  [string[]]$DNS = @('1.1.1.1', '8.8.8.8'),
  [switch]$SansReseau
)
$ErrorActionPreference = 'Stop'
if (-not $SansReseau -and (-not $IP -or -not $GW)) { throw 'Indique -IP et -GW, ou -SansReseau pour garder le réseau actuel.' }
$Site = 'C:\NovaOS-Site'
try { Start-Transcript -Path 'C:\NovaOS-Site-install.log' -Append | Out-Null } catch { }

if ($SansReseau) {
  Write-Host '> Réseau : inchangé (-SansReseau)'
} else {
  Write-Host "> Réseau : $IP/$Prefix, passerelle $GW"
  $nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Sort-Object ifIndex | Select-Object -First 1
  if (-not $nic) { throw 'Aucune carte réseau active.' }
  Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled -ErrorAction SilentlyContinue
  Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
  Get-NetRoute -InterfaceIndex $nic.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
  New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $IP -PrefixLength $Prefix -DefaultGateway $GW | Out-Null
  Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $DNS
  Start-Sleep 3
  if (-not (Test-Connection $GW -Count 2 -Quiet)) { Write-Warning "La passerelle $GW ne répond pas." }
}

Write-Host '> Téléchargement du site'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$zip = Join-Path $env:TEMP 'novaos-main.zip'; $tmp = Join-Path $env:TEMP 'novaos-main'
Invoke-WebRequest 'https://github.com/Elronne2/NovaOS/archive/refs/heads/main.zip' -OutFile $zip -UseBasicParsing
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
Expand-Archive $zip $tmp -Force
$src = Get-ChildItem $tmp -Directory | Select-Object -First 1 | ForEach-Object { Join-Path $_.FullName 'site' }
if (-not (Test-Path $src)) { throw 'Dossier site/ introuvable dans l''archive.' }
New-Item $Site -ItemType Directory -Force | Out-Null
Copy-Item "$src\*" $Site -Recurse -Force

Write-Host '> Serveur web (IIS)'
$iis = $false
try {
  $feats = 'IIS-WebServerRole', 'IIS-WebServer', 'IIS-CommonHttpFeatures', 'IIS-StaticContent', 'IIS-DefaultDocument'
  foreach ($f in $feats) {
    $st = (Get-WindowsOptionalFeature -Online -FeatureName $f).State
    if ($st -ne 'Enabled') { Write-Host "  activation $f"; Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart | Out-Null }
  }
  # attendre le service W3SVC (créé par l'activation d'IIS)
  for ($i = 0; $i -lt 60 -and -not (Get-Service W3SVC -ErrorAction SilentlyContinue); $i++) { Start-Sleep 2 }
  Set-Service W3SVC -StartupType Automatic
  Start-Service W3SVC
  (Get-Service W3SVC).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
  Import-Module WebAdministration
  if (-not (Test-Path 'IIS:\Sites\Default Web Site')) { New-Website -Name 'Default Web Site' -Port 80 -PhysicalPath $Site | Out-Null }
  Set-ItemProperty 'IIS:\Sites\Default Web Site' -Name physicalPath -Value $Site
  # type MIME pour les ISO (sinon IIS renvoie 404.3)
  $mime = Get-WebConfigurationProperty -PSPath 'IIS:\' -Filter 'system.webServer/staticContent' -Name '.' | Select-Object -ExpandProperty Collection | Where-Object fileExtension -eq '.iso'
  if (-not $mime) { Add-WebConfigurationProperty -PSPath 'IIS:\' -Filter 'system.webServer/staticContent' -Name '.' -Value @{ fileExtension = '.iso'; mimeType = 'application/octet-stream' } }
  & icacls $Site /grant 'IIS_IUSRS:(OI)(CI)RX' | Out-Null
  Start-Website 'Default Web Site' -ErrorAction SilentlyContinue
  $iis = $true
} catch { Write-Warning "IIS indisponible ($($_.Exception.Message)) : serveur Node de secours." }

if (-not $iis) {
  $node = Get-Command node -ErrorAction SilentlyContinue
  if (-not $node) { throw 'Ni IIS ni Node.js disponibles.' }
  $js = Join-Path $Site 'serve.js'
  @'
const http = require('http'), fs = require('fs'), path = require('path');
const root = __dirname, types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml' };
http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if (p.endsWith('/')) p += 'index.html';
  const f = path.join(root, path.normalize(p).replace(/^(\.\.[\/\\])+/, ''));
  if (!f.startsWith(root)) { r.writeHead(403); return r.end(); }
  fs.readFile(f, (e, d) => { if (e) { r.writeHead(404); return r.end('404'); } r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); r.end(d); });
}).listen(80);
'@ | Set-Content $js -Encoding UTF8
  $act = New-ScheduledTaskAction -Execute $node.Source -Argument "`"$js`""
  $trg = New-ScheduledTaskTrigger -AtStartup
  Register-ScheduledTask 'NovaOS-Site' -Action $act -Trigger $trg -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
  Start-ScheduledTask 'NovaOS-Site'
}

Write-Host '> Pare-feu : port 80'
if (-not (Get-NetFirewallRule -DisplayName 'NovaOS Site HTTP' -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -DisplayName 'NovaOS Site HTTP' -Direction Inbound -Protocol TCP -LocalPort 80 -Action Allow | Out-Null
}
$url = if ($SansReseau) { 'http://localhost/' } else { "http://$IP/" }
try { $c = (Invoke-WebRequest 'http://localhost/' -UseBasicParsing -TimeoutSec 10).StatusCode; Write-Host "Test local : HTTP $c" } catch { Write-Warning "Test local en échec : $($_.Exception.Message)" }
Write-Host "OK : site en ligne sur $url (journal : C:\NovaOS-Site-install.log)"
try { Stop-Transcript | Out-Null } catch { }
