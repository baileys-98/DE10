#!/usr/bin/env python3
"""Запускает SQL-симуляцию одного рабочего дня для проекта DE-10."""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Смоделировать один рабочий день в OLTP-базе DE-10."
    )
    parser.add_argument(
        "--day",
        type=int,
        required=True,
        choices=range(1, 6),
        metavar="{1,2,3,4,5}",
        help="номер дня демонстрации (от 1 до 5)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    try:
        import psycopg
        from dotenv import load_dotenv
    except ImportError:
        print(
            "Не установлены зависимости проекта. Выполните: "
            "python -m pip install -r requirements.txt",
            file=sys.stderr,
        )
        return 2

    load_dotenv(ROOT / ".env")

    required = ("PGHOST", "PGPORT", "PGDATABASE", "PGUSER")
    missing = [key for key in required if not os.getenv(key)]
    if missing:
        print(
            "Не заданы параметры подключения в .env: " + ", ".join(missing),
            file=sys.stderr,
        )
        return 2

    try:
        with psycopg.connect(
            host=os.environ["PGHOST"],
            port=int(os.environ["PGPORT"]),
            dbname=os.environ["PGDATABASE"],
            user=os.environ["PGUSER"],
            password=os.getenv("PGPASSWORD") or None,
            connect_timeout=10,
        ) as connection:
            with connection.cursor() as cursor:
                cursor.execute("SELECT oltp.simulate_day(%s);", (args.day,))
        print(f"День {args.day}: симуляция успешно выполнена.")
        return 0
    except (psycopg.Error, ValueError) as error:
        print(f"Ошибка симуляции дня {args.day}: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
