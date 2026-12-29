#!/usr/bin/env python3
"""Generate App Store screenshots (3 iPhone 1206x2622 + 3 iPad 2064x2752) for Save Video for X.

Usage:
    python3 AppStoreScreenshots/build_screenshots.py

Requires:
    - Python 3 + Pillow (`pip install pillow`)
    - SF Pro fonts installed in `/Library/Fonts/` (or falls back to `/System/Library/Fonts/SFNS.ttf`)
"""

import os
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT_DIR = Path(__file__).resolve().parent
SOURCES_DIR = ROOT_DIR / "sources"


def resolve_font(preferred: str, fallback: str = "/System/Library/Fonts/SFNS.ttf") -> str:
    return preferred if os.path.exists(preferred) else fallback


FONT_BOLD = resolve_font("/Library/Fonts/SF-Pro-Display-Bold.otf")
FONT_SEMIBOLD = resolve_font("/Library/Fonts/SF-Pro-Display-Semibold.otf")
FONT_REGULAR = resolve_font("/Library/Fonts/SF-Pro-Text-Regular.otf")

IPHONE_SOURCES = [
    SOURCES_DIR / "iphone" / "01_library.jpg",
    SOURCES_DIR / "iphone" / "02_quality.jpg",
    SOURCES_DIR / "iphone" / "03_saved.jpg",
]

IPAD_SOURCES = [
    SOURCES_DIR / "ipad" / "01_library.png",
    SOURCES_DIR / "ipad" / "02_quality.png",
    SOURCES_DIR / "ipad" / "03_saved.png",
]

SLIDES = [
    {
        "filename": "01_Save_Videos_from_X.png",
        "eyebrow": "FAST & PRIVATE",
        "headline": "Save Videos from X",
        "subtitle": "Paste any link or use the Share Extension",
        "bg_top": (10, 22, 56),
        "bg_bottom": (22, 66, 174),
        "glow_1": (56, 148, 255, 130),
        "glow_1_pos": (0.82, 0.20, 0.72),
        "glow_2": (36, 107, 242, 115),
        "glow_2_pos": (0.18, 0.78, 0.85),
        "pill_bg": (255, 255, 255, 34),
        "pill_border": (147, 197, 253, 120),
        "pill_text": (191, 224, 255),
    },
    {
        "filename": "02_Pick_Your_Quality.png",
        "eyebrow": "HD UP TO 1080P",
        "headline": "Pick Your Quality",
        "subtitle": "Download crisp HD or compact MP4 in one tap",
        "bg_top": (13, 24, 66),
        "bg_bottom": (30, 82, 206),
        "glow_1": (99, 136, 255, 125),
        "glow_1_pos": (0.16, 0.22, 0.72),
        "glow_2": (56, 189, 248, 105),
        "glow_2_pos": (0.86, 0.74, 0.80),
        "pill_bg": (255, 255, 255, 34),
        "pill_border": (165, 196, 255, 125),
        "pill_text": (204, 224, 255),
    },
    {
        "filename": "03_Watch_and_Share.png",
        "eyebrow": "OFFLINE READY",
        "headline": "Watch & Share Anywhere",
        "subtitle": "Play offline, AirDrop, or save to Photos",
        "bg_top": (9, 28, 56),
        "bg_bottom": (20, 78, 168),
        "glow_1": (34, 197, 154, 95),
        "glow_1_pos": (0.78, 0.24, 0.68),
        "glow_2": (36, 107, 242, 130),
        "glow_2_pos": (0.24, 0.76, 0.86),
        "pill_bg": (255, 255, 255, 34),
        "pill_border": (134, 239, 196, 120),
        "pill_text": (187, 247, 218),
    },
]


def make_gradient_bg(w: int, h: int, slide: dict) -> Image.Image:
    """Create a smooth, band-free vertical gradient + radial atmospheric glows."""
    sw, sh = w // 4, h // 4
    top = slide["bg_top"]
    bot = slide["bg_bottom"]

    base = Image.new("RGB", (sw, sh))
    px = base.load()
    for y in range(sh):
        t = y / max(sh - 1, 1)
        t_smooth = t * t * (3 - 2 * t)
        r = int(round(top[0] + (bot[0] - top[0]) * t_smooth))
        g = int(round(top[1] + (bot[1] - top[1]) * t_smooth))
        b = int(round(top[2] + (bot[2] - top[2]) * t_smooth))
        for x in range(sw):
            px[x, y] = (r, g, b)

    bg = base.resize((w, h), Image.Resampling.BICUBIC).convert("RGBA")

    for glow_key, pos_key in [("glow_1", "glow_1_pos"), ("glow_2", "glow_2_pos")]:
        gr, gg, gb, ga = slide[glow_key]
        cx_f, cy_f, rad_f = slide[pos_key]
        g_layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
        g_draw = ImageDraw.Draw(g_layer)
        cx, cy = int(sw * cx_f), int(sh * cy_f)
        rad = int(min(sw, sh) * rad_f)
        steps = 22
        for i in range(steps, 0, -1):
            frac = i / steps
            r_cur = int(rad * frac)
            alpha = int(ga * ((1.0 - frac) ** 1.45) * 0.28)
            if alpha <= 0:
                continue
            g_draw.ellipse(
                [cx - r_cur, cy - r_cur, cx + r_cur, cy + r_cur],
                fill=(gr, gg, gb, alpha),
            )
        g_layer = g_layer.filter(ImageFilter.GaussianBlur(radius=max(sw, sh) * 0.08))
        bg = Image.alpha_composite(bg, g_layer.resize((w, h), Image.Resampling.BICUBIC))

    vig = Image.new("RGBA", (1, sh), (0, 0, 0, 0))
    vpx = vig.load()
    for y in range(sh):
        t = y / max(sh - 1, 1)
        if t > 0.65:
            a = int(((t - 0.65) / 0.35) ** 1.6 * 70)
            vpx[0, y] = (4, 10, 28, a)
    bg = Image.alpha_composite(bg, vig.resize((w, h), Image.Resampling.BICUBIC))

    return bg


def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    """Anti-aliased supersampled rounded-rectangle alpha mask."""
    w, h = size
    scale = 2
    m = Image.new("L", (w * scale, h * scale), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle([0, 0, w * scale - 1, h * scale - 1], radius=radius * scale, fill=255)
    return m.resize((w, h), Image.Resampling.LANCZOS)


def draw_centered_text(
    overlay: Image.Image,
    text: str,
    y: int,
    canvas_w: int,
    font: ImageFont.FreeTypeFont,
    fill: tuple,
    shadow_offset: int = 0,
) -> int:
    draw = ImageDraw.Draw(overlay)
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    x = (canvas_w - tw) // 2 - bbox[0]
    draw_y = y - bbox[1]
    if shadow_offset > 0:
        draw.text((x, draw_y + shadow_offset), text, font=font, fill=(0, 8, 28, 95))
    draw.text((x, draw_y), text, font=font, fill=fill)
    return y + th


def draw_header(canvas: Image.Image, slide: dict, is_ipad: bool) -> int:
    """Draw translucent frosted eyebrow pill, headline, and subtitle using true alpha compositing."""
    w, h = canvas.size
    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    if is_ipad:
        top_y = 92
        eyebrow_font = ImageFont.truetype(FONT_SEMIBOLD, 30)
        headline_font = ImageFont.truetype(FONT_BOLD, 122)
        subtitle_font = ImageFont.truetype(FONT_REGULAR, 50)
        pill_pad_x, pill_pad_y = 36, 15
        gap_pill_to_head = 40
        gap_head_to_sub = 30
    else:
        top_y = 102
        eyebrow_font = ImageFont.truetype(FONT_SEMIBOLD, 25)
        headline_font = ImageFont.truetype(FONT_BOLD, 82)
        subtitle_font = ImageFont.truetype(FONT_REGULAR, 38)
        pill_pad_x, pill_pad_y = 29, 13
        gap_pill_to_head = 33
        gap_head_to_sub = 25

    eyebrow = slide["eyebrow"]
    eb_box = draw.textbbox((0, 0), eyebrow, font=eyebrow_font)
    eb_w = eb_box[2] - eb_box[0]
    eb_h = eb_box[3] - eb_box[1]
    pill_w = eb_w + pill_pad_x * 2
    pill_h = eb_h + pill_pad_y * 2
    pill_x0 = (w - pill_w) // 2
    pill_y0 = top_y

    draw.rounded_rectangle(
        [pill_x0, pill_y0, pill_x0 + pill_w, pill_y0 + pill_h],
        radius=pill_h // 2,
        fill=slide["pill_bg"],
        outline=slide["pill_border"],
        width=2,
    )
    draw.text(
        (pill_x0 + pill_pad_x - eb_box[0], pill_y0 + pill_pad_y - eb_box[1]),
        eyebrow,
        font=eyebrow_font,
        fill=slide["pill_text"] + (255,),
    )

    head_y = pill_y0 + pill_h + gap_pill_to_head
    headline = slide["headline"]
    max_head_w = int(w * 0.90)
    h_box = draw.textbbox((0, 0), headline, font=headline_font)
    if (h_box[2] - h_box[0]) > max_head_w:
        words = headline.split()
        best_split = len(words) // 2
        lines = [" ".join(words[:best_split]), " ".join(words[best_split:])]
    else:
        lines = [headline]

    line_gap = 18 if not is_ipad else 22
    cur_y = head_y
    for i, line in enumerate(lines):
        cur_y = draw_centered_text(
            overlay,
            line,
            cur_y,
            w,
            headline_font,
            fill=(255, 255, 255, 255),
            shadow_offset=4,
        )
        if i < len(lines) - 1:
            cur_y += line_gap

    sub_y = cur_y + gap_head_to_sub
    sub_bottom = draw_centered_text(
        overlay,
        slide["subtitle"],
        sub_y,
        w,
        subtitle_font,
        fill=(220, 236, 255, 235),
        shadow_offset=0,
    )

    canvas.alpha_composite(overlay)
    return sub_bottom


def build_device_mockup(
    screenshot_path: Path,
    screen_w: int,
    screen_h: int,
    screen_radius: int,
    bezel: int,
    rim: int,
    add_dynamic_island: bool = False,
    crop_ipad_corner_handle: bool = False,
) -> tuple[Image.Image, int]:
    """Render a realistic dark titanium / space-black device frame around a screenshot."""
    src = Image.open(screenshot_path).convert("RGB")
    if crop_ipad_corner_handle:
        sw_orig, sh_orig = src.size
        sample_color = src.getpixel((sw_orig - 120, sh_orig - 40))
        sdraw = ImageDraw.Draw(src)
        sdraw.rectangle([sw_orig - 76, sh_orig - 76, sw_orig, sh_orig], fill=sample_color)

    screen = src.resize((screen_w, screen_h), Image.Resampling.LANCZOS).convert("RGBA")

    if add_dynamic_island:
        di_w = int(screen_w * 0.295)
        di_h = int(screen_w * 0.084)
        di_x = (screen_w - di_w) // 2
        di_y = int(screen_w * 0.032)
        di_draw = ImageDraw.Draw(screen)
        di_draw.rounded_rectangle(
            [di_x, di_y, di_x + di_w, di_y + di_h],
            radius=di_h // 2,
            fill=(10, 10, 12, 255),
        )
        lens_r = int(di_h * 0.19)
        lens_cx = di_x + di_w - int(di_h * 0.58)
        lens_cy = di_y + di_h // 2
        di_draw.ellipse(
            [lens_cx - lens_r, lens_cy - lens_r, lens_cx + lens_r, lens_cy + lens_r],
            fill=(24, 32, 48, 255),
            outline=(42, 54, 76, 200),
            width=1,
        )

    inner_w = screen_w + bezel * 2
    inner_h = screen_h + bezel * 2
    inner_r = screen_radius + bezel

    outer_w = inner_w + rim * 2
    outer_h = inner_h + rim * 2
    outer_r = inner_r + rim

    shadow_pad = 120
    comp_w = outer_w + shadow_pad * 2
    comp_h = outer_h + shadow_pad * 2
    comp = Image.new("RGBA", (comp_w, comp_h), (0, 0, 0, 0))

    shadow_1 = Image.new("RGBA", (comp_w, comp_h), (0, 0, 0, 0))
    sd1 = ImageDraw.Draw(shadow_1)
    sd1.rounded_rectangle(
        [shadow_pad, shadow_pad + 36, shadow_pad + outer_w, shadow_pad + outer_h + 36],
        radius=outer_r,
        fill=(2, 8, 24, 165),
    )
    shadow_1 = shadow_1.filter(ImageFilter.GaussianBlur(radius=46))
    comp = Image.alpha_composite(comp, shadow_1)

    shadow_2 = Image.new("RGBA", (comp_w, comp_h), (0, 0, 0, 0))
    sd2 = ImageDraw.Draw(shadow_2)
    sd2.rounded_rectangle(
        [shadow_pad, shadow_pad + 12, shadow_pad + outer_w, shadow_pad + outer_h + 12],
        radius=outer_r,
        fill=(4, 12, 34, 125),
    )
    shadow_2 = shadow_2.filter(ImageFilter.GaussianBlur(radius=16))
    comp = Image.alpha_composite(comp, shadow_2)

    body = Image.new("RGBA", (outer_w, outer_h), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(body)
    bdraw.rounded_rectangle(
        [0, 0, outer_w - 1, outer_h - 1],
        radius=outer_r,
        fill=(56, 63, 76, 255),
        outline=(128, 146, 174, 170),
        width=2,
    )
    bdraw.rounded_rectangle(
        [rim, rim, rim + inner_w - 1, rim + inner_h - 1],
        radius=inner_r,
        fill=(14, 16, 20, 255),
    )

    s_mask = rounded_mask((screen_w, screen_h), screen_radius)
    body.paste(screen, (rim + bezel, rim + bezel), s_mask)

    bdraw.rounded_rectangle(
        [rim + bezel, rim + bezel, rim + bezel + screen_w - 1, rim + bezel + screen_h - 1],
        radius=screen_radius,
        outline=(255, 255, 255, 24),
        width=2,
    )

    comp.paste(body, (shadow_pad, shadow_pad), body)
    return comp, shadow_pad


def render_iphone_set() -> None:
    out_dir = ROOT_DIR / "iPhone"
    out_dir.mkdir(parents=True, exist_ok=True)
    W, H = 1206, 2622

    for slide, src_path in zip(SLIDES, IPHONE_SOURCES):
        canvas = make_gradient_bg(W, H, slide)
        header_bottom = draw_header(canvas, slide, is_ipad=False)

        screen_w = 906
        screen_h = int(round(screen_w * (2000.0 / 921.0)))
        bezel = 20
        rim = 7
        screen_radius = 104

        mockup, shadow_pad = build_device_mockup(
            src_path,
            screen_w=screen_w,
            screen_h=screen_h,
            screen_radius=screen_radius,
            bezel=bezel,
            rim=rim,
            add_dynamic_island=True,
            crop_ipad_corner_handle=False,
        )

        outer_w = screen_w + (bezel + rim) * 2
        dev_x = (W - outer_w) // 2 - shadow_pad
        dev_y = header_bottom + 70 - shadow_pad
        canvas.alpha_composite(mockup, (dev_x, dev_y))

        final = canvas.convert("RGB")
        out_path = out_dir / slide["filename"]
        final.save(out_path, format="PNG", optimize=True)
        print(f"Saved iPhone: {out_path} ({final.size[0]}x{final.size[1]}, mode={final.mode})")


def render_ipad_set() -> None:
    out_dir = ROOT_DIR / "iPad"
    out_dir.mkdir(parents=True, exist_ok=True)
    W, H = 2064, 2752

    for slide, src_path in zip(SLIDES, IPAD_SOURCES):
        canvas = make_gradient_bg(W, H, slide)
        header_bottom = draw_header(canvas, slide, is_ipad=True)

        screen_w = 1620
        screen_h = int(round(screen_w * (2752.0 / 2064.0)))
        bezel = 34
        rim = 8
        screen_radius = 44

        mockup, shadow_pad = build_device_mockup(
            src_path,
            screen_w=screen_w,
            screen_h=screen_h,
            screen_radius=screen_radius,
            bezel=bezel,
            rim=rim,
            add_dynamic_island=False,
            crop_ipad_corner_handle=True,
        )

        outer_w = screen_w + (bezel + rim) * 2
        dev_x = (W - outer_w) // 2 - shadow_pad
        dev_y = header_bottom + 72 - shadow_pad
        canvas.alpha_composite(mockup, (dev_x, dev_y))

        final = canvas.convert("RGB")
        out_path = out_dir / slide["filename"]
        final.save(out_path, format="PNG", optimize=True)
        print(f"Saved iPad:   {out_path} ({final.size[0]}x{final.size[1]}, mode={final.mode})")


if __name__ == "__main__":
    render_iphone_set()
    render_ipad_set()
