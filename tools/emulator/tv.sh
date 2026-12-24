#!/bin/bash
# Runs in the container: the TV's display, with its viewer, and the TV. emu.sh starts it.
set -eu
rm -f /tmp/.X0-lock
Xvnc :0 -geometry 2240x1160 -depth 24 -SecurityTypes None -AlwaysShared >/tmp/xvnc.log 2>&1 &
until xdotool getdisplaygeometry >/dev/null 2>&1; do sleep 0.1; done
openbox >/tmp/openbox.log 2>&1 &
# sdb forwards the web inspector to loopback; this carries it to the published port.
socat TCP-LISTEN:9230,fork,reuseaddr TCP:127.0.0.1:9229 &

vm=~/tizen-studio-data/emulator/vms/tv
[ -f "$vm/vm_launch.conf" ] || em-cli create -n tv -p "$(em-cli list-platform | head -1)"
mkdir -p "$vm/logs"
rm -f "$vm/vm.lock"

# em-cli picks the software renderer without a GPU, and the TV does not start on it.
sed -e 's/^-device vigs,backend=sw.*/-device vigs,backend=gl,wsi=${wsi}\n-device yagl,wsi=${wsi}/' \
    -e "s/^ram=.*/ram=${RAM:-2048}/" -e "s/^process_num=.*/process_num=${CPUS:-4}/" \
    "$vm/vm_launch.conf" > "$vm/pf.conf"
# The container has no sound card; the silent driver keeps the TV's audio clock running.
export QEMU_AUDIO_DRV=none
exec ~/tizen-studio/platforms/tizen-*/tv-samsung/emulator/bin/emulator.sh --conf "$vm/pf.conf"
