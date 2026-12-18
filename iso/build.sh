#!/bin/bash
# Construit l'ISO NovaOS (Debian 12 + bureau NovaOS en mode kiosque).
# À lancer en root sur Debian/Ubuntu, ou via le workflow GitHub Actions « Construire l'ISO ».
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"
VERSION="${NOVA_VERSION:-1.0.0}"

apt-get update
apt-get install -y live-build debootstrap squashfs-tools xorriso isolinux syslinux-common grub-pc-bin grub-efi-amd64-bin mtools dosfstools ca-certificates

# Copie de NovaOS dans l'image
rm -rf config/includes.chroot/opt/novaos
mkdir -p config/includes.chroot/opt/novaos
cp -r "$ROOT/shell" "$ROOT/novad" config/includes.chroot/opt/novaos/
rm -rf config/includes.chroot/opt/novaos/novad/node_modules
echo "$VERSION" > config/includes.chroot/opt/novaos/VERSION

lb clean --purge || true
lb config \
  --distribution bookworm \
  --architectures amd64 \
  --binary-images iso-hybrid \
  --archive-areas "main contrib non-free non-free-firmware" \
  --debian-installer live \
  --debian-installer-gui true \
  --iso-application "NovaOS" \
  --iso-volume "NovaOS $VERSION" \
  --iso-publisher "NovaOS" \
  --memtest none \
  --chroot-squashfs-compression-type xz \
  --bootappend-live "boot=live components quiet splash hostname=novaos username=nova locales=fr_FR.UTF-8 keyboard-layouts=fr timezone=Europe/Paris"
lb build
mkdir -p "$ROOT/dist"
mv -f live-image-amd64.hybrid.iso "$ROOT/dist/NovaOS-$VERSION-amd64.iso"
( cd "$ROOT/dist" && sha256sum "NovaOS-$VERSION-amd64.iso" > "NovaOS-$VERSION-amd64.iso.sha256"
  # GitHub refuse les fichiers de plus de 2 Go : on découpe si besoin
  if [ "$(stat -c %s "NovaOS-$VERSION-amd64.iso")" -ge 2000000000 ]; then
    split -b 1900M -d "NovaOS-$VERSION-amd64.iso" "NovaOS-$VERSION-amd64.iso.part"
    rm -f "NovaOS-$VERSION-amd64.iso"
    echo "Assembler : cat NovaOS-$VERSION-amd64.iso.part* > NovaOS-$VERSION-amd64.iso  (Windows : copy /b NovaOS-$VERSION-amd64.iso.part00+NovaOS-$VERSION-amd64.iso.part01 NovaOS-$VERSION-amd64.iso)" > LISEZMOI-ISO-en-parties.txt
  fi )
echo "ISO prête : dist/NovaOS-$VERSION-amd64.iso"
