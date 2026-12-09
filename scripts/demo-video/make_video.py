"""Edits the recorded iPhone tour into the product video: 1920x1080, 30 fps, silent.

Each scene: the phone screen on the right (rounded, soft shadow), lit by a blurred copy of itself on a dark background
(the landing page's look), a slow 4 % zoom, a short French caption on the left that fades in. Scenes join with 0.4 s
fades; an opening and a closing card frame them. Motion stays gentle: no flashes, no fast cuts, eased zooms.

Usage: python3 scripts/demo-video/make_video.py <tour.mov> <out.mp4>
The recording comes from UITests/MobileSources/DemoTourTests.swift under `xcrun simctl io <sim> recordVideo`; the scene
starts below are seconds into the recording of 2026-12-09: re-read them from the test's `TOUR|` marks for a new one.
"""
import subprocess, os, sys

SRC = os.path.abspath(sys.argv[1])
OUT = os.path.abspath(sys.argv[2])
DIR = os.path.join(os.path.dirname(OUT), "demo-video-parts")
os.makedirs(DIR, exist_ok=True)
FONT = "/System/Library/Fonts/SFNS.ttf"
W, H, FPS = 1920, 1080, 30
PHONE_H = 880
PHONE_W = round(1320 * PHONE_H / 2868 / 2) * 2  # 442
FADE = 0.4

# (start in tour.mov, duration, caption line 1, caption line 2)
SCENES = [
    (21.6, 10.0, "Quoi regarder ce soir ?", "Le Top 10 du jour, les sorties, les tendances."),
    (48.3, 6.0, "Tout sur chaque film", "Casting, bande-annonce, titres similaires."),
    (71.8, 12.0, "Chaque saga dans l’ordre", "De sortie… ou de l’histoire, d’une touche."),
    (88.4, 4.6, "Vos séries suivies", "Les prochains épisodes, en tête de Ma liste."),
    (93.5, 9.0, "Le calendrier des sorties", "Jour par jour, pour tout ce que vous suivez."),
    (114.2, 9.6, "Une recherche qui vous comprend", "Même avec une faute de frappe."),
]


def run(args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)


def esc(text):
    return text.replace("\\", "\\\\").replace(":", "\\:").replace("'", "’").replace("%", "\\%")


def text(line, size, y, color, start, alpha_max=1.0):
    fade = f"if(lt(t,{start}),0,min(1,(t-{start})/0.5))*{alpha_max}"
    return (f"drawtext=fontfile={FONT}:text='{esc(line)}':fontsize={size}:fontcolor={color}:"
            f"x=150:y={y}:alpha='{fade}'")


def mask():
    path = os.path.join(DIR, "mask.png")
    r = 54  # corner radius at this size, matching the device's screen corners
    run(["-f", "lavfi", "-i", f"color=black:s={PHONE_W}x{PHONE_H},format=gray", "-frames:v", "1", "-vf",
         f"geq=lum='if(gt(abs(X-{PHONE_W}/2),{PHONE_W}/2-{r})*gt(abs(Y-{PHONE_H}/2),{PHONE_H}/2-{r}),"
         f"if(lte(hypot(abs(X-{PHONE_W}/2)-({PHONE_W}/2-{r}),abs(Y-{PHONE_H}/2)-({PHONE_H}/2-{r})),{r}),255,0),255)'",
         path])
    return path


def scene(i, start, dur, title, sub, mask_png):
    out = os.path.join(DIR, f"scene{i}.mp4")
    zoom = f"1+0.04*(1-cos(PI*min(t/{dur},1)))/2"  # eased 0 → 4 %
    graph = (
        f"[0:v]fps={FPS},split=2[a][b];"
        # background: the screen, blurred and dimmed, filling the frame
        f"[a]scale={W}:-2,crop={W}:{H},gblur=sigma=60,eq=brightness=-0.32:saturation=1.3[bg];"
        f"[b]scale={PHONE_W}:{PHONE_H}[ph];"
        f"[ph][1:v]alphamerge[phr];"
        f"[phr]scale=w='trunc({PHONE_W}*({zoom})/2)*2':h='trunc({PHONE_H}*({zoom})/2)*2':eval=frame[phz];"
        f"[bg]drawbox=x=0:y=0:w={W}:h={H}:color=0x141414@0.35:t=fill[bgd];"
        f"[bgd][phz]overlay=x='1380-overlay_w/2':y='(H-overlay_h)/2':eval=frame[comp];"
        f"[comp]{text(title, 64, 430, 'white', 0.3)},"
        f"{text(sub, 34, 520, 'white', 0.6, 0.72)},"
        f"drawbox=x=150:y=400:w=56:h=6:color=0xE50914@1:t=fill,"
        f"format=yuv420p[v]"
    )
    run(["-ss", str(start), "-t", str(dur), "-i", SRC, "-loop", "1", "-i", mask_png, "-filter_complex", graph,
         "-map", "[v]", "-t", str(dur), "-r", str(FPS), "-c:v", "libx264", "-crf", "18", "-preset", "medium", out])
    return out, dur


def card(name, dur, lines):
    out = os.path.join(DIR, f"{name}.mp4")
    draws = ",".join(
        f"drawtext=fontfile={FONT}:text='{esc(t)}':fontsize={s}:fontcolor=white:x=(w-text_w)/2:y={y}:"
        f"alpha='if(lt(t,{d}),0,min(1,(t-{d})/0.6))*{a}'"
        for t, s, y, d, a in lines)
    graph = (f"color=0x141414:s={W}x{H}:r={FPS}:d={dur},format=rgb24,"
             f"geq=r='20+90*exp(-(pow((X-{W}/2)/700,2)+pow((Y-{H}*0.45)/420,2)))':g='20+4*exp(-(pow((X-{W}/2)/700,2)+pow((Y-{H}*0.45)/420,2)))':b='20+6*exp(-(pow((X-{W}/2)/700,2)+pow((Y-{H}*0.45)/420,2)))',"
             f"{draws},format=yuv420p")
    run(["-f", "lavfi", "-i", graph, "-t", str(dur), "-c:v", "libx264", "-crf", "18", "-preset", "medium", out])
    return out, dur


def join(parts):
    inputs, graph, last, offset = [], [], "0:v", 0.0
    for i, (path, dur) in enumerate(parts):
        inputs += ["-i", path]
    offset = parts[0][1] - FADE
    for i in range(1, len(parts)):
        label = f"x{i}"
        graph.append(f"[{last}][{i}:v]xfade=transition=fade:duration={FADE}:offset={offset:.2f}[{label}]")
        last = label
        offset += parts[i][1] - FADE
    run([*inputs, "-filter_complex", ";".join(graph), "-map", f"[{last}]", "-c:v", "libx264", "-crf", "19",
         "-preset", "slow", "-pix_fmt", "yuv420p", "-movflags", "+faststart", OUT])


if __name__ == "__main__":
    m = mask()
    parts = [card("intro", 3.2, [("Plaid TV", 120, 400, 0.2, 1), ("Films et séries pour iPhone, iPad et Apple TV", 40, 560, 0.7, 0.75)])]
    parts += [scene(i, *s, m) for i, s in enumerate(SCENES)]
    parts.append(card("outro", 4.0, [("Plaid TV", 110, 360, 0.2, 1), ("Gratuit sur l’App Store", 46, 520, 0.6, 0.85),
                                     ("plaidtv.com", 40, 600, 1.0, 0.7)]))
    join(parts)
    print("done", OUT)
