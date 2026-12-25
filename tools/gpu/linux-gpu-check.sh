#!/bin/bash
# Graphics check for an Underlay Linux machine. Run as your user, inside the
# desktop session (a terminal on the desktop) or from `underlay`.
#
#   bash linux-gpu-check.sh            run the tests, write ~/underlay-gpu
#   bash linux-gpu-check.sh --install  install the test programs first
#
# Each test runs on its own with a time limit, from the safest (asking the
# driver what it has) to the one that froze the machine before (an Electron
# app on the GPU), which asks first. Progress is written to disk before each
# test, so after a freeze the report still says where it stopped: restart
# the machine and run the script again with --report.
set -u
out=$HOME/underlay-gpu
prog=$out/progress.txt
qml_file=$out/test.qml

have() { command -v "$1" >/dev/null 2>&1; }

install_tools() {
    if have pacman; then
        sudo pacman -S --needed --noconfirm vulkan-tools mesa-utils glmark2 qt6-declarative
    elif have dnf; then
        sudo dnf -y install vulkan-tools mesa-demos glmark2 qt6-qtdeclarative
    elif have apt-get; then
        sudo apt-get install -y vulkan-tools mesa-utils mesa-utils-bin glmark2-es2-wayland qml6-module-qtquick qt6-declarative-dev-tools
    fi
}

session_env() {
    export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
        local s
        s=$(ls "$XDG_RUNTIME_DIR"/wayland-[0-9] 2>/dev/null | head -1)
        [[ -n $s ]] && export WAYLAND_DISPLAY=${s##*/}
    fi
    # Test the GPU path, whatever the desktop's workarounds say.
    unset QT_QUICK_BACKEND LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER
}

# run NAME SECONDS COMMAND...: one test, its output and exit status.
run() {
    local name=$1 secs=$2; shift 2
    printf '%-22s ' "$name"
    if ! have "$1"; then echo "skipped (no $1)"; echo "SKIP $name" >> "$prog"; return; fi
    echo "START $name $(date +%T)" >> "$prog"; sync
    local t0=$SECONDS
    timeout -k 5 "$secs" "$@" > "$out/$name.log" 2>&1
    local rc=$?
    local how
    case $rc in
        0) how=ok ;;
        124|137) how="ran $secs s (stopped by the time limit)" ;;
        134) how="CRASHED (abort)" ;;
        139) how="CRASHED (segfault)" ;;
        *) how="failed (exit $rc)" ;;
    esac
    echo "$how, $((SECONDS - t0)) s"
    echo "END $name rc=$rc $how" >> "$prog"; sync
}

tests() {
    rm -rf "$out"; mkdir -p "$out"
    date -Is > "$out/started"
    { uname -a; cat /etc/os-release; cat /proc/cmdline; } > "$out/system.txt" 2>&1
    session_env
    echo "WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-none}" >> "$out/system.txt"
    cat > "$qml_file" <<'QML'
import QtQuick
Window {
    width: 640; height: 480; visible: true; title: "underlay-gpu-check"
    Rectangle {
        anchors.fill: parent; color: "#203040"
        Rectangle {
            width: 120; height: 120; radius: 20; color: "#35b4f0"; anchors.centerIn: parent
            RotationAnimation on rotation { from: 0; to: 360; duration: 2000; loops: Animation.Infinite }
        }
        Text { text: "Qt Quick on " + GraphicsInfo.api; color: "white"; font.pixelSize: 24 }
    }
}
QML
    echo "Results in $out"
    run 01-vulkaninfo 30 vulkaninfo
    run 02-eglinfo 30 eglinfo -B
    run 03-vkcube 15 vkcube --wsi wayland
    run 04-gles-wayland 15 es2gears_wayland
    run 05-glmark2-wayland 60 glmark2-es2-wayland -b build:duration=3 -b texture:duration=3 -b shading:duration=3 -b refract:duration=3 -b desktop:duration=3
    run 06-glmark2-offscreen 60 glmark2-es2-wayland --off-screen -b build:duration=3 -b refract:duration=3 -b jellyfish:duration=3
    local qml
    qml=$(command -v qml6 || command -v qml || ls /usr/lib/qt6/bin/qml /usr/lib64/qt6/bin/qml 2>/dev/null | head -1)
    if [[ -n $qml ]]; then run 07-qtquick 10 "$qml" "$qml_file"; else echo "07-qtquick             skipped (no qml)"; fi
    local editor
    editor=$(command -v code || command -v codium || command -v chromium || command -v google-chrome-stable)
    if [[ -n $editor ]]; then
        echo
        echo "Last test: $(basename "$editor") on the GPU. It froze the machine before."
        read -r -p "Run it? If the machine freezes, restart it and run: bash $0 --report  [y/N] " a
        if [[ $a == [yY]* ]]; then
            local data=$out/electron-data argv=$HOME/.vscode/argv.json moved=
            [[ -e $argv ]] && mv "$argv" "$argv.gpu-check" && moved=1
            run 08-electron-gpu 60 "$editor" --user-data-dir="$data" --disable-extensions --ignore-gpu-blocklist --enable-logging=stderr --v=0 --new-window "$out"
            [[ -n $moved ]] && mv "$argv.gpu-check" "$argv"
        fi
    fi
    report
}

report() {
    local since s=$out/summary.txt
    since=$(cat "$out/started" 2>/dev/null) || { echo "no results in $out: run the tests first"; exit 1; }
    journalctl --since "$since" --no-pager > "$out/journal.txt" 2>&1
    coredumpctl list --since "$since" --no-pager > "$out/coredumps.txt" 2>&1
    for pid in $(coredumpctl list --since "$since" --no-pager -q 2>/dev/null | awk '{print $5}'); do
        coredumpctl info "$pid" --no-pager > "$out/coredump-$pid.txt" 2>&1
    done
    sudo -n dmesg 2>/dev/null | tail -100 > "$out/dmesg.txt"
    {
        echo "== system"; grep -E "PRETTY_NAME|underlay.vulkan|WAYLAND_DISPLAY" "$out/system.txt"; uname -r
        echo "== tests"; grep -E "^(END|SKIP)" "$out/progress.txt"
        local last
        last=$(grep -E "^START" "$out/progress.txt" | tail -1 | cut -d' ' -f2)
        [[ -z $last ]] || grep -q "^END $last " "$out/progress.txt" || echo "!! the machine stopped during $last"
        echo "== driver"; grep -m6 -E "deviceName|driverName|driverInfo|nullDescriptor|logicOp|customBorderColors" "$out/01-vulkaninfo.log" 2>/dev/null
        grep -m3 -iE "renderer|version string" "$out/02-eglinfo.log" 2>/dev/null
        echo "== errors from the tests"
        cat "$out"/0[3-9]*.log 2>/dev/null | grep -iE "error|fail|abort|lost|zink|venus|MESA|segfault|not supported|unsupported" | sort | uniq -c | sort -rn | head -25
        echo "== crashes"
        for f in "$out"/coredump-*.txt; do
            [[ -e $f ]] || continue
            grep -m1 -E "Command Line|Executable" "$f"
            grep -A8 "Stack trace of thread" "$f" | head -9
        done
        echo "== kernel"; grep -iE "virtio_gpu|drm|gpu|hung|oom" "$out/dmesg.txt" "$out/journal.txt" | grep -iv "audit" | tail -15
    } > "$s" 2>&1
    tar -C "$HOME" -czf "$HOME/underlay-gpu.tgz" underlay-gpu
    echo
    cat "$s"
    echo
    echo "Full results: $HOME/underlay-gpu.tgz"
}

case ${1:-} in
    --install) install_tools; tests ;;
    --report) report ;;
    "") tests ;;
    *) echo "usage: $0 [--install|--report]" >&2; exit 2 ;;
esac
