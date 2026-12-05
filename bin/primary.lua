
-- =========================================================
-- pcshopOS: PRIMARY — УПРАВЛЕНИЕ ОСНОВНЫМИ КОМПОНЕНТАМИ
-- =========================================================
-- Использование:
--   primary <тип> [адрес]
--
-- Возможности:
--   primary internet
--       Показать адрес основного интернет-компонента.
--
--   primary internet <адрес>
--       Назначить основной интернет-компонент.
--
--   Адрес компонента можно указывать сокращённо.
-- =========================================================

local component = require("component")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write("Использование: primary <тип> [адрес]\n\n")
  io.write("Назначение и просмотр основных компонентов.\n\n")
  io.write("Примеры:\n")
  io.write("  primary internet\n")
  io.write("  primary internet <адрес>\n")
  io.write("  primary gpu\n")
  io.write("  primary modem\n\n")
  io.write("Адрес компонента можно указывать сокращённо.\n")
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.help or options.h then
  showHelp()
  return 0
end

if options.version then
  io.write("primary для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if #args == 0 then
  showHelp()
  return 1
end

if #args > 2 then
  io.stderr:write("Ошибка: слишком много аргументов.\n")
  io.stderr:write("Используйте: primary <тип> [адрес]\n")
  return 1
end

local componentType = args[1]

-- =========================================================
-- ПРОВЕРКА ТИПА КОМПОНЕНТА
-- =========================================================

if type(componentType) ~= "string"
  or componentType == "" then
  io.stderr:write("Ошибка: не указан тип компонента.\n")
  return 1
end

-- =========================================================
-- НАЗНАЧЕНИЕ ОСНОВНОГО КОМПОНЕНТА
-- =========================================================

if #args == 2 then
  local address = args[2]

  if type(address) ~= "string" or address == "" then
    io.stderr:write("Ошибка: не указан адрес компонента.\n")
    return 1
  end

  local success, found = pcall(
    component.get,
    address
  )

  if not success or not found then
    io.stderr:write(
      "Ошибка: компонент с таким адресом не найден.\n"
    )
    return 1
  end

  local setSuccess, result = pcall(
    component.setPrimary,
    componentType,
    address
  )

  if not setSuccess then
    io.stderr:write(
      "Ошибка назначения основного компонента: ",
      tostring(result),
      "\n"
    )
    return 1
  end

  -- Даём системе время обработать события.
  os.sleep(0.1)
end

-- =========================================================
-- ПОЛУЧЕНИЕ ОСНОВНОГО КОМПОНЕНТА
-- =========================================================

local availableSuccess, available = pcall(
  component.isAvailable,
  componentType
)

if not availableSuccess or not available then
  io.stderr:write(
    "Ошибка: основной компонент типа ",
    componentType,
    " не найден.\n"
  )
  return 1
end

local primarySuccess, primary = pcall(
  component.getPrimary,
  componentType
)

if not primarySuccess or not primary then
  io.stderr:write(
    "Ошибка: не удалось получить основной компонент.\n"
  )
  return 1
end

-- =========================================================
-- ВЫВОД АДРЕСА
-- =========================================================

if not primary.address then
  io.stderr:write(
    "Ошибка: основной компонент не имеет адреса.\n"
  )
  return 1
end

io.write(primary.address, "\n")

return 0
