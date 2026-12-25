#!/bin/bash
# Graphics diagnostics for Underlay on the Mac (macOS 15, MoltenVK).
#
#   bash mac-gpu-debug.sh start     quit Underlay, start it with Vulkan and
#                                   Metal validation on, dump the host GPU
#   bash mac-gpu-debug.sh collect   after the Linux tests: gather the logs
#                                   into ~/Desktop/underlay-gpu-mac.tgz and
#                                   print a summary to paste
#
# Validation makes graphics in the VM slow. Start Underlay normally again
# (quit it, open it from Applications) to go back.
set -u
app=${UNDERLAY_APP:-/Applications/Underlay.app}
out=$HOME/Desktop/underlay-gpu-mac
logs=$HOME/Library/Logs/Underlay
mvk_icd=$app/Contents/Resources/vulkan/moltenvk_icd.json

die() { echo "mac-gpu-debug: $*" >&2; exit 1; }

start() {
    [[ -d $app ]] || die "no Underlay at $app"
    command -v brew >/dev/null || die "needs Homebrew (https://brew.sh) for the validation layer"
    for f in vulkan-validationlayers vulkan-tools; do
        brew list --formula "$f" >/dev/null 2>&1 || brew install "$f" || die "could not install $f"
    done
    local layers
    layers=$(brew --prefix)/share/vulkan/explicit_layer.d
    [[ -e $layers/VkLayer_khronos_validation.json ]] || die "no validation layer in $layers"

    rm -rf "$out"; mkdir -p "$out"
    sw_vers > "$out/sw_vers.txt"
    sysctl -n machdep.cpu.brand_string hw.memsize >> "$out/sw_vers.txt"
    # The host GPU as MoltenVK shows it to the VM: features, limits, formats.
    VK_DRIVER_FILES=$mvk_icd vulkaninfo > "$out/host-vulkaninfo.txt" 2>&1
    VK_DRIVER_FILES=$mvk_icd vulkaninfo --summary > "$out/host-vulkaninfo-summary.txt" 2>&1

    pkill -x Underlay; pkill -f Contents/Helpers/underlayd; sleep 3
    date -u +%Y-%m-%dT%H:%M:%SZ > "$out/started"
    # Inherited by underlayd. VKR_DEBUG=validate makes virglrenderer load the
    # Khronos validation layer on every Linux Vulkan context: it reports each
    # call that MoltenVK does not support (portability subset, formats,
    # usages). The Metal layers name the resource behind a GPU fault.
    VK_ADD_LAYER_PATH=$layers \
    VKR_DEBUG=validate \
    VK_KHRONOS_VALIDATION_REPORT_FLAGS=error,warn \
    VK_KHRONOS_VALIDATION_DUPLICATE_MESSAGE_LIMIT=5 \
    MVK_CONFIG_LOG_LEVEL=3 \
    MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=nslog \
    MTL_SHADER_VALIDATION=${MTL_SHADER_VALIDATION:-1} \
        nohup "$app/Contents/MacOS/Underlay" >"$out/app-stdout.txt" 2>&1 &
    echo "Underlay is starting with validation on (graphics will be slow)."
    echo "Start the Linux machine, run the Linux check, then: bash $0 collect"
}

collect() {
    [[ -f $out/started ]] || die "run '$0 start' first"
    cp "$logs"/*.log "$out/" 2>/dev/null
    local since
    since=$(cat "$out/started")
    log show --start "$(date -j -u -f %Y-%m-%dT%H:%M:%SZ "$since" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '-1h')" \
        --predicate 'process == "underlayd" OR process == "Underlay"' --style compact > "$out/unified.log" 2>/dev/null
    local d=$out/underlayd.log s=$out/summary.txt
    {
        echo "== macOS"; cat "$out/sw_vers.txt"
        echo "== MoltenVK"; grep -m4 -E "deviceName|driverInfo|apiVersion" "$out/host-vulkaninfo-summary.txt"
        echo "== MoltenVK errors"; grep -E "\[mvk-error\]" "$d" | sort | uniq -c | sort -rn | head -15
        echo "== validation (most frequent)"
        grep -oE "VUID-[A-Za-z0-9_-]+" "$d" | sort | uniq -c | sort -rn | head -30
        echo "== validation (first of each)"
        grep -E "VUID-|Validation (Error|Warning)" "$d" | awk '{k=$0; sub(/.*VUID-/,"",k); sub(/ .*/,"",k); if(!seen[k]++) print substr($0,1,400)}' | head -30
        echo "== Metal"
        grep -iE "MTLDebug|validation|fault|out of bounds|invalid" "$out/unified.log" "$d" | grep -v VUID | sort -u | head -30
        echo "== GPU loss"
        grep -iE "lost|OUT_OF_DEVICE_MEMORY|kIOGPU" "$d" | head -10
    } > "$s" 2>&1
    tar -C "$(dirname "$out")" -czf "$out.tgz" "$(basename "$out")"
    cat "$s"
    echo
    echo "Full logs: $out.tgz"
}

case ${1:-} in
    start) start ;;
    collect) collect ;;
    *) echo "usage: $0 start|collect" >&2; exit 2 ;;
esac
