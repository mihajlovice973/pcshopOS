
-- =========================================================
-- pcshopOS: MKТMP — СОЗДАНИЕ ВРЕМЕННЫХ ФАЙЛОВ И КАТАЛОГОВ
-- =========================================================
-- Использование:
--   mktmp [ПАРАМЕТРЫ] [КАТАЛОГ]
--
-- Параметры:
--   -d              Создать каталог вместо файла.
--   -v, --verbose   Всегда выводить созданный путь.
--   -q, --quiet     Не выводить путь.
--   --help          Показать справку.
--   --version       Показать версию.
--
-- Если каталог не указан, используется TMPDIR.
-- Если TMPDIR не задан, используется /tmp.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")
local sh = require("sh")

local VERSION = "1.1.0"

-- =========================================================
-- ЗАГРУЗКА СИСТЕМНЫХ КОМАНД
-- =========================================================

local function loadCommand(name)
  local path = shell.resolve(name, "lua")

  if not path then
    return nil
  end

  local command, reason = loadfile(path)

  if not command then
    return nil, reason
  end

  return command
end

local touch, touchError = loadCommand("touch")
local mkdir, mkdirError = loadCommand("mkdir")

if not touch or not mkdir then
  local reason = not touch
    and ("не найдена команда touch: " .. tostring(touchError))
    or ("не найдена команда mkdir: " .. tostring(mkdirError))

  io.stderr:write("mktmp: ошибка: ", reason, "\n")
  return 1, reason
end

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("mktmp: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  mktmp [ПАРАМЕТРЫ] [КАТАЛОГ]

Назначение:
  Создаёт временный файл со случайным именем.
  Позволяет создавать временные каталоги.

Параметры:
  -d              Создать каталог вместо файла.
  -v, --verbose   Всегда выводить созданный путь.
  -q, --quiet     Не выводить путь.
  --help          Показать эту справку.
  --version       Показать версию команды.

Аргументы:
  КАТАЛОГ         Каталог для создания временного объекта.

Если каталог не указан:
  Используется переменная TMPDIR.
  Если она не задана, используется /tmp.

Примеры:
  mktmp
  mktmp /tmp
  mktmp -d
  mktmp -d /home/user
  mktmp -v
  mktmp -q
]])
end

local function parseBoolean(value)
  return value == true
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

local function pop(...)
  local result

  for _, key in ipairs({...}) do
    if options[key] ~= nil then
      result = options[key]
    end

    options[key] = nil
  end

  return result
end

local directory = parseBoolean(pop("d"))
local verbose = parseBoolean(pop("v", "verbose"))
local quiet = parseBoolean(pop("q", "quiet"))
local help = pop("help", "h")
local version = pop("version")

if help then
  showHelp()
  return 0
end

if version then
  io.write("mktmp для pcshopOS, версия ", VERSION, "\n")
  return 0
end

-- Проверка неизвестных параметров.
local unknownOption = next(options)

if unknownOption then
  writeError("неизвестный параметр: --" .. tostring(unknownOption))
  io.write("Используйте mktmp --help для справки.\n")
  return 1
end

if #args > 1 then
  writeError("указано слишком много аргументов.")
  showHelp()
  return 1
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ РЕЖИМА ВЫВОДА
-- =========================================================

if not verbose and not quiet then
  if io.stdout.tty then
    verbose = true
  end
end

-- Параметр -v имеет приоритет над -q.
if verbose then
  quiet = false
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ КАТАЛОГА
-- =========================================================

local prefix = args[1]

if not prefix then
  prefix = os.getenv("TMPDIR")

  if not prefix or prefix == "" then
    prefix = "/tmp"
  end
end

prefix = shell.resolve(prefix)

if not prefix or not fs.exists(prefix) then
  writeError("каталог не существует: " .. tostring(prefix))
  return 1
end

if not fs.isDirectory(prefix) then
  writeError("указанный путь не является каталогом: " .. prefix)
  return 1
end

-- Проверка доступности записи.
local writable = fs.isReadOnly(prefix)

if writable then
  writeError("каталог доступен только для чтения: " .. prefix)
  return 1
end

-- =========================================================
-- СОЗДАНИЕ ВРЕМЕННОГО ОБЪЕКТА
-- =========================================================

local function createTemporary()
  local attempts = 20

  for _ = 1, attempts do
    local name = os.tmpname()

    if not name or name == "" then
      return nil, "не удалось получить временное имя."
    end

    -- Перенос временного имени в выбранный каталог.
    local filename = fs.concat(prefix, fs.name(name))

    -- Не допускаем перезапись существующих объектов.
    if not fs.exists(filename) then
      local command = directory and mkdir or touch

      local success, result, reason = pcall(
        command,
        filename
      )

      if not success then
        return nil, result
      end

      if sh.internal.command_passed(result) then
        if fs.exists(filename) then
          return filename
        end

        return nil, "команда завершилась успешно, но объект не найден."
      end

      -- Если имя занято из-за гонки, пробуем другое.
      if not fs.exists(filename) then
        return nil, reason or "не удалось создать временный объект."
      end
    end
  end

  return nil, "не удалось подобрать свободное имя после нескольких попыток."
end

local path, reason = createTemporary()

if not path then
  writeError(reason)
  return 1
end

-- =========================================================
-- РЕЗУЛЬТАТ
-- =========================================================

if verbose and not quiet then
  io.write(path, "\n")
end

return path
