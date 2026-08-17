#!/usr/bin/env python3
"""Генератор индекса sessions.json.

Нужен для двух вещей, которые иначе не проверить:
  * критерий приёмки «индекс на 100 записей, сгенерированный скриптом» — список должен
    открываться и скроллиться без рывков;
  * снимки экрана списка и карточки с непустыми числами. На симуляторе высота не приходит,
    поэтому настоящая запись даёт четыре нуля, и вёрстку длинных чисел на ней не увидеть.

Записи синтетические. Это НЕ доказательство расчёта — расчёт доказывают юнит-тесты.

    python3 fixtures/make-index.py 100 /путь/к/Documents/sessions.json
"""

import json
import sys
from datetime import datetime, timedelta, timezone

ZONE = timezone(timedelta(hours=1))  # Альпы зимой
NOTES = ["", "", "лёд на выкате", "", "первый день сезона", "", "ветер сверху", ""]


def make(index: int) -> dict:
    started = datetime(2026, 2, 3, 9, 12, 44, tzinfo=ZONE) - timedelta(days=index)
    duration = 14400 + (index % 7) * 1800
    ended = started + timedelta(seconds=duration)
    descent_distance = 18000 + (index % 11) * 1200
    descent = 7000 + (index % 9) * 400
    descent_time = descent_distance / (8.0 + (index % 5) * 0.4)
    return {
        "id": started.astimezone(timezone.utc).strftime("%Y-%m-%dT%H-%M-%SZ") + f"-{index:04x}",
        "startedAt": started.isoformat(),
        "endedAt": ended.isoformat(),
        "durationSec": duration,
        "descentDistanceM": descent_distance,
        "descentM": descent,
        "maxSpeedMps": 19.5 + (index % 13) * 0.7,
        "avgSpeedMps": descent_distance / descent_time,
        "note": NOTES[index % len(NOTES)],
    }


def main() -> None:
    if len(sys.argv) != 3:
        print(__doc__)
        raise SystemExit(1)
    count, target = int(sys.argv[1]), sys.argv[2]
    records = [make(i) for i in range(count)]
    with open(target, "w", encoding="utf-8") as handle:
        json.dump(records, handle, ensure_ascii=False)
    print(f"записано {count} записей в {target}")


if __name__ == "__main__":
    main()
