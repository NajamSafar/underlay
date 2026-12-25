# Login shells get the same Mesa settings as systemd user services
# (/etc/environment.d/50-underlay-mesa.conf), so a compositor started from
# a login shell or by a display manager renders on the GPU too.
if [ -r /etc/environment.d/50-underlay-mesa.conf ]; then
    while IFS='=' read -r _k _v; do
        case $_k in ''|\#*) continue ;; esac
        export "$_k=$_v"
    done < /etc/environment.d/50-underlay-mesa.conf
    unset _k _v
fi
# On MoltenVK, the same as /usr/lib/systemd/user-environment-generators/60-underlay-moltenvk.
case " $(cat /proc/cmdline 2>/dev/null) " in
    *" underlay.vulkan=moltenvk "*) export LIBGL_KOPPER_DISABLE=true ;;
esac
