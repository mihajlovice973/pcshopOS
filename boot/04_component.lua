
-- =========================================================
-- pcshopOS: BOOT — УПРАВЛЕНИЕ ОСНОВНЫМИ УСТРОЙСТВАМИ
-- =========================================================
-- Назначение:
--   Управление основными компонентами компьютера.
--   Автоматический выбор Primary-устройств.
--   Обработка подключения и отключения оборудования.
--   Выбор подходящей клавиатуры для основного экрана.
--
-- Основные функции:
--   component.getPrimary() — получение основного устройства.
--   component.setPrimary() — назначение основного устройства.
--   component.isPrimary()  — проверка основного устройства.
--   component.isAvailable() — проверка доступности компонента.
--
-- Системные события:
--   component_added       — подключение компонента.
--   component_removed     — отключение компонента.
--   component_available   — устройство стало основным.
--   component_unavailable — устройство перестало быть основным.
--
-- =========================================================

local component = require("component")
local computer = require("computer")
local event = require("event")

-- Устройства, ожидающие назначения основными.
local adding = {}

-- Текущие основные устройства.
local primaries = {}

-- =========================================================
-- ДОСТУП К ОСНОВНЫМ УСТРОЙСТВАМ ЧЕРЕЗ COMPONENT
-- =========================================================

-- Позволяет обращаться к основному устройству напрямую:
--
--   component.modem.open(123)
--
-- Вместо:
--
--   component.getPrimary("modem").open(123)
--
-- Это сокращает запись и делает код удобнее.

setmetatable(component, {

  __index = function(_, key)
    return component.getPrimary(key)
  end,

  -- Объединяем обычные компоненты и основные устройства
  -- при переборе таблицы component.
  __pairs = function(self)

    local primaryPhase = false

    return function(_, key)

      if primaryPhase then
        return next(primaries, key)
      end

      local componentKey, componentValue = next(self, key)

      if not componentKey then
        primaryPhase = true
        return next(primaries)
      end

      return componentKey, componentValue
    end
  end
})

-- =========================================================
-- ПОИСК КОМПОНЕНТА ПО АДРЕСУ ИЛИ ЕГО НАЧАЛУ
-- =========================================================

function component.get(address, componentType)

  checkArg(1, address, "string")
  checkArg(2, componentType, "string", "nil")

  -- Ищем компонент среди доступных устройств.
  for componentAddress in component.list(componentType, true) do

    -- Разрешаем использовать сокращённый адрес.
    if componentAddress:sub(1, #address) == address then
      return componentAddress
    end
  end

  return nil, "no such component"
end

-- =========================================================
-- ПРОВЕРКА ДОСТУПНОСТИ ТИПА КОМПОНЕНТА
-- =========================================================

function component.isAvailable(componentType)

  checkArg(1, componentType, "string")

  -- Если основное устройство ещё не назначено
  -- и назначение не выполняется, пробуем выбрать
  -- первый доступный компонент данного типа.
  if not primaries[componentType]
    and not adding[componentType] then

    -- Это также предотвращает повторные попытки
    -- создания прокси при нехватке памяти.
    --
    -- Повторное создание прокси в условиях OOM
    -- может только усугубить ситуацию.

    component.setPrimary(
      componentType,
      component.list(componentType, true)()
    )
  end

  return primaries[componentType] ~= nil
end

-- =========================================================
-- ПРОВЕРКА, ЯВЛЯЕТСЯ ЛИ УСТРОЙСТВО ОСНОВНЫМ
-- =========================================================

function component.isPrimary(address)

  local componentType = component.type(address)

  if componentType then

    if component.isAvailable(componentType) then

      return primaries[componentType].address == address
    end
  end

  return false
end

-- =========================================================
-- ПОЛУЧЕНИЕ ОСНОВНОГО УСТРОЙСТВА
-- =========================================================

function component.getPrimary(componentType)

  checkArg(1, componentType, "string")

  assert(
    component.isAvailable(componentType),
    "no primary '" .. componentType .. "' available"
  )

  return primaries[componentType]
end

-- =========================================================
-- НАЗНАЧЕНИЕ ОСНОВНОГО УСТРОЙСТВА
-- =========================================================

function component.setPrimary(componentType, address)

  checkArg(1, componentType, "string")
  checkArg(2, address, "string", "nil")

  -- Если передан адрес, проверяем существование компонента
  -- и соответствие его типа.
  if address ~= nil then

    address = component.get(address, componentType)

    assert(address, "no such component")
  end

  local previousPrimary = primaries[componentType]

  -- Устройство уже является основным.
  if previousPrimary and address == previousPrimary.address then
    return
  end

  local pendingPrimary = adding[componentType]

  -- Устройство уже ожидает назначения основным.
  if pendingPrimary and address == pendingPrimary.address then
    return
  end

  -- Отменяем предыдущее отложенное назначение.
  if pendingPrimary then
    event.cancel(pendingPrimary.timer)
  end

  -- Сбрасываем текущее состояние.
  primaries[componentType] = nil
  adding[componentType] = nil

  -- Создаём прокси нового основного устройства.
  local primary = address and component.proxy(address) or nil

  -- Уведомляем систему о потере предыдущего
  -- основного устройства.
  if previousPrimary then

    computer.pushSignal(
      "component_unavailable",
      componentType
    )
  end

  if primary then

    -- Если ранее существовало основное устройство
    -- или выполнялось другое назначение, используем
    -- небольшую задержку перед переключением.
    if previousPrimary or pendingPrimary then

      adding[componentType] = {
        address = address,
        proxy = primary,

        timer = event.timer(0.1, function()

          -- Завершаем отложенное назначение.
          adding[componentType] = nil
          primaries[componentType] = primary

          -- Сообщаем системе о доступности устройства.
          computer.pushSignal(
            "component_available",
            componentType
          )
        end)
      }

    else

      -- Первичное назначение выполняется сразу.
      primaries[componentType] = primary

      computer.pushSignal(
        "component_available",
        componentType
      )
    end
  end
end

-- =========================================================
-- ОБРАБОТКА ПОДКЛЮЧЕНИЯ НОВОГО КОМПОНЕНТА
-- =========================================================

local function onComponentAdded(_, address, componentType)

  -- Получаем текущее основное устройство
  -- или устройство, ожидающее назначения.
  local previous = primaries[componentType]
    or (adding[componentType] and adding[componentType].proxy)

  if previous then

    -- -----------------------------------------------------
    -- СПЕЦИАЛЬНАЯ ОБРАБОТКА ЭКРАНОВ
    -- -----------------------------------------------------

    if componentType == "screen" then

      -- Если у текущего основного экрана нет клавиатуры,
      -- проверяем подключённую клавиатуру нового экрана.
      if #previous.getKeyboards() == 0 then

        local firstKeyboard =
          component.invoke(address, "getKeyboards")[1]

        if firstKeyboard then

          -- Назначаем клавиатуру нового экрана основной.
          component.setPrimary(
            "keyboard",
            firstKeyboard
          )

          -- Новый экран предпочтительнее предыдущего.
          previous = nil
        end
      end

    -- -----------------------------------------------------
    -- СПЕЦИАЛЬНАЯ ОБРАБОТКА КЛАВИАТУР
    -- -----------------------------------------------------

    elseif componentType == "keyboard" then

      -- Если подключённая клавиатура уже является
      -- основной, ничего менять не требуется.
      if address ~= previous.address then

        -- Получаем основной экран или экран,
        -- ожидающий назначения.
        local currentScreen = primaries.screen
          or (adding.screen and adding.screen.proxy)

        -- Без основного экрана невозможно определить,
        -- какая клавиатура предпочтительнее.
        if currentScreen then

          -- Клавиатура нового компонента должна
          -- принадлежать основному экрану.
          --
          -- При этом предпочтение отдаётся первой
          -- клавиатуре, подключённой к экрану.
          --
          -- Порядок появления событий оборудования
          -- не гарантирует порядок обнаружения клавиатур.

          previous = address ~= currentScreen.getKeyboards()[1]
        end
      end
    end
  end

  -- Если более подходящего основного устройства нет,
  -- назначаем подключённый компонент основным.
  if not previous then

    component.setPrimary(
      componentType,
      address
    )
  end
end

-- =========================================================
-- ОБРАБОТКА ОТКЛЮЧЕНИЯ КОМПОНЕНТА
-- =========================================================

local function onComponentRemoved(_, address, componentType)

  local currentPrimary = primaries[componentType]
  local pendingPrimary = adding[componentType]

  -- Проверяем, являлось ли отключённое устройство
  -- основным или ожидало назначения основным.
  if
    (currentPrimary and currentPrimary.address == address)
    or
    (pendingPrimary and pendingPrimary.address == address)
  then

    -- Ищем следующий доступный компонент.
    local nextAddress = component.list(componentType, true)()

    -- Назначаем новое основное устройство.
    component.setPrimary(
      componentType,
      nextAddress
    )

    -- -----------------------------------------------------
    -- ВОССТАНОВЛЕНИЕ КЛАВИАТУРЫ ДЛЯ НОВОГО ЭКРАНА
    -- -----------------------------------------------------

    if componentType == "screen" and nextAddress then

      -- Получаем прокси нового основного экрана.
      local screenProxy = primaries.screen
        or (adding.screen and adding.screen.proxy)

      if screenProxy then

        -- Получаем первую клавиатуру нового экрана.
        -- Вызов getKeyboards является относительно
        -- затратной операцией, поэтому используем
        -- его только при смене основного экрана.
        local nextKeyboard = screenProxy.getKeyboards()[1]

        local previousKeyboard = primaries.keyboard
          or adding.keyboard

        -- Если новый экран имеет клавиатуру,
        -- и она отличается от предыдущей,
        -- назначаем её основной.
        if nextKeyboard
          and (
            not previousKeyboard
            or previousKeyboard.address ~= nextKeyboard
          )
        then

          component.setPrimary(
            "keyboard",
            nextKeyboard
          )
        end
      end
    end
  end
end

-- =========================================================
-- РЕГИСТРАЦИЯ ОБРАБОТЧИКОВ ОБОРУДОВАНИЯ
-- =========================================================

event.listen(
  "component_added",
  onComponentAdded
)

event.listen(
  "component_removed",
  onComponentRemoved
)

-- =========================================================
-- ВОССТАНОВЛЕНИЕ ОСНОВНОГО ЭКРАНА ЗАГРУЗКИ
-- =========================================================

-- Если загрузчик заранее определил экран,
-- назначаем его основным.
if _G.boot_screen then

  component.setPrimary(
    "screen",
    _G.boot_screen
  )
end

-- Освобождаем временную ссылку загрузчика.
_G.boot_screen = nil

-- =========================================================
-- УПРАВЛЕНИЕ ОСНОВНЫМИ УСТРОЙСТВАМИ АКТИВИРОВАНО
-- =========================================================
