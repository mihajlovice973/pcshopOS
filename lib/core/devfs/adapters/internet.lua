
-- =========================================================
-- pcshopOS: DEVFS — АДАПТЕР ИНТЕРНЕТ-КОМПОНЕНТА
-- =========================================================
-- Предоставляет информацию о сетевых возможностях
-- компонента internet.
--
-- httpEnabled — доступность HTTP-запросов.
-- tcpEnabled  — доступность TCP-соединений.
--
-- Значения доступны только для чтения.
-- =========================================================

return function(proxy)
  -- Получаем текущее состояние сетевых функций.
  local http_enabled = proxy.isHttpEnabled()
  local tcp_enabled = proxy.isTcpEnabled()

  return
  {
    -- Доступность HTTP.
    httpEnabled =
    {
      http_enabled
    },

    -- Доступность TCP.
    tcpEnabled =
    {
      tcp_enabled
    }
  }
end
