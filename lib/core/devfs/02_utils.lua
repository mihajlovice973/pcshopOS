
-- =========================================================
-- pcshopOS: СПЕЦИАЛЬНЫЕ ВИРТУАЛЬНЫЕ УСТРОЙСТВА
-- =========================================================
-- Описание специальных файлов и устройств:
--
-- eeprom       - содержимое EEPROM.
-- eeprom-data  - пользовательские данные EEPROM.
-- null         - устройство, игнорирующее запись.
-- random       - генератор случайных байтов.
-- zero         - источник нулевых байтов.
--
-- Формат таблицы совместим с механизмом устройств
-- виртуальной файловой системы OpenComputers.
-- =========================================================

return
{
  -- =======================================================
  -- EEPROM
  -- =======================================================

  eeprom =
  {
    link = "components/by-type/eeprom/0/contents",

    isAvailable = function()
      local comp = require("component")
      return comp.list("eeprom")()
    end
  },

  -- =======================================================
  -- ДАННЫЕ EEPROM
  -- =======================================================

  ["eeprom-data"] =
  {
    link = "components/by-type/eeprom/0/data",

    isAvailable = function()
      local comp = require("component")
      return comp.list("eeprom")()
    end
  },

  -- =======================================================
  -- /dev/null
  -- =======================================================

  null =
  {
    open = function()
      return
      {
        -- Чтение возвращает nil.
        read = function() end,

        -- Запись игнорируется.
        write = function() end
      }
    end
  },

  -- =======================================================
  -- /dev/random
  -- =======================================================

  random =
  {
    open = function(mode)
      -- Устройство доступно только для чтения.
      if mode and not mode:match("r") then
        return nil, "Устройство доступно только для чтения"
      end

      return
      {
        read = function(_, n)
          -- Проверяем количество запрашиваемых байтов.
          if type(n) ~= "number" or n < 0 then
            return nil, "Некорректное количество байтов"
          end

          n = math.floor(n)

          local chars = {}

          for i = 1, n do
            chars[i] = string.char(math.random(0, 255))
          end

          return table.concat(chars)
        end
      }
    end
  },

  -- =======================================================
  -- /dev/zero
  -- =======================================================

  zero =
  {
    open = function()
      return
      {
        -- Возвращает указанное количество нулевых байтов.
        read = function(_, n)
          if type(n) ~= "number" or n < 0 then
            return nil, "Некорректное количество байтов"
          end

          n = math.floor(n)

          return ("\0"):rep(n)
        end,

        -- Запись игнорируется.
        write = function() end
      }
    end
  }
}
