#!/bin/bash
# Fabrique Windows10-NovaOS.iso à partir de TON ISO officiel de Windows 10 (Linux, ex. Proxmox).
# Usage : bash build-iso-windows.sh /chemin/Win10.iso [/chemin/sortie.iso]
# L'ISO produit contient des fichiers Microsoft : garde-le pour ton usage, ne le publie pas.
#
# Réglages facultatifs (variables d'environnement) :
#   NOVA_SETUP_EXE=/chemin/NovaOS-x.y.z-x64-nsis.exe   installeur NovaOS déjà téléchargé
#   NOVA_CHROME_MSI=/chemin/chrome.msi                 Chrome déjà téléchargé (« non » : ne pas l'intégrer)
#   NOVA_SANS_INSTALLEUR=1                             accepter un ISO sans NovaOS
#   NOVA_TMP=/dossier                                  dossier de travail (défaut : /var/tmp)
set -euo pipefail
fail() { echo "Erreur : $*" >&2; exit 1; }

[ $# -ge 1 ] || { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[ -f "$1" ] || fail "ISO introuvable : $1"
SRC="$(readlink -f "$1")"
OUT="${2:-$(dirname "$SRC")/Windows10-NovaOS.iso}"
[ -d "$(dirname "$OUT")" ] || fail "dossier de sortie introuvable : $(dirname "$OUT")"
[ ! -d "$OUT" ] || fail "la sortie doit être un fichier .iso, pas un dossier : $OUT"
if [ -e "$OUT" ] && [ "$SRC" -ef "$OUT" ]; then fail "la sortie écraserait ton ISO d'origine : indique un autre nom en 2e paramètre."; fi
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${NOVA_REPO_API:-https://api.github.com/repos/Elronne2/NovaOS/releases?per_page=30}"
CHROME_URL="https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi"
FAT32_MAX=4294967295   # plus gros fichier possible sur une clé FAT32
PART_MIO=3800          # taille des morceaux de install.wim

# Installeur fourni à la main : on vérifie tout de suite, pas après une demi-heure de copie
is_exe() { [ "$(head -c 2 "$1")" = MZ ]; }
is_msi() { [ "$(head -c 8 "$1" | od -An -tx1 | tr -d ' \n')" = d0cf11e0a1b11ae1 ]; }
SETUP="${NOVA_SETUP_EXE:-}"
if [ -n "$SETUP" ]; then
  [ -f "$SETUP" ] || fail "NOVA_SETUP_EXE introuvable : $SETUP"
  is_exe "$SETUP" || fail "NOVA_SETUP_EXE n'est pas un programme Windows : $SETUP"
  case "$(basename "$SETUP" | tr '[:upper:]' '[:lower:]')" in *portable*) fail "prends l'installeur « nsis », pas la version portable." ;; esac
fi
CHROME="${NOVA_CHROME_MSI:-}"
if [ -n "$CHROME" ] && [ "$CHROME" != non ]; then
  [ -f "$CHROME" ] || fail "NOVA_CHROME_MSI introuvable : $CHROME"
  is_msi "$CHROME" || fail "NOVA_CHROME_MSI n'est pas un fichier .msi : $CHROME"
fi

need=()
command -v xorriso >/dev/null || need+=(xorriso)
command -v wimlib-imagex >/dev/null || need+=(wimtools)
command -v curl >/dev/null || need+=(curl)
command -v jq >/dev/null || need+=(jq)
if [ ${#need[@]} -gt 0 ]; then
  [ "$(id -u)" = 0 ] || fail "il manque ${need[*]} : relance en root, ou installe-les."
  apt-get update && apt-get install -y "${need[@]}"
fi

WORK="$(mktemp -d "${NOVA_TMP:-/var/tmp}/novaos-iso.XXXXXX")"
PART="$OUT.partiel"
cleanup() {
  if mountpoint -q "$WORK/mnt" 2>/dev/null; then umount "$WORK/mnt" 2>/dev/null || umount -l "$WORK/mnt" || true; fi
  rm -rf --one-file-system "$WORK"; rm -f "$PART"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
mkdir -p "$WORK/mnt" "$WORK/iso" "$WORK/ajouts"

# --- Ouverture de l'ISO : montage, ou 7z si le montage est refusé (conteneur LXC, utilisateur normal)
MOUNTED=
if [ "$(id -u)" = 0 ] && { mount -t udf -o loop,ro "$SRC" "$WORK/mnt" || mount -o loop,ro "$SRC" "$WORK/mnt"; } 2>/dev/null; then
  MOUNTED=1
elif ! command -v 7z >/dev/null; then
  [ "$(id -u)" = 0 ] || fail "impossible de monter l'ISO : relance en root, ou installe p7zip-full."
  echo "> Montage impossible ici, installation de 7z"
  apt-get update && apt-get install -y p7zip-full
fi

# --- Espace disque. Sans montage, install.wim existe un moment en double (entier + découpé)
free_kib() { df -Pk "$1" | awk 'NR==2 {print $4}'; }
SRC_KIB=$(( $(stat -c %s "$SRC") / 1024 ))
MARGE=$((512 * 1024))
W=$((SRC_KIB + MARGE)); [ -n "$MOUNTED" ] || W=$((SRC_KIB * 2 + MARGE))
O=$((SRC_KIB + MARGE))
if [ "$(stat -c %d "$WORK")" = "$(stat -c %d "$(dirname "$OUT")")" ]; then W=$((W + O)); O=0; fi
[ "$(free_kib "$WORK")" -ge "$W" ] || fail "pas assez de place dans ${NOVA_TMP:-/var/tmp} : il faut $((W / 1048576 + 1)) Go libres (NOVA_TMP=/autre/dossier pour changer)."
[ "$(free_kib "$(dirname "$OUT")")" -ge "$O" ] || fail "pas assez de place dans $(dirname "$OUT") : il faut $((O / 1048576 + 1)) Go libres."

# --- Téléchargements, avant les étapes longues
if [ -n "$SETUP" ]; then
  name="$(basename "$SETUP")"
  case "$name" in NovaOS-*-nsis.exe) ;; *) name=NovaOS-fourni-nsis.exe ;; esac   # nom attendu par install-novaos.ps1
  cp "$SETUP" "$WORK/ajouts/$name"
elif [ "${NOVA_SANS_INSTALLEUR:-}" = 1 ]; then
  echo "Attention : ISO sans NovaOS (NOVA_SANS_INSTALLEUR=1). Il sera à installer après Windows."
else
  echo "> Téléchargement de l'installeur NovaOS (dernière Release GitHub qui le contient)"
  info="$(curl -fsSL --retry 3 "$REPO" | jq -r '
    [ (if type == "array" then .[] else . end) | select((.draft or .prerelease) | not)
      | .assets[]? | select(.name | test("^NovaOS-.*-nsis\\.exe$")) ][0]
    | select(. != null) | [.name, .size, (.digest // "-"), .browser_download_url] | @tsv')" || info=
  [ -n "$info" ] || fail "installeur NovaOS introuvable sur GitHub (pas d'Internet, ou Release sans installeur). Télécharge-le et relance avec NOVA_SETUP_EXE=chemin, ou NOVA_SANS_INSTALLEUR=1."
  IFS=$'\t' read -r name size digest url <<<"$info"
  case "$name" in */*) fail "nom de fichier inattendu : $name" ;; esac
  curl -fL --retry 3 "$url" -o "$WORK/ajouts/$name" || fail "téléchargement de $name interrompu : relance le script."
  [ "$(stat -c %s "$WORK/ajouts/$name")" = "$size" ] || fail "$name est incomplet : relance le script."
  is_exe "$WORK/ajouts/$name" || fail "$name n'est pas un programme Windows."
  case "$digest" in
    sha256:*) echo "${digest#sha256:}  $WORK/ajouts/$name" | sha256sum -c --quiet - >/dev/null 2>&1 || fail "l'empreinte SHA-256 de $name ne correspond pas à celle de GitHub."
              echo "  Empreinte SHA-256 vérifiée : $name" ;;
    *) echo "Attention : GitHub ne donne pas d'empreinte pour $name, seule sa taille est vérifiée." ;;
  esac
fi

if [ "$CHROME" = non ]; then
  echo "> Google Chrome non intégré (NOVA_CHROME_MSI=non)"
elif [ -n "$CHROME" ]; then
  cp "$CHROME" "$WORK/ajouts/GoogleChrome.msi"
else
  echo "> Google Chrome intégré à l'ISO (installeur entreprise hors ligne)"
  # Google ne publie pas d'empreinte : la signature est vérifiée par Windows avant l'installation
  if curl -fL --retry 3 "$CHROME_URL" -o "$WORK/chrome.part" && is_msi "$WORK/chrome.part"; then
    mv "$WORK/chrome.part" "$WORK/ajouts/GoogleChrome.msi"
  else
    rm -f "$WORK/chrome.part"
    echo "Attention : Chrome non téléchargé, il sera installé par winget au premier démarrage s'il y a Internet."
  fi
fi

# --- Extraction (tout sauf install.wim quand l'ISO est monté : il est copié ou découpé directement)
echo "> Extraction de $SRC"
if [ -n "$MOUNTED" ]; then
  tar -C "$WORK/mnt" --exclude='[iI][nN][sS][tT][aA][lL][lL].[wW][iI][mM]' -cf - . | tar -C "$WORK/iso" --no-same-owner -xf -
  FROM="$WORK/mnt"
else
  7z x -y -bso0 -bsp0 '-x![BOOT]' -o"$WORK/iso" "$SRC" || fail "ISO illisible ou incomplet : $SRC"
  FROM="$WORK/iso"
fi
chmod -R u+rwX "$WORK/iso"
# Chemin réel sans tenir compte des majuscules ; vide si absent
trouve() { find "$1" -ipath "$1/$2" -print -quit; }

SOURCES="$(trouve "$WORK/iso" sources)"
WIM="$(trouve "$FROM" sources/install.wim)"; ESD="$(trouve "$WORK/iso" sources/install.esd)"; SWM="$(trouve "$WORK/iso" sources/install.swm)"
if [ -z "$SOURCES" ] || [ -z "$WIM$ESD$SWM" ]; then
  [ -z "$(trouve "$WORK/iso" x64/sources)" ] || fail "cet ISO regroupe les versions 32 et 64 bits : prends un ISO « 64 bits (x64) » seul."
  fail "ce n'est pas un ISO d'installation Windows."
fi
BOOTX64="$(trouve "$WORK/iso" efi/boot/bootx64.efi)"
[ -n "$BOOTX64" ] || fail "cet ISO n'est pas en 64 bits (efi/boot/bootx64.efi absent) : NovaOS et le démarrage UEFI demandent la version x64."
BIOSBOOT="$(trouve "$WORK/iso" boot/etfsboot.com)"; UEFIBOOT="$(trouve "$WORK/iso" efi/microsoft/boot/efisys.bin)"
if [ -z "$BIOSBOOT" ] || [ -z "$UEFIBOOT" ]; then fail "fichiers de démarrage absents (etfsboot.com, efisys.bin) : l'ISO est incomplet."; fi

# Un fichier de plus de 4 Go ne tient pas sur une clé FAT32 : morceaux .swm (lus nativement par l'installation Windows)
if [ -n "$WIM" ]; then
  if [ "$(stat -c %s "$WIM")" -gt "$FAT32_MAX" ]; then
    echo "> Découpage de install.wim (> 4 Go)"
    wimlib-imagex split "$WIM" "$SOURCES/install.swm" "$PART_MIO"
    [ -n "$MOUNTED" ] || rm -f "$WIM"
  elif [ -n "$MOUNTED" ]; then
    cp "$WIM" "$SOURCES/install.wim"; chmod u+rw "$SOURCES/install.wim"
  fi
elif [ -n "$ESD" ] && [ "$(stat -c %s "$ESD")" -gt "$FAT32_MAX" ]; then
  echo "Attention : install.esd dépasse 4 Go. Laisse Rufus choisir NTFS (il le propose seul)."
fi
if [ -n "$MOUNTED" ]; then umount "$WORK/mnt"; fi

# Habillage NovaOS de l'installation Windows (fond d'écran du programme d'installation)
BOOTWIM="$(trouve "$WORK/iso" sources/boot.wim)"
[ -n "$BOOTWIM" ] || fail "sources/boot.wim absent : l'ISO est incomplet."
export WIMLIB_IMAGEX_IGNORE_CASE=1
if [ -f "$HERE/branding/background_cli.png" ] && wimlib-imagex info "$BOOTWIM" 2 >/dev/null 2>&1; then
  echo "> Habillage NovaOS de l'installation"
  if printf 'add "%s" /sources/background_cli.png\nadd "%s" /sources/background_svr.png\n' "$HERE/branding/background_cli.png" "$HERE/branding/background_cli.png" | wimlib-imagex update "$BOOTWIM" 2 >/dev/null; then
    cp "$HERE/branding/background_cli.png" "$SOURCES/background_cli.png"
  else
    echo "Attention : habillage non appliqué (sans conséquence sur l'installation)."
  fi
fi

echo "> Ajout de l'installation automatique NovaOS"
cp "$HERE/autounattend.xml" "$WORK/autounattend.xml"
# L'ISO n'est pas en français : langue d'affichage de l'ISO, clavier et formats français conservés
LANGINI="$(trouve "$WORK/iso" sources/lang.ini)"
if [ -n "$LANGINI" ]; then
  langs="$(tr -d '\0\r' <"$LANGINI" | awk '/^\[/ {s = ($0 ~ /Available UI Languages/)} s && /=/ {sub(/[ \t]*=.*/, ""); print tolower($0)}')"
  if [ -n "$langs" ] && ! grep -qx fr-fr <<<"$langs"; then
    l="$(head -1 <<<"$langs")"
    [[ "$l" =~ ^[a-z0-9-]+$ ]] || fail "langue de l'ISO illisible dans sources/lang.ini."
    echo "Attention : cet ISO n'est pas en français. Windows sera affiché en « $l »."
    sed -i "s|<UILanguage>fr-FR</UILanguage>|<UILanguage>$l</UILanguage>|g" "$WORK/autounattend.xml"
  fi
fi
OEM="$SOURCES/\$OEM\$/\$\$"; DEST="$OEM/Setup/NovaOS"
mkdir -p "$DEST" "$OEM/Panther"
cp "$WORK/autounattend.xml" "$WORK/iso/autounattend.xml"
# Même fichier ici : sinon Rufus propose « Personnaliser l'installation de Windows », coché par défaut,
# et son propre fichier remplace le nôtre (ni compte « nova », ni NovaOS)
cp "$WORK/autounattend.xml" "$OEM/Panther/unattend.xml"
cp "$HERE"/setup/* "$HERE/../scripts/secours-shell.ps1" "$DEST/"
if [ -f "$HERE/branding/novaos-logo.bmp" ]; then cp "$HERE/branding/novaos-logo.bmp" "$DEST/"; fi
find "$WORK/ajouts" -type f -exec cp -t "$DEST" {} +
# Empreintes relues au premier démarrage : une clé USB fatiguée abîme parfois les fichiers
(cd "$DEST" && for f in *.exe *.msi; do if [ -f "$f" ]; then sha256sum "$f"; fi; done >empreintes.txt)

echo "> Création de $OUT (démarrage BIOS + UEFI)"
rm -f "$PART"
xorriso -as mkisofs -iso-level 3 -J -joliet-long -D -N -relaxed-filenames \
  -V "WIN10_NOVAOS" \
  -b "${BIOSBOOT#"$WORK/iso/"}" -no-emul-boot -boot-load-size 8 \
  -eltorito-alt-boot -e "${UEFIBOOT#"$WORK/iso/"}" -no-emul-boot \
  -o "$PART" "$WORK/iso"
mv -f "$PART" "$OUT"
echo "OK : ISO prêt : $OUT ($(du -h "$OUT" | cut -f1))"
echo "Clé USB avec Rufus : schéma GPT, système de destination UEFI. Si Rufus propose « Personnaliser"
echo "l'installation de Windows », décoche tout : ses réglages remplaceraient ceux de NovaOS."
