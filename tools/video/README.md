# Launcher video preparation

The shipped launcher only needs WPF and Windows media playback. These optional
build scripts use the existing Python OpenCV/NumPy toolchain; they do not add
runtime packages or an external player.

1. For the original 720x960 green-screen source and its 1280x720 composite:
   `python tools/video/repair-matte.py --source <green.mp4> --target <original.mp4> --output <repaired.mp4>`.
   `matte-frame-map.json` is the checked 600-frame mapping for that specific
   source pair. A different source needs a new alignment and frame mapping.
   The repair preserves opaque character interiors and only changes the
   contour band before encoding.
2. Remove the old brand header and right-hand status labels:
   `python tools/video/prepare-launcher-scene.py --input <repaired.mp4> --output <scene.mp4>`.
   The rectangles are specific to the current 1280x720 scene.
3. Encode with Windows' built-in H.264 encoder:
   `powershell -File tools/video/Compress-Video.ps1 -Source <scene.mp4> -Destination launcher/dsh-startup-loop.mp4`.
   Defaults are 1280x720, 30fps, 4Mbps and no audio. Extract the encoded video's
   first frame into `launcher/dsh-startup-poster.png` with the existing video
   tooling.

The script wordmark, status rings and real gradient progress bar are native
WPF elements in `launcher/DshVideoProgress.cs`; they are not baked into the
movie. Intermediate videos, frames and logs belong in ignored `output/`.
