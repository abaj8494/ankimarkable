#!/bin/sh
# Runs ON THE TABLET. install.sh / install.ps1 copy it there with the kit and
# run it; don't run it by hand.
#
#   sh install-device.sh <staging-dir> <expected-hostname> <ankimarkable-sha256> <stop-app:0|1> <qmd:0|1>
#
# If ankiweb.txt doesn't exist yet, the AnkiWeb email and password arrive on
# stdin (two lines) and go straight into ankiweb.txt, mode 600.
# Never touches the collection, its media or an existing ankiweb.txt.
set -eu
STAGE=$1 WANT_HOST=$2 WANT_SHA=$3 STOP_APP=$4 QMD=$5
APP=/home/root/xovi/exthome/appload/anki
DATA=/home/root/.ankimarkable
QRR=/home/root/xovi/exthome/qt-resource-rebuilder

fail() { echo "ERROR: $*"; rm -rf "$STAGE"; exit 1; }

[ "$(cat /etc/hostname)" = "$WANT_HOST" ] || fail "this tablet is not the one the installer checked."

if pidof ankimarkable >/dev/null 2>&1; then
  [ "$STOP_APP" = 1 ] || fail "ankimarkable is open on the tablet. Close it and run the installer again."
  killall ankimarkable 2>/dev/null || true
  sleep 1
fi

got=$(sha256sum "$STAGE/anki/ankimarkable" | cut -d' ' -f1)
[ "$got" = "$WANT_SHA" ] || fail "the app didn't copy over completely. Run the installer again."

# App: write next to the old files, then rename over them.
mkdir -p "$APP"
for f in ankimarkable icon.png external.manifest.json; do
  cp "$STAGE/anki/$f" "$APP/$f.new"
done
chmod 755 "$APP/ankimarkable.new"
for f in ankimarkable icon.png external.manifest.json; do
  mv -f "$APP/$f.new" "$APP/$f"
done

# Maths helper and fonts.
mkdir -p "$DATA/bin"
cp "$STAGE/mathpng/mathpng" "$DATA/bin/mathpng.new"
chmod 755 "$DATA/bin/mathpng.new"
mv -f "$DATA/bin/mathpng.new" "$DATA/bin/mathpng"
rm -rf "$DATA/microtex-res.new"
cp -r "$STAGE/microtex-res" "$DATA/microtex-res.new"
rm -rf "$DATA/microtex-res"
mv "$DATA/microtex-res.new" "$DATA/microtex-res"

# Optional screen-orientation plugin.
if [ "$QMD" = 1 ] && [ -f "$STAGE/screenOrientation.qmd" ]; then
  mkdir -p "$QRR"
  cp "$STAGE/screenOrientation.qmd" "$QRR/screenOrientation.qmd"
fi

# AnkiWeb login, only if there isn't one already.
if [ ! -s "$DATA/ankiweb.txt" ]; then
  IFS= read -r user || true
  IFS= read -r pass || true
  # Windows PowerShell may send CRLF line endings.
  user=$(printf '%s' "${user:-}" | tr -d '\r'); pass=$(printf '%s' "${pass:-}" | tr -d '\r')
  if [ -n "${user:-}" ] && [ -n "${pass:-}" ]; then
    (umask 077; printf '%s\n%s\n' "$user" "$pass" > "$DATA/ankiweb.txt")
    chmod 600 "$DATA/ankiweb.txt"
    echo "saved your AnkiWeb login on the tablet"
  fi
fi

rm -rf "$STAGE"
echo "INSTALLED"
