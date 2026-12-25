# Plasma sources this at sign-in. Plasma's Qt Quick programs (shell,
# splash) crashed on MoltenVK (macOS 15) in Zink's own swapchain; Mesa now
# leaves that off there (60-underlay-moltenvk), so they draw on the GPU.
# Should they still fail, `sudo touch /etc/underlay/qt-software` makes them
# draw in software again, from the next sign-in.
if [ -e /etc/underlay/qt-software ]; then
    export QT_QUICK_BACKEND=software
fi
