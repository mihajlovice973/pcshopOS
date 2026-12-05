
-- =========================================================
-- pcshopOS: SOURCE — ЗАГРУЗКА КОМАНД ИЗ ФАЙЛА
-- =========================================================
-- Назначение:
--   Выполнение команд из файла в текущей среде оболочки.
--
-- Использование:
--   source ФАЙЛ
--   source -q ФАЙЛ
--
-- Параметры:
--   -q             Не показывать ошибку открытия файла.
--   -h, --help     Показать справку.
--   -V, --version  Показать версию.
--
-- Особенности:
--   Изменения переменных окружения и псевдонимов
--   передаются текущей оболочке.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local shell = require("shell")
local process = require("process")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.h or options.help then
  io.write([[
Использование: source [ПАРАМЕТРЫ] ФАЙЛ

Назначение:
  Выполняет команды из указанного файла
  в среде текущей оболочки pcshopOS.

Параметры:
  -q             Скрыть ошибку открытия файла.
  -h, --help     Показать эту справку.
  -V, --version  Показать версию.

Примеры:
  source /etc/profile
  source ~/.profile
  source config.sh
  source -q optional.conf

Особенности:
  Переменные окружения и псевдонимы команд
  передаются текущей оболочке.

Примечание:
  Команды выполняются построчно.
]])
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("source — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if #args ~= 1 then
  io.stderr:write(
    "source: необходимо указать один файл\n"
  )

  io.write("Использование: source ФАЙЛ\n")

  return 1
end

-- =========================================================
-- РАЗРЕШЕНИЕ ПУТИ
-- =========================================================

local pathSuccess, path = pcall(
  shell.resolve,
  args[1]
)

if not pathSuccess or not path then
  if not options.q then
    io.stderr:write(
      "source: не удалось определить путь к файлу: ",
      tostring(path),
      "\n"
    )
  end

  return 1
end

-- =========================================================
-- ОТКРЫТИЕ ФАЙЛА
-- =========================================================

local file, openReason = io.open(path, "r")

if not file then
  if not options.q then
    io.stderr:write(
      "source: не удалось открыть файл ",
      string.format("%q", args[1]),
      ": ",
      tostring(openReason or "неизвестная ошибка"),
      "\n"
    )
  end

  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ ТЕКУЩЕЙ СРЕДЫ ОБОЛОЧКИ
-- =========================================================

local infoSuccess, currentInfo = pcall(
  process.info
)

if not infoSuccess
  or type(currentInfo) ~= "table"
  or type(currentInfo.data) ~= "table" then

  file:close()

  io.stderr:write(
    "source: не удалось получить данные текущего процесса\n"
  )

  return 1
end

local currentData = currentInfo.data

-- =========================================================
-- ПОЛУЧЕНИЕ ПУТИ К ОБОЛОЧКЕ
-- =========================================================

local shellPath = os.getenv("SHELL")

if type(shellPath) ~= "string" or shellPath == "" then

  file:close()

  io.stderr:write(
    "source: переменная окружения SHELL не задана\n"
  )

  return 1
end

-- =========================================================
-- ПРОВЕРКА ПОДСИСТЕМЫ ПРОЦЕССОВ
-- =========================================================

if type(process.load) ~= "function"
  or type(process.internal) ~= "table"
  or type(process.internal.continue) ~= "function"
  or type(process.list) ~= "table" then

  file:close()

  io.stderr:write(
    "source: подсистема процессов недоступна или несовместима\n"
  )

  return 1
end

-- =========================================================
-- ВЫПОЛНЕНИЕ КОМАНД ИЗ ФАЙЛА
-- =========================================================

local executed = 0
local failed = false

for line in file:lines() do

  -- Получаем актуальные данные оболочки.
  -- Это необходимо для сохранения изменений,
  -- выполненных предыдущими строками.
  local currentSuccess, current = pcall(
    process.info
  )

  if not currentSuccess
    or type(current) ~= "table"
    or type(current.data) ~= "table" then

    io.stderr:write(
      "source: не удалось получить состояние оболочки\n"
    )

    failed = true
    break
  end

  currentData = current.data

  -- Создаём процесс оболочки.
  local loadSuccess, sourceProc = pcall(
    process.load,
    shellPath
  )

  if not loadSuccess or not sourceProc then

    io.stderr:write(
      "source: не удалось создать процесс оболочки: ",
      tostring(sourceProc),
      "\n"
    )

    failed = true
    break
  end

  -- Получаем данные нового процесса.
  local sourceData = process.list[sourceProc]

  if type(sourceData) ~= "table"
    or type(sourceData.data) ~= "table" then

    io.stderr:write(
      "source: не удалось получить данные нового процесса\n"
    )

    failed = true
    break
  end

  sourceData = sourceData.data

  -- =======================================================
  -- ПЕРЕДАЧА ДАННЫХ ТЕКУЩЕЙ ОБОЛОЧКИ
  -- =======================================================

  -- Сохраняем псевдонимы команд.
  sourceData.aliases = currentData.aliases

  -- Сохраняем переменные окружения.
  sourceData.vars = currentData.vars

  -- =======================================================
  -- ВЫПОЛНЕНИЕ СТРОКИ
  -- =======================================================

  -- Используем оригинальный механизм OpenOS.
  -- Не заменять на dofile() или loadfile():
  -- это изменит поведение среды оболочки.
  process.internal.continue(
    sourceProc,
    _ENV,
    line
  )

  executed = executed + 1
end

-- =========================================================
-- ЗАКРЫТИЕ ФАЙЛА
-- =========================================================

local closeSuccess, closeResult = pcall(
  file.close,
  file
)

if not closeSuccess or closeResult == nil then
  io.stderr:write(
    "source: ошибка закрытия файла\n"
  )

  failed = true
end

-- =========================================================
-- ИТОГОВАЯ ИНФОРМАЦИЯ
-- =========================================================

if failed then
  return 1
end

io.write(
  "Загрузка завершена. Обработано строк: ",
  tostring(executed),
  "\n"
)

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
