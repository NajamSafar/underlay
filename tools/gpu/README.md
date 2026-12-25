# Graphics diagnostics (macOS 15, MoltenVK)

Two scripts that find out where the Linux graphics path breaks on MoltenVK.

1. On the Mac: `bash mac-gpu-debug.sh start`. It quits Underlay, records the
   host GPU as MoltenVK reports it, and starts Underlay with virglrenderer's
   Vulkan validation (`VKR_DEBUG=validate`, the Khronos layer from Homebrew)
   and Metal's API and shader validation.
2. In Linux: `bash linux-gpu-check.sh --install`. It runs Vulkan, OpenGL (Zink),
   Qt Quick and, after asking, an Electron app on the GPU, each with a time limit,
   and writes `~/underlay-gpu.tgz` and a summary. After a freeze, restart the
   machine and run `bash linux-gpu-check.sh --report`.
3. On the Mac: `bash mac-gpu-debug.sh collect`. It writes
   `~/Desktop/underlay-gpu-mac.tgz` and a summary.

To go back to normal graphics, quit Underlay and open it from Applications.
