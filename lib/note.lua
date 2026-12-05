
--[[
  pcshopOS — Библиотека музыкальных нот
  -------------------------------------
  Преобразование музыкальных нот, MIDI-кодов
  и звуковых частот.

  Поддерживаемые возможности:
    note.midi()  — получение MIDI-кода;
    note.freq()  — получение частоты;
    note.name()  — получение названия ноты;
    note.ticks() — преобразование нотных тиков;
    note.play()  — воспроизведение ноты.

  Диапазон нот:
    MIDI 21–95.

  Поддерживаются:
    Диезы (#): C#4, F#3, A#5;
    Бемоли (b): Db4, Gb3, Bb5.

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local computer = require("computer")

local note = {}

-------------------------------------------------------------------------------
-- Внутренние таблицы
-------------------------------------------------------------------------------

-- Названия нот по порядку музыкальной гаммы.
local baseNotes = {
  "c", "c#", "d", "d#", "e", "f",
  "f#", "g", "g#", "a", "a#", "b"
}

-- Таблица соответствия названий нот MIDI-кодам.
local notes = {}

-- Обратная таблица: MIDI-код -> название ноты.
local reverseNotes = {}

-- Минимальный и максимальный поддерживаемые MIDI-коды.
local MIN_MIDI = 21
local MAX_MIDI = 95

local REFERENCE_MIDI = 69
local REFERENCE_FREQ = 440

local SEMITONES_PER_OCTAVE = 12

-------------------------------------------------------------------------------
-- Вспомогательные функции
-------------------------------------------------------------------------------

-- Проверяет, является ли число допустимым.
local function isValidNumber(value)
  return type(value) == "number"
    and value == value
    and value ~= math.huge
    and value ~= -math.huge
end

-- Преобразует MIDI-код в частоту.
local function midiToFrequency(midi)
  return REFERENCE_FREQ * 2 ^ (
    (midi - REFERENCE_MIDI) / SEMITONES_PER_OCTAVE
  )
end

-- Проверяет существование MIDI-кода в таблице нот.
local function isSupportedMidi(midi)
  return midi >= MIN_MIDI and midi <= MAX_MIDI
end

-------------------------------------------------------------------------------
-- Генерация таблицы музыкальных нот
-------------------------------------------------------------------------------

do
  local midi = MIN_MIDI

  -- Формируем последовательность нот от A0 до B6.
  for octave = 0, 6 do
    for _, name in ipairs(baseNotes) do

      -- Первые две ноты диапазона начинаются с A0.
      if octave == 0 and name:sub(1, 1) ~= "a"
        and name:sub(1, 1) ~= "b" then
        break
      end

      if midi > MAX_MIDI then
        break
      end

      local fullName = name .. tostring(octave)

      notes[fullName] = midi
      reverseNotes[midi] = fullName

      midi = midi + 1
    end

    if midi > MAX_MIDI then
      break
    end
  end

  -- Добавляем альтернативные названия через бемоли.
  -- Например:
  -- Db4 = C#4
  -- Eb4 = D#4
  -- Gb4 = F#4
  -- Ab4 = G#4
  -- Bb4 = A#4

  local flatAliases = {
    db = "c#",
    eb = "d#",
    gb = "f#",
    ab = "g#",
    bb = "a#"
  }

  for octave = 0, 6 do
    for flat, sharp in pairs(flatAliases) do
      local sharpName = sharp .. tostring(octave)
      local flatName = flat .. tostring(octave)

      local midiCode = notes[sharpName]

      if midiCode then
        notes[flatName] = midiCode
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Получение MIDI-кода
-------------------------------------------------------------------------------

-- Принимает:
--   Название ноты: "A4", "C#4", "Db4";
--   Частоту: 440, 261.63 и т. д.
--
-- Возвращает MIDI-код.

function note.midi(value)
  local valueType = type(value)

  if valueType == "string" then
    local name = string.lower(value)

    local midi = notes[name]

    if midi then
      return midi
    end

    error(
      "Неверное название ноты: "
      .. tostring(value)
      .. ". Используйте формат A4, C#4 или Db4.",
      2
    )

  elseif valueType == "number" then

    if not isValidNumber(value) or value <= 0 then
      error(
        "Частота должна быть положительным конечным числом.",
        2
      )
    end

    -- Сохраняем поведение оригинальной библиотеки:
    -- округление MIDI-кода вниз.
    return math.floor(
      SEMITONES_PER_OCTAVE
      * (math.log(value / REFERENCE_FREQ) / math.log(2))
      + REFERENCE_MIDI
    )

  end

  error(
    "Неверный тип аргумента. Ожидается название ноты или частота.",
    2
  )
end

-------------------------------------------------------------------------------
-- Получение частоты
-------------------------------------------------------------------------------

-- Принимает:
--   Название ноты: "A4", "C#4", "Db4";
--   MIDI-код: 69, 60 и т. д.
--
-- Возвращает частоту в герцах.

function note.freq(value)
  local valueType = type(value)

  if valueType == "string" then
    local midi = notes[string.lower(value)]

    if midi then
      return midiToFrequency(midi)
    end

    error(
      "Неизвестная музыкальная нота: "
      .. tostring(value),
      2
    )

  elseif valueType == "number" then

    if not isValidNumber(value) then
      error(
        "MIDI-код должен быть конечным числом.",
        2
      )
    end

    return midiToFrequency(value)
  end

  error(
    "Неверный тип аргумента. Ожидается название ноты или MIDI-код.",
    2
  )
end

-------------------------------------------------------------------------------
-- Получение названия ноты
-------------------------------------------------------------------------------

-- Принимает MIDI-код.
-- Возвращает название ноты.
--
-- Например:
--   69 -> A4
--   60 -> C4
--   61 -> C#4

function note.name(value)
  local midi = tonumber(value)

  if not isValidNumber(midi)
    or midi ~= math.floor(midi) then

    error(
      "MIDI-код должен быть целым числом.",
      2
    )
  end

  local name = reverseNotes[midi]

  if not name then
    error(
      "Нота с MIDI-кодом "
      .. tostring(midi)
      .. " отсутствует в поддерживаемом диапазоне.",
      2
    )
  end

  -- Преобразуем первую букву в верхний регистр.
  return string.upper(name:sub(1, 1)) .. name:sub(2)
end

-------------------------------------------------------------------------------
-- Преобразование нотных тиков Minecraft
-------------------------------------------------------------------------------

-- Преобразует:
--   Тики нотного блока (0–24) в MIDI (34–58);
--   MIDI (34–58) в тики нотного блока (0–24).

function note.ticks(value)
  if not isValidNumber(value) then
    error(
      "Количество тиков должно быть числом.",
      2
    )
  end

  if value ~= math.floor(value) then
    error(
      "Количество тиков должно быть целым числом.",
      2
    )
  end

  if value >= 0 and value <= 24 then
    return value + 34

  elseif value >= 34 and value <= 58 then
    return value - 34
  end

  error(
    "Недопустимое значение. Используйте диапазон 0–24 или 34–58.",
    2
  )
end

-------------------------------------------------------------------------------
-- Воспроизведение музыкальной ноты
-------------------------------------------------------------------------------

-- Принимает:
--   Название ноты или MIDI-код;
--   Продолжительность звука.
--
-- Примеры:
--   note.play("A4", 0.5)
--   note.play(69, 0.5)
--   note.play("C#4", 1)

function note.play(tone, duration)
  local frequency = note.freq(tone)

  -- Если продолжительность не указана,
  -- используем стандартную продолжительность computer.beep.
  if duration == nil then
    computer.beep(frequency)
    return true
  end

  if not isValidNumber(duration) or duration < 0 then
    error(
      "Продолжительность звука должна быть неотрицательным конечным числом.",
      2
    )
  end

  computer.beep(frequency, duration)

  return true
end

-------------------------------------------------------------------------------
-- Дополнительная информация
-------------------------------------------------------------------------------

-- Возвращает минимальный MIDI-код.
function note.minMidi()
  return MIN_MIDI
end

-- Возвращает максимальный MIDI-код.
function note.maxMidi()
  return MAX_MIDI
end

-- Возвращает количество поддерживаемых нот.
function note.count()
  return MAX_MIDI - MIN_MIDI + 1
end

-- Проверяет, существует ли название ноты.
function note.exists(value)
  if type(value) ~= "string" then
    return false
  end

  return notes[string.lower(value)] ~= nil
end

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return note
