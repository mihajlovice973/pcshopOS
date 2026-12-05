
-- =========================================================
-- pcshopOS: USERLIST — СПИСОК ПОЛЬЗОВАТЕЛЕЙ
-- =========================================================
-- Назначение:
--   Просмотр пользователей, зарегистрированных в системе.
--
-- Использование:
--   userlist [ПАРАМЕТРЫ]
--
-- Параметры:
--   --help       Показать справку.
--   --version    Показать версию.
--   --count      Показать только количество пользователей.
--
-- =========================================================

local computer = require("computer")
local shell = require("shell")

local VERSION = "1.0.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  userlist [ПАРАМЕТРЫ]

Назначение:
  Показывает список пользователей pcshopOS,
  зарегистрированных в системе OpenComputers.

Параметры:
  --help       Показать эту справку.
  --version    Показать версию команды.
  --count      Показать только количество пользователей.

Примеры:
  userlist
  userlist --count
  userlist --help
  userlist --version

Примечание:
  Пользователи добавляются командой useradd.
  Удаление пользователей выполняется командой userdel.
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "userlist: ошибка: ",
    tostring(message),
    "\n"
  )
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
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
  io.write("userlist для pcshopOS, версия ", VERSION, "\n")
  return 0
end

for key in pairs(options) do
  if key ~= "count" then
    writeError("неизвестный параметр: --" .. tostring(key))
    io.stderr:write("Используйте userlist --help для справки.\n")
    return 1
  end
end

if #args > 0 then
  writeError("команда не принимает позиционные аргументы.")
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ СПИСКА ПОЛЬЗОВАТЕЛЕЙ
-- =========================================================

if type(computer.users) ~= "function" then
  writeError("функция получения пользователей недоступна.")
  return 1
end

local success, result = pcall(computer.users)

if not success then
  writeError("не удалось получить список пользователей: " ..
    tostring(result))
  return 1
end

if type(result) ~= "table" then
  writeError("система вернула некорректный список пользователей.")
  return 1
end

-- =========================================================
-- ОБРАБОТКА СПИСКА
-- =========================================================

local users = {}

for key, value in pairs(result) do
  local username

  if type(key) == "number" then
    username = value
  elseif value == true then
    username = key
  end

  if type(username) == "string" and username ~= "" then
    users[#users + 1] = username
  end
end

-- Сортировка пользователей по имени.
table.sort(users, function(a, b)
  return a:lower() < b:lower()
end)

local count = #users

-- =========================================================
-- РЕЖИМ ПОДСЧЁТА
-- =========================================================

if options.count then
  io.write(tostring(count), "\n")
  return 0
end

-- =========================================================
-- ВЫВОД СПИСКА
-- =========================================================

io.write("========================================\n")
io.write("       ПОЛЬЗОВАТЕЛИ pcshopOS\n")
io.write("========================================\n")

if count == 0 then
  io.write("В системе пока нет зарегистрированных пользователей.\n")
else
  for i = 1, count do
    io.write(
      string.format("%3d. %s\n", i, users[i])
    )
  end
end

io.write("----------------------------------------\n")
io.write("Всего пользователей: ", tostring(count), "\n")
io.write("========================================\n")

return 0
