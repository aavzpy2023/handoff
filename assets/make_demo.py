"""Regenerate assets/demo.gif, an illustrative session: the project and the replies are made up.

Usage: uv run --with pillow python assets/make_demo.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parent / "demo.gif"
FONT = "/usr/share/fonts/noto/NotoSansMono-Regular.ttf"
COLS, ROWS, SIZE, PAD = 88, 12, 15, 16
BG, FG, PROMPT = (24, 26, 33), (220, 223, 228), (120, 200, 140)
AMBER, MUTED = (229, 180, 95), (140, 146, 158)

SCENES = [
    ("/handoff", [
        ("Checked git, tmux and the files named today. Saved to project memory.", MUTED),
        ("", FG),
        ("Still open", PROMPT),
        ("  1. Retry failed webhooks: the code is in, the test for duplicates is not", FG),
        ("  2. Load test running in tmux session `load`, log in logs/load.txt", FG),
        ("Waiting on you", AMBER),
        ("  3. Keep failed events 30 or 90 days? I suggest 30: it covers the refund window", FG),
        ("", FG),
        ("You can /clear now.", MUTED),
    ]),
    ("/clear", []),
    ("/handoff open", [
        ("Saved 14 h ago. One commit since then, so only item 1 was checked again.", MUTED),
        ("", FG),
        ("  1. Test for duplicate webhooks, in tests/test_webhooks.py", FG),
        ("  2. The load test has finished: read logs/load.txt", FG),
        ("Waiting on you", AMBER),
        ("  3. Keep failed events 30 or 90 days? Suggested: 30", FG),
        ("", FG),
        ("Already settled: retries use the provider's event id. Not reopening it.", MUTED),
    ]),
]


def frame(lines: list[tuple[str, tuple[int, int, int]]], font: ImageFont.FreeTypeFont) -> Image.Image:
    size = (PAD * 2 + int(font.getlength("M") * COLS), PAD * 2 + ROWS * (SIZE + 6))
    img = Image.new("RGB", size, BG)
    draw = ImageDraw.Draw(img)
    for row, (text, fill) in enumerate(lines[-ROWS:]):
        draw.text((PAD, PAD + row * (SIZE + 6)), text, font=font, fill=fill)
    return img


def main() -> None:
    font = ImageFont.truetype(FONT, SIZE)
    frames: list[Image.Image] = []
    durations: list[int] = []
    for command, reply in SCENES:
        for k in range(len(command) + 1):
            frames.append(frame([("> " + command[:k] + "▌", PROMPT)], font))
            durations.append(70)
        frames.append(frame([("> " + command, PROMPT), ("", FG), *reply], font))
        durations.append(6500 if reply else 900)
    frames[0].save(OUT, save_all=True, append_images=frames[1:], duration=durations, loop=0, optimize=True, disposal=2)
    print(f"{OUT} - {len(frames)} frames, {OUT.stat().st_size / 1e3:.0f} kB")


if __name__ == "__main__":
    main()
