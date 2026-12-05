
-- =========================================================
-- pcshopOS: DEVFS — АДАПТЕР ЭКРАНА
-- =========================================================
-- Предоставляет доступ к параметрам компонента screen:
--
-- aspectRatio       - соотношение сторон экрана.
-- keyboards         - список подключённых клавиатур.
-- on                - состояние экрана.
-- precise           - режим точного позиционирования.
-- touchModeInverted - инвертированный режим сенсорного ввода.
-- =========================================================

local adapter_api = ...

return function(proxy)
  return
  {
    -- =====================================================
    -- СООТНОШЕНИЕ СТОРОН
    -- =====================================================

    aspectRatio =
    {
      proxy.getAspectRatio()
    },

    -- =====================================================
    -- ПОДКЛЮЧЁННЫЕ КЛАВИАТУРЫ
    -- =====================================================

    keyboards =
    {
      read = function()
        local keyboards = {}

        for _, keyboardAddress in ipairs(proxy.getKeyboards()) do
          table.insert(keyboards, keyboardAddress)
        end

        return table.concat(keyboards, "\n")
      end
    },

    -- =====================================================
    -- СОСТОЯНИЕ ЭКРАНА
    -- =====================================================

    -- turnOn и turnOff используются для переключения.
    on = adapter_api.create_toggle(
      proxy.isOn,
      proxy.turnOn,
      proxy.turnOff
    ),

    -- =====================================================
    -- ТОЧНОЕ ПОЗИЦИОНИРОВАНИЕ
    -- =====================================================

    precise = adapter_api.create_toggle(
      proxy.isPrecise,
      proxy.setPrecise
    ),

    -- =====================================================
    -- СЕНСОРНЫЙ РЕЖИМ
    -- =====================================================

    touchModeInverted = adapter_api.create_toggle(
      proxy.isTouchModeInverted,
      proxy.setTouchModeInverted
    )
  }
end
