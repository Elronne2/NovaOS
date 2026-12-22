# NovaOS — rétablit l'interface Windows classique pour l'utilisateur courant.
# (La tâche « NovaOS-Secours » ne fait plus rien une fois cette valeur supprimée.)
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
Remove-ItemProperty -Path $key -Name 'Shell' -ErrorAction SilentlyContinue
if ((Get-ItemProperty -Path $key -Name 'Shell' -ErrorAction SilentlyContinue).Shell) {
  Write-Host "Impossible de modifier le registre : l'interface NovaOS est toujours active." -ForegroundColor Red
  exit 1
}
Write-Host "Interface Windows rétablie. Elle s'appliquera à la prochaine ouverture de session." -ForegroundColor Green
Start-Process explorer.exe
