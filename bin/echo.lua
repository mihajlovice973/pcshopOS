
-- =========================================================
-- pcshopOS: ECHO
-- =========================================================
-- Вывод текста в стандартный поток вывода.
--
-- Использование:
--   echo [параметры] [текст...]
--
-- Параметры:
--   -n          Не добавлять перевод строки.
--   -e          Обрабатывать управляющие последовательности.
--   -E          Не обрабатывать управляющие последовательности.
--   --help      Показать справку.
--   --version   Показать версию.
--
-- Поддерживаемые последовательности при -e:
--   \a    Звуковой сигнал
--   \b    Возврат на один символ
--   \c    Прекратить вывод и не добавлять перевод строки
--   \e    ESC (код 27)
--   \f    Перевод страницы
--   \n    Новая строка
--   \r    Возврат каретки
--   \t    Горизонтальная табуляция
--   \v    Вертикальная табуляция
--   \\    Обратная косая черта
--   \0NNN Символ с восьмеричным кодом NNN
--   \xHH  Символ с шестнадцатеричным кодом HH
--
-- =========================================================

local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
Использование:
  echo [параметры] [текст...]

Назначение:
  Выводит текст в стандартный поток вывода.

Параметры:
  -n          Не добавлять перевод строки.
  -e          Обрабатывать управляющие последовательности.
  -E          Не обрабатывать управляющие последовательности.
  --help      Показать эту справку.
  --version   Показать версию.

Управляющие последовательности (-e):
  \a          Звуковой сигнал.
  \b          Возврат на один символ.
  \c          Прекратить вывод без перевода строки.
  \e          Символ ESC (код 27).
  \f          Перевод страницы.
  \n          Новая строка.
  \r          Возврат каретки.
  \t          Горизонтальная табуляция.
  \v          Вертикальная табуляция.
  \\          Обратная косая черта.
  \0NNN       Символ с восьмеричным кодом.
  \xHH        Символ с шестнадцатеричным кодом.

Примеры:
  echo Привет, pcshopOS!
  echo -n Загрузка...
  echo -e "Первая строка\nВторая строка"
  echo -e "\e[32mГотово\e[0m"
  echo -E "\n" 

]])
end

-- =========================================================
-- ОБРАБОТКА УПРАВЛЯЮЩИХ ПОСЛЕДОВАТЕЛЬНОСТЕЙ
-- =========================================================

local escapeMap = {
  ["a"] = "\7",
  ["b"] = "\8",
  ["e"] = "\27",
  ["f"] = "\12",
  ["n"] = "\n",
  ["r"] = "\r",
  ["t"] = "\t",
  ["v"] = "\11",
  ["\\"] = "\\"
}

local function decodeEscapes(value)
  local result = {}
  local index = 1
  local length = #value

  while index <= length do
    local char = value:sub(index, index)

    if char ~= "\\" then
      result[#result + 1] = char
      index = index + 1
    else
      local nextChar = value:sub(index + 1, index + 1)

      if nextChar == "" then
        result[#result + 1] = "\\"
        index = index + 1

      elseif nextChar == "c" then
        return table.concat(result), true

      elseif nextChar == "0" then
        -- Восьмеричная последовательность: \0NNN.
        local digits = value:sub(index + 2, index + 4)
        local octal = digits:match("^([0-7][0-7]?[0-7]?)")

        if octal then
          local number = tonumber(octal, 8)

          if number and number <= 255 then
            result[#result + 1] = string.char(number)
            index = index + 2 + #octal
          else
            result[#result + 1] = "\\0" .. octal
            index = index + 2 + #octal
          end
        else
          result[#result + 1] = "\\0"
          index = index + 2
        end

      elseif nextChar == "x" then
        -- Шестнадцатеричная последовательность: \xHH.
        local digits = value:sub(index + 2, index + 3)
        local hex = digits:match("^([%da-fA-F][%da-fA-F])")

        if hex then
          result[#result + 1] = string.char(tonumber(hex, 16))
          index = index + 4
        else
          result[#result + 1] = "\\x"
          index = index + 2
        end

      else
        local replacement = escapeMap[nextChar]

        if replacement then
          result[#result + 1] = replacement
        else
          -- Неизвестные последовательности сохраняются.
          result[#result + 1] = "\\" .. nextChar
        end

        index = index + 2
      end
    end
  end

  return table.concat(result), false
end

-- =========================================================
-- ПОЛУЧЕНИЕ ПАРАМЕТРОВ
-- =========================================================

local args, options = shell.parse(...)

if not args or not options then
  io.stderr:write("echo: не удалось разобрать параметры.\n")
  return 1
end

if options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("echo для pcshopOS, версия ", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local noNewline = options.n
local interpretEscapes = options.e

if options.e and options.E then
  io.stderr:write("echo: параметры -e и -E нельзя использовать вместе.\n")
  return 1
end

-- Проверяем неизвестные параметры.
for key, value in pairs(options) do
  if key ~= "n" and key ~= "e" and key ~= "E"
    and key ~= "help" and key ~= "version" then

    io.stderr:write(
      "echo: неизвестный параметр: --",
      tostring(key),
      "\n"
    )

    return 1
  end
end

-- =========================================================
-- ФОРМИРОВАНИЕ ВЫВОДА
-- =========================================================

local output = table.concat(args, " ")
local stopOutput = false

if interpretEscapes then
  output, stopOutput = decodeEscapes(output)
end

-- =========================================================
-- ВЫВОД
-- =========================================================

local success, reason = pcall(function()
  io.write(output)

  if not noNewline and not stopOutput then
    io.write("\n")
  end
end)

if not success then
  io.stderr:write(
    "echo: ошибка вывода: ",
    tostring(reason),
    "\n"
  )

  return 1
end

return 0
