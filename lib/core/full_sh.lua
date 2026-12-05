
-------------------------------------------------------------------------------
-- pcshopOS
-- Внутренняя командная оболочка
--
-- Модуль sh отвечает за:
--   • Перенаправление ввода и вывода.
--   • Обработку масок файлов (* и ?).
--   • Поиск исполняемых программ.
--   • Автодополнение команд и путей.
--   • Проверку синтаксиса конвейеров.
--   • Обработку операторов ;, && и ||.
--   • Логическое отрицание команд (!).
--   • Подстановку результатов других команд.
--
-- Совместимость: OpenComputers / OpenOS
-------------------------------------------------------------------------------

local fs = require("filesystem")
local process = require("process")
local shell = require("shell")
local text = require("text")
local tx = require("transforms")
local unicode = require("unicode")

local sh = require("sh")

local isWordOf = sh.internal.isWordOf

-------------------------------------------------------------------------------
-- Проверка результата выполнения команды.
-------------------------------------------------------------------------------

function sh.internal.command_passed(exitCode)
  return sh.internal.command_result_as_code(exitCode) == 0
end

-------------------------------------------------------------------------------
-- Создание списка перенаправлений ввода и вывода.
--
-- Обнаруживает конструкции:
--
--   command > file
--   command >> file
--   command < file
--   command 2> file
--   command 2>&1
--   command <&0
--
-- Найденные операторы удаляются из списка аргументов.
--
-- Возвращает:
--   redirects — таблица перенаправлений;
--   nil, error — при синтаксической ошибке.
-------------------------------------------------------------------------------

function sh.internal.buildCommandRedirects(words)
  checkArg(1, words, "table")

  local redirects = {}
  local index = 1

  local fromIO
  local toIO
  local mode

  local syntaxError = "syntax error near unexpected token "

  while true do
    local word = words[index]

    if not word then
      break
    end

    local part = word[1]

    -- Перенаправление должно быть отдельной незаключённой
    -- в кавычки частью команды.
    local token =
      not word[2] and part and not part.qr and part.txt or ""

    local _, _, fromIOTxt, modeTxt, toIOTxt =
      token:find("(%d*)([<>]>?)%&?(.*)")

    if modeTxt then
      if mode then
        return nil, syntaxError .. token
      end

      local modes = {
        ["<"] = "r",
        [">"] = "w",
        [">>"] = "a"
      }

      mode = modes[modeTxt]

      if not mode then
        return nil, syntaxError .. token
      end

      fromIO =
        fromIOTxt ~= "" and tonumber(fromIOTxt)
        or mode == "r" and 0
        or 1

      if not fromIO then
        return nil, syntaxError .. token
      end

      toIO = toIOTxt ~= "" and tonumber(toIOTxt)

    elseif mode then
      -- Следующее слово является целью перенаправления.
      local evaluated = sh.internal.evaluate({word})

      if not evaluated then
        return nil, string.format(
          "%s: ambiguous redirect",
          part and part.txt or ""
        )
      end

      if #evaluated ~= 1 then
        return nil, string.format(
          "%s: ambiguous redirect",
          part and part.txt or ""
        )
      end

      toIO = evaluated[1]

    else
      index = index + 1
    end

    if mode then
      table.remove(words, index)
    end

    if toIO then
      redirects[#redirects + 1] = {
        fromIO,
        toIO,
        mode
      }

      mode = nil
      toIO = nil
      fromIO = nil
    end
  end

  if mode then
    return nil, syntaxError .. "newline"
  end

  return redirects
end

-------------------------------------------------------------------------------
-- Открытие перенаправлений команд.
--
-- Перенаправления могут направлять поток:
--   • В другой файловый дескриптор.
--   • В файл.
--
-- Используется таблица IO текущего процесса.
-------------------------------------------------------------------------------

function sh.internal.openCommandRedirects(redirects)
  checkArg(1, redirects, "table")

  local info = process.info()
  local data = info and info.data

  if not data or type(data.io) ~= "table" then
    return nil, "Таблица потоков процесса недоступна"
  end

  local ios = data.io

  for _, redirect in ipairs(redirects) do
    local fromIO, toIO, mode = table.unpack(redirect)

    if type(toIO) == "number" then
      -- Перенаправление одного файлового дескриптора в другой.
      local source = ios[toIO]

      if not source then
        return nil, "Недопустимый файловый дескриптор: " .. toIO
      end

      local success, duplicated = pcall(io.dup, source)

      if not success or not duplicated then
        return nil, "Не удалось дублировать файловый дескриптор"
      end

      ios[fromIO] = duplicated

    else
      -- Перенаправление в файл.
      local file, reason = io.open(
        shell.resolve(toIO),
        mode
      )

      if not file then
        io.stderr:write(
          "Не удалось открыть файл '",
          tostring(toIO),
          "': ",
          tostring(reason),
          "\n"
        )

        os.exit(1)
      end

      ios[fromIO] = file
    end
  end

  return true
end

-------------------------------------------------------------------------------
-- Обработка файловых масок.
--
-- Поддерживаемые символы:
--   * — любое количество символов;
--   ? — один символ.
--
-- Маски внутри кавычек не обрабатываются.
-------------------------------------------------------------------------------

function sh.internal.glob(eword)
  checkArg(1, eword, "table")

  local globbers = {
    {"*", ".*"},
    {"?", "."}
  }

  local globPattern = ""
  local hasGlob = false

  for _, part in ipairs(eword) do
    local nextPart = part.txt

    if not part.qr then
      local escaped = text.escapeMagic(nextPart)
      nextPart = escaped

      for _, rule in ipairs(globbers) do
        -- Удаляем повторяющиеся символы маски.
        while true do
          local previous = nextPart

          nextPart = nextPart:gsub(
            text.escapeMagic(rule[1]):rep(2),
            rule[1]
          )

          if previous == nextPart then
            break
          end
        end

        -- Преобразуем маску в шаблон Lua.
        nextPart = nextPart:gsub(
          "%%%" .. rule[1],
          rule[2]
        )
      end

      hasGlob = hasGlob or nextPart ~= escaped
    end

    globPattern = globPattern .. nextPart
  end

  if not hasGlob then
    return {eword.txt}
  end

  local segments = text.split(
    globPattern,
    {"/"},
    true
  )

  local hidden = tx.foreach(
    segments,
    function(segment)
      return segment:match("^%%%.") == nil
    end
  )

  local function isVisible(name, index)
    return not hidden[index] or name:match("^%.") == nil
  end

  local function isMagical(segment)
    for _, rule in ipairs(globbers) do
      if (" " .. segment):match(
        "[^%%]" .. text.escapeMagic(rule[2])
      ) then
        return true
      end
    end

    return false
  end

  local absolute = globPattern:sub(1, 1) == "/"

  local root = absolute
    and ""
    or shell.getWorkingDirectory():gsub("([^/])$", "%1/")

  local paths = {
    absolute and "/" or ""
  }

  local separator = ""

  for index, segment in ipairs(segments) do
    local enclosedPattern = string.format(
      "^(%s)/?$",
      segment
    )

    local nextPaths = {}

    for _, path in ipairs(paths) do
      if fs.isDirectory(root .. path) then
        if isMagical(segment) then
          for file in fs.list(root .. path) do
            if file:match(enclosedPattern)
              and isVisible(file, index) then

              nextPaths[#nextPaths + 1] =
                path
                .. separator
                .. file:gsub("/+$", "")
            end
          end

        else
          local plain = text.removeEscapes(segment)

          local filePath =
            root .. path .. separator .. plain

          local hit =
            path
            .. separator
            .. plain:gsub("/+$", "")

          if fs.exists(filePath) then
            nextPaths[#nextPaths + 1] = hit
          end
        end
      end
    end

    paths = nextPaths

    if not next(paths) then
      return {eword.txt}
    end

    separator = "/"
  end

  return paths
end

-------------------------------------------------------------------------------
-- Поиск программ для автодополнения.
--
-- Учитывает:
--   • Псевдонимы команд.
--   • Исполняемые файлы из PATH.
-------------------------------------------------------------------------------

function sh.getMatchingPrograms(baseName)
  if type(baseName) ~= "string" or baseName == "" then
    return {}
  end

  local result = {}
  local resultKeys = {}

  local function check(key)
    if type(key) == "string"
      and key:find(baseName, 1, true) == 1
      and not resultKeys[key] then

      result[#result + 1] = key
      resultKeys[key] = true
    end
  end

  -- Проверяем псевдонимы.
  for alias in shell.aliases() do
    check(alias)
  end

  -- Проверяем каталоги PATH.
  local path = os.getenv("PATH") or ""

  for basePath in path:gmatch("[^:]+") do
    local resolved = shell.resolve(basePath)

    if fs.isDirectory(resolved) then
      for file in fs.list(resolved) do
        check(file:gsub("%.lua$", ""))
      end
    end
  end

  return result
end

-------------------------------------------------------------------------------
-- Поиск файлов и каталогов для автодополнения.
--
-- Возвращает список подходящих путей.
-------------------------------------------------------------------------------

function sh.getMatchingFiles(partialPath)
  checkArg(1, partialPath, "string")

  local name = partialPath:gsub("^.*/", "")

  local basePath = unicode.sub(
    partialPath,
    1,
    -unicode.len(name) - 1
  )

  local resolvedPath = shell.resolve(basePath)

  local result = {}
  local baseName

  if not fs.isDirectory(resolvedPath) then
    return result
  end

  -- Если имя отсутствует, показываем содержимое каталога.
  if name == "" then
    baseName = "^(.-)/?$"
  else
    baseName = "^(" .. text.escapeMagic(name) .. ".-)/?$"
  end

  for file in fs.list(resolvedPath) do
    local match = file:match(baseName)

    if match then
      result[#result + 1] =
        basePath .. match:gsub("(%s)", "\\%1")
    end
  end

  -- Если найден только один каталог, добавляем /.
  if #result == 1
    and fs.isDirectory(shell.resolve(result[1])) then

    result[1] = result[1] .. "/"
  end

  return result
end

-------------------------------------------------------------------------------
-- Разбор строки для автодополнения.
--
-- Учитывает:
--   • Разделители команд.
--   • Незакрытые кавычки.
--   • Пробелы после аргументов.
--   • Положение текущей команды.
-------------------------------------------------------------------------------

function sh.internal.hintHandlerSplit(line)
  -- Незавершённое экранирование.
  if line:match("\\$") then
    return nil
  end

  local splits = text.internal.tokenize(
    line,
    {show_escapes = true}
  )

  if not splits then
    return nil
  end

  local count = #splits
  local lastClose = 0

  -- Ищем последний разделитель команд.
  for index = count, 1, -1 do
    if isWordOf(
      splits[index],
      {";", "&&", "||", "|"}
    ) then
      lastClose = index
      break
    end
  end

  if lastClose == count then
    return nil
  end

  local lastWord = splits[count]

  local normal = text.internal.normalize(
    {lastWord}
  )[1]

  -- После пробела ожидается следующий аргумент.
  if unicode.sub(line, -unicode.len(normal)) ~= normal then
    return line, nil, ""
  end

  local prefix = unicode.sub(
    line,
    1,
    -unicode.len(normal) - 1
  )

  normal = text.internal.normalize(
    text.internal.tokenize(normal),
    true
  )[1]

  if lastClose == count - 1 then
    return prefix, normal, nil
  end

  return prefix, nil, normal
end

-------------------------------------------------------------------------------
-- Реализация автодополнения.
--
-- fullLine — полная строка терминала.
-- cursor   — позиция курсора.
-------------------------------------------------------------------------------

function sh.internal.hintHandlerImpl(fullLine, cursor)
  checkArg(1, fullLine, "string")
  checkArg(2, cursor, "number")

  local line = unicode.sub(
    fullLine,
    1,
    cursor - 1
  )

  local suffix = unicode.sub(
    fullLine,
    cursor
  )

  local previous, command, argument =
    sh.internal.hintHandlerSplit(line)

  if not previous then
    return {}
  end

  local result

  local searchInPath =
    command ~= nil
    and not command:find("/", 1, true)

  if searchInPath then
    result = sh.getMatchingPrograms(command)

  else
    -- Автодополнение значений после знака равенства.
    if argument then
      local equalIndex = argument:find("=[^=]*$")

      if equalIndex then
        previous = previous .. unicode.sub(
          argument,
          1,
          equalIndex
        )

        argument = unicode.sub(
          argument,
          equalIndex + 1
        )
      end
    end

    result = sh.getMatchingFiles(command or argument)
  end

  local resultSuffix = suffix

  -- Добавляем пробел после однозначного результата.
  -- Скобки исправляют приоритет логических операторов.
  if #result > 0
    and (
      searchInPath
      or (
        unicode.sub(result[1], -1) ~= "/"
        and not suffix:sub(1, 1):match("%s")
        and #result == 1
      )
    ) then

    resultSuffix = " " .. resultSuffix
  end

  table.sort(result)

  for index = 1, #result do
    result[index] =
      previous .. result[index] .. resultSuffix
  end

  return result
end

-------------------------------------------------------------------------------
-- Проверка синтаксиса конвейеров.
--
-- Запрещает:
--   • Конвейер в начале команды.
--   • Два последовательных оператора конвейера.
--   • Конвейер в конце команды.
--
-- Операторы внутри кавычек не считаются разделителями.
-------------------------------------------------------------------------------

function sh.internal.hasValidPiping(words, pipes)
  checkArg(1, words, "table")
  checkArg(2, pipes, "table", "nil")

  if #words == 0 then
    return true
  end

  local semiSplit = tx.first(
    text.syntax,
    {{";"}}
  )

  pipes = pipes or tx.sub(
    text.syntax,
    semiSplit + 1
  )

  local state = ""

  for wordIndex = 1, #words do
    local word = words[wordIndex]

    for partIndex = 1, #word do
      local part = word[partIndex]

      if part.qr then
        state = nil

      elseif part.txt == "" then
        state = nil

      elseif #text.split(part.txt, pipes, true) == 0 then
        local previous = state

        state = part.txt

        if previous then
          word = nil
          break
        end

      else
        state = nil
      end
    end

    if not word then
      break
    end
  end

  if state then
    return false,
      "syntax error near unexpected token " .. state
  end

  return true
end

-------------------------------------------------------------------------------
-- Обработка логических операторов.
--
-- Поддерживаются:
--   command1 && command2
--   command1 || command2
--   ! command
--
-- && — выполнить следующую команду, если предыдущая успешна.
-- || — выполнить следующую команду, если предыдущая завершилась ошибкой.
-- !  — инвертировать результат.
-------------------------------------------------------------------------------

function sh.internal.boolean_executor(chains, predicator)
  local function notGate(result, reason)
    return sh.internal.command_passed(result) and 1 or 0, reason
  end

  local last = true
  local lastReason

  local booleanStage = 1
  local negationStage = 2
  local commandStage = 0

  local stage = negationStage
  local skip = false

  for chainIndex = 1, #chains do
    local nextChain = chains[chainIndex]

    local single =
      #nextChain == 1
      and #nextChain[1] == 1
      and not nextChain[1][1].qr
      and nextChain[1][1].txt

    if single == "||" then
      if stage ~= commandStage then
        return nil,
          "syntax error near unexpected token '" .. single .. "'"
      end

      if sh.internal.command_passed(last) then
        skip = true
      end

      stage = booleanStage

    elseif single == "&&" then
      if stage ~= commandStage then
        return nil,
          "syntax error near unexpected token '" .. single .. "'"
      end

      if not sh.internal.command_passed(last) then
        skip = true
      end

      stage = booleanStage

    elseif not skip then
      local previousCount = #nextChain

      local negate = sh.internal.remove_negation(nextChain)
      local chomped = previousCount ~= #nextChain

      if negate then
        local previousPredicator = predicator

        predicator = function(n, i)
          local result, reason = notGate(
            previousPredicator(n, i)
          )

          predicator = previousPredicator

          return result, reason
        end
      end

      if chomped then
        stage = negationStage
      end

      if #nextChain > 0 then
        last, lastReason = predicator(
          nextChain,
          chainIndex
        )

        stage = commandStage
      end

    else
      skip = false
      stage = commandStage
    end
  end

  if stage == negationStage then
    last = notGate(last)
  end

  return last, lastReason
end

-------------------------------------------------------------------------------
-- Разделение команд по точке с запятой.
-------------------------------------------------------------------------------

function sh.internal.splitStatements(words, semicolon)
  checkArg(1, words, "table")
  checkArg(2, semicolon, "string", "nil")

  semicolon = semicolon or ";"

  return tx.partition(
    words,
    function(word, index)
      if isWordOf(word, {semicolon}) then
        return index, index
      end
    end,
    true
  )
end

-------------------------------------------------------------------------------
-- Разделение команд по оператору конвейера.
--
-- По умолчанию используется символ |.
-------------------------------------------------------------------------------

function sh.internal.splitChains(source, pipe)
  checkArg(1, source, "table")
  checkArg(2, pipe, "string", "nil")

  pipe = pipe or "|"

  return tx.partition(
    source,
    function(word)
      if isWordOf(word, {pipe}) then
        return true
      end
    end,
    true
  )
end

-------------------------------------------------------------------------------
-- Группировка команд по логическим операторам.
-------------------------------------------------------------------------------

function sh.internal.groupChains(source)
  checkArg(1, source, "table")

  return tx.partition(
    source,
    function(word)
      return isWordOf(word, {"&&", "||"})
    end
  )
end

-------------------------------------------------------------------------------
-- Удаление логического отрицания.
--
-- Поддерживает несколько последовательных !.
-------------------------------------------------------------------------------

function sh.internal.remove_negation(chain)
  if isWordOf(chain[1], {"!"}) then
    table.remove(chain, 1)

    return not sh.internal.remove_negation(chain)
  end

  return false
end

-------------------------------------------------------------------------------
-- Выполнение сложной команды.
--
-- Обрабатывает:
--   • Несколько инструкций через ;
--   • Логические операторы;
--   • Конвейеры.
--
-- Перед выполнением проверяется синтаксис всех конвейеров.
-------------------------------------------------------------------------------

function sh.internal.execute_complex(words, eargs, env)
  -- Сначала разделяем инструкции.
  local statements = sh.internal.splitStatements(words)

  -- Проверяем синтаксис до выполнения команд.
  for index = 1, #statements do
    local valid, reason =
      sh.internal.hasValidPiping(statements[index])

    if not valid then
      return nil, reason
    end
  end

  -- Выполняем инструкции последовательно.
  for statementIndex = 1, #statements do
    local statement = statements[statementIndex]

    local chains = sh.internal.groupChains(statement)

    local lastCode, reason =
      sh.internal.boolean_executor(
        chains,
        function(chain, chainIndex)
          local pipeParts =
            sh.internal.splitChains(chain)

          local nextArgs =
            chainIndex == #chains
            and statementIndex == #statements
            and eargs
            or {}

          return sh.internal.executePipes(
            pipeParts,
            nextArgs,
            env
          )
        end
      )

    sh.internal.ec.last =
      sh.internal.command_result_as_code(lastCode, reason)
  end

  return sh.internal.ec.last == 0
end

-------------------------------------------------------------------------------
-- Обработка аргументов команды.
--
-- Выполняет:
--   • Поиск перенаправлений.
--   • Подстановку команд.
--   • Раскрытие переменных.
--   • Обработку файловых масок.
--
-- Возвращает:
--   args      — готовые аргументы;
--   redirects — перенаправления потоков.
-------------------------------------------------------------------------------

function sh.internal.evaluate(words)
  checkArg(1, words, "table")

  local redirects, reason =
    sh.internal.buildCommandRedirects(words)

  if not redirects then
    return nil, reason
  end

  -- Подстановка результатов команд.
  do
    local normalized = text.internal.normalize(words)
    local commandText = table.concat(normalized, " ")

    local substituted = sh.internal.parse_sub(commandText)

    if substituted ~= commandText then
      local parsed, parseReason =
        text.internal.tokenize(substituted)

      if not parsed then
        return nil, parseReason
      end

      words = parsed
    end
  end

  -- Раскрытие переменных окружения.
  local repack = false

  for _, word in ipairs(words) do
    for _, part in ipairs(word) do
      if not (part.qr or {})[3] then
        local expanded = sh.expand(part.txt)

        if expanded ~= part.txt then
          part.txt = expanded
          repack = true
        end
      end
    end
  end

  -- Повторный разбор после раскрытия переменных.
  if repack then
    local normalized = text.internal.normalize(words)
    local commandText = table.concat(normalized, " ")

    local parsed, parseReason =
      text.internal.tokenize(commandText)

    if not parsed then
      return nil, parseReason
    end

    words = parsed
  end

  -- Формирование итоговых аргументов.
  local args = {}

  for _, word in ipairs(words) do
    local eword = {
      txt = ""
    }

    for _, part in ipairs(word) do
      eword.txt = eword.txt .. part.txt

      eword[#eword + 1] = {
        qr = part.qr,
        txt = part.txt
      }
    end

    local expanded = sh.internal.glob(eword)

    for _, argument in ipairs(expanded) do
      args[#args + 1] = argument
    end
  end

  return args, redirects
end

-------------------------------------------------------------------------------
-- Подстановка результатов выполнения команд.
--
-- Используется обратный апостроф:
--
--   echo `date`
--
-- Результат команды вставляется в исходную строку.
-- Завершающие символы новой строки удаляются.
-------------------------------------------------------------------------------

function sh.internal.parse_sub(input, quotes)
  checkArg(1, input, "string")
  checkArg(2, quotes, "table", "nil")

  -- Если подстановка находится внутри кавычек,
  -- сохраняем её границы до обработки.
  if quotes and quotes[1] == "`" then
    input = string.format("`%s`", input)

    quotes[1] = ""
    quotes[2] = ""
  end

  local packed = {}

  local index = 1
  local length = #input

  while index <= length do
    local first, last, capture =
      input:find("`([^`]*)`", index)

    if not first then
      packed[#packed + 1] = input:sub(index)
      break
    end

    -- Текст перед подстановкой.
    packed[#packed + 1] = input:sub(
      index,
      first - 1
    )

    -- Выполняем вложенную команду.
    local sub = io.popen(capture)

    if not sub then
      return nil, "Не удалось выполнить подстановку команды"
    end

    local result, readReason = sub:read("*a")
    local closeResult, closeReason = sub:close()

    if result == nil then
      return nil, readReason or "Ошибка чтения результата команды"
    end

    -- Удаляем завершающие переводы строк.
    packed[#packed + 1] = result:gsub("\n+$", "")

    index = last + 1
  end

  return table.concat(packed)
end
