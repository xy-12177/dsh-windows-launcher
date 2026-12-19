# Launcher video preparation

## 晨海启航

The launcher ships an 8-second, 30 fps, 1520×928 silent H.264 loop and a PNG
of the first decoded frame. The scene was rendered from the open-eye and
closed-eye illustrations, with local eyelid motion, wind at the hair tips,
moving water, reflections and passing gulls. The head silhouette stays fixed.

The movie includes the whale mark and title. Keep the bottom of the scene
clear for the native WPF overlay in `launcher/DshVideoProgress.cs`. Do not
use a demo recording with progress or timing text embedded. After replacing
the movie, extract the poster from the same encode and verify both the
`VideoLoop` and `Fallback` modes in `tests/Test-VideoProgress.ps1`.

The launcher only needs WPF and Windows media playback at runtime.

## Archived keyboard scene

The following optional tools and coordinates apply only to the previous
keyboard scene. Write experiments to the ignored `output/` directory.

1. For the original 720x960 green-screen source and its 1280x720 composite:
   `python tools/video/repair-matte.py --source <green.mp4> --target <original.mp4> --output <repaired.mp4>`.
   `matte-frame-map.json` is the checked 600-frame mapping for that specific
   source pair. A different source needs a new alignment and frame mapping.
   The repair preserves opaque character interiors and only changes the
   contour band before encoding.
2. Remove the old brand header and right-hand status labels:
   `python tools/video/prepare-launcher-scene.py --input <repaired.mp4> --output <scene.mp4>`.
   The rectangles are specific to the original 1280x720 scene.
3. Encode with Windows' built-in H.264 encoder:
   `powershell -File tools/video/Compress-Video.ps1 -Source <scene.mp4> -Destination output/keyboard-loop.mp4`.
   Defaults are 1280x720, 30fps, 4Mbps and no audio.
