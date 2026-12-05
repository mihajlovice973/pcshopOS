
-- =========================================================
-- pcshopOS: BOOT — ИНИЦИАЛИЗАЦИЯ GPU И SCREEN
-- =========================================================
-- Назначение:
--   Обнаружение графического процессора и экрана.
--   Автоматическая привязка GPU к доступному экрану.
--   Настройка текстового терминала.
--
-- Поддерживаемые компоненты:
--   GPU    — графический процессор.
--   Screen — экран.
--
-- Системные события:
--   component_available — компонент стал доступен.
--   gpu_bound           — GPU привязан к экрану.
--   term_available      — терминал стал доступен.
--
-- ВНИМАНИЕ:
--   pcshopOS использует только текстовый интерфейс.
--   GPU необходим для вывода текста в терминал.
-- =========================================================

local event = require("event")

-- =========================================================
-- ОБРАБОТЧИК ПОЯВЛЕНИЯ ОБОРУДОВАНИЯ
-- =========================================================

local function onComponentAvailable(_, componentType)

  -- Нас интересуют только GPU и Screen.
  if componentType ~= "gpu" and componentType ~= "screen" then
    return
  end

  -- Загружаем системные модули.
  local component = require("component")
  local tty = require("tty")

  -- -------------------------------------------------------
  -- ПРОВЕРКА ДОСТУПНОСТИ ОБОРУДОВАНИЯ
  -- -------------------------------------------------------

  if not component.isAvailable("gpu")
    or not component.isAvailable("screen") then
    return
  end

  -- Получаем основные компоненты.
  local gpu = component.gpu
  local screen = component.screen

  -- Дополнительная проверка компонентов.
  if not gpu or not screen then
    return
  end

  -- Получаем адрес экрана.
  local screenAddress = screen.address

  if not screenAddress then
    return
  end

  -- -------------------------------------------------------
  -- ПРИВЯЗКА GPU К ЭКРАНУ
  -- -------------------------------------------------------

  -- Проверяем текущую привязку GPU.
  local success, currentScreen = pcall(gpu.getScreen)

  if not success then
    return
  end

  -- Если GPU ещё не привязан к нужному экрану,
  -- выполняем привязку.
  if currentScreen ~= screenAddress then

    local bindSuccess, bindResult = pcall(
      gpu.bind,
      screenAddress
    )

    -- Не продолжаем инициализацию,
    -- если привязка завершилась ошибкой.
    if not bindSuccess or not bindResult then
      return
    end
  end

  -- -------------------------------------------------------
  -- ОПРЕДЕЛЕНИЕ ГЛУБИНЫ ЦВЕТА
  -- -------------------------------------------------------

  local depthSuccess, gpuDepth = pcall(gpu.getDepth)

  if not depthSuccess or type(gpuDepth) ~= "number"
    or gpuDepth < 1 then
    return
  end

  -- Переводим глубину цвета в количество цветов.
  local colorCount = math.floor(2 ^ gpuDepth)

  -- Настраиваем тип текстового терминала.
  os.setenv("TERM", "term-" .. colorCount .. "color")

  -- -------------------------------------------------------
  -- УВЕДОМЛЕНИЕ О ПРИВЯЗКЕ GPU
  -- -------------------------------------------------------

  event.push(
    "gpu_bound",
    gpu.address,
    screenAddress
  )

  -- -------------------------------------------------------
  -- ИНИЦИАЛИЗАЦИЯ ТЕРМИНАЛА
  -- -------------------------------------------------------

  -- Проверяем, какой GPU использует терминал.
  local ttySuccess, currentGPU = pcall(tty.gpu)

  if not ttySuccess then
    return
  end

  -- Если терминал использует другой GPU,
  -- переключаем его на новое устройство.
  if currentGPU ~= gpu then

    local bindSuccess = pcall(tty.bind, gpu)

    if not bindSuccess then
      return
    end

    -- Сообщаем системе о доступности терминала.
    event.push("term_available")
  end
end

-- =========================================================
-- РЕГИСТРАЦИЯ ОБРАБОТЧИКА
-- =========================================================

event.listen(
  "component_available",
  onComponentAvailable
)

-- =========================================================
-- ИНИЦИАЛИЗАЦИЯ ОБОРУДОВАНИЯ АКТИВИРОВАНА
-- =========================================================
