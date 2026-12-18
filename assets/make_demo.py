"""Regenerate assets/demo.gif, an illustrative session: the project and the replies are made up.

The meter counts the conversation only, not what Claude Code loads in every session (about 45k where it was measured).
The 7k is what `/handoff open` added in real sessions, measured 2026-12-18. The other figures are examples.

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
    tokens: int
    hold: int
    grows: bool = False  # the reply appears line by line while the meter fills
    typed: bool = True  # False: the previous command is still running


DONE = [
    ("  [x] Send failed webhooks again, with backoff", MUTED),
    ("  [x] Ignore repeated events, by event id", MUTED),
]
LEFT = [
    ("  [ ] Test: the same event sent twice", FG),
    ("  [ ] Test: old failed events are deleted", FG),
]
PASSED = [(text.replace("[ ]", "[x]"), PROMPT) for text, _ in LEFT]
QUESTION = ("  Keep failed events 30 or 90 days? Suggested: 30", AMBER)
# The task itself is a checklist; what handoff prints is a numbered list, as SKILL.md asks.
AGENDA = [
    ("  1. Test: the same event sent twice", FG),
    ("  2. Test: old failed events are deleted", FG),
    ("Waiting on you", AMBER),
    ("  3. Keep failed events 30 or 90 days? Suggested: 30", FG),
]

SCENES = [
    Scene("add retries to our webhooks, with tests", [
        *DONE, *LEFT,
        ("", FG),
        ("Only the tests are left. Before I write them:", FG),
        QUESTION,
    ], "A long task, and the tests are still missing", 500, 4500, grows=True),
    Scene("/handoff save", [
        ("Saved to project memory. Still open:", PROMPT),
        *AGENDA,
        ("", FG),
        ("You can /clear now.", FG),
    ], "Save where the task stands", 500, 4500),
    Scene("/clear", [], "The conversation is gone, the note is not", 0, 2400),
    Scene("/handoff open", [
        ("Nothing moved since the note, so nothing was checked again.", PROMPT),
        *AGENDA,
        ("", FG),
        ("Already done: retries with backoff, repeated events ignored.", MUTED),
    ], "Back at the same point", 7, 5000),
    Scene("30 days, go on", [*DONE, *LEFT], "The same task goes on", 7, 1300),
    Scene("30 days, go on", [*DONE, PASSED[0], LEFT[1]], "The same task goes on", 25, 1300, typed=False),
    Scene("30 days, go on", [
        *DONE, *PASSED,
        ("", FG),
        ("44 passed. The task is done.", FG),
    ], "Same task, finished in a light conversation", 40, 4500, typed=False),
]


def frame(lines: list[Line], caption: str, tokens: int, font: ImageFont.FreeTypeFont) -> Image.Image:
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
    color = AMBER if tokens > METER_MAX // 2 else PROMPT
    meter = int(cell * METER_COLS)
    left, top = width - PAD - meter, body + FOOTER // 2 - 5
    draw.rectangle((left, top, left + meter, top + 10), fill=BG)
    if tokens:
        draw.rectangle((left, top, left + meter * tokens // METER_MAX, top + 10), fill=color)
    label = f"conversation {tokens}k" if tokens else "conversation 0"
    draw.text((left - cell - font.getlength(label), text_y), label, font=font, fill=color)
    return img


def main() -> None:
    font = ImageFont.truetype(FONT, SIZE)
    frames: list[Image.Image] = []
    durations: list[int] = []

    def add(lines: list[Line], caption: str, tokens: int, duration: int) -> None:
        frames.append(frame(lines, caption, tokens, font))
        durations.append(duration)

    caption, tokens = "A new task", 0
    lines: list[Line] = []
    for scene in SCENES:
        if scene.typed:
            for k in range(len(scene.command) + 1):
                add([("> " + scene.command[:k] + "▌", PROMPT)], caption, tokens, 50)
        before, lines = lines, [("> " + scene.command, PROMPT), ("", FG), *scene.reply]
        if scene.tokens != tokens:
            steps, pause = (18, 150) if scene.grows else (10, 50) if scene.typed else (15, 100)
            for k in range(1, steps):
                if scene.typed:
                    before = lines[:2 + len(scene.reply) * k // steps] if scene.grows else lines[:1]
                add(before, scene.caption, tokens + (scene.tokens - tokens) * k // steps, pause)
        caption, tokens = scene.caption, scene.tokens
        add(lines, caption, tokens, scene.hold)
    frames[0].save(OUT, save_all=True, append_images=frames[1:], duration=durations, loop=0, optimize=True, disposal=1)
    print(f"{OUT} - {len(frames)} frames, {sum(durations) / 1e3:.0f} s, {OUT.stat().st_size / 1e3:.0f} kB")


if __name__ == "__main__":
    main()
