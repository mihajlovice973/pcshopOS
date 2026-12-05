
-- =========================================================
-- pcshopOS: WGET — ЗАГРУЗКА ФАЙЛОВ ИЗ ИНТЕРНЕТА
-- =========================================================
-- Назначение:
--   Загрузка файлов по HTTP и HTTPS.
--   Сохранение полученных данных в файловую систему.
--   Контроль ошибок сетевого соединения.
--   Безопасная замена существующих файлов.
--
-- Использование:
--   wget URL
--   wget URL имя_файла
--   wget -f URL
--   wget -q URL
--   wget -Q URL
--
-- Параметры:
--   -f  Перезаписать существующий файл.
--   -q  Скрыть сообщения о состоянии загрузки.
--   -Q  Скрыть все сообщения об ошибках.
--   -h  Показать справку.
--   -V  Показать версию.
--
-- Возвращаемые значения:
--   true       — успешная загрузка.
--   nil, error — ошибка загрузки.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local component = require("component")
local computer = require("computer")
local fs = require("filesystem")
local internet = require("internet")
local shell = require("shell")
local text = require("text")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"
local BUFFER_SIZE = 1024

local USER_AGENT = "pcshopOS-Wget/" .. VERSION

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

-- ---------------------------------------------------------
-- ВЫВОД СООБЩЕНИЙ
-- ---------------------------------------------------------

local function writeError(message, quiet)
  if not quiet then
    io.stderr:write(
      "wget: ",
      tostring(message),
      "\n"
    )
  end
end

local function writeStatus(message, quiet)
  if not quiet then
    io.write(message, "\n")
  end
end

-- ---------------------------------------------------------
-- ЗАВЕРШЕНИЕ С ОШИБКОЙ
-- ---------------------------------------------------------

local function fail(message, quiet)
  writeError(message, quiet)
  return nil, tostring(message)
end

-- ---------------------------------------------------------
-- БЕЗОПАСНОЕ УДАЛЕНИЕ ВРЕМЕННОГО ФАЙЛА
-- ---------------------------------------------------------

local function removeTemporaryFile(filename)
  if filename and fs.exists(filename) then
    pcall(fs.remove, filename)
  end
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

-- Режимы вывода.
local quiet = options.q or options.Q
local superQuiet = options.Q

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.h or options.help then

  io.write("Использование: wget [ПАРАМЕТРЫ] URL [ИМЯ_ФАЙЛА]\n\n")

  io.write("Назначение:\n")
  io.write("  Загрузка файлов по HTTP и HTTPS.\n\n")

  io.write("Параметры:\n")
  io.write("  -f             Перезаписать существующий файл\n")
  io.write("  -q             Скрыть сообщения о загрузке\n")
  io.write("  -Q             Скрыть сообщения, включая ошибки\n")
  io.write("  -h, --help     Показать справку\n")
  io.write("  -V, --version  Показать версию\n\n")

  io.write("Примеры:\n")
  io.write("  wget https://example.com/file.txt\n")
  io.write("  wget https://example.com/file.txt test.txt\n")
  io.write("  wget -f https://example.com/update.lua\n")

  return 0
end

-- =========================================================
-- ИНФОРМАЦИЯ О ВЕРСИИ
-- =========================================================

if options.V or options.version then

  io.write("wget — pcshopOS v" .. VERSION .. "\n")
  io.write("Модуль загрузки файлов HTTP/HTTPS.\n")

  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if #args < 1 then

  writeError("не указан адрес загрузки", superQuiet)
  writeStatus("Использование: wget [ПАРАМЕТРЫ] URL [ИМЯ_ФАЙЛА]", false)

  return nil, "missing URL"
end

-- =========================================================
-- ПРОВЕРКА СЕТЕВОГО ОБОРУДОВАНИЯ
-- =========================================================

if not component.isAvailable("internet") then

  return fail(
    "не обнаружена интернет-карта OpenComputers",
    superQuiet
  )
end

-- =========================================================
-- ПОЛУЧЕНИЕ АДРЕСА
-- =========================================================

local url = text.trim(args[1])

if url == "" then
  return fail("пустой адрес загрузки", superQuiet)
end

-- Поддерживаем только HTTP и HTTPS.
if not url:match("^https?://") then

  return fail(
    "поддерживаются только адреса HTTP и HTTPS",
    superQuiet
  )
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ИМЕНИ ФАЙЛА
-- =========================================================

local filename = args[2]

if not filename then

  -- Убираем параметры URL и фрагмент.
  local cleanUrl = url:gsub("[?#].*$", "")

  -- Получаем имя последнего элемента пути.
  filename = cleanUrl:match("/([^/]+)$") or ""
end

filename = text.trim(filename or "")

if filename == "" then

  return fail(
    "не удалось определить имя файла; укажите его вручную",
    superQuiet
  )
end

-- Разрешаем путь относительно рабочего каталога.
local resolvedFilename, resolveReason = shell.resolve(filename)

if not resolvedFilename then

  return fail(
    "не удалось определить путь файла: "
      .. tostring(resolveReason or filename),
    superQuiet
  )
end

filename = resolvedFilename

-- =========================================================
-- ПРОВЕРКА СУЩЕСТВУЮЩЕГО ФАЙЛА
-- =========================================================

local preexisted = fs.exists(filename)

if preexisted and not options.f then

  return fail(
    "файл уже существует: " .. filename,
    superQuiet
  )
end

-- =========================================================
-- СОЗДАНИЕ ВРЕМЕННОГО ИМЕНИ
-- =========================================================

-- Загрузка выполняется во временный файл.
-- Основной файл не затрагивается до завершения загрузки.

local temporaryFilename =
  filename
  .. ".pcshop-download-"
  .. tostring(math.floor(computer.uptime() * 1000))

local suffix = 0

while fs.exists(temporaryFilename) do

  suffix = suffix + 1

  temporaryFilename =
    filename
    .. ".pcshop-download-"
    .. tostring(math.floor(computer.uptime() * 1000))
    .. "-"
    .. tostring(suffix)
end

-- =========================================================
-- ПОДГОТОВКА HTTP-ЗАПРОСА
-- =========================================================

if not quiet then
  io.write("Подключение к серверу... ")
end

local requestSuccess, response, requestReason = pcall(
  internet.request,
  url,
  nil,
  {
    ["user-agent"] = USER_AGENT
  }
)

if not requestSuccess or not response then

  if not quiet then
    io.write("ошибка.\n")
  end

  return fail(
    requestSuccess
      and tostring(requestReason or response or "сервер не ответил")
      or tostring(response),
    superQuiet
  )
end

if not quiet then
  io.write("готово.\n")
  io.write("Загрузка файла... ")
end

-- =========================================================
-- СОЗДАНИЕ ВРЕМЕННОГО ФАЙЛА
-- =========================================================

local file, openReason = io.open(temporaryFilename, "wb")

if not file then

  if not quiet then
    io.write("ошибка.\n")
  end

  return fail(
    "не удалось создать временный файл: "
      .. tostring(openReason),
    superQuiet
  )
end

-- =========================================================
-- ЗАГРУЗКА ДАННЫХ
-- =========================================================

local downloadedBytes = 0

local downloadSuccess, downloadReason = pcall(function()

  -- Читаем ответ сервера частями.
  for chunk in response do

    if type(chunk) ~= "string" then
      error("сервер передал некорректные данные")
    end

    if #chunk > 0 then

      -- Записываем полученные данные.
      local writeSuccess, writeResult, writeReason = pcall(
        file.write,
        file,
        chunk
      )

      if not writeSuccess then
        error(tostring(writeResult))
      end

      if writeResult == nil or writeResult == false then
        error(tostring(writeReason or "ошибка записи файла"))
      end

      downloadedBytes = downloadedBytes + #chunk
    end
  end
end)

-- =========================================================
-- ЗАКРЫТИЕ ВРЕМЕННОГО ФАЙЛА
-- =========================================================

local closeSuccess, closeResult, closeReason = pcall(
  file.close,
  file
)

file = nil

-- Проверяем результат загрузки.
if not downloadSuccess then

  removeTemporaryFile(temporaryFilename)

  if not quiet then
    io.write("ошибка.\n")
  end

  return fail(
    "ошибка загрузки: " .. tostring(downloadReason),
    superQuiet
  )
end

-- Проверяем результат закрытия.
if not closeSuccess
  or closeResult == nil
  or closeResult == false then

  removeTemporaryFile(temporaryFilename)

  if not quiet then
    io.write("ошибка.\n")
  end

  return fail(
    "не удалось завершить запись файла: "
      .. tostring(closeReason or closeResult),
    superQuiet
  )
end

-- =========================================================
-- ЗАМЕНА СУЩЕСТВУЮЩЕГО ФАЙЛА
-- =========================================================

-- Если основной файл уже существует,
-- сначала сохраняем его резервную копию.

local backupFilename

if preexisted then

  backupFilename = temporaryFilename .. ".backup"

  local backupSuccess, backupResult, backupReason = pcall(
    fs.rename,
    filename,
    backupFilename
  )

  if not backupSuccess
    or backupResult == false
    or backupResult == nil then

    removeTemporaryFile(temporaryFilename)

    return fail(
      "не удалось сохранить исходный файл: "
        .. tostring(backupReason or backupResult),
      superQuiet
    )
  end
end

-- Перемещаем загруженный файл на место основного.
local renameSuccess, renameResult, renameReason = pcall(
  fs.rename,
  temporaryFilename,
  filename
)

if not renameSuccess
  or renameResult == false
  or renameResult == nil then

  -- Пытаемся восстановить предыдущий файл.
  if backupFilename then

    pcall(
      fs.rename,
      backupFilename,
      filename
    )
  end

  removeTemporaryFile(temporaryFilename)

  return fail(
    "не удалось сохранить загруженный файл: "
      .. tostring(renameReason or renameResult),
    superQuiet
  )
end

-- Удаляем резервную копию после успешной замены.
if backupFilename then
  removeTemporaryFile(backupFilename)
end

-- =========================================================
-- ЗАВЕРШЕНИЕ ЗАГРУЗКИ
-- =========================================================

if not quiet then

  io.write("успешно.\n")

  io.write(
    "Файл сохранён: ",
    filename,
    "\n"
  )

  io.write(
    "Получено данных: ",
    tostring(downloadedBytes),
    " байт\n"
  )
end

-- =========================================================
-- УСПЕШНОЕ ЗАВЕРШЕНИЕ
-- =========================================================

return true

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
