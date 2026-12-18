#!/bin/bash
# Fabrique Windows10-NovaOS.iso à partir de TON ISO officiel de Windows 10 (Linux, ex. Proxmox).
# Usage : bash build-iso-windows.sh /chemin/Win10.iso [/chemin/sortie.iso]
# L'ISO produit contient des fichiers Microsoft : garde-le pour ton usage, ne le publie pas.
set -euo pipefail
SRC="$1"
OUT="${2:-$(dirname "$SRC")/Windows10-NovaOS.iso}"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${NOVA_REPO_API:-https://api.github.com/repos/Elronne2/NovaOS/releases/latest}"
WORK="$(mktemp -d /var/tmp/novaos-iso.XXXX)"
cleanup() { umount "$WORK/mnt" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

command -v xorriso >/dev/null && command -v wimlib-imagex >/dev/null || { apt-get update && apt-get install -y xorriso wimtools; }
command -v curl >/dev/null || apt-get install -y curl

echo "> Extraction de $SRC"
mkdir -p "$WORK/mnt" "$WORK/iso"
mount -o loop,ro "$SRC" "$WORK/mnt"
cp -a "$WORK/mnt/." "$WORK/iso/"
umount "$WORK/mnt"
chmod -R u+w "$WORK/iso"
if [ ! -f "$WORK/iso/sources/install.wim" ] && [ ! -f "$WORK/iso/sources/install.esd" ]; then
  echo "Ce n'est pas un ISO d'installation Windows."; exit 1
fi

# install.wim > 4 Go : on le découpe en .swm (lu nativement par l'installation Windows)
if [ -f "$WORK/iso/sources/install.wim" ] && [ "$(stat -c %s "$WORK/iso/sources/install.wim")" -gt 4000000000 ]; then
  echo "> Découpage de install.wim (> 4 Go)"
  wimlib-imagex split "$WORK/iso/sources/install.wim" "$WORK/iso/sources/install.swm" 3800
  rm -f "$WORK/iso/sources/install.wim"
fi

# Habillage NovaOS de l'installation Windows (fond d'écran du programme d'installation)
if [ -f "$HERE/branding/background_cli.png" ] && [ -f "$WORK/iso/sources/boot.wim" ]; then
  echo "> Habillage NovaOS de l'installation"
  printf 'add %s /sources/background_cli.png\nadd %s /sources/background_svr.png\n' "$HERE/branding/background_cli.png" "$HERE/branding/background_cli.png" | wimlib-imagex update "$WORK/iso/sources/boot.wim" 2 >/dev/null
  cp "$HERE/branding/background_cli.png" "$WORK/iso/sources/background_cli.png" 2>/dev/null || true
  cp "$HERE/branding/novaos-logo.bmp" "$HERE/setup/" 2>/dev/null || true
fi

echo "> Ajout de l'installation automatique NovaOS"
cp "$HERE/autounattend.xml" "$WORK/iso/autounattend.xml"
DEST="$WORK/iso/sources/\$OEM\$/\$\$/Setup/NovaOS"
mkdir -p "$DEST"
cp "$HERE"/setup/* "$DEST/"

if [ -n "${NOVA_SETUP_EXE:-}" ]; then
  cp "$NOVA_SETUP_EXE" "$DEST/"
else
  echo "> Téléchargement de l'installeur NovaOS (dernière Release GitHub)"
  URL="$(curl -fsSL "$REPO" | tr ',' '\n' | grep browser_download_url | grep nsis | head -1 | cut -d '"' -f 4 || true)"
  if [ -n "$URL" ]; then
    curl -fL "$URL" -o "$DEST/$(basename "$URL")"
  else
    echo "Attention : aucune Release avec installeur. Windows sera installé, NovaOS sera à ajouter ensuite (ou relance avec NOVA_SETUP_EXE=chemin)."
  fi
fi

echo "> Google Chrome intégré à l'ISO (installeur entreprise hors ligne)"
curl -fL "https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi" -o "$DEST/GoogleChrome.msi" || echo "Attention : Chrome non téléchargé, il sera installé par winget au premier démarrage."

echo "> Création de $OUT (démarrage BIOS + UEFI)"
xorriso -as mkisofs -iso-level 3 -J -joliet-long -D -N -relaxed-filenames \
  -V "WIN10_NOVAOS" \
  -b boot/etfsboot.com -no-emul-boot -boot-load-size 8 \
  -eltorito-alt-boot -e efi/microsoft/boot/efisys.bin -no-emul-boot \
  -o "$OUT" "$WORK/iso"
echo "OK : ISO prêt : $OUT ($(du -h "$OUT" | cut -f1))"
