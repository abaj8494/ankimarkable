#!/bin/bash
# ankimarkable installer for macOS and Linux.
#
# From the unzipped kit folder, with the tablet connected:
#   bash install.sh              # asks for the tablet address (default 10.11.99.1 over USB)
#   bash install.sh --dry-run    # only checks the tablet; changes nothing
#   bash install.sh --ip 192.168.1.20
#
# Needs: developer mode on the tablet, xovi + AppLoad installed. ssh asks for
# the tablet's root password (Settings > General > Help > About > Copyrights
# and licenses). Safe to run again: an upgrade keeps your collection and login.
set -u
cd "$(dirname "$0")" || exit 1

XOVI_URL=https://github.com/asivery/xovi
APPLOAD_URL=https://github.com/asivery/rm-appload
STAGE=/home/root/.ankimarkable-install

say()  { printf '%s\n' "$*"; }
stop() { printf '\nStopped: %s\n' "$*" >&2; exit 1; }
ask()  { # ask "question" default(y/n) → 0 for yes
  local a; read -r -p "$1 " a </dev/tty || a=""; a=${a:-$2}
  case $a in [Yy]*) return 0 ;; *) return 1 ;; esac
}

DRY=0 IP=""
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) DRY=1 ;;
    --ip) IP=${2:-}; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) stop "unknown option '$1' (try: bash install.sh --help)" ;;
  esac
  shift
done

# ── the kit ───────────────────────────────────────────────────────────────────
for f in anki/ankimarkable anki/icon.png anki/external.manifest.json mathpng/mathpng microtex-res install-device.sh; do
  [ -e "$f" ] || stop "'$f' is missing. Run this from inside the unzipped ankimarkable folder."
done
if grep -q '"aspectRatio": *"auto"' anki/external.manifest.json; then
  KIT="reMarkable Paper Pro Move" WANT_HOST=imx93-chiappa
else
  KIT="reMarkable Paper Pro" WANT_HOST=imx8mm-ferrari
fi
if command -v sha256sum >/dev/null; then SHA=$(sha256sum anki/ankimarkable | cut -d' ' -f1)
else SHA=$(shasum -a 256 anki/ankimarkable | cut -d' ' -f1); fi

say "ankimarkable installer — this kit is for the $KIT."
if [ -z "$IP" ]; then
  read -r -p "Tablet address [10.11.99.1 = USB cable]: " IP </dev/tty || true
  IP=${IP:-10.11.99.1}
fi

# One ssh connection for the whole run, so the password is asked once.
CM=$(mktemp -d "${TMPDIR:-/tmp}/ankimarkable.XXXXXX")
trap 'ssh -o ControlPath="$CM/c" -O exit "root@$IP" >/dev/null 2>&1; rm -rf "$CM"' EXIT
SSHO=(-o ControlMaster=auto -o ControlPath="$CM/c" -o ControlPersist=120
      -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)
on_tablet() { ssh "${SSHO[@]}" "root@$IP" "$@"; }

# ── checks (read-only) ────────────────────────────────────────────────────────
say "Connecting to root@$IP (type the tablet's password when asked)…"
PRE=$(on_tablet 'echo "host=$(cat /etc/hostname)"
  [ -f /home/root/xovi/start ] && echo xovi=1
  { [ -f /home/root/xovi/extensions.d/appload.so ] || [ -d /home/root/xovi/exthome/appload ]; } && echo appload=1
  [ -d /home/root/xovi/exthome/appload/anki ] && echo installed=1
  [ -s /home/root/.ankimarkable/ankiweb.txt ] && echo creds=1
  [ -f /home/root/.ankimarkable/collection.anki2 ] && echo collection=1
  pidof ankimarkable >/dev/null 2>&1 && echo running=1
  echo ok=1' 2>"$CM/err")
if ! grep -q '^ok=1' <<<"$PRE"; then
  err=$(cat "$CM/err")
  case $err in
    *"IDENTIFICATION HAS CHANGED"*)
      stop "the tablet's SSH key changed (normal after a factory reset or some updates). Run: ssh-keygen -R $IP  then run the installer again." ;;
    *"Permission denied"*)
      stop "the password was not accepted. It's on the tablet under Settings > General > Help > About > Copyrights and licenses." ;;
    *)
      stop "couldn't reach the tablet at $IP. Check that it is on and unlocked, the USB cable is plugged in (or both are on the same Wi-Fi if you used a Wi-Fi address), and developer mode is on.
($err)" ;;
  esac
fi
val() { grep -q "^$1=1" <<<"$PRE"; }
HOST=$(sed -n 's/^host=//p' <<<"$PRE")

if [ "$HOST" != "$WANT_HOST" ]; then
  case $HOST in
    imx8mm-ferrari) stop "that tablet is a reMarkable Paper Pro, but this kit is for the $KIT. Download the Paper Pro kit instead." ;;
    imx93-chiappa)  stop "that tablet is a reMarkable Paper Pro Move, but this kit is for the $KIT. Download the Move kit instead." ;;
    *) stop "that device ('$HOST') isn't a reMarkable Paper Pro or Paper Pro Move." ;;
  esac
fi
val xovi    || stop "xovi isn't installed on the tablet. Install it first (free): $XOVI_URL — then run this again."
val appload || stop "AppLoad isn't installed on the tablet. Install it first (free): $APPLOAD_URL — then run this again."

say "Tablet OK: $KIT, xovi and AppLoad found."
if val installed; then say "ankimarkable is already installed; this will update it."; fi
if val collection; then say "Your collection stays as it is."; fi
if val creds; then say "Your AnkiWeb login is already saved on the tablet; it stays as it is."; fi

if [ $DRY = 1 ]; then
  say ""
  say "Dry run: nothing was changed. Without --dry-run the installer would:"
  say "  - copy the app to /home/root/xovi/exthome/appload/anki/"
  say "  - copy the maths helper and fonts to /home/root/.ankimarkable/"
  val creds || say "  - ask for your AnkiWeb email and password and save them on the tablet"
  val running && say "  - ask to close ankimarkable, which is open on the tablet"
  exit 0
fi

ask "Install now? [Y/n]" y || stop "nothing was changed."

STOP_APP=0
if val running; then
  ask "ankimarkable is open on the tablet. Close it now? [Y/n]" y || stop "close ankimarkable on the tablet, then run this again. Nothing was changed."
  STOP_APP=1
fi

USER_ANKI="" PASS_ANKI=""
if ! val creds; then
  say ""
  say "Your AnkiWeb login goes only to the tablet (not saved on this computer)."
  read -r -p "AnkiWeb email (leave empty to add it later): " USER_ANKI </dev/tty || true
  if [ -n "$USER_ANKI" ]; then
    read -r -s -p "AnkiWeb password (not shown): " PASS_ANKI </dev/tty || true
    say ""
  fi
fi

QMD=0
if [ -f screenOrientation.qmd ]; then
  say ""
  say "Optional: a small plugin lets the pen follow the tablet when it's turned upside down."
  say "It needs the tablet's interface restarted once (about 20 seconds)."
  ask "Install the orientation plugin too? [y/N]" n && QMD=1
fi

# ── copy and install ──────────────────────────────────────────────────────────
say ""
say "Copying files to the tablet…"
on_tablet "rm -rf $STAGE && mkdir -p $STAGE" || stop "couldn't create a folder on the tablet."
EXTRA=(); [ $QMD = 1 ] && EXTRA=(screenOrientation.qmd)
scp -q -r "${SSHO[@]}" anki mathpng microtex-res install-device.sh ${EXTRA[@]+"${EXTRA[@]}"} "root@$IP:$STAGE/" \
  || stop "copying to the tablet failed partway. Nothing on the tablet was replaced; run the installer again."

OUT=$(printf '%s\n%s\n' "$USER_ANKI" "$PASS_ANKI" | on_tablet "sh $STAGE/install-device.sh $STAGE $WANT_HOST $SHA $STOP_APP $QMD" 2>&1)
PASS_ANKI="" USER_ANKI=""
say "$OUT" | grep -v '^INSTALLED$'
grep -q '^INSTALLED$' <<<"$OUT" || stop "the install didn't finish (see above). Your collection wasn't touched; run the installer again."

say ""
say "Installed."
if [ $QMD = 1 ]; then
  if ask "Restart the tablet's interface now to turn on the orientation plugin? [Y/n]" y; then
    on_tablet 'systemctl reset-failed xochitl; bash /home/root/xovi/start' >/dev/null 2>&1
    say "Restarted. Give the tablet about 20 seconds."
  else
    say "The plugin turns on the next time xovi starts."
  fi
fi
say "On the tablet: open the AppLoad menu (tap Reload if Anki isn't listed yet), open Anki and tap Sync."
