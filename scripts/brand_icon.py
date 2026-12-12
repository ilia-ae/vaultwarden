#!/usr/bin/env python3
"""Generates the Vault Approver brand icon (plan DUO-36): blue, no baked
corner radius. Standard library only; deterministic output.

Writes (all generated, do not edit by hand):

  assets/icon/vault_approver_1024.svg      master artwork, full bleed 1024
  assets/icon/AppIcon.icon/icon.json       Icon Composer document
  assets/icon/AppIcon.icon/Assets/*.svg    its layers (shield, monogram)
  assets/icon/vault_approver_splash.svg    the icon masked to the iOS
                                           app-icon shape (launch screen)
  assets/icon/vault_approver_foreground.svg  Android adaptive foreground
  assets/icon/vault_approver_background.svg  Android adaptive background

With --png (needs `rsvg-convert`, Homebrew librsvg) it also renders the
PNGs that flutter_launcher_icons / flutter_native_splash read:

  assets/icon/vault_approver_1024.png, vault_approver_splash.png,
  vault_approver_foreground.png, vault_approver_background.png

--check exits non-zero when a committed SVG / JSON differs from what this
script would write (PNGs are not compared: rasterisers differ by version).

Then:
  dart run flutter_launcher_icons   # iOS AppIcon set + Android mipmaps
  dart run flutter_native_splash:create
"""
from __future__ import annotations

import argparse
import json
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICON = ROOT / "assets" / "icon"

# System blue around the app's accent (#007AFF): lighter at the top, deeper
# at the bottom, like the old green's 600 -> 800 ramp.
TOP = "#2B8CFF"
BOTTOM = "#0062DB"
# Dark appearance (iOS 18+ dark icons): the app's dark scene, blue glyph.
DARK_TOP = "#1C1D26"
DARK_BOTTOM = "#0A0A0F"
DARK_GLYPH = "#0A84FF"

# The shield (two outlines) and the "VA" monogram, on the 1024 canvas.
# The shield outline comes from the original icon (UXWing shield, scaled
# 5.76x and moved to the centre); the letters are drawn as paths so no
# font is needed anywhere.
SHIELD_TRANSFORM = "translate(190 158) scale(5.76)"
SHIELD_OUTER = (
    "M55.713,0c20.848,13.215,39.682,19.467,55.846,17.989"
    "c2.823,57.098-18.263,90.818-55.63,104.891"
    "C19.844,109.708-1.5,77.439,0.083,17.123"
    "C19.058,18.116,37.674,14.014,55.713,0L55.713,0z"
)
SHIELD_INNER = (
    "M55.735,7.055c18.454,11.697,35.126,17.232,49.434,15.923"
    "c2.498,50.541-16.166,80.39-49.241,92.846"
    "C23.986,104.165,5.091,75.603,6.493,22.211"
    "C23.29,23.091,39.768,19.46,55.735,7.055L55.735,7.055z"
)
MONOGRAM = (
    # V
    "M355 457H398L431 561L465 457H508L452 628H410Z"
    # A, with its counter (even-odd)
    "M566 457H607L669 628H630L617 590H553L540 628H502Z"
    "M563 562H607L585 499Z"
)

# iOS app-icon corner radius relative to the side (a circular corner of
# this radius is close to the system's continuous one at launch size).
CORNER_RATIO = 0.2237


def _hex_to_p3ish(hex_colour: str) -> str:
    """'#RRGGBB' as Icon Composer's 'srgb:r,g,b,a' string."""
    r, g, b = (int(hex_colour[i : i + 2], 16) / 255 for i in (1, 3, 5))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def _svg(body: str, defs: str = "") -> str:
    head = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" '
        'width="1024" height="1024">\n'
    )
    defs_block = f"  <defs>\n{defs}  </defs>\n" if defs else ""
    return head + defs_block + body + "</svg>\n"


def _gradient(gid: str, top: str, bottom: str) -> str:
    return (
        f'    <linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1">\n'
        f'      <stop offset="0" stop-color="{top}"/>\n'
        f'      <stop offset="1" stop-color="{bottom}"/>\n'
        "    </linearGradient>\n"
    )


def _shield(colour: str = "#FFFFFF") -> str:
    return (
        f'  <g transform="{SHIELD_TRANSFORM}" fill="none" stroke="{colour}" '
        'stroke-linejoin="round">\n'
        f'    <path d="{SHIELD_OUTER}" stroke-width="3.5"/>\n'
        f'    <path d="{SHIELD_INNER}" stroke-width="2.5" '
        'stroke-opacity="0.85"/>\n'
        "  </g>\n"
    )


def _monogram(colour: str = "#FFFFFF") -> str:
    return f'  <path d="{MONOGRAM}" fill="{colour}" fill-rule="evenodd"/>\n'


def _glyph(scale: float = 1.0) -> str:
    """Shield and monogram, scaled about the centre."""
    inner = _shield() + _monogram()
    if scale == 1.0:
        return inner
    t = 512 * (1 - scale)
    indented = "".join("  " + line + "\n" for line in inner.splitlines())
    return f'  <g transform="translate({t:g} {t:g}) scale({scale:g})">\n{indented}  </g>\n'


def files() -> dict[pathlib.Path, str]:
    out: dict[pathlib.Path, str] = {}
    grad = _gradient("bg", TOP, BOTTOM)
    background = '  <rect width="1024" height="1024" fill="url(#bg)"/>\n'

    # Master: full bleed, no corner radius (the system applies the mask).
    out[ICON / "vault_approver_1024.svg"] = _svg(background + _glyph(), grad)

    # Launch screen: the icon as iOS shows it (masked), transparent corners.
    radius = 1024 * CORNER_RATIO
    out[ICON / "vault_approver_splash.svg"] = _svg(
        '  <g clip-path="url(#m)">\n'
        + "".join("  " + line + "\n" for line in (background + _glyph()).splitlines())
        + "  </g>\n",
        grad
        + '    <clipPath id="m"><rect width="1024" height="1024" '
        + f'rx="{radius:.1f}"/></clipPath>\n',
    )

    # Android adaptive icon: 108 dp canvas, the glyph inside the 66 dp safe
    # circle (61 %), the gradient as its own background layer.
    out[ICON / "vault_approver_foreground.svg"] = _svg(_glyph(scale=0.66))
    out[ICON / "vault_approver_background.svg"] = _svg(background, grad)

    # Icon Composer layers: one glyph per layer, white, on the 1024 canvas
    # (Icon Composer centres a layer; full-canvas layers keep the master's
    # placement exactly).
    assets = ICON / "AppIcon.icon" / "Assets"
    out[assets / "shield.svg"] = _svg(_shield())
    out[assets / "monogram.svg"] = _svg(_monogram())

    def layer(name: str, opacity: float) -> dict:
        return {
            "fill-specializations": [
                {"appearance": "dark", "value": {"solid": _hex_to_p3ish(DARK_GLYPH)}},
            ],
            "glass": True,
            "image-name": f"{name}.svg",
            "name": name,
            "opacity": opacity,
            "position": {"scale": 1, "translation-in-points": [0, 0]},
        }

    doc = {
        "fill-specializations": [
            {
                "value": {
                    "linear-gradient": [_hex_to_p3ish(TOP), _hex_to_p3ish(BOTTOM)],
                    "orientation": {
                        "start": {"x": 0.5, "y": 0},
                        "stop": {"x": 0.5, "y": 1},
                    },
                }
            },
            {
                "appearance": "dark",
                "value": {
                    "linear-gradient": [
                        _hex_to_p3ish(DARK_TOP),
                        _hex_to_p3ish(DARK_BOTTOM),
                    ],
                    "orientation": {
                        "start": {"x": 0.5, "y": 0},
                        "stop": {"x": 0.5, "y": 1},
                    },
                },
            },
        ],
        "groups": [
            {
                "layers": [layer("monogram", 1.0)],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.2},
            },
            {
                "layers": [layer("shield", 0.95)],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.3},
            },
        ],
        "supported-platforms": {"squares": "shared"},
    }
    out[ICON / "AppIcon.icon" / "icon.json"] = json.dumps(doc, indent=2) + "\n"
    return out


PNGS = {
    "vault_approver_1024.svg": "vault_approver_1024.png",
    "vault_approver_splash.svg": "vault_approver_splash.png",
    "vault_approver_foreground.svg": "vault_approver_foreground.png",
    "vault_approver_background.svg": "vault_approver_background.png",
}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--png", action="store_true")
    args = ap.parse_args()
    stale = []
    for path, text in files().items():
        if args.check:
            if not path.exists() or path.read_text() != text:
                stale.append(path.relative_to(ROOT))
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    if args.check:
        for p in stale:
            print(f"stale: {p}", file=sys.stderr)
        return 1 if stale else 0
    if args.png:
        tool = shutil.which("rsvg-convert")
        if tool is None:
            print("rsvg-convert not found (brew install librsvg)", file=sys.stderr)
            return 1
        for svg, png in PNGS.items():
            subprocess.run(
                [tool, "-w", "1024", "-h", "1024", "-o", str(ICON / png), str(ICON / svg)],
                check=True,
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
