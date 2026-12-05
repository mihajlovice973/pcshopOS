
-- =========================================================
-- pcshopOS: RC — УПРАВЛЕНИЕ СИСТЕМНЫМИ СЛУЖБАМИ
-- =========================================================
-- Назначение:
--   Управление системными службами pcshopOS.
--
-- Возможности:
--   start     — запуск службы.
--   stop      — остановка службы.
--   restart   — перезапуск службы.
--   enable    — включение автозапуска.
--   disable   — отключение автозапуска.
--   unload    — выгрузка службы из памяти.
--
-- Каталог служб:
--   /etc/rc.d/
--
-- Конфигурация:
--   /etc/rc.cfg
--
-- Автоматический запуск:
--   rc вызывается без аргументов во время загрузки.
--
-- Совместимость:
--   Lua / OpenComputers / pcshopOS.
-- =========================================================

local rc = require("rc")
local fs = require("filesystem")
local serialization = require("serialization")

local VERSION = "1.1.0"

local CONFIG_PATH = "/etc/rc.cfg"
local SERVICE_PATH = "/etc/rc.d"

-- =========================================================
-- СОВМЕСТИМОСТЬ LUA
-- =========================================================

local unpack = table.unpack or unpack

local function pack(...)
  return {
    n = select("#", ...),
    ...
  }
end

local function traceback(err)
  if debug and type(debug.traceback) == "function" then
    return debug.traceback(tostring(err), 2)
  end

  return tostring(err)
end

-- =========================================================
-- ИНИЦИАЛИЗАЦИЯ
-- =========================================================

rc.loaded = rc.loaded or {}

-- =========================================================
-- ПРОВЕРКА ИМЕНИ СЛУЖБЫ
-- =========================================================

local function validServiceName(name)
  return type(name) == "string"
    and name ~= ""
    and name:match("^[%w_-]+$") ~= nil
end

-- =========================================================
-- ЗАГРУЗКА КОНФИГУРАЦИИ
-- =========================================================

local function loadConfig()
  local env = {}

  local file, reason = loadfile(CONFIG_PATH, "t", env)

  if not file then
    return nil,
      "не удалось загрузить конфигурацию: " ..
      tostring(reason)
  end

  local success, result = xpcall(file, traceback)

  if not success then
    return nil,
      "ошибка выполнения конфигурации: " ..
      tostring(result)
  end

  if env.enabled ~= nil and type(env.enabled) ~= "table" then
    return nil,
      "параметр enabled должен быть таблицей"
  end

  return env
end

-- =========================================================
-- СОХРАНЕНИЕ КОНФИГУРАЦИИ
-- =========================================================

local function saveConfig(conf)
  local file, reason = io.open(CONFIG_PATH, "w")

  if not file then
    return nil,
      "не удалось открыть конфигурацию: " ..
      tostring(reason)
  end

  local keys = {}

  for key in pairs(conf) do
    if type(key) ~= "string"
      or not key:match("^[%a_][%w_]*$") then

      file:close()

      return nil,
        "недопустимое имя параметра конфигурации"
    end

    keys[#keys + 1] = key
  end

  table.sort(keys)

  local success, writeError = pcall(function()
    for _, key in ipairs(keys) do
      local value = serialization.serialize(conf[key])

      if type(value) ~= "string" then
        error("не удалось сериализовать параметр " .. key)
      end

      file:write(
        key,
        " = ",
        value,
        "\n"
      )
    end
  end)

  local closeSuccess, closeError = pcall(function()
    file:close()
  end)

  if not success then
    return nil,
      "ошибка записи конфигурации: " ..
      tostring(writeError)
  end

  if not closeSuccess then
    return nil,
      "ошибка закрытия конфигурации: " ..
      tostring(closeError)
  end

  return true
end

-- =========================================================
-- ЗАГРУЗКА СЛУЖБЫ
-- =========================================================

local function loadService(name, args)
  if not validServiceName(name) then
    return nil, "недопустимое имя службы"
  end

  if rc.loaded[name] then
    rc.loaded[name].args = args
    return rc.loaded[name]
  end

  local fileName = fs.concat(
    SERVICE_PATH,
    name .. ".lua"
  )

  local env = setmetatable({
    args = args
  }, {
    __index = _G
  })

  local file, reason = loadfile(fileName, "t", env)

  if not file then
    return nil,
      fileName .. ": не удалось загрузить службу: " ..
      tostring(reason)
  end

  local success, result = xpcall(file, traceback)

  if not success then
    return nil,
      fileName .. ": ошибка запуска службы: " ..
      tostring(result)
  end

  rc.loaded[name] = env

  return env
end

-- =========================================================
-- ВЫГРУЗКА СЛУЖБЫ
-- =========================================================

function rc.unload(name)
  if not validServiceName(name) then
    return nil, "недопустимое имя службы"
  end

  if not rc.loaded[name] then
    return nil, "служба не загружена"
  end

  rc.loaded[name] = nil

  return true
end

-- =========================================================
-- ВЫЗОВ КОМАНДЫ СЛУЖБЫ
-- =========================================================

local function rawRunCommand(conf, name, cmd, args, ...)
  local service, reason = loadService(name, args)

  if not service then
    return nil, reason
  end

  -- -------------------------------------------------------
  -- СПИСОК КОМАНД
  -- -------------------------------------------------------

  if not cmd then
    local commands = {}

    for command, value in pairs(service) do
      if type(value) == "function" then
        commands[#commands + 1] = tostring(command)
      end
    end

    table.sort(commands)

    io.write(
      "Команды службы ",
      name,
      ":\n"
    )

    for _, command in ipairs(commands) do
      io.write("  ", command, "\n")
    end

    return true
  end

  -- -------------------------------------------------------
  -- ОБЫЧНЫЕ КОМАНДЫ
  -- -------------------------------------------------------

  if type(service[cmd]) == "function" then
    local success, result = xpcall(
      service[cmd],
      traceback,
      ...
    )

    if success then
      return true
    end

    return nil,
      "ошибка выполнения команды " ..
      cmd .. ": " .. tostring(result)
  end

  -- -------------------------------------------------------
  -- ПЕРЕЗАПУСК
  -- -------------------------------------------------------

  if cmd == "restart"
    and type(service.stop) == "function"
    and type(service.start) == "function" then

    local success, result = xpcall(
      service.stop,
      traceback,
      ...
    )

    if not success then
      return nil,
        "ошибка остановки службы: " ..
        tostring(result)
    end

    success, result = xpcall(
      service.start,
      traceback,
      ...
    )

    if not success then
      return nil,
        "ошибка повторного запуска службы: " ..
        tostring(result)
    end

    return true
  end

  -- -------------------------------------------------------
  -- ВКЛЮЧЕНИЕ АВТОЗАПУСКА
  -- -------------------------------------------------------

  if cmd == "enable" then
    conf.enabled = conf.enabled or {}

    for _, enabledName in ipairs(conf.enabled) do
      if enabledName == name then
        return nil, "служба уже включена в автозапуск"
      end
    end

    conf.enabled[#conf.enabled + 1] = name

    return saveConfig(conf)
  end

  -- -------------------------------------------------------
  -- ОТКЛЮЧЕНИЕ АВТОЗАПУСКА
  -- -------------------------------------------------------

  if cmd == "disable" then
    conf.enabled = conf.enabled or {}

    local found = false

    for index = #conf.enabled, 1, -1 do
      if conf.enabled[index] == name then
        table.remove(conf.enabled, index)
        found = true
      end
    end

    if not found then
      return nil, "служба не включена в автозапуск"
    end

    return saveConfig(conf)
  end

  -- -------------------------------------------------------
  -- НЕИЗВЕСТНАЯ КОМАНДА
  -- -------------------------------------------------------

  return nil,
    "команда '" .. tostring(cmd) ..
    "' не найдена в службе '" .. name .. "'"
end

-- =========================================================
-- ЗАПУСК ОДНОЙ КОМАНДЫ
-- =========================================================

local function runCommand(name, cmd, ...)
  local conf, reason = loadConfig()

  if not conf then
    return nil, reason
  end

  return rawRunCommand(
    conf,
    name,
    cmd,
    conf[name],
    ...
  )
end

-- =========================================================
-- ЗАПУСК КОМАНДЫ ДЛЯ ВСЕХ СЛУЖБ
-- =========================================================

local function allRunCommand(cmd, ...)
  local conf, reason = loadConfig()

  if not conf then
    return nil, reason
  end

  local results = {}

  conf.enabled = conf.enabled or {}

  for _, name in ipairs(conf.enabled) do
    if validServiceName(name) then
      results[#results + 1] = {
        name = name,
        result = pack(
          rawRunCommand(
            conf,
            name,
            cmd,
            conf[name],
            ...
          )
        )
      }
    end
  end

  return results
end

-- =========================================================
-- ВЫВОД ОШИБОК
-- =========================================================

local stream = io.stderr
local write = stream.write

local function writeError(message)
  write(stream, "pcshopOS rc: ", tostring(message), "\n")
end

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
pcshopOS — управление системными службами

Использование:
  rc <служба>
  rc <служба> <команда>
  rc --help
  rc --version

Команды:
  start
      Запустить службу.

  stop
      Остановить службу.

  restart
      Перезапустить службу.

  enable
      Добавить службу в автозапуск.

  disable
      Убрать службу из автозапуска.

  unload
      Выгрузить службу из памяти.

Дополнительно:
  rc <служба>
      Показать доступные команды службы.

Каталог служб:
  /etc/rc.d/

Конфигурация:
  /etc/rc.cfg

Примеры:
  rc network start
  rc network stop
  rc network restart
  rc network enable
  rc network disable
  rc network
]])
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

local function showVersion()
  io.write("pcshopOS rc v", VERSION, "\n")
end

-- =========================================================
-- ТОЧКА ВХОДА
-- =========================================================

local argv = pack(...)

-- ---------------------------------------------------------
-- ЗАПУСК СЛУЖБ ПРИ ЗАГРУЗКЕ
-- ---------------------------------------------------------

if argv.n == 0 then

  -- Во время загрузки направляем ошибки
  -- в системный обработчик событий.

  if _G.runlevel == "S" then
    write = function(_, message)
      local success, event = pcall(require, "event")

      if success and type(event.onError) == "function" then
        event.onError(message)
      end
    end
  end

  local results, reason = allRunCommand("start")

  if not results then
    writeError(
      "не удалось запустить службы: " ..
      tostring(reason)
    )

    return 1
  end

  for _, entry in ipairs(results) do
    local ok, err = unpack(entry.result, 1, entry.result.n)

    if not ok then
      writeError(
        "служба " .. entry.name .. ": " ..
        tostring(err)
      )
    end
  end

  return 0
end

-- ---------------------------------------------------------
-- СПРАВКА И ВЕРСИЯ
-- ---------------------------------------------------------

if argv[1] == "--help" or argv[1] == "-h" then
  showHelp()
  return 0
end

if argv[1] == "--version" or argv[1] == "-V" then
  showVersion()
  return 0
end

-- ---------------------------------------------------------
-- ПРОВЕРКА ИМЕНИ СЛУЖБЫ
-- ---------------------------------------------------------

local serviceName = argv[1]
local command = argv[2]

if not validServiceName(serviceName) then
  writeError("недопустимое имя службы")
  return 1
end

-- ---------------------------------------------------------
-- ВЫЗОВ КОМАНДЫ
-- ---------------------------------------------------------

local result, reason = runCommand(
  serviceName,
  command,
  unpack(argv, 3, argv.n)
)

if not result then
  writeError(reason)
  return 1
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
