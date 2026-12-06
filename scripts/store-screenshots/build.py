#!/usr/bin/env python3
"""Lays out the iPhone App Store screenshots in Apple's own iPhone 17 Pro Max frame (Koubou's frame cache).

Raw captures: docs/release/screenshots/1.3/raw/iphone/*.png (simulator, 1320x2868). The frame PNG is 1470x3000 with the
screen hole at (75, 66), 1320x2868: the capture goes under it, so nothing is redrawn. Two kinds of output:
  - single: one 1320x2868 screenshot, the phone upright and bleeding off the bottom;
  - panorama: one 2640x2868 canvas cut in two, with the phone turned in 3D across the cut and a floating piece of UI.
Usage: CHROME_PATH=... python3 scripts/store-screenshots/build.py [outdir]   (needs `kou setup-frames` once)
"""
import os, subprocess, sys, tempfile
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "docs/release/screenshots/1.3/raw/iphone"
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "docs/release/screenshots/1.3/iphone"
FRAME = Path.home() / ".koubou/frames/0.20.0/iPhone 17 Pro Max - Deep Blue - Portrait.png"
W, H = 1320, 2868

SINGLES = [
    dict(name="1-accueil", c1="#3a0a10", c2="#e50914", img="01-home.png",
         kicker="Chaque soir", title="Quoi regarder ce soir ?", sub="Le Top 10 du jour, les sorties, les tendances."),
    dict(name="2-fiche", c1="#14102e", c2="#6d4fd6", img="02-detail.png",
         kicker="Une fiche claire", title="Un clic pour lancer.", sub="Casting, saisons, bande-annonce."),
    dict(name="3-notifications", c1="#2e1a05", c2="#e08a12", img="06-notifications.png",
         kicker="Notifications", title="Prévenu à chaque sortie.", sub="Épisodes et films, titre par titre."),
]
PANORAMAS = [
    dict(name="4-calendrier", c1="#0c2a24", c2="#1fa37a", phone="04-calendar.png", card="05-malist.png", card_crop=0.33,
         kicker="Calendrier", title="Vos sorties, jour par jour.", sub="Les dates de vos films et séries, et vos prochains épisodes."),
]

CSS = """
*{box-sizing:border-box;margin:0}
html,body{width:%dpx;height:%dpx;overflow:hidden;font-family:-apple-system,'SF Pro Display','Helvetica Neue',sans-serif;color:#fff}
.bg{position:absolute;inset:0;background:linear-gradient(130deg,var(--c1) 0%%,var(--c1) 25%%,var(--c2) 100%%)}
.glow{position:absolute;border-radius:50%%;background:radial-gradient(closest-side,rgba(255,255,255,.2),rgba(255,255,255,0))}
.cap{position:absolute;width:1080px;line-height:1.04}
.kick{font-size:54px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;opacity:.75;margin-bottom:34px}
.title{font-size:150px;font-weight:800;letter-spacing:-.025em;text-wrap:balance}
.sub{font-size:58px;font-weight:500;opacity:.86;margin-top:40px;line-height:1.2}
.scene{position:absolute;inset:0;perspective:3400px;perspective-origin:50%% 45%%}
.ph{position:absolute;display:block;filter:drop-shadow(0 90px 110px rgba(0,0,0,.55))}
.card{position:absolute;overflow:hidden;border-radius:80px;box-shadow:0 0 0 4px rgba(255,255,255,.16),0 80px 140px rgba(0,0,0,.55)}
.card img{display:block;width:100%%}
""" % (2 * W, H)

def framed(shot: Path, dest: Path) -> Path:
    frame = Image.open(FRAME).convert("RGBA")
    canvas = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    canvas.paste(Image.open(shot).convert("RGBA"), (75, 66))
    out = Image.alpha_composite(canvas, frame)
    out.save(dest)
    return dest

def text(spec, x, y=150):
    return f'<div class="cap" style="left:{x}px;top:{y}px"><div class="kick">{spec["kicker"]}</div><div class="title">{spec["title"]}</div><div class="sub">{spec["sub"]}</div></div>'

def chrome(html, png, width):
    page = png.with_suffix(".html")
    page.write_text(html)
    subprocess.run([os.environ["CHROME_PATH"], "--headless=new", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--allow-file-access-from-files", f"--window-size={width},{H}", f"--screenshot={png}", page.as_uri()],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def single(spec, tmp):
    phone = framed(RAW / spec["img"], tmp / f'{spec["name"]}-phone.png')
    html = (f'<!doctype html><meta charset="utf-8"><style>{CSS}</style><body style="--c1:{spec["c1"]};--c2:{spec["c2"]}">'
            f'<div class="bg"></div><div class="glow" style="left:-300px;top:1100px;width:1900px;height:1900px"></div>'
            f'{text(spec, 120)}<div class="scene"><img class="ph" src="{phone.as_uri()}" style="width:1180px;left:70px;top:1090px"></div></body>')
    png = tmp / f'{spec["name"]}.png'
    chrome(html, png, W)
    Image.open(png).convert("RGB").save(OUT / f'{spec["name"]}.png')

def panorama(spec, tmp):
    phone = framed(RAW / spec["phone"], tmp / f'{spec["name"]}-phone.png')
    card = RAW / spec["card"]
    card_h = int(1000 * 2868 / 1320 * spec["card_crop"])
    html = (f'<!doctype html><meta charset="utf-8"><style>{CSS}</style><body style="--c1:{spec["c1"]};--c2:{spec["c2"]}">'
            f'<div class="bg"></div><div class="glow" style="left:900px;top:900px;width:2400px;height:2400px"></div>'
            f'{text(spec, 120)}'
            f'<div class="scene">'
            f'<img class="ph" src="{phone.as_uri()}" style="width:1500px;left:1020px;top:640px;transform:rotateY(-24deg) rotateX(9deg) rotateZ(7deg)">'
            f'<div class="card" style="width:1000px;height:{card_h}px;left:150px;top:1960px;transform:rotateY(18deg) rotateX(4deg) rotateZ(-5deg)"><img src="{card.as_uri()}" style="margin-top:-130px"></div>'
            f'</div></body>')
    png = tmp / f'{spec["name"]}.png'
    chrome(html, png, 2 * W)
    full = Image.open(png).convert("RGB")
    full.crop((0, 0, W, H)).save(OUT / f'{spec["name"]}-a.png')
    full.crop((W, 0, 2 * W, H)).save(OUT / f'{spec["name"]}-b.png')
    full.resize((W // 2, H // 4)).save(OUT / f'_panorama-{spec["name"]}.png')

OUT.mkdir(parents=True, exist_ok=True)
for old in OUT.glob("*.png"):
    old.unlink()
with tempfile.TemporaryDirectory() as t:
    for s in SINGLES:
        single(s, Path(t)); print("single", s["name"])
    for p in PANORAMAS:
        panorama(p, Path(t)); print("panorama", p["name"])
