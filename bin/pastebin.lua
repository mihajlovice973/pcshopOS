
-- =========================================================
-- pcshopOS: PASTEBIN — ОБМЕН ФАЙЛАМИ ЧЕРЕЗ PASTEBIN
-- =========================================================
-- Возможности:
--   put <файл>          Загрузить файл.
--   get <id> <файл>     Скачать вставку.
--   run <id> [аргументы] Скачать и выполнить Lua-код.
--
-- Параметры:
--   -f  Перезаписать существующий файл.
--   -k  Сохранить исходные окончания строк.
--
-- Конфигурация:
--   /etc/pastebin.conf
--
-- ВНИМАНИЕ:
--   Команда run выполняет загруженный из интернета код.
--   Запускайте только доверенные вставки.
-- =========================================================

local component = require("component")
local fs = require("filesystem")
local internet = require("internet")
local shell = require("shell")

local VERSION = "1.1.0"
local CONFIG_PATH = "/etc/pastebin.conf"

local unpackArgs = table.unpack or unpack

-- =========================================================
-- ПРОВЕРКА ИНТЕРНЕТ-КОМПОНЕНТА
-- =========================================================

if not component.isAvailable("internet") then
  io.stderr:write(
    "Ошибка: для работы Pastebin требуется интернет-компонент.\n"
  )
  return 1
end

-- =========================================================
-- АРГУМЕНТЫ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(tostring(message), "\n")
end

local function encode(value)
  value = tostring(value or "")

  value = string.gsub(value, "([^%w ])", function(char)
    return string.format("%%%02X", string.byte(char))
  end)

  return string.gsub(value, " ", "+")
end

local function validPasteId(id)
  return type(id) == "string"
    and id ~= ""
    and string.match(id, "^[%w]+$") ~= nil
end

local function removeFile(path)
  if fs.exists(path) then
    local success, result = pcall(fs.remove, path)

    return success and result ~= false
  end

  return true
end

-- =========================================================
-- СКАЧИВАНИЕ ВСТАВКИ
-- =========================================================

local function get(pasteId, filename)
  if not validPasteId(pasteId) then
    writeError("Ошибка: некорректный идентификатор Pastebin.")
    return false
  end

  local file, reason = io.open(filename, "w")

  if not file then
    writeError("Не удалось открыть файл для записи: " .. tostring(reason))
    return false
  end

  io.write("Загрузка с pastebin.com... ")

  local url = "https://pastebin.com/raw/" .. pasteId

  local requestSuccess, response = pcall(
    internet.request,
    url
  )

  if not requestSuccess or not response then
    file:close()
    removeFile(filename)

    io.write("ошибка.\n")
    writeError("Ошибка HTTP-запроса: " .. tostring(response))

    return false
  end

  local downloadSuccess, downloadError = pcall(function()
    for chunk in response do
      if not options.k then
        chunk = string.gsub(chunk, "\r\n", "\n")
      end

      local writeSuccess, writeError = file:write(chunk)

      if not writeSuccess then
        error(writeError or "Ошибка записи файла")
      end
    end
  end)

  local closeSuccess, closeError = file:close()

  if not downloadSuccess or closeSuccess == nil then
    removeFile(filename)

    io.write("ошибка.\n")

    writeError(
      "Не удалось сохранить файл: "
        .. tostring(downloadError or closeError)
    )

    return false
  end

  io.write("готово.\n")
  io.write("Файл сохранён: ", filename, "\n")

  return true
end

-- =========================================================
-- ЗАГРУЗКА ФАЙЛА НА PASTEBIN
-- =========================================================

local function put(path)
  -- Загрузка конфигурации.
  local config = {}

  local configFile, configError = loadfile(
    CONFIG_PATH,
    "t",
    config
  )

  if configFile then
    local success, reason = pcall(configFile)

    if not success then
      writeError(
        "Ошибка загрузки конфигурации: " .. tostring(reason)
      )
      return false
    end
  end

  -- Ключ разработчика Pastebin.
  config.key = config.key or "fd92bd40a84c127eeb6804b146793c97"

  local file, reason = io.open(path, "r")

  if not file then
    writeError("Не удалось открыть файл: " .. tostring(reason))
    return false
  end

  local readSuccess, data = pcall(function()
    return file:read("*a")
  end)

  file:close()

  if not readSuccess or data == nil then
    writeError("Не удалось прочитать файл: " .. tostring(data))
    return false
  end

  local filename = fs.name(path)

  local requestData =
    "api_option=paste&" ..
    "api_dev_key=" .. encode(config.key) .. "&" ..
    "api_paste_format=lua&" ..
    "api_paste_expire_date=N&" ..
    "api_paste_name=" .. encode(filename) .. "&" ..
    "api_paste_code=" .. encode(data)

  io.write("Загрузка на pastebin.com... ")

  local requestSuccess, response = pcall(
    internet.request,
    "https://pastebin.com/api/api_post.php",
    requestData
  )

  if not requestSuccess or not response then
    io.write("ошибка.\n")
    writeError("Ошибка HTTP-запроса: " .. tostring(response))
    return false
  end

  local readResponseSuccess, info = pcall(function()
    local result = {}

    for chunk in response do
      result[#result + 1] = chunk
    end

    return table.concat(result)
  end)

  if not readResponseSuccess then
    io.write("ошибка.\n")
    writeError("Не удалось получить ответ Pastebin: " .. tostring(info))
    return false
  end

  if string.match(info, "^Bad API request, ") then
    io.write("ошибка.\n")
    writeError(info)
    return false
  end

  local pasteId = string.match(info, "([^/]+)$")

  if not pasteId or not validPasteId(pasteId) then
    io.write("ошибка.\n")
    writeError("Pastebin вернул некорректный ответ: " .. info)
    return false
  end

  io.write("готово.\n")
  io.write("Вставка загружена: ", info, "\n")
  io.write(
    'Для скачивания используйте: pastebin get ',
    pasteId,
    ' <файл>\n'
  )

  return true
end

-- =========================================================
-- ВРЕМЕННОЕ ВЫПОЛНЕНИЕ ВСТАВКИ
-- =========================================================

local function run(pasteId, ...)
  if not validPasteId(pasteId) then
    writeError("Ошибка: некорректный идентификатор Pastebin.")
    return false
  end

  local tmpFile = os.tmpname()

  if not tmpFile then
    writeError("Не удалось создать временный файл.")
    return false
  end

  if not get(pasteId, tmpFile) then
    removeFile(tmpFile)
    return false
  end

  io.write("Выполнение программы...\n")

  local success, result, reason = pcall(
    shell.execute,
    tmpFile,
    nil,
    ...
  )

  removeFile(tmpFile)

  if not success then
    writeError("Ошибка выполнения: " .. tostring(result))
    return false
  end

  if not result then
    writeError("Программа завершилась с ошибкой: " .. tostring(reason))
    return false
  end

  return true
end

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write("Pastebin для pcshopOS, версия ", VERSION, "\n\n")

  io.write("Использование:\n")
  io.write("  pastebin put [-f] <файл>\n")
  io.write("  pastebin get [-f] <id> <файл>\n")
  io.write("  pastebin run [-f] <id> [аргументы...]\n\n")

  io.write("Параметры:\n")
  io.write("  -f  Разрешить перезапись существующего файла.\n")
  io.write("  -k  Сохранить исходные окончания строк.\n\n")

  io.write("Команды:\n")
  io.write("  put  Загрузить файл на Pastebin.\n")
  io.write("  get  Скачать вставку.\n")
  io.write("  run  Скачать и выполнить Lua-код.\n\n")

  io.write("ВНИМАНИЕ: run выполняет удалённый код.\n")
end

-- =========================================================
-- ОБРАБОТКА КОМАНД
-- =========================================================

if options.help or options.h then
  showHelp()
  return 0
end

if options.version then
  io.write("Pastebin для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local command = args[1]

-- ---------------------------------------------------------
-- PUT
-- ---------------------------------------------------------

if command == "put" then
  if #args ~= 2 then
    showHelp()
    return 1
  end

  local path = shell.resolve(args[2])

  if not fs.exists(path) then
    writeError("Ошибка: файл не существует.")
    return 1
  end

  if fs.isDirectory(path) then
    writeError("Ошибка: указан каталог, а не файл.")
    return 1
  end

  return put(path) and 0 or 1
end

-- ---------------------------------------------------------
-- GET
-- ---------------------------------------------------------

if command == "get" then
  if #args ~= 3 then
    showHelp()
    return 1
  end

  local pasteId = args[2]
  local path = shell.resolve(args[3])

  if fs.exists(path) then
    if not options.f then
      writeError("Ошибка: файл уже существует. Используйте -f.")
      return 1
    end

    if not removeFile(path) then
      writeError("Ошибка: не удалось удалить существующий файл.")
      return 1
    end
  end

  return get(pasteId, path) and 0 or 1
end

-- ---------------------------------------------------------
-- RUN
-- ---------------------------------------------------------

if command == "run" then
  if #args < 2 then
    showHelp()
    return 1
  end

  return run(
    args[2],
    unpackArgs(args, 3)
  ) and 0 or 1
end

-- =========================================================
-- НЕИЗВЕСТНАЯ КОМАНДА
-- =========================================================

showHelp()
return 1
