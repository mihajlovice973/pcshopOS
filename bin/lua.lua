
-- =========================================================
-- pcshopOS: LUA — ЗАПУСК LUA-ПРОГРАММ
-- =========================================================
-- Назначение:
--   Компиляция и выполнение Lua-файлов.
--
-- Использование:
--   lua [ФАЙЛ] [АРГУМЕНТЫ...]
--
-- Если файл не указан:
--   Запускается системная интерактивная оболочка.
--
-- =========================================================

local shell = require("shell")

local VERSION = "1.1.0"
local DEFAULT_SHELL = "/lib/core/lua_shell.lua"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local unpackArgs = table.unpack or unpack

local function writeError(message)
  io.stderr:write("lua: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  lua [ФАЙЛ] [АРГУМЕНТЫ...]

Назначение:
  Запускает Lua-программу или системную интерактивную оболочку.

Аргументы:
  ФАЙЛ          Путь к Lua-программе.
  АРГУМЕНТЫ     Аргументы, передаваемые программе.

Если файл не указан:
  Запускается системная оболочка pcshopOS.

Параметры:
  -h, --help    Показать справку.
  --version     Показать версию.

Примеры:
  lua
  lua program.lua
  lua program.lua hello world
  lua /home/scripts/test.lua
]])
end

-- =========================================================
-- ЧТЕНИЕ LUA-ФАЙЛА
-- =========================================================

local function readFile(filename)
  local file, reason = io.open(filename, "r")

  if not file then
    return nil, "не удалось открыть файл '" ..
      tostring(filename) .. "': " .. tostring(reason)
  end

  local success, content = pcall(function()
    return file:read("*a")
  end)

  local closeSuccess, closeReason = file:close()

  if not success then
    return nil, "ошибка чтения файла: " .. tostring(content)
  end

  if content == nil then
    return nil, "не удалось прочитать содержимое файла."
  end

  if closeSuccess == nil then
    return nil, "ошибка закрытия файла: " .. tostring(closeReason)
  end

  return content
end

-- =========================================================
-- УДАЛЕНИЕ SHEBANG
-- =========================================================

local function removeShebang(source)
  -- Убираем BOM UTF-8, если он присутствует.
  if source:sub(1, 3) == "\239\187\191" then
    source = source:sub(4)
  end

  -- Удаляем первую строку вида #!/usr/bin/env lua.
  source = source:gsub("^#![^\r\n]*", "", 1)

  return source
end

-- =========================================================
-- КОМПИЛЯЦИЯ ПРОГРАММЫ
-- =========================================================

local function compileScript(source, filename)
  local compiler = loadstring or load

  if not compiler then
    return nil, "компилятор Lua недоступен."
  end

  local success, script, reason = pcall(
    compiler,
    source,
    "=" .. filename
  )

  if not success then
    return nil, script
  end

  if not script then
    return nil, reason
  end

  return script
end

-- =========================================================
-- ВЫПОЛНЕНИЕ ПРОГРАММЫ
-- =========================================================

local function executeScript(script, args)
  local success, result = xpcall(function()
    return script(unpackArgs(args))
  end, function(err)
    if type(err) == "table" and err.reason then
      return tostring(err.reason)
    end

    return tostring(err)
  end)

  if not success then
    return false, result
  end

  return true, result
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.h or options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("Lua для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  writeError("неизвестный параметр: --" .. tostring(next(options)))
  return 1
end

-- Если файл не указан, запускаем системную оболочку.
if #args == 0 then
  args = {DEFAULT_SHELL}
end

local filename = shell.resolve(args[1])

if not filename or filename == "" then
  writeError("не указан корректный путь к программе.")
  return 1
end

-- =========================================================
-- ЧТЕНИЕ ПРОГРАММЫ
-- =========================================================

local source, readError = readFile(filename)

if not source then
  writeError(readError)
  return 1
end

source = removeShebang(source)

-- =========================================================
-- КОМПИЛЯЦИЯ
-- =========================================================

local script, compileError = compileScript(source, filename)

if not script then
  writeError("ошибка компиляции:")
  writeError(compileError)
  return 1
end

-- =========================================================
-- ЗАПУСК
-- =========================================================

local scriptArgs = {}

for i = 2, #args do
  scriptArgs[#scriptArgs + 1] = args[i]
end

local success, result = executeScript(script, scriptArgs)

if not success then
  writeError("ошибка выполнения программы:")
  writeError(result)
  return 1
end

return 0
