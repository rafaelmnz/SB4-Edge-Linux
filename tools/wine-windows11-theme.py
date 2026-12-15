#!/usr/bin/env python3
"""Restyle Wine's built-in Aero theme (dlls/aero.msstyles) to look like classic Win32 programs on Windows 11.

Usage: wine-windows11-theme.py <wine source tree>   (run by build-wine.sh after the patches)

Win32 programs on Windows 11 do not get the rounded WinUI controls: they get Windows 11's aero.msstyles, i.e. the
Windows 10 look (square #E1E1E1 buttons with a blue hover, square checkboxes, #0078D7 accent, green progress bars,
Segoe UI 9 pt). Wine cannot load that file (format 4; Wine reads format 3), so this script redraws the parts that
matter in Wine's own theme instead:
  - aero.rc: system colors, fonts (Segoe UI), caption size, control text/border colors, progress colors, no
    scrollbar grippers.
  - SVG sources of push buttons, checkboxes, radio buttons, edit borders, scrollbar thumbs/arrows/tracks.
build-wine.sh then renders the changed SVGs to BMP with Wine's tools/buildimage. The title bar itself is not themed
by Wine; patches/wine/0002 draws it Windows 11 style.
"""
import re
import sys
from pathlib import Path

ACCENT = "#0078D7"
ACCENT_DARK = "#005499"
PRESSED_FILL = "#CCE4F7"
HOT_FILL = "#E5F1FB"

HEAD = ('<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg id="bitmap:{w}-32" width="{w}" height="{h}" version="1.1" viewBox="0 0 {w} {h}" '
        'xmlns="http://www.w3.org/2000/svg">\n')


def svg(w, h, body):
    return HEAD.format(w=w, h=h) + body + "</svg>\n"


def rect(x, y, w, h, fill="none", stroke=None, sw=1, rx=0):
    """A rectangle whose stroke lies inside (x, y, w, h), pixel-aligned."""
    if stroke:
        i = sw / 2
        return (f' <rect x="{x + i:g}" y="{y + i:g}" width="{w - sw:g}" height="{h - sw:g}" rx="{rx:g}" '
                f'fill="{fill}" stroke="{stroke}" stroke-width="{sw:g}"/>\n')
    return f' <rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" rx="{rx:g}" fill="{fill}"/>\n'


# --- push button: 6 states (normal, hot, pressed, disabled, defaulted, defaulted+animating), 22x22 each
def button():
    w = h = 22
    states = [("#E1E1E1", "#ADADAD", 1), (HOT_FILL, ACCENT, 1), (PRESSED_FILL, ACCENT_DARK, 1),
              ("#CCCCCC", "#BFBFBF", 1), ("#E1E1E1", ACCENT, 2), ("#E1E1E1", ACCENT, 2)]
    body = "".join(rect(0, i * h, w, h, fill, stroke, sw) for i, (fill, stroke, sw) in enumerate(states))
    return svg(w, h * len(states), body)


# Border, fill and glyph color of the four interaction states: normal, hot, pressed, disabled.
TOGGLE = [("#333333", "#FFFFFF", "#333333"), (ACCENT, "#FFFFFF", ACCENT),
          (ACCENT_DARK, PRESSED_FILL, ACCENT_DARK), ("#CCCCCC", "#FFFFFF", "#CCCCCC")]


# --- checkbox: 20 states (unchecked, checked, mixed, implicit, excluded x 4), n x n each
def checkbox(n):
    k = n / 13
    bw = max(1, round(k))
    body = ""
    for group in range(5):            # unchecked, checked, mixed, implicit (like unchecked), excluded (ditto)
        for s, (border, fill, glyph) in enumerate(TOGGLE):
            y = (group * 4 + s) * n
            body += rect(0, y, n, n, fill, border, bw)
            if group == 1:
                pts = [(3 * k, 6.6 * k), (5.4 * k, 9 * k), (10 * k, 4.2 * k)]
                d = "M" + " L".join(f"{px:.2f},{py + y:.2f}" for px, py in pts)
                body += (f' <path d="{d}" fill="none" stroke="{glyph}" stroke-width="{1.6 * k:.2f}" '
                         'stroke-linecap="square" stroke-linejoin="miter"/>\n')
            elif group == 2:
                m = round(3 * k)
                body += rect(m, y + m, n - 2 * m, n - 2 * m, glyph)
    return svg(n, n * 20, body)


# --- radio button: 8 states (unchecked x 4, checked x 4), n x n each
def radio(n):
    k = n / 13
    bw = max(1, round(k))
    body = ""
    for group in range(2):
        for s, (border, fill, glyph) in enumerate(TOGGLE):
            cy = (group * 4 + s) * n + n / 2
            body += (f' <circle cx="{n / 2:g}" cy="{cy:g}" r="{(n - bw) / 2:g}" fill="{fill}" stroke="{border}" '
                     f'stroke-width="{bw}"/>\n')
            if group:
                body += f' <circle cx="{n / 2:g}" cy="{cy:g}" r="{n * 0.2:.2f}" fill="{glyph}"/>\n'
    return svg(n, n * 8, body)


# --- edit border: 4 states (normal, hot, focused, disabled), 5x5 each, 1 px border, transparent inside
def edit_border():
    body = "".join(rect(0, i * 5, 5, 5, "none", c, 1)
                   for i, c in enumerate(["#7A7A7A", "#171717", ACCENT, "#CCCCCC"]))
    return svg(5, 20, body)


# --- scrollbar arrow buttons: 20 states (up, down, left, right x normal/hot/pressed/disabled, then 4 x hover)
ARROW_BG = ["#F0F0F0", "#DADADA", "#606060", "#F0F0F0"]
ARROW_FG = ["#606060", "#000000", "#FFFFFF", "#BFBFBF"]


def scroll_arrows(w, h):
    order = [ARROW_BG[s] for d in range(4) for s in range(4)] + ["#F0F0F0"] * 4
    return svg(w, h * 20, "".join(rect(0, i * h, w, h, c) for i, c in enumerate(order)))


def arrow_glyphs(n):
    body = ""
    colors = [ARROW_FG[s] for d in range(4) for s in range(4)] + [ARROW_FG[0]] * 4
    dirs = [d for d in range(4) for s in range(4)] + [0, 1, 2, 3]
    a = n * 0.22                      # half the triangle's base
    for i, (c, d) in enumerate(zip(colors, dirs)):
        cx, cy = n / 2, i * n + n / 2
        if d == 0:   pts = [(cx - a, cy + a / 2), (cx + a, cy + a / 2), (cx, cy - a / 2)]
        elif d == 1: pts = [(cx - a, cy - a / 2), (cx + a, cy - a / 2), (cx, cy + a / 2)]
        elif d == 2: pts = [(cx + a / 2, cy - a), (cx + a / 2, cy + a), (cx - a / 2, cy)]
        else:        pts = [(cx - a / 2, cy - a), (cx - a / 2, cy + a), (cx + a / 2, cy)]
        body += ' <path d="M' + " L".join(f"{x:.2f},{y:.2f}" for x, y in pts) + f' Z" fill="{c}"/>\n'
    return svg(n, n * 20, body)


# --- scrollbar thumb: 5 states (normal, hot, pressed, disabled, hover over the bar)
THUMB = ["#CDCDCD", "#A6A6A6", "#606060", "#F0F0F0", "#CDCDCD"]


def thumb(w, h, vertical):
    body = ""
    for i, c in enumerate(THUMB):
        if vertical: body += rect(0, i * h, w, h, "#F0F0F0") + rect(1, i * h, w - 2, h, c)
        else:        body += rect(0, i * h, w, h, "#F0F0F0") + rect(0, i * h + 1, w, h - 2, c)
    return svg(w, h * len(THUMB), body)


def track(w, h, frames):
    return svg(w, h * frames, "".join(rect(0, i * h, w, h, c) for i, c in
                                      enumerate((["#F0F0F0", "#F0F0F0", "#DADADA", "#F0F0F0", "#F0F0F0"] * 4)[:frames])))


def size_of(path):
    m = re.search(r'<svg[^>]*\swidth="(\d+)"[^>]*\sheight="(\d+)"', path.read_text())
    return int(m.group(1)), int(m.group(2))


def frames_of(rc, image):
    """ImageCount of the section that uses <image>.bmp."""
    sec = rc[:rc.index(image + ".bmp")]
    return int(re.findall(r"ImageCount = (\d+)", sec)[-1])


# ------------------------------------------------------------------------------------------------- aero.rc
SYSCOLORS = {
    "Scrollbar": "200 200 200", "Background": "0 0 0", "ActiveCaption": "255 255 255",
    "InactiveCaption": "243 243 243", "Menu": "240 240 240", "Window": "255 255 255",
    "WindowFrame": "100 100 100", "MenuText": "0 0 0", "WindowText": "0 0 0", "CaptionText": "0 0 0",
    "ActiveBorder": "255 255 255", "InactiveBorder": "243 243 243", "AppWorkSpace": "171 171 171",
    "Highlight": "0 120 215", "HighlightText": "255 255 255", "BtnFace": "240 240 240",
    "BtnShadow": "160 160 160", "GrayText": "109 109 109", "BtnText": "0 0 0",
    "InactiveCaptionText": "138 138 138", "BtnHighlight": "255 255 255", "DkShadow3d": "105 105 105",
    "Light3d": "227 227 227", "InfoText": "0 0 0", "InfoBk": "255 255 225", "ButtonAlternateFace": "0 0 0",
    "HotTracking": "0 102 204", "GradientActiveCaption": "255 255 255",
    "GradientInactiveCaption": "243 243 243", "MenuHilight": "0 120 215", "MenuBar": "240 240 240",
}


def set_in_section(rc, section, key, value):
    """Set key = value in [section] of the BLUE_INI text (add the section if missing)."""
    hdr = f'"[{section}]\\r\\n"\n'
    if hdr not in rc:
        anchor = '"\\r\\n; Progress\\r\\n"\n'
        return rc.replace(anchor, f'"\\r\\n"\n{hdr}"{key} = {value}\\r\\n"\n' + anchor, 1)
    start = rc.index(hdr) + len(hdr)
    end = rc.find('"[', start)
    end = len(rc) if end < 0 else end
    body = rc[start:end]
    line = re.compile(rf'"{re.escape(key)} = [^"\\]*\\r\\n"\n')
    new = f'"{key} = {value}\\r\\n"\n'
    body = line.sub(lambda _: new, body, count=1) if line.search(body) else new + body
    return rc[:start] + body + rc[end:]


def restyle_rc(rc):
    for k, v in SYSCOLORS.items():
        rc = re.sub(rf'"{k} = [0-9 ]+\\r\\n"', lambda _, k=k, v=v: f'"{k} = {v}\\r\\n"', rc)
    rc = rc.replace("Tahoma", "Segoe UI")
    rc = rc.replace('"CaptionFont = Segoe UI, 9, bold', '"CaptionFont = Segoe UI, 9')
    rc = rc.replace('"SmallCaptionFont = Segoe UI, 9, bold', '"SmallCaptionFont = Segoe UI, 9')
    rc = rc.replace('"CaptionBarHeight = 25\\r\\n"', '"CaptionBarHeight = 30\\r\\n"\n"CaptionBarWidth = 46\\r\\n"')
    rc = rc.replace('"SMCaptionBarHeight = 17\\r\\n"', '"SMCaptionBarHeight = 22\\r\\n"')
    rc = rc.replace('"SMCaptionBarWidth = 17\\r\\n"', '"SMCaptionBarWidth = 22\\r\\n"')
    # Accent: Aero's 48 150 250 / 50 150 250 / 41 121 255 -> Windows' 0 120 215
    for old in ("48 150 250", "50 150 250", "41 121 255"):
        rc = rc.replace(old, "0 120 215")
    # Push buttons: black text everywhere except disabled
    rc = set_in_section(rc, "Button.Pushbutton(Pressed)", "TextColor", "0 0 0")
    rc = set_in_section(rc, "Button.Pushbutton(Disabled)", "TextColor", "131 131 131")
    rc = rc.replace('"SizingMargins = 8, 8, 8, 8\\r\\n"\n"SizingType = Stretch\\r\\n"\n"ContentMargins = 3, 3, 3, 3\\r\\n"\n'
                    '"ImageFile = blue_button.bmp',
                    '"SizingMargins = 3, 3, 3, 3\\r\\n"\n"SizingType = Stretch\\r\\n"\n"ContentMargins = 3, 3, 3, 3\\r\\n"\n'
                    '"ImageFile = blue_button.bmp')
    for s in ("Checkbox", "Radiobutton"):
        for st in ("Checkeddisabled", "Uncheckeddisabled"):
            rc = set_in_section(rc, f"Button.{s}({st})", "TextColor", "131 131 131")
    # Edit boxes (BorderFill): Windows 10/11 border colors per state
    rc = set_in_section(rc, "Edit", "BorderColor", "122 122 122")
    rc = set_in_section(rc, "Edit.EditText(Hot)", "BorderColor", "23 23 23")
    rc = set_in_section(rc, "Edit.EditText(Focused)", "BorderColor", "0 120 215")
    rc = set_in_section(rc, "Edit.Edittext(Disabled)", "BorderColor", "204 204 204")
    rc = set_in_section(rc, "Edit.Edittext(Disabled)", "FillColor", "240 240 240")
    rc = set_in_section(rc, "Edit.Edittext(Disabled)", "TextColor", "109 109 109")
    rc = set_in_section(rc, "Edit.Edittext(ReadOnly)", "FillColor", "240 240 240")
    # Progress: grey track, green bar
    rc = set_in_section(rc, "Progress", "BorderColor", "188 188 188")
    rc = set_in_section(rc, "Progress", "FillColor", "230 230 230")
    for s in ("Progress.Bar", "Progress.BarVert", "Progress.TransparentBar", "Progress.TransparentBarVert"):
        rc = set_in_section(rc, s, "FillColor", "230 230 230")
    for s in ("Progress.Chunk", "Progress.ChunkVert", "Progress.Fill", "Progress.FillVert"):
        rc = set_in_section(rc, s, "FillColor", "6 176 37")
    for s in ("Progress.Fill(Error)", "Progress.FillVert(Error)"):
        rc = set_in_section(rc, s, "FillColor", "218 38 38")
    for s in ("Progress.Fill(Paused)", "Progress.FillVert(Paused)"):
        rc = set_in_section(rc, s, "FillColor", "218 203 38")
    # No grippers on scrollbar thumbs
    for s in ("ScrollBar.GripperHorz", "ScrollBar.GripperVert"):
        rc = set_in_section(rc, s, "BgType", "None")
    return rc


def main():
    root = Path(sys.argv[1]) / "dlls" / "aero.msstyles"
    rcf = root / "aero.rc"
    rc = rcf.read_text(encoding="utf-8")
    out = {"blue_button.svg": button()}
    for p in root.glob("blue_checkbox_*px.svg"):
        out[p.name] = checkbox(int(re.search(r"_(\d+)px", p.name).group(1)))
    for p in root.glob("blue_radiobutton_*px.svg"):
        out[p.name] = radio(int(re.search(r"_(\d+)px", p.name).group(1)))
    for p in root.glob("blue_edit_border_*.svg"):
        out[p.name] = edit_border()
    for p in root.glob("blue_scrollbar_arrow_glyphs_*px.svg"):
        out[p.name] = arrow_glyphs(int(re.search(r"_(\d+)px", p.name).group(1)))
    w, h = size_of(root / "blue_scrollbar_arrows.svg")
    out["blue_scrollbar_arrows.svg"] = scroll_arrows(w, h // 20)
    for name, vertical in (("blue_scrollbar_thumb_vertical", True), ("blue_scrollbar_thumb_horizontal", False)):
        w, h = size_of(root / f"{name}.svg")
        out[f"{name}.svg"] = thumb(w, h // frames_of(rc, name), vertical)
    for name in ("upper_track_vertical", "lower_track_vertical", "upper_track_horizontal", "lower_track_horizontal"):
        f = f"blue_scrollbar_{name}"
        w, h = size_of(root / f"{f}.svg")
        n = frames_of(rc, f)
        out[f"{f}.svg"] = track(w, h // n, n)
    for name, text in out.items():
        (root / name).write_text(text)
    rcf.write_text(restyle_rc(rc), encoding="utf-8")
    print("\n".join(sorted(out)))


if __name__ == "__main__":
    main()
