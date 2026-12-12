#!/usr/bin/env bash
# Genesis/Sofia · Crea la imagen de persistencia USB (ext4).
#
# Uso (WSL Debian, como root):
#   ./make-persistence.sh <salida.img> <GB>     (GB por defecto: 8)
#
# La imagen lleva filesystem label "persistence" y un persistence.conf
# en su raíz. live-boot (en el initrd de la ISO) busca ese label solo
# si la entrada de arranque trae el token `persistence` (la imagen lo
# trae vía --bootappend-live en auto/config).
#
# SEMÁNTICA ELEGIDA (spec §2/§4, 2026-12-11): solo persiste /home.
#   persistence.conf:  /home union,source=home
# Es decir: archivos y ajustes del usuario (~/Documentos, ~/.config...)
# sobreviven entre arranques desde el USB; los paquetes del sistema
# instalados con apt NO persisten (viven en el overlay temporal), y la
# cuenta creada por el asistente de primer arranque tampoco persiste
# como cuenta (su /etc/passwd y el marcador /etc/genesis-installed
# están en el overlay): el asistente vuelve a ofrecerse en la entrada
# "Instalar" hasta que exista instalador a disco (Task 11). El
# contenido de su home sí queda en la persistencia.
#
# La imagen se construye sobre el sistema de archivos nativo de WSL
# (mktemp) y se copia a la salida al final: montar en loop un archivo
# que ya vive en drvfs (USB montado en /mnt/<letra>) es frágil.
set -euo pipefail

OUT="${1:?uso: make-persistence.sh <salida.img> [GB]}"
GB="${2:-8}"
case "$GB" in
  *[!0-9]*|'') echo "E: GB debe ser un entero (recibido: $GB)" >&2; exit 1 ;;
esac
if [ "$GB" -lt 1 ] || [ "$GB" -gt 1024 ]; then
  echo "E: GB fuera de rango 1..1024 (recibido: $GB)" >&2
  exit 1
fi

PERSISTENCE_CONF_LINE="/home union,source=home"

WORK="$(mktemp -d)"
cleanup() {
  mountpoint -q "$WORK/mnt" 2>/dev/null && umount "$WORK/mnt" || true
  rm -rf "$WORK"
}
trap cleanup EXIT

IMG="$WORK/persistence.img"
truncate -s "${GB}G" "$IMG"
mkfs.ext4 -L persistence -F "$IMG" >/dev/null
mkdir -p "$WORK/mnt"
mount -o loop "$IMG" "$WORK/mnt"
printf '%s\n' "$PERSISTENCE_CONF_LINE" > "$WORK/mnt/persistence.conf"
mkdir -p "$WORK/mnt/home"
umount "$WORK/mnt"

OUT_DIR="$(dirname "$OUT")"
[ -n "$OUT_DIR" ] && mkdir -p "$OUT_DIR"
cp -f "$IMG" "$OUT"

LABEL="$(blkid -p -o value -s LABEL "$OUT" 2>/dev/null || true)"
if [ "$LABEL" != "persistence" ]; then
  echo "E: verificación de label falló en $OUT (LABEL='$LABEL', esperado 'persistence')" >&2
  exit 1
fi
echo "W: persistence image OK: $OUT (${GB} GB, label=persistence)"
echo "W: persistence.conf: $PERSISTENCE_CONF_LINE"
ls -lh "$OUT"
