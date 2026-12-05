
-- =========================================================
-- pcshopOS: ALIAS — УПРАВЛЕНИЕ ПСЕВДОНИМАМИ
-- =========================================================
-- Назначение:
--   Создание, просмотр и управление псевдонимами команд.
--
-- Использование:
--   alias
--   alias ИМЯ
--   alias ИМЯ=КОМАНДА
--
-- =========================================================

local shell = require("shell")

local VERSION = "1.1.0"
local ERROR_PREFIX = "alias:"

local exitCode = 0

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  alias
  alias ИМЯ
  alias ИМЯ=КОМАНДА
  alias ИМЯ1=КОМАНДА1 ИМЯ2=КОМАНДА2

Назначение:
  Управление псевдонимами командной оболочки.

Команды:
  alias                  Показать все псевдонимы.
  alias ИМЯ              Показать определённый псевдоним.
  alias ИМЯ=КОМАНДА      Создать или изменить псевдоним.

Параметры:
  --help                 Показать эту справку.
  --version              Показать версию.

Примеры:
  alias
  alias ll='ls -l'
  alias home='cd /home'
  alias ll
]]

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(ERROR_PREFIX, " ", tostring(message), "\n")
  exitCode = 1
end

-- Проверка имени псевдонима.
local function validAliasName(name)
  if type(name) ~= "string" or name == "" then
    return false
  end

  -- Запрещаем символы, способные нарушить синтаксис оболочки.
  return name:find("[/%$`=|&;%(%)<> \t\r\n]") == nil
end

-- Безопасное отображение значения псевдонима.
local function printAlias(name, value)
  io.write("alias ", name, "='", tostring(value), "'\n")
end

-- =========================================================
-- СОЗДАНИЕ ПСЕВДОНИМА
-- =========================================================

local function setAlias(name, value)
  if not validAliasName(name) then
    writeError("'" .. tostring(name) .. "': недопустимое имя псевдонима.")
    return
  end

  if value == nil or value == "" then
    writeError("'" .. name .. "': не указана команда.")
    return
  end

  local success, reason = pcall(shell.setAlias, name, value)

  if not success then
    writeError("'" .. name .. "': не удалось создать псевдоним: " ..
      tostring(reason))
  end
end

-- =========================================================
-- ПРОСМОТР ПСЕВДОНИМА
-- =========================================================

local function showAlias(name)
  if not validAliasName(name) then
    writeError("'" .. tostring(name) .. "': недопустимое имя псевдонима.")
    return
  end

  local success, value = pcall(shell.getAlias, name)

  if not success then
    writeError("'" .. name .. "': ошибка получения псевдонима: " ..
      tostring(value))
    return
  end

  if value == nil then
    writeError("'" .. name .. "': псевдоним не найден.")
    return
  end

  printAlias(name, value)
end

-- =========================================================
-- РАЗБОР ПАРЫ ИМЯ=ЗНАЧЕНИЕ
-- =========================================================

local function splitPair(argument)
  local position = argument:find("=", 1, true)

  if not position or position == 1 then
    return argument, nil
  end

  local name = argument:sub(1, position - 1)
  local value = argument:sub(position + 1)

  return name, value
end

local function handlePair(argument)
  local name, value = splitPair(argument)

  if value ~= nil then
    setAlias(name, value)
  else
    showAlias(name)
  end
end

-- =========================================================
-- РАЗБОР ПАРАМЕТРОВ
-- =========================================================

local args, options, reason = shell.parse(...)

if not args then
  writeError(reason or "не удалось разобрать параметры.")
  return 1
end

options = options or {}

if options.help then
  io.write(HELP)
  return 0
end

if options.version then
  io.write("alias для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте alias --help для справки.\n")
  return 1
end

-- =========================================================
-- ВЫПОЛНЕНИЕ
-- =========================================================

if #args == 0 then
  -- Показать все псевдонимы.
  local success, iterator = pcall(shell.aliases)

  if not success then
    writeError("не удалось получить список псевдонимов: " ..
      tostring(iterator))
    return 1
  end

  if type(iterator) ~= "function" then
    writeError("оболочка вернула некорректный список псевдонимов.")
    return 1
  end

  local aliases = {}

  local readOk, readReason = pcall(function()
    for name, value in iterator do
      aliases[#aliases + 1] = {
        name = tostring(name),
        value = tostring(value)
      }
    end
  end)

  if not readOk then
    writeError("ошибка чтения списка псевдонимов: " ..
      tostring(readReason))
    return 1
  end

  table.sort(aliases, function(a, b)
    return a.name < b.name
  end)

  for i = 1, #aliases do
    printAlias(aliases[i].name, aliases[i].value)
  end
else
  -- Создать псевдонимы или показать выбранные.
  for i = 1, #args do
    if type(args[i]) ~= "string" then
      writeError("аргумент должен быть строкой.")
    else
      handlePair(args[i])
    end
  end
end

return exitCode
