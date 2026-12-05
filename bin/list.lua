
-- =========================================================
-- pcshopOS: LIST — ПРОСМОТР СОДЕРЖИМОГО КАТАЛОГА
-- =========================================================
-- Назначение:
--   Выводит список файлов и каталогов без форматирования.
--
-- Особенности:
--   Минимальное потребление оперативной памяти.
--   Подходит для компьютеров с ограниченными ресурсами.
--
-- Использование:
--   list [путь]
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.help or options.h then
  io.write([[
Использование:
  list [путь]

Назначение:
  Выводит содержимое указанного каталога без форматирования.

Аргументы:
  путь          Путь к каталогу (по умолчанию: текущий).

Параметры:
  -h, --help    Показать эту справку.

Особенности:
  Облегчённая команда с низким потреблением памяти.
  Не использует сложное форматирование вывода.

Примеры:
  list
  list /
  list /home
  list ./documents
]])
  return 0
end

-- Команда по умолчанию использует текущий каталог.
if #args == 0 then
  args[1] = "."
end

if #args > 1 then
  io.stderr:write(
    "list: ошибка: слишком много аргументов.\n",
    "Использование: list [путь]\n"
  )
  return 1
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ПУТИ
-- =========================================================

local argument = args[1]
local pathSuccess, path = pcall(shell.resolve, argument)

if not pathSuccess or type(path) ~= "string" then
  io.stderr:write(
    "list: не удалось определить путь '",
    tostring(argument),
    "'.\n"
  )
  return 1
end

-- Получаем физический путь без переходов через ссылки.
local realSuccess, realPath, reason = pcall(fs.realPath, path)

if not realSuccess then
  io.stderr:write(
    "list: ошибка определения пути: ",
    tostring(realPath),
    "\n"
  )
  return 1
end

if not realPath then
  io.stderr:write(
    "list: невозможно получить доступ к '",
    tostring(argument),
    "': ",
    tostring(reason or "путь не существует"),
    "\n"
  )
  return 1
end

-- Проверяем существование физического пути.
local existsSuccess, exists = pcall(fs.exists, realPath)

if not existsSuccess or not exists then
  io.stderr:write(
    "list: невозможно получить доступ к '",
    tostring(argument),
    "': файл или каталог не существует.\n"
  )
  return 1
end

-- Проверяем, что указанный путь является каталогом.
local directorySuccess, isDirectory = pcall(
  fs.isDirectory,
  realPath
)

if not directorySuccess or not isDirectory then
  io.stderr:write(
    "list: '",
    tostring(argument),
    "' не является каталогом.\n"
  )
  return 1
end

-- =========================================================
-- ВЫВОД СОДЕРЖИМОГО КАТАЛОГА
-- =========================================================

local listSuccess, iterator, state, initial = pcall(
  fs.list,
  realPath
)

if not listSuccess then
  io.stderr:write(
    "list: не удалось прочитать каталог: ",
    tostring(iterator),
    "\n"
  )
  return 1
end

if type(iterator) ~= "function" then
  io.stderr:write(
    "list: файловая система вернула некорректный список.\n"
  )
  return 1
end

while true do
  local nextSuccess, item = pcall(iterator, state, initial)
  
  if not nextSuccess then
    io.stderr:write(
      "list: ошибка чтения каталога: ",
      tostring(item),
      "\n"
    )
    return 1
  end

  if item == nil then
    break
  end

  initial = item

  local writeSuccess, writeError = pcall(
    io.write,
    item,
    "\n"
  )

  if not writeSuccess then
    io.stderr:write(
      "list: ошибка вывода: ",
      tostring(writeError),
      "\n"
    )
    return 1
  end
end

return 0
