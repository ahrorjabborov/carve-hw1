#!/usr/bin/env python3
"""Замер контраста текста к фону по скриншоту.

Критерий приёмки требует не «мы взяли системные цвета, они наверняка хорошие»,
а измерения. Скрипт разбирает PNG сам: PIL в системном python3 нет, а тянуть
зависимость ради одного замера — против правил проекта.

Как считает: в заданном прямоугольнике самый частый цвет объявляется фоном,
а цветом текста — самый далёкий от него по яркости среди достаточно частых
(сглаженные края пикселей лежат между ними и в расчёт не идут).

    python3 fixtures/contrast.py evidence/dark-list-100.png 80,560,860,660
"""

import struct
import sys
import zlib
from collections import Counter

PAETH = lambda a, b, c: (  # noqa: E731 - предсказатель из спецификации PNG
    a if abs(b - c) <= abs(a - c) and abs(b - c) <= abs(a + b - 2 * c) else
    b if abs(a - c) <= abs(a + b - 2 * c) else c
)


def decode_png(path: str):
    with open(path, "rb") as handle:
        data = handle.read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "это не PNG"

    offset, idat, header = 8, bytearray(), None
    while offset < len(data):
        (length,) = struct.unpack(">I", data[offset:offset + 4])
        kind = data[offset + 4:offset + 8]
        body = data[offset + 8:offset + 8 + length]
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
        offset += 12 + length

    width, height, depth, color_type, _, _, interlace = header
    assert depth == 8 and interlace == 0, "поддерживается только 8 бит без чересстрочности"
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[color_type]

    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    out, previous = [], bytearray(stride)
    position = 0
    for _ in range(height):
        filter_type = raw[position]
        position += 1
        line = bytearray(raw[position:position + stride])
        position += stride
        for i in range(stride):
            left = line[i - channels] if i >= channels else 0
            up = previous[i]
            upleft = previous[i - channels] if i >= channels else 0
            if filter_type == 1:
                line[i] = (line[i] + left) & 0xFF
            elif filter_type == 2:
                line[i] = (line[i] + up) & 0xFF
            elif filter_type == 3:
                line[i] = (line[i] + (left + up) // 2) & 0xFF
            elif filter_type == 4:
                line[i] = (line[i] + PAETH(left, up, upleft)) & 0xFF
        out.append(bytes(line))
        previous = line
    return width, height, channels, out


def luminance(color) -> float:
    def channel(value: int) -> float:
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    red, green, blue = color
    return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)


def contrast(first, second) -> float:
    light, dark = sorted((luminance(first), luminance(second)), reverse=True)
    return (light + 0.05) / (dark + 0.05)


def main() -> None:
    if len(sys.argv) != 3:
        print(__doc__)
        raise SystemExit(1)
    path = sys.argv[1]
    x0, y0, x1, y1 = (int(v) for v in sys.argv[2].split(","))

    width, height, channels, rows = decode_png(path)
    counter = Counter()
    for y in range(max(0, y0), min(height, y1)):
        row = rows[y]
        for x in range(max(0, x0), min(width, x1)):
            base = x * channels
            counter[(row[base], row[base + 1], row[base + 2])] += 1

    total = sum(counter.values())
    background, background_count = counter.most_common(1)[0]
    threshold = total * 0.005
    candidates = [c for c, n in counter.items() if n >= threshold]
    text = max(candidates, key=lambda c: abs(luminance(c) - luminance(background)))

    print(f"файл:   {path}  область {x0},{y0}–{x1},{y1}  ({total} пикселей)")
    print(f"фон:    rgb{background}  ({background_count * 100 // total} % области)")
    print(f"текст:  rgb{text}")
    print(f"контраст: {contrast(background, text):.2f}:1  (порог 4,5:1)")


if __name__ == "__main__":
    main()
