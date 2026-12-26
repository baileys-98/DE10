$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

function Import-ProjectEnv {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Не найден файл .env. Скопируйте .env.example в .env и заполните параметры подключения."
    }

    foreach ($rawLine in Get-Content -LiteralPath $Path) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^([^=]+)=(.*)$') { continue }

        $name = $Matches[1].Trim()
        $value = $Matches[2].Trim()
        if (($value.StartsWith('"') -and $value.EndsWith('"')) -or
            ($value.StartsWith("'") -and $value.EndsWith("'"))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        [Environment]::SetEnvironmentVariable($name, $value, 'Process')
    }
}

function Invoke-PsqlFile {
    param([string]$FileName)
    $fullPath = Join-Path $ProjectRoot $FileName
    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "Не найден SQL-файл: $FileName"
    }

    Write-Host "`n>>> Выполняется $FileName" -ForegroundColor Cyan
    & $script:PsqlPath -X -v ON_ERROR_STOP=1 `
        --host $env:PGHOST --port $env:PGPORT `
        --username $env:PGUSER --dbname $env:PGDATABASE `
        --file $fullPath
    if ($LASTEXITCODE -ne 0) {
        throw "Ошибка выполнения $FileName (код $LASTEXITCODE). Дальнейший запуск остановлен."
    }
}

function Invoke-PsqlCommand {
    param([string]$Command)
    & $script:PsqlPath -X -v ON_ERROR_STOP=1 `
        --host $env:PGHOST --port $env:PGPORT `
        --username $env:PGUSER --dbname $env:PGDATABASE `
        --command $Command
    if ($LASTEXITCODE -ne 0) {
        throw "Ошибка выполнения SQL-команды (код $LASTEXITCODE)."
    }
}

Import-ProjectEnv (Join-Path $ProjectRoot '.env')

$required = @('PGHOST', 'PGPORT', 'PGDATABASE', 'PGUSER')
foreach ($key in $required) {
    if (-not [Environment]::GetEnvironmentVariable($key, 'Process')) {
        throw "В .env не задан параметр $key."
    }
}

$psqlCommand = Get-Command psql -ErrorAction SilentlyContinue
if (-not $psqlCommand) {
    throw "Команда psql не найдена. Добавьте папку PostgreSQL\bin в PATH или откройте PowerShell из настроенной среды PostgreSQL."
}
$script:PsqlPath = $psqlCommand.Source

$pythonCommand = Get-Command python -ErrorAction SilentlyContinue
if (-not $pythonCommand) {
    throw "Python не найден. Установите Python 3.11 или новее и добавьте его в PATH."
}

$script:PythonPath = $pythonCommand.Source
Write-Host 'Проверка версии Python и зависимостей...' -ForegroundColor Cyan
& $script:PythonPath -c 'import sys, psycopg, dotenv; assert sys.version_info >= (3, 11), "Требуется Python 3.11+"'
if ($LASTEXITCODE -ne 0) {
    throw "Не установлены зависимости. Выполните: python -m pip install -r requirements.txt"
}

Write-Host "`nВНИМАНИЕ: 1setup.sql удалит и заново создаст схемы oltp и dwh в выбранной базе." -ForegroundColor Yellow
Write-Host "База данных: $env:PGDATABASE"

# 1. Создание OLTP и DWH, триггеров, исходных данных и функций.
Invoke-PsqlFile '1setup.sql'

# 2. Первичная загрузка из OLTP в DWH.
Invoke-PsqlFile '2demo.sql'

# 3. Пять последовательных рабочих дней: Python-симуляция -> ETL -> DQ.
for ($day = 1; $day -le 5; $day++) {
    Write-Host "`n========== ДЕНЬ $day ИЗ 5 ==========" -ForegroundColor Green
    & $script:PythonPath (Join-Path $ProjectRoot 'simulate_day.py') --day $day
    if ($LASTEXITCODE -ne 0) {
        throw "Симуляция дня $day завершилась ошибкой."
    }

    Invoke-PsqlCommand 'SELECT dwh.load_incremental();'
    Invoke-PsqlCommand @'
SELECT dq_id, checked_at, check_name, status, details
FROM dwh.dq_results
ORDER BY dq_id DESC
LIMIT 8;
'@
}

# 4. Итоговые аналитические запросы и проверка идемпотентности.
Invoke-PsqlFile '3results.sql'

Write-Host "`nГотово. Проверьте результаты DQ: в столбце status должны быть PASS." -ForegroundColor Green
