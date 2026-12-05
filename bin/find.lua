
-- =========================================================
-- pcshopOS: FIND — ПОИСК ФАЙЛОВ И КАТАЛОГОВ
-- =========================================================
-- Назначение:
--   Рекурсивный поиск объектов файловой системы.
--
-- Использование:
--   find [путь] [параметры]
--
-- Параметры:
--   --name=МАСКА       Поиск по имени.
--   --iname=МАСКА      Поиск без учёта регистра.
--   --type=ТИП         Тип: f — файл, d — каталог, s — ссылка.
--   --max-depth=N      Максимальная глубина поиска.
--   --mindepth=N       Минимальная глубина поиска.
--   --count            Показать количество результатов.
--   --help             Показать справку.
--   --version          Показать версию.
--
-- Маски:
--   * — любое количество символов.
--   ? — один произвольный символ.
--
-- Примеры:
--   find
--   find /home
--   find /home --name=*.lua
--   find /home --iname=README*
--   find /home --type=f
--   find /home --type=d
--
-- =========================================================

local shell = require("shell")
local fs = require("filesystem")
local text = require("text")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
Использование:
  find [путь] [параметры]

Назначение:
  Выполняет рекурсивный поиск файлов и каталогов.

Параметры:
  --name=МАСКА       Поиск по имени с учётом регистра.
  --iname=МАСКА      Поиск без учёта регистра.
  --type=ТИП         Тип объекта:
                       f — обычный файл;
                       d — каталог;
                       s — символическая ссылка.
  --max-depth=N      Максимальная глубина поиска.
  --mindepth=N       Минимальная глубина поиска.
  --count            Показать количество найденных объектов.
  --help             Показать справку.
  --version          Показать версию.

Маски:
  * — любое количество символов.
  ? — один символ.

Примеры:
  find
  find /home
  find /home --name=*.lua
  find /home --iname=readme*
  find /home --type=f
  find /home --type=d
  find / --name=*.cfg --count
  find /home --max-depth=2

Результаты выводятся по одному пути на строку.
]])
end

local function writeError(message)
  io.stderr:write("find: ошибка: ", tostring(message), "\n")
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

local help = options.help
local version = options.version

options.help = nil
options.version = nil

if help then
  showHelp()
  return 0
end

if version then
  io.write("find для pcshopOS, версия ", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if next(options) then
  local key = next(options)

  writeError("неизвестный параметр: " .. tostring(key))
  io.write("Используйте find --help для просмотра справки.\n")

  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ ПАРАМЕТРОВ
-- =========================================================

-- shell.parse возвращает параметры в таблице options.
-- Получаем их до проверки неизвестных параметров.

local argsUnused = args

-- =========================================================
-- ПОВТОРНАЯ ОБРАБОТКА ПАРАМЕТРОВ
-- =========================================================

local args, options = shell.parse(...)

local function pop(...)
  local result

  for i = 1, select("#", ...) do
    local key = select(i, ...)

    if options[key] ~= nil then
      result = options[key]
      options[key] = nil
    end
  end

  return result
end

local namePattern = pop("name")
local insensitivePattern = pop("iname")
local objectType = pop("type")

local maxDepth = pop("max-depth")
local minDepth = pop("mindepth")

local showCount = pop("count")

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ ПОИСКА
-- =========================================================

if namePattern and insensitivePattern then
  writeError("нельзя одновременно использовать --name и --iname.")
  return 1
end

local function parseDepth(value, defaultValue, optionName)
  if value == nil then
    return defaultValue
  end

  local number = tonumber(value)

  if not number or number < 0 or number ~= math.floor(number) then
    writeError(
      optionName .. " должен быть неотрицательным целым числом."
    )

    return nil
  end

  return number
end

maxDepth = parseDepth(maxDepth, math.huge, "--max-depth")

if maxDepth == nil then
  return 1
end

minDepth = parseDepth(minDepth, 0, "--mindepth")

if minDepth == nil then
  return 1
end

if minDepth > maxDepth then
  writeError("--mindepth не может быть больше --max-depth.")
  return 1
end

if objectType ~= nil
  and objectType ~= "f"
  and objectType ~= "d"
  and objectType ~= "s" then

  writeError(
    "неизвестный тип объекта: " .. tostring(objectType)
  )

  io.write("Допустимые типы: f, d, s.\n")

  return 1
end

if next(options) then
  writeError("неизвестный параметр: " .. tostring(next(options)))
  return 1
end

-- =========================================================
-- ПОДГОТОВКА МАСКИ
-- =========================================================

local pattern = namePattern or insensitivePattern
local ignoreCase = insensitivePattern ~= nil

local luaPattern

if pattern then
  if type(pattern) ~= "string" or pattern == "" then
    writeError("маска имени не может быть пустой.")
    return 1
  end

  -- Экранируем специальные символы Lua.
  luaPattern = text.escapeMagic(pattern)

  -- Преобразуем маски файловой системы в шаблон Lua.
  luaPattern = luaPattern:gsub("%%%*", ".*")
  luaPattern = luaPattern:gsub("%%%?", ".")
  
  if ignoreCase then
    luaPattern = luaPattern:lower()
  end
end

-- =========================================================
-- НАЧАЛЬНЫЙ ПУТЬ
-- =========================================================

if #args > 1 then
  writeError("слишком много путей.")
  return 1
end

local startPath = args[1] or "."

local resolvedStart = shell.resolve(startPath)

if not resolvedStart or not fs.exists(resolvedStart) then
  writeError("путь не найден: " .. startPath)
  return 1
end

-- =========================================================
-- СОСТОЯНИЕ ПОИСКА
-- =========================================================

local foundCount = 0
local errorCount = 0

-- Защита от повторного посещения каталогов.
local visited = {}

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ТИПА ОБЪЕКТА
-- =========================================================

local function getObjectType(path)
  if fs.isLink(path) then
    return "s"
  end

  if fs.isDirectory(path) then
    return "d"
  end

  return "f"
end

-- =========================================================
-- ПРОВЕРКА ИМЕНИ
-- =========================================================

local function matchesName(path)
  if not luaPattern then
    return true
  end

  local name = path:match("([^/]+)/?$") or path

  if name == "" then
    return false
  end

  if ignoreCase then
    name = name:lower()
  end

  local success, first, last = pcall(
    string.find,
    name,
    luaPattern
  )

  if not success then
    return false
  end

  return first == 1 and last == #name
end

-- =========================================================
-- ПРОВЕРКА ОБЪЕКТА
-- =========================================================

local function isValid(path, depth)
  if depth < minDepth then
    return false
  end

  if not matchesName(path) then
    return false
  end

  if objectType then
    return getObjectType(path) == objectType
  end

  return true
end

-- =========================================================
-- ВЫВОД РЕЗУЛЬТАТА
-- =========================================================

local function printResult(path)
  io.write(path, "\n")
  foundCount = foundCount + 1
end

-- =========================================================
-- РЕКУРСИВНЫЙ ОБХОД
-- =========================================================

local function visit(path, depth)
  local resolved = shell.resolve(path)

  if not resolved then
    errorCount = errorCount + 1
    writeError("не удалось определить путь: " .. path)
    return
  end

  if not fs.exists(resolved) then
    errorCount = errorCount + 1
    writeError("объект не найден: " .. path)
    return
  end

  if isValid(path, depth) then
    printResult(path)
  end

  -- Не обходим ссылки как каталоги.
  -- Это предотвращает циклические переходы.
  if fs.isLink(resolved) then
    return
  end

  if not fs.isDirectory(resolved) then
    return
  end

  if depth >= maxDepth then
    return
  end

  local listSuccess, iterator, reason = pcall(
    fs.list,
    resolved
  )

  if not listSuccess or not iterator then
    errorCount = errorCount + 1

    writeError(
      "не удалось прочитать каталог '" ..
      path .. "': " .. tostring(reason or iterator)
    )

    return
  end

  -- Получаем канонический путь для защиты от циклов.
  local canonical = fs.canonical(resolved) or resolved

  if visited[canonical] then
    return
  end

  visited[canonical] = true

  while true do
    local success, entry = pcall(iterator)

    if not success then
      errorCount = errorCount + 1
      writeError("ошибка чтения каталога: " .. tostring(entry))
      break
    end

    if entry == nil then
      break
    end

    -- filesystem.list в OpenComputers может возвращать
    -- имена с завершающим символом "/".
    local isDirectoryEntry = entry:sub(-1) == "/"
    local childName = entry:gsub("/+$", "")

    if childName ~= "" and childName ~= "." and childName ~= ".." then
      local childPath =
        path:gsub("/+$", "") .. "/" .. childName

      local childResolved = shell.resolve(childPath)

      if childResolved then
        visit(childPath, depth + 1)
      end
    end

    -- Периодически уступаем процессорное время.
    if computer and false then
      os.sleep(0)
    end
  end
end

-- =========================================================
-- ЗАПУСК ПОИСКА
-- =========================================================

visit(startPath, 0)

-- =========================================================
-- ИТОГОВАЯ ИНФОРМАЦИЯ
-- =========================================================

if showCount then
  io.write("\nНайдено объектов: ", tostring(foundCount), "\n")
end

if errorCount > 0 then
  io.stderr:write(
    "find: количество ошибок: ",
    tostring(errorCount),
    "\n"
  )

  return 1
end

return 0
