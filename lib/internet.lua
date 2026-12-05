
--[[
  pcshopOS — Библиотека интернет-соединений
  -----------------------------------------
  HTTP-запросы, TCP-соединения и потоковая
  передача данных через интернет-компонент.

  Основные функции:
    internet.request() — HTTP-запрос;
    internet.socket()  — создание TCP-соединения;
    internet.open()    — создание буферизированного потока.

  Зависимости:
    buffer
    component
    os

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local buffer = require("buffer")
local component = require("component")

local internet = {}

-------------------------------------------------------------------------------
-- Получение интернет-компонента
-------------------------------------------------------------------------------

-- Возвращает основной интернет-компонент.
-- Если компонент отсутствует, возвращает nil и описание ошибки.

local function getInternetComponent()
  if not component.isAvailable("internet") then
    return nil, "Интернет-компонент не найден"
  end

  local inet = component.internet

  if not inet then
    return nil, "Не удалось получить интернет-компонент"
  end

  return inet
end

-------------------------------------------------------------------------------
-- HTTP-запрос
-------------------------------------------------------------------------------

-- Выполняет HTTP-запрос.
--
-- Аргументы:
--   url     — адрес ресурса;
--   data    — данные запроса (строка или таблица);
--   headers — HTTP-заголовки;
--   method  — HTTP-метод.
--
-- Возвращает вызываемый объект, который позволяет
-- получать ответ частями.
--
-- Пример:
--   local response = internet.request("https://example.com")
--
--   for chunk in response do
--     print(chunk)
--   end
--
--   response.close()

function internet.request(url, data, headers, method)
  checkArg(1, url, "string")
  checkArg(2, data, "string", "table", "nil")
  checkArg(3, headers, "table", "nil")
  checkArg(4, method, "string", "nil")

  local inet, reason = getInternetComponent()

  if not inet then
    error(reason, 2)
  end

  ---------------------------------------------------------------------------
  -- Подготовка данных запроса
  ---------------------------------------------------------------------------

  local post

  if type(data) == "string" then
    post = data

  elseif type(data) == "table" then
    for key, value in pairs(data) do
      post = post and (post .. "&") or ""

      post = post
        .. tostring(key)
        .. "="
        .. tostring(value)
    end
  end

  ---------------------------------------------------------------------------
  -- Выполнение запроса
  ---------------------------------------------------------------------------

  local request, requestReason = inet.request(
    url,
    post,
    headers,
    method
  )

  if not request then
    error(requestReason or "Не удалось выполнить HTTP-запрос", 2)
  end

  local closed = false

  ---------------------------------------------------------------------------
  -- Безопасное закрытие запроса
  ---------------------------------------------------------------------------

  local function closeRequest()
    if closed then
      return
    end

    closed = true

    if request.close then
      return request.close()
    end
  end

  ---------------------------------------------------------------------------
  -- Объект HTTP-ответа
  ---------------------------------------------------------------------------

  local response = {

    ["()"] = "function():string -- Чтение данных из сетевого соединения",

    close = setmetatable({}, {
      __call = function()
        return closeRequest()
      end,

      __tostring = function()
        return "function() -- закрытие сетевого соединения"
      end
    })
  }

  return setmetatable(response, {

    -------------------------------------------------------------------------
    -- Чтение ответа
    -------------------------------------------------------------------------

    __call = function()
      if closed then
        return nil
      end

      while true do
        local chunk, readReason = request.read()

        if not chunk then
          closeRequest()

          if readReason then
            error(readReason, 2)
          end

          -- Достигнут конец ответа.
          return nil

        elseif #chunk > 0 then
          return chunk
        end

        -- Данных пока нет.
        -- Передаём управление другим процессам.
        os.sleep(0)
      end
    end,

    -------------------------------------------------------------------------
    -- Доступ к оригинальным методам запроса
    -------------------------------------------------------------------------

    __index = request
  })
end

-------------------------------------------------------------------------------
-- Поток TCP-соединения
-------------------------------------------------------------------------------

local socketStream = {}

-------------------------------------------------------------------------------
-- Закрытие TCP-соединения
-------------------------------------------------------------------------------

function socketStream:close()
  if self.socket then
    local socket = self.socket

    -- Сразу помечаем соединение закрытым,
    -- чтобы повторное закрытие не вызвало ошибку.
    self.socket = nil

    return socket.close()
  end

  return true
end

-------------------------------------------------------------------------------
-- Перемещение по потоку
-------------------------------------------------------------------------------

-- TCP-соединение не поддерживает произвольное перемещение
-- по данным, поэтому seek всегда возвращает ошибку.

function socketStream:seek()
  return nil, "Невозможно перемещаться по TCP-потоку"
end

-------------------------------------------------------------------------------
-- Чтение из TCP-соединения
-------------------------------------------------------------------------------

function socketStream:read(n)
  if not self.socket then
    return nil, "Соединение закрыто"
  end

  return self.socket.read(n)
end

-------------------------------------------------------------------------------
-- Запись в TCP-соединение
-------------------------------------------------------------------------------

function socketStream:write(value)
  checkArg(2, value, "string")

  if not self.socket then
    return nil, "Соединение закрыто"
  end

  while #value > 0 do
    local written, reason = self.socket.write(value)

    if not written then
      return nil, reason or "Не удалось отправить данные"
    end

    -------------------------------------------------------------------------
    -- Некоторые реализации возвращают true,
    -- если вся строка была успешно отправлена.
    -------------------------------------------------------------------------

    if written == true then
      return true
    end

    -------------------------------------------------------------------------
    -- Поддержка частичной записи.
    -------------------------------------------------------------------------

    if type(written) ~= "number"
      or written <= 0
      or written % 1 ~= 0
      or written > #value then

      return nil, "Некорректный результат отправки данных"
    end

    value = string.sub(value, written + 1)
  end

  return true
end

-------------------------------------------------------------------------------
-- Создание TCP-соединения
-------------------------------------------------------------------------------

-- Создаёт сетевое соединение.
--
-- Аргументы:
--   address — адрес сервера;
--   port    — порт (необязательно).
--
-- Возвращает:
--   stream        — объект потока;
--   nil, reason   — если соединение создать не удалось.

function internet.socket(address, port)
  checkArg(1, address, "string")
  checkArg(2, port, "number", "nil")

  if address == "" then
    return nil, "Не указан адрес сервера"
  end

  if port ~= nil then
    if port % 1 ~= 0 or port < 1 or port > 65535 then
      return nil, "Некорректный номер порта"
    end

    address = address .. ":" .. port
  end

  local inet, reason = getInternetComponent()

  if not inet then
    return nil, reason
  end

  ---------------------------------------------------------------------------
  -- Подключение к серверу
  ---------------------------------------------------------------------------

  local socket, connectReason = inet.connect(address)

  if not socket then
    return nil, connectReason or "Не удалось подключиться к серверу"
  end

  ---------------------------------------------------------------------------
  -- Создание потока
  ---------------------------------------------------------------------------

  local stream = {
    inet = inet,
    socket = socket
  }

  local metatable = {
    __index = socketStream,
    __metatable = "socketstream"
  }

  return setmetatable(stream, metatable)
end

-------------------------------------------------------------------------------
-- Создание буферизированного TCP-потока
-------------------------------------------------------------------------------

-- Создаёт TCP-соединение и оборачивает его
-- в буферизированный файловый объект.
--
-- Режим rwb:
--   r — чтение;
--   w — запись;
--   b — двунаправленная работа с потоком.

function internet.open(address, port)
  local stream, reason = internet.socket(address, port)

  if not stream then
    return nil, reason
  end

  local result, bufferReason = buffer.new("rwb", stream)

  if not result then
    stream:close()
    return nil, bufferReason
  end

  return result
end

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return internet
