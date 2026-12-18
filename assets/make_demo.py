"""Regenerate assets/demo.gif, an illustrative session: the project and the replies are made up.

The 45k and 50k of the context meter are typical of real sessions, measured 2026-12-18: a fresh session and one
that has just run `/handoff open`. The 500k is an example of a long one.

Usage: uv run --with pillow python assets/make_demo.py
"""
from pathlib import Path
from typing import NamedTuple

from PIL import Image, ImageDraw, ImageFont

Color = tuple[int, int, int]
Line = tuple[str, Color]

OUT = Path(__file__).resolve().parent / "demo.gif"
FONT = "/usr/share/fonts/noto/NotoSansMono-Regular.ttf"
COLS, ROWS, SIZE, PAD = 88, 10, 15, 16
LEADING = SIZE + 6
FOOTER = 44
METER_COLS, METER_MAX = 20, 500
BG, FG, PROMPT = (24, 26, 33), (220, 223, 228), (120, 200, 140)
AMBER, MUTED, FOOTER_BG = (229, 180, 95), (140, 146, 158), (36, 39, 49)


class Scene(NamedTuple):
    command: str
    reply: list[Line]
    caption: str
    context: int
    hold: int


LONG, FRESH, OPENED = 500, 45, 50

SCENES = [
    Scene("run the webhook tests again", [
        ("41 passed, 1 failed: test_duplicate_event", FG),
        ("", FG),
        ("The handler ignores repeats now. The test is wrong: it sends two different ids.", FG),
    ], "Halfway through a task, rereading it all each time", LONG, 4500),
    Scene("/handoff", [
        ("Checked git, tmux and the files named today. Saved to project memory.", MUTED),
        ("", FG),
        ("Half done", PROMPT),
        ("  Duplicate webhooks: the handler is fixed, test_duplicate_event is not", FG),
        ("  Next: send the same event id twice, then `make test`", FG),
        ("", FG),
        ("You can /clear now.", MUTED),
    ], "Save where the task stands", LONG, 5000),
    Scene("/clear", [], "Same task, fresh context", FRESH, 2600),
    Scene("/handoff open", [
        ("Nothing moved since the note, so nothing was checked again.", MUTED),
        ("", FG),
        ("Half done", PROMPT),
        ("  Next: in test_duplicate_event, send the same event id twice", FG),
        ("", FG),
        ("Already settled: the key is the provider's event id, not the timestamp.", MUTED),
    ], "Back at the same point", OPENED, 5000),
    Scene("go on", [
        ("Edited tests/test_webhooks.py", MUTED),
        ("", FG),
        ("42 passed.", PROMPT),
    ], "The task goes on, at a tenth of the context", OPENED, 4000),
]


def frame(lines: list[Line], caption: str, context: int, font: ImageFont.FreeTypeFont) -> Image.Image:
    cell = font.getlength("M")
    width = PAD * 2 + int(cell * COLS)
    body = PAD * 2 + ROWS * LEADING
    img = Image.new("RGB", (width, body + FOOTER), BG)
    draw = ImageDraw.Draw(img)
    for row, (text, fill) in enumerate(lines[-ROWS:]):
        draw.text((PAD, PAD + row * LEADING), text, font=font, fill=fill)

    draw.rectangle((0, body, width, body + FOOTER), fill=FOOTER_BG)
    text_y = body + (FOOTER - LEADING) // 2
    draw.text((PAD, text_y), caption, font=font, fill=FG)
    color = AMBER if context > METER_MAX // 2 else PROMPT
    meter = int(cell * METER_COLS)
    left, top = width - PAD - meter, body + FOOTER // 2 - 5
    draw.rectangle((left, top, left + meter, top + 10), fill=BG)
    draw.rectangle((left, top, left + meter * context // METER_MAX, top + 10), fill=color)
    label = f"context {context}k"
    draw.text((left - cell - font.getlength(label), text_y), label, font=font, fill=color)
    return img


def main() -> None:
    font = ImageFont.truetype(FONT, SIZE)
    frames: list[Image.Image] = []
    durations: list[int] = []

    def add(lines: list[Line], caption: str, context: int, duration: int) -> None:
        frames.append(frame(lines, caption, context, font))
        durations.append(duration)

    caption, context = SCENES[0].caption, SCENES[0].context
    for scene in SCENES:
        for k in range(len(scene.command) + 1):
            add([("> " + scene.command[:k] + "▌", PROMPT)], caption, context, 60)
        lines = [("> " + scene.command, PROMPT), ("", FG), *scene.reply]
        if scene.context < context:
            steps = 12
            for k in range(1, steps):
                add(lines, scene.caption, context - (context - scene.context) * k // steps, 50)
        caption, context = scene.caption, scene.context
        add(lines, caption, context, scene.hold)
    frames[0].save(OUT, save_all=True, append_images=frames[1:], duration=durations, loop=0, optimize=True, disposal=1)
    print(f"{OUT} - {len(frames)} frames, {sum(durations) / 1e3:.0f} s, {OUT.stat().st_size / 1e3:.0f} kB")


if __name__ == "__main__":
    main()
