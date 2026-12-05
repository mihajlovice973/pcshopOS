
-- =========================================================
-- pcshopOS: DU — ИСПОЛЬЗОВАНИЕ ДИСКОВОГО ПРОСТРАНСТВА
-- =========================================================
-- Назначение:
--   Подсчёт размера файлов и каталогов.
--
-- Использование:
--   du [параметры] [файлы или каталоги...]
--
-- Параметры:
--   -h, --human-readable  Человекочитаемый формат.
--   -s, --summarize       Только общий размер каждого пути.
--   -a, --all             Показывать размеры всех файлов.
--   -c, --total           Дополнительно показывать общий итог.
--       --si              Использовать единицы по 1000.
--       --help            Показать справку.
--       --version         Показать версию.
--
-- =========================================================

local shell = require("shell")
local fs = require("filesystem")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  du [ПАРАМЕТРЫ] [ФАЙЛЫ ИЛИ КАТАЛОГИ...]

Назначение:
  Показывает объём дискового пространства, занимаемый объектами.

Параметры:
  -h, --human-readable  Человекочитаемый формат (КиБ, МиБ, ГиБ).
  -s, --summarize       Показывать только итог для каждого пути.
  -a, --all             Показывать размеры всех файлов.
  -c, --total           Дополнительно показывать общий итог.
      --si              Использовать единицы по 1000 вместо 1024.
      --help            Показать эту справку.
      --version         Показать версию.

Примеры:
  du
  du /home
  du -h /home
  du -sh /home
  du -ah /home
  du -ch /home /mnt
  du --si -h /

По умолчанию:
  Если путь не указан, используется текущий каталог.

Примечание:
  Символические ссылки не обходятся рекурсивно.
]]

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("du: ", tostring(message), "\n")
end

local function showHelp()
  io.write(HELP)
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if not args or not options then
  writeError("не удалось разобрать параметры.")
  return 1
end

if options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("du для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local function takeOption(shortName, longName)
  local enabled = options[shortName] or options[longName]

  options[shortName] = nil
  options[longName] = nil

  return enabled
end

local humanReadable = takeOption("h", "human-readable")
local summarize = takeOption("s", "summarize")
local showAll = takeOption("a", "all")
local showTotal = takeOption("c", "total")

local si = options.si
options.si = nil

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: --" .. tostring(key))
  end

  io.stderr:write("Используйте du --help для справки.\n")
  return 1
end

if #args == 0 then
  args[1] = "."
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ РАЗМЕРА
-- =========================================================

local function formatSize(size)
  size = tonumber(size) or 0

  if not humanReadable then
    return tostring(math.floor(size))
  end

  local base = si and 1000 or 1024

  local units

  if si then
    units = {"Б", "кБ", "МБ", "ГБ", "ТБ"}
  else
    units = {"Б", "КиБ", "МиБ", "ГиБ", "ТиБ"}
  end

  local unit = 1

  while size >= base and unit < #units do
    size = size / base
    unit = unit + 1
  end

  if unit == 1 then
    return string.format("%.0f%s", size, units[unit])
  end

  return string.format("%.1f%s", size, units[unit])
end

-- =========================================================
-- ВЫВОД РЕЗУЛЬТАТА
-- =========================================================

local function printSize(size, path)
  io.write(
    string.format("%-12s %s\n", formatSize(size), path)
  )
end

-- =========================================================
-- ПОЛУЧЕНИЕ РАЗМЕРА ФАЙЛА
-- =========================================================

local function getFileSize(path)
  local success, size = pcall(fs.size, path)

  if not success or type(size) ~= "number" then
    writeError("не удалось определить размер: " .. path)
    return 0, false
  end

  return size, true
end

-- =========================================================
-- РЕКУРСИВНЫЙ ПОДСЧЁТ
-- =========================================================

local function calculateDirectory(path, depth, visited)
  local total = 0
  local hasError = false

  local resolved = shell.resolve(path)

  if not resolved or not fs.exists(resolved) then
    writeError("объект не найден: " .. path)
    return 0, true
  end

  if fs.isLink(resolved) then
    return 0, false
  end

  if not fs.isDirectory(resolved) then
    local size, success = getFileSize(resolved)
    return size, not success
  end

  -- Проверка повторного посещения каталога.
  local canonical = fs.canonical(resolved) or resolved

  if visited[canonical] then
    return 0, false
  end

  visited[canonical] = true

  local listSuccess, iterator, reason = pcall(fs.list, resolved)

  if not listSuccess or not iterator then
    writeError(
      "не удалось прочитать каталог '" ..
      path .. "': " .. tostring(reason or iterator)
    )

    return 0, true
  end

  while true do
    local success, entry = pcall(iterator)

    if not success then
      writeError(
        "ошибка чтения каталога '" ..
        path .. "': " .. tostring(entry)
      )

      hasError = true
      break
    end

    if entry == nil then
      break
    end

    local childName = entry:gsub("/+$", "")

    if childName ~= "" and childName ~= "." and childName ~= ".." then
      local childPath = path:gsub("/+$", "") .. "/" .. childName
      local childResolved = shell.resolve(childPath)

      if childResolved and fs.exists(childResolved) then
        if fs.isLink(childResolved) then
          -- Ссылки не обходятся и не учитываются.
        elseif fs.isDirectory(childResolved) then
          local childTotal, childError = calculateDirectory(
            childPath,
            depth + 1,
            visited
          )

          total = total + childTotal
          hasError = hasError or childError

          if not summarize then
            printSize(childTotal, childPath)
          end
        else
          local size, sizeSuccess = getFileSize(childResolved)

          total = total + size
          hasError = hasError or not sizeSuccess

          if showAll and not summarize then
            printSize(size, childPath)
          end
        end
      else
        writeError("объект недоступен: " .. childPath)
        hasError = true
      end
    end
  end

  return total, hasError
end

-- =========================================================
-- ОБРАБОТКА ПУТЕЙ
-- =========================================================

local grandTotal = 0
local overallError = false

for _, argument in ipairs(args) do
  local path = shell.resolve(argument)

  if not path or not fs.exists(path) then
    writeError(
      "не удалось получить доступ к '" ..
      tostring(argument) .. "': объект не найден."
    )

    overallError = true
  elseif fs.isLink(path) then
    printSize(0, argument)
  elseif fs.isDirectory(path) then
    local total, hasError = calculateDirectory(
      argument,
      0,
      {}
    )

    grandTotal = grandTotal + total
    overallError = overallError or hasError

    if summarize then
      printSize(total, argument)
    else
      printSize(total, argument)
    end
  else
    local size, success = getFileSize(path)

    printSize(size, argument)

    grandTotal = grandTotal + size
    overallError = overallError or not success
  end
end

-- =========================================================
-- ОБЩИЙ ИТОГ
-- =========================================================

if showTotal then
  io.write("--------------------------------\n")
  printSize(grandTotal, "Итого")
end

if overallError then
  return 1
end

return 0
