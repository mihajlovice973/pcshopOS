
-- =========================================================
-- pcshopOS: DEVFS — АДАПТЕР ГРАФИЧЕСКОГО ПРОЦЕССОРА
-- =========================================================
-- Предоставляет доступ к настройкам компонента gpu.
--
-- viewport       — область отображения.
-- resolution     — текущее разрешение.
-- maxResolution  — максимальное разрешение.
-- screen         — подключённый экран.
-- depth          — текущая глубина цвета.
-- maxDepth       — максимальная глубина цвета.
-- background     — цвет фона.
-- foreground     — цвет текста.
--
-- Для изменения параметров используются функции записи.
-- =========================================================

local adapter_api = ...

return function(proxy)

  -- Получаем адрес подключённого экрана.
  local screen_address = proxy.getScreen()

  -- Формируем относительный путь к экрану.
  local screen_link = screen_address
    and ("../" .. screen_address)

  return
  {
    -- =====================================================
    -- ОБЛАСТЬ ОТОБРАЖЕНИЯ
    -- =====================================================

    viewport =
    {
      write = adapter_api.createWriter(
        proxy.setViewport,
        2,
        "number",
        "number"
      ),

      proxy.getViewport()
    },

    -- =====================================================
    -- РАЗРЕШЕНИЕ GPU
    -- =====================================================

    resolution =
    {
      write = adapter_api.createWriter(
        proxy.setResolution,
        2,
        "number",
        "number"
      ),

      proxy.getResolution()
    },

    -- Максимально поддерживаемое разрешение.
    maxResolution =
    {
      proxy.maxResolution()
    },

    -- =====================================================
    -- ПОДКЛЮЧЁННЫЙ ЭКРАН
    -- =====================================================

    screen =
    {
      link = screen_link,
      isAvailable = proxy.getScreen
    },

    -- =====================================================
    -- ГЛУБИНА ЦВЕТА
    -- =====================================================

    depth =
    {
      write = adapter_api.createWriter(
        proxy.setDepth,
        1,
        "number"
      ),

      proxy.getDepth()
    },

    -- Максимальная глубина цвета.
    maxDepth =
    {
      proxy.maxDepth()
    },

    -- =====================================================
    -- ЦВЕТ ФОНА
    -- =====================================================

    background =
    {
      write = adapter_api.createWriter(
        proxy.setBackground,
        1,
        "number",
        "boolean"
      ),

      proxy.getBackground()
    },

    -- =====================================================
    -- ЦВЕТ ТЕКСТА
    -- =====================================================

    foreground =
    {
      write = adapter_api.createWriter(
        proxy.setForeground,
        1,
        "number",
        "boolean"
      ),

      proxy.getForeground()
    }
  }
end
