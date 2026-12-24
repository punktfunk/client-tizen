#!/usr/bin/env bash
# Samsung's TV emulator in a container: develop the client without a set.
#
#   emu.sh up                 build if needed, start the TV, wait until it takes commands
#   emu.sh install <wgt>      install a package signed for the emulator (see `cert`)
#   emu.sh debug              start the app, playing video in software, with the web inspector
#   emu.sh run | stop         start or stop the app without it
#   emu.sh view               open the TV's screen and remote (VNC on 127.0.0.1:5905)
#   emu.sh key left ok ...    press remote keys: up down left right ok back home play
#   emu.sh shot <png>         save the TV's picture
#   emu.sh log [regex]        follow the TV's system log
#   emu.sh sdb <args>         any sdb command
#   emu.sh reset | down       new empty TV | stop, keeping apps and data
#   emu.sh cert               once, on the desk: a Samsung certificate for the emulator's device ID
#
# Env: EMU_HOST  ssh destination of a Linux box with /dev/kvm; unset = this machine
#      TV        9.0 (2025 sets such as the S95F, Chromium 120) or 10.0 (2026, Chromium 130)
#      APP_ID, RAM (MB), CPUS
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export TV=${TV:-9.0} APP_ID=${APP_ID:-punktfunk0.punktfunk} RAM=${RAM:-2048} CPUS=${CPUS:-4}
DUID=XTCJYJZXZBZVK # every emulator reports this one
cmd=${1:-help}; [ $# -gt 0 ] && shift

case $cmd in
  help|-h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p;}' "$0"; exit ;;
  cert)
    out=$HOME/tizen-studio-data/SamsungCertificate/emulator; ca=$HOME/tizen-studio-data/samsung-ca
    mkdir -p "$out"
    # The CLI takes a password of base64 characters for an encrypted one, hence the "!".
    [ -f "$out/jdk-password" ] || (umask 077; printf 'emu!%s' "$(openssl rand -hex 12)" > "$out/jdk-password")
    # The tool stays for its 15-minute login timeout after it has written the files: do not wait for it.
    rm -f "$out/distributor.p12"
    npx --yes samsung-tv-cert@1.0.0 --duid "$DUID" --profile emulator --password-file "$out/jdk-password" & tool=$!
    until [ -s "$out/distributor.p12" ]; do
      kill -0 $tool 2>/dev/null || { echo "no certificate was issued"; exit 1; }
      sleep 1
    done
    kill $tool
    # Its .p12 files hide the key from the CLI's Java: export them again with openssl.
    openssl x509 -in "$ca/vd_tizen_dev_author_ca.cer" -out "$out/author-ca.pem"
    openssl x509 -in "$ca/vd_tizen_dev_public2.crt" -out "$out/distributor-ca.pem"
    for k in author distributor; do
      openssl x509 -in "$out/$k.crt" -out "$out/$k-leaf.pem"
      openssl pkcs12 -export -inkey "$out/$k.pri" -in "$out/$k-leaf.pem" -certfile "$out/$k-ca.pem" \
        -name usercertificate -out "$out/$k-jdk.p12" -passout "file:$out/jdk-password"
    done
    chmod 600 "$out"/*.p12
    echo "done. Sign with: PROFILE=emulator tools/sign.sh"
    exit ;;
esac

software() { node "$here/software.mjs" || echo "video will not play: software decoding is off (needs Node 22 or newer)"; }

if [ -n "${EMU_HOST:-}" ]; then
  dir=.cache/pf-tizen-emulator
  far() { ssh -o BatchMode=yes "$EMU_HOST" "cd $dir && $(printf '%q ' env TV="$TV" APP_ID="$APP_ID" RAM="$RAM" CPUS="$CPUS" FAR=1 bash emu.sh "$@")"; }
  tunnel() { nc -z 127.0.0.1 "$1" 2>/dev/null || ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -fNL "127.0.0.1:$1:127.0.0.1:$1" "$EMU_HOST"; }
  ssh -o BatchMode=yes "$EMU_HOST" "mkdir -p $dir"
  scp -q "$here"/{Dockerfile,tv.sh,emu.sh} "$here"/packages-*.txt "$EMU_HOST:$dir/"
  case $cmd in
    install) scp -q "$1" "$EMU_HOST:$dir/app.wgt"; far install app.wgt ;;
    shot) far shot - > "$1" ;;
    debug) far debug; tunnel 9229; software; echo "inspector: http://127.0.0.1:9229 (chrome://inspect)" ;;
    view) tunnel 5905; if [ "$(uname)" = Darwin ]; then open vnc://127.0.0.1:5905; else echo vnc://127.0.0.1:5905; fi ;;
    *) far "$cmd" "$@" ;;
  esac
  exit
fi

e=$(command -v podman || command -v docker) || { echo "podman or docker is needed"; exit 1; }
x() { "$e" exec pf-tv "$@"; }
win() { x xdotool search --name 'Tizen Emulator' "$@"; }
image=pf-tizen-tv:$TV volume=pf-tizen-tv-$TV
klog='tizen-studio-data/emulator/vms/tv/logs/emulator.klog'

case $cmd in
  up)
    [ -w /dev/kvm ] || { echo "/dev/kvm is missing or not writable for $USER"; exit 1; }
    nice "$e" build -q -t "$image" --build-arg TV="$TV" "$here"
    "$e" rm -f pf-tv >/dev/null 2>&1 || true
    # The TV runs as uid 1000, and /dev/kvm often belongs to a group.
    group=$(stat -c %g /dev/kvm)
    case $e in *podman) [ "$(id -u)" = 0 ] || group=keep-groups ;; esac
    # Loopback only: the debug bridge and the viewer have no password.
    "$e" run -d --name pf-tv --device /dev/kvm --group-add "$group" --security-opt label=disable --shm-size 1g --stop-timeout 2 \
      -e RAM -e CPUS -v "$volume:/home/tizen/tizen-studio-data" \
      -p 127.0.0.1:26101:26101 -p 127.0.0.1:5905:5900 -p 127.0.0.1:9229:9230 "$image" >/dev/null
    for _ in $(seq 90); do
      "$e" logs pf-tv 2>&1 | grep -q 'boot completed' && {
        # From half size to 1:1, so that a picture is the TV's own 1920x1080.
        for _ in 1 2; do win windowactivate --sync key ctrl+shift+equal; sleep 1; done
        echo "TV $TV is up"; exit; }
      [ "$("$e" inspect -f '{{.State.Running}}' pf-tv)" = true ] || break
      sleep 1
    done
    "$e" logs pf-tv 2>&1 | grep -v ALSA | tail -20; echo "the TV did not start"; exit 1 ;;
  down) "$e" rm -f pf-tv ;;
  reset) "$e" rm -f pf-tv >/dev/null 2>&1 || true; "$e" volume rm -f "$volume" >/dev/null; exec bash "$0" up ;;
  install)
    t=/home/owner/share/tmp/sdk_tools/tmp/app.wgt
    "$e" cp "$1" pf-tv:/tmp/app.wgt
    x sdb push /tmp/app.wgt $t | tail -1
    x sdb shell 0 vd_appinstall "$APP_ID" $t | grep -v 'installing\[' | tee /dev/stderr | grep -q 'install completed' ;;
  run) x sdb shell 0 execute "$APP_ID" ;;
  stop) x sdb shell 0 kill "${APP_ID%%.*}" ;;
  debug)
    out=$(x sdb shell 0 debug "$APP_ID"); echo "$out"
    port=$(echo "$out" | sed -n 's/.*port: *\([0-9]*\).*/\1/p')
    [ -n "$port" ] || exit 1
    x sdb forward tcp:9229 "tcp:$port"
    [ -n "${FAR:-}" ] || software ;;
  key)
    for k in "$@"; do
      case $k in # Back, Home and Play exist only on the drawn remote, right of the picture.
        back) win mousemove --window %1 1962 212 click 1 ;;
        home) win mousemove --window %1 1992 227 click 1 ;;
        play) win mousemove --window %1 2023 212 click 1 ;;
        ok) win windowactivate --sync key Return ;;
        up|down|left|right) win windowactivate --sync key "${k^}" ;;
        *) win windowactivate --sync key "$k" ;;
      esac
      sleep "${GAP:-0.3}"
    done ;;
  shot)
    [ "$1" = - ] || exec > "$1"
    x bash -c 'import -window "$(xdotool search --name "Tizen Emulator")" -crop 1920x1080+11+11 +repage png:-' ;;
  log) x tail -n 200 -F $klog | grep -aE --line-buffered "${1:-.}" ;;
  sdb) x sdb "$@" ;;
  view) echo vnc://127.0.0.1:5905 ;;
  *) echo "unknown command: $cmd"; exit 1 ;;
esac
