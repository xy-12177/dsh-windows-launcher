"""Remove baked wordmark/status labels for native WPF overlays; retain other pixels.

Uses the existing local OpenCV/NumPy toolchain. No launcher runtime dependency.
Input: repaired 1280x720, 30fps scene. Output: high quality H.264 intermediate.
"""
import argparse
import json
from pathlib import Path

import cv2
import numpy as np

PATCHES = [(202, 88, 678, 164)] + [(674, y-14, 759, y+14) for y in (425, 465, 505, 545)]


def clear_labels(frame):
    result = frame.copy()
    for x1, y1, x2, y2 in PATCHES:
        pad = 5
        patch = frame[y1-pad:y2+pad, x1-pad:x2+pad]
        height, width = patch.shape[:2]
        yy, xx = np.mgrid[:height, :width].astype(np.float64)
        xx = (xx-width/2)/width
        yy = (yy-height/2)/height
        basis = np.stack([np.ones_like(xx), xx, yy, xx*xx, xx*yy, yy*yy], axis=-1)
        border = np.ones((height, width), bool)
        border[pad:-pad, pad:-pad] = False
        coefficients = np.linalg.lstsq(basis[border], patch[border].astype(float), rcond=None)[0]
        background = np.clip(basis[pad:-pad, pad:-pad] @ coefficients, 0, 255)
        # Feather only the empty margin, keeping the old glyphs fully removed.
        h, w = y2-y1, x2-x1
        ys, xs = np.mgrid[:h, :w]
        weight = np.minimum.reduce([xs, ys, w-1-xs, h-1-ys])/3.0
        weight = np.clip(weight, 0, 1)[..., None]
        original = frame[y1:y2, x1:x2].astype(float)
        result[y1:y2, x1:x2] = np.rint(background*weight+original*(1-weight)).astype(np.uint8)
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--input', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--preview-only', action='store_true')
    args = parser.parse_args()
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    cap = cv2.VideoCapture(args.input)
    assert cap.isOpened(), args.input
    assert (int(cap.get(3)), int(cap.get(4))) == (1280, 720)
    ok, frame = cap.read()
    assert ok
    result = clear_labels(frame)
    if args.preview_only:
        cv2.imwrite(str(output), result)
        cap.release()
        return
    writer = cv2.VideoWriter(str(output), cv2.CAP_MSMF, cv2.VideoWriter_fourcc(*'H264'), 30, (1280, 720))
    assert writer.isOpened()
    count = 0
    while ok:
        result = clear_labels(frame)
        writer.write(result)
        if count in (0, 150, 300, 450, 599):
            cv2.imwrite(str(output.with_name(output.stem+f'-{count:03d}.png')), result)
        count += 1
        if count % 100 == 0:
            print(f'{count} frames', flush=True)
        ok, frame = cap.read()
    writer.release()
    cap.release()
    output.with_suffix('.json').write_text(json.dumps({'frames': count, 'fps': 30, 'cleared_rectangles': PATCHES}), encoding='utf-8')
    assert count == 600, count
    print(f'Complete: {count} frames, {output.stat().st_size} bytes', flush=True)


if __name__ == '__main__':
    main()
