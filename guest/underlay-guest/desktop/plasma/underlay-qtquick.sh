# Plasma sources this at sign-in. On macOS 15 the host's Vulkan driver is
# MoltenVK (underlayd adds underlay.vulkan=moltenvk to the kernel command
# line), and Qt Quick programs drawn through Zink there crash when they show
# a frame. Plasma's own Qt Quick programs (shell, splash) draw in software;
# KWin and other apps keep the GPU.
case " $(cat /proc/cmdline 2>/dev/null) " in
    *" underlay.vulkan=moltenvk "*) export QT_QUICK_BACKEND=software ;;
esac
