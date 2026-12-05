
-- =========================================================
-- pcshopOS: BOOT — ОТСЛЕЖИВАНИЕ ИЗМЕНЕНИЙ ОБОРУДОВАНИЯ
-- =========================================================
-- Отслеживает подключение и отключение компонентов.
--
-- Обрабатываемые события:
--   component_added       — компонент подключён.
--   component_removed     — компонент отключён.
--   component_available   — компонент стал доступен.
--   component_unavailable — компонент стал недоступен.
--
-- Контролируемые устройства:
--   GPU       — графический процессор.
--   Screen    — экран.
--   Keyboard  — клавиатура.
--
-- При изменении оборудования обновляется состояние
-- терминального окна.
-- =========================================================

local event = require("event")

-- =========================================================
-- ОБРАБОТЧИК ИЗМЕНЕНИЙ ОБОРУДОВАНИЯ
-- =========================================================

local function components_changed(event_name, address, component_type)

  -- Получаем интерфейс терминала.
  local tty = require("tty")
  local window = tty.window

  -- Если терминальное окно отсутствует,
  -- обработка изменений не требуется.
  if not window then
    return
  end

  -- -------------------------------------------------------
  -- НОРМАЛИЗАЦИЯ СОБЫТИЙ
  -- -------------------------------------------------------

  -- Для событий доступности второй аргумент
  -- содержит тип компонента.
  if event_name == "component_available"
    or event_name == "component_unavailable" then

    component_type = address
  end

  -- -------------------------------------------------------
  -- ОТКЛЮЧЕНИЕ ИЛИ ПОТЕРЯ ДОСТУПНОСТИ УСТРОЙСТВА
  -- -------------------------------------------------------

  if event_name == "component_removed"
    or event_name == "component_unavailable" then

    -- GPU отключён или стал недоступен.
    if component_type == "gpu" then

      -- Проверяем наличие используемого GPU.
      if window.gpu and window.gpu.address == address then
        window.gpu = nil
        window.keyboard = nil
      end

    -- Клавиатура отключена или стала недоступна.
    elseif component_type == "keyboard" then

      -- Сбрасываем кэш клавиатуры.
      -- Терминальная библиотека выберет доступную
      -- клавиатуру при следующем обращении.
      window.keyboard = nil
    end

    -- Проверяем доступность терминала после
    -- отключения экрана или графического процессора.
    if (component_type == "screen"
      or component_type == "gpu")
      and not tty.isAvailable() then

      event.push("term_unavailable")
    end

  -- -------------------------------------------------------
  -- ПОДКЛЮЧЕНИЕ НОВОЙ КЛАВИАТУРЫ
  -- -------------------------------------------------------

  elseif (event_name == "component_added"
    or event_name == "component_available")
    and component_type == "keyboard" then

    -- Сбрасываем сохранённую клавиатуру.
    --
    -- Терминальная библиотека самостоятельно
    -- определит наиболее подходящее устройство.
    window.keyboard = nil
  end
end

-- =========================================================
-- РЕГИСТРАЦИЯ ОБРАБОТЧИКОВ СОБЫТИЙ
-- =========================================================

event.listen("component_removed", components_changed)
event.listen("component_added", components_changed)
event.listen("component_available", components_changed)
event.listen("component_unavailable", components_changed)

-- =========================================================
-- ОТСЛЕЖИВАНИЕ ОБОРУДОВАНИЯ АКТИВИРОВАНО
-- =========================================================
