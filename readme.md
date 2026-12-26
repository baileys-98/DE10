# DE-10: Инкрементальная загрузка OLTP → DWH (SCD2)

Стек: PostgreSQL 18, Python 3.11+, PowerShell.

Реализована инкрементальная загрузка из `oltp` (`customers`, `products`, `orders`, `order_items`) в `dwh` (`stg_*`, `dim_*`, `fact_order_items`) по `updated_at` с водяными метками (чтение через `>=`, без перезаписи неизменившихся строк в staging). Для клиентов и товаров поддерживается SCD2 (суррогатные ключи, хэш атрибутов, soft delete). Перенос и 8 проверок качества (`dwh.dq_results`) выполняются в одной транзакции.

## Файлы
* `1setup.sql` — схемы, таблицы, начальные данные и SQL-функции.
* `2demo.sql` — первичная загрузка в DWH.
* `3results.sql` — аналитические запросы, проверка идемпотентности и вывод `dq_results`.
* `simulate_day.py` — симуляция дня (`--day 1..5`).
* `run_demo.ps1` — автоматический прогон всего проекта.
* `requirements.txt`, `.env.example`, `.gitignore` — зависимости и шаблон конфига.

## Запуск
1. Создать пустую БД в PostgreSQL (например, `de10_db`). Убедиться, что `psql` есть в `PATH`.
2. Скопировать `.env.example` в `.env` и заполнить креды к БД.
3. Установить зависимости:
   ```powershell
   python -m venv .venv
   .\.venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   ```
4. Запустить всё сразу:
   ```powershell
   .\run_demo.ps1
   ```
   *(1setup.sql пересоздаёт схемы `oltp` и `dwh` при каждом запуске).*

Для ручного запуска: выполнить `1setup.sql` и `2demo.sql` в pgAdmin, затем для дней 1–5 по очереди гонять `python simulate_day.py --day N` и `SELECT dwh.load_incremental();`, в конце выполнить `3results.sql`.

## Проверка
Результаты смотрим в `3results.sql`: история адресов и цен (SCD2), выручка по старому и текущему городу, тест повторной загрузки (`PASS`, нулевые дельты, водяные метки и staging не меняются) и лог `dwh.dq_results`.

*Примечание: загрузка реализована на водяных метках, без Debezium и Kafka.*