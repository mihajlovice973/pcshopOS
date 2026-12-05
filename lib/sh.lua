
--[[
  pcshopOS
  Системный командный интерпретатор.

  Назначение:
  - Выполнение команд.
  - Раскрытие псевдонимов.
  - Подстановка переменных окружения.
  - Обработка кодов завершения.
  - Создание процессов для запуска программ.
  - Выполнение командных конвейеров.
  - Подготовка перенаправлений ввода и вывода.
  - Обработка сложных команд.
  - Передача подсказок командной оболочке.

  Поддерживаемые операторы:
  ;   — разделитель команд;
  &&  — выполнение при успехе;
  ||  — выполнение при ошибке;
  |   — передача вывода следующей команде;
  >   — перенаправление вывода;
  >>  — добавление вывода в файл;
  <   — перенаправление ввода.

  Поддерживаемые подстановки:
  $VARIABLE
  ${VARIABLE}
  $?

  Совместимость:
  - Minecraft OpenComputers
  - OpenOS
  - Lua 5.2

  Зависимости:
  - process
  - shell
  - text
  - transforms
  - pipe
  - /lib/core/full_sh.lua

  Важно:
  Публичный API сохранён.
]]

local process = require("process")
local shell = require("shell")
local text = require("text")
local tx = require("transforms")

local sh = {}
sh.internal = {}

local string = string
local table = table
local type = type
local tostring = tostring
local os = os
local io = io

-- =========================================================
-- Проверка текстового слова
-- =========================================================

-- Проверяет, соответствует ли слово одному
-- из переданных специальных операторов.
--
-- Слова внутри кавычек не считаются операторами.

function sh.internal.isWordOf(w, values)
  return w
    and #w == 1
    and not w[1].qr
    and tx.first(values, {{w[1].txt}}) ~= nil
end

local isWordOf = sh.internal.isWordOf

-- =========================================================
-- Коды завершения команд
-- =========================================================

sh.internal.ec = {}

-- Код ошибки разбора команды.
sh.internal.ec.parseCommand = 127

-- Код завершения последней команды.
sh.internal.ec.last = 0

-- Возвращает код завершения последней команды.

function sh.getLastExitCode()
  return sh.internal.ec.last
end

-- Преобразует результат выполнения Lua-функции
-- в код завершения командной оболочки.
--
-- false       -> 1
-- nil         -> 0
-- true        -> 0
-- number      -> переданный код
-- другие типы -> 2

function sh.internal.command_result_as_code(ec, reason)
  local code

  if ec == false then
    code = 1

  elseif ec == nil or ec == true then
    code = 0

  elseif type(ec) ~= "number" then
    code = 2

  else
    code = ec
  end

  -- Выводим причину ошибки.
  if reason and code ~= 0 then
    io.stderr:write(
      tostring(reason),
      "\n"
    )
  end

  return code
end

-- =========================================================
-- Раскрытие псевдонимов
-- =========================================================

-- Обрабатывает псевдонимы команд.
--
-- Псевдонимы раскрываются только в позиции команды.
-- Операторы оболочки не заменяются.
--
-- resolved хранит уже обработанные псевдонимы,
-- чтобы предотвращать бесконечное повторное раскрытие.

function sh.internal.resolveActions(input, resolved)
  resolved = resolved or {}

  local processed = {}
  local prevWasDelim = true

  -- Разбираем исходную строку.
  local words, reason = text.internal.tokenize(input)

  if not words then
    return nil, reason
  end

  while #words > 0 do
    local nextWord = table.remove(words, 1)

    -- Проверяем разделители команд.
    if isWordOf(nextWord, {
      ";",
      "&&",
      "||",
      "|"
    }) then

      prevWasDelim = true
      resolved = {}

    elseif prevWasDelim then

      prevWasDelim = false

      -- Проверяем, является ли слово командой.
      if nextWord
        and #nextWord == 1
        and not nextWord[1].qr then

        local key = nextWord[1].txt

        -- Специальная команда повторного выполнения.
        if key == "!" then
          prevWasDelim = true

        elseif not resolved[key] then

          -- Получаем псевдоним.
          resolved[key] = shell.getAlias(key)

          local value = resolved[key]

          if value and key ~= value then

            -- Рекурсивно раскрываем псевдоним.
            local replacementTokens, resolveReason =
              sh.internal.resolveActions(value, resolved)

            if not replacementTokens then
              return nil, resolveReason
            end

            -- Добавляем раскрытые слова перед
            -- оставшимися аргументами команды.
            words = tx.concat(
              replacementTokens,
              words
            )

            nextWord = table.remove(words, 1)
          end
        end
      end
    end

    processed[#processed + 1] = nextWord
  end

  return processed
end

-- =========================================================
-- Проверка имени переменной
-- =========================================================

-- Допустимые идентификаторы:
-- ABC
-- PATH
-- HOME
-- SERVER_NAME
--
-- Имя должно начинаться с буквы или подчёркивания.

function sh.internal.isIdentifier(key)
  if type(key) ~= "string" then
    return false
  end

  return key:match("^[%a_][%w_]*$") == key
end

-- =========================================================
-- Подстановка переменных окружения
-- =========================================================

-- Обрабатывает:
--
-- $HOME
-- $PATH
-- $?
-- ${HOME}
--
-- Неизвестные переменные заменяются пустой строкой.

function sh.expand(value)
  if type(value) ~= "string" then
    return value
  end

  local expanded = value

  -- Короткая форма: $VARIABLE и $?.
  expanded = expanded:gsub(
    "%$([_%w%?]+)",
    function(key)

      -- Код завершения предыдущей команды.
      if key == "?" then
        return tostring(sh.getLastExitCode())
      end

      return os.getenv(key) or ""
    end
  )

  -- Полная форма: ${VARIABLE}.
  --
  -- Используем шаблон [^}]* вместо (.*).
  -- Это предотвращает захват нескольких
  -- подстановок одной общей группой.

  expanded = expanded:gsub(
    "%${([^}]*)}",
    function(key)

      if sh.internal.isIdentifier(key) then
        return os.getenv(key) or ""
      end

      io.stderr:write(
        "Некорректная подстановка переменной: ${",
        key,
        "}\n"
      )

      os.exit(1)

      return ""
    end
  )

  return expanded
end

-- =========================================================
-- Создание процессов
-- =========================================================

-- Создаёт процессы для выполнения команд.
--
-- Каждый процесс получает:
-- - исполняемую программу;
-- - аргументы;
-- - собственное окружение;
-- - настройки перенаправления.
--
-- При ошибке создания одного из процессов
-- ранее созданные процессы закрываются.

function sh.internal.createThreads(commands, env, start_args)
  local threads = {}

  for i = 1, #commands do
    local command = commands[i]

    local program, args, redirects = table.unpack(command)

    local name = tostring(program)

    -- Окружение передаётся только для Lua-программ.
    local threadEnv =
      type(program) == "string" and env or nil

    local thread, reason = process.load(
      program or "/dev/null",
      threadEnv,

      function(...)

        -- Подготавливаем перенаправления.
        if redirects then
          sh.internal.openCommandRedirects(redirects)
        end

        -- Объединяем аргументы команды.
        args = tx.concat(
          args,
          start_args[i] or {},
          table.pack(...)
        )

        -- Обеспечиваем правильный порядок
        -- запуска процессов при использовании popen.
        io.write("")

        return table.unpack(
          args,
          1,
          args.n or #args
        )
      end,

      name
    )

    if not thread then

      -- Закрываем ранее созданные процессы.
      for _, createdThread in ipairs(threads) do
        process.internal.close(createdThread)
      end

      return nil, reason
    end

    threads[i] = thread
  end

  -- Создаём цепочку конвейера.
  if #threads > 1 then
    require("pipe").buildPipeChain(threads)
  end

  return threads
end

-- =========================================================
-- Выполнение конвейеров
-- =========================================================

-- Подготавливает команды к запуску.
--
-- Для каждой команды:
-- 1. Объединяет текстовые фрагменты.
-- 2. Определяет необходимость подстановок.
-- 3. Обрабатывает аргументы.
-- 4. Подготавливает перенаправления.
-- 5. Добавляет команду в список процессов.

function sh.internal.executePipes(pipeParts, eargs, env)
  local commands = {}

  for _, words in ipairs(pipeParts) do
    local args = {}
    local reparse

    -- Объединяем фрагменты каждого слова.
    for _, word in ipairs(words) do
      local value = ""

      for _, part in ipairs(word) do

        -- Проверяем, требуется ли повторная обработка.
        reparse = reparse
          or part.qr
          or part.txt:find("[%$%*%?<>]")

        value = value .. part.txt
      end

      args[#args + 1] = value
    end

    local redirects

    -- Выполняем расширенную обработку,
    -- если в команде присутствуют специальные конструкции.
    if reparse then

      args, redirects = sh.internal.evaluate(words)

      if not args then
        return false, redirects
      end
    end

    -- Формируем запись команды.
    commands[#commands + 1] = table.pack(
      table.remove(args, 1),
      args,
      redirects
    )
  end

  -- Создаём процессы и передаём аргументы
  -- последней команде конвейера.
  local threads, reason = sh.internal.createThreads(
    commands,
    env,
    {
      [#commands] = eargs
    }
  )

  if not threads then
    return false, reason
  end

  -- Запускаем первый процесс цепочки.
  return process.internal.continue(threads[1])
end

-- =========================================================
-- Выполнение команд
-- =========================================================

function sh.execute(env, command, ...)
  checkArg(2, command, "string")

  -- Игнорируем комментарии.
  if command:find("^%s*#") then
    return true, 0
  end

  -- Раскрываем псевдонимы.
  local words, reason =
    sh.internal.resolveActions(command)

  if type(words) ~= "table" then
    return words, reason

  elseif #words == 0 then
    return true
  end

  -- Сохраняем все аргументы, включая nil.
  local eargs = table.pack(...)

  -- Определяем, требуется ли сложный режим.
  --
  -- Простые команды не содержат операторов,
  -- подстановок или перенаправлений.

  if not command:find("[;%$&|!<>]") then

    sh.internal.ec.last =
      sh.internal.command_result_as_code(
        sh.internal.executePipes(
          {words},
          eargs,
          env
        )
      )

    return sh.internal.ec.last == 0
  end

  -- Сложные команды обрабатываются расширенным
  -- интерпретатором из full_sh.lua.
  return sh.internal.execute_complex(
    words,
    eargs,
    env
  )
end

-- =========================================================
-- Обработка подсказок
-- =========================================================

-- Передаёт строку ввода и позицию курсора
-- расширенному обработчику подсказок.

function sh.hintHandler(full_line, cursor)
  return sh.internal.hintHandlerImpl(
    full_line,
    cursor
  )
end

-- =========================================================
-- Подключение расширений
-- =========================================================

-- Дополнительная логика командной оболочки:
-- - разбор сложных команд;
-- - раскрытие шаблонов;
-- - перенаправления;
-- - конвейеры;
-- - обработка подсказок.

require("package").delay(
  sh,
  "/lib/core/full_sh.lua"
)

-- =========================================================
-- Экспорт библиотеки
-- =========================================================

return sh
