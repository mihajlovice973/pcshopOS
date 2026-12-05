
--[[
  pcshopOS — Библиотека битовых операций
  ---------------------------------------
  Реализация совместимости со стандартным API bit32
  для Lua 5.3 и более новых версий.

  Возможности:
    band     — побитовое И;
    bor      — побитовое ИЛИ;
    bxor     — побитовое исключающее ИЛИ;
    bnot     — побитовое НЕ;
    btest    — проверка битовых масок;
    extract  — извлечение битового поля;
    replace  — замена битового поля;
    lshift   — логический сдвиг влево;
    rshift   — логический сдвиг вправо;
    arshift  — арифметический сдвиг вправо;
    lrotate  — циклический сдвиг влево;
    rrotate  — циклический сдвиг вправо.

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
    Lua 5.3+.

  Примечание:
    Все результаты битовых операций ограничиваются
    диапазоном беззнакового 32-битного числа.
]]

local bit32 = {}

-------------------------------------------------------------------------------
-- Константы
-------------------------------------------------------------------------------

local UINT32_MASK = 0xFFFFFFFF
local BIT_WIDTH = 32

-------------------------------------------------------------------------------
-- Внутренние функции
-------------------------------------------------------------------------------

-- Приведение числа к беззнаковому 32-битному значению.
local function trim(value)
  return value & UINT32_MASK
end

-- Создание маски указанной ширины.
local function mask(width)
  if width == BIT_WIDTH then
    return UINT32_MASK
  end

  return (1 << width) - 1
end

-- Последовательное применение операции ко всем аргументам.
local function fold(initial, operation, ...)
  local result = initial
  local arguments = table.pack(...)

  for i = 1, arguments.n do
    result = operation(result, trim(arguments[i]))
  end

  return trim(result)
end

-- Нормализация смещения битового сдвига.
local function normalizeShift(displacement)
  displacement = math.tointeger(displacement)

  if not displacement then
    error("смещение должно быть целым числом", 3)
  end

  return displacement
end

-- Проверка параметров битового поля.
local function fieldargs(field, width)
  field = math.tointeger(field)
  width = math.tointeger(width or 1)

  assert(field, "номер бита должен быть целым числом")
  assert(width, "ширина поля должна быть целым числом")

  assert(field >= 0, "номер бита не может быть отрицательным")
  assert(width > 0, "ширина поля должна быть положительной")
  assert(field + width <= BIT_WIDTH,
    "выход за пределы 32-битного числа")

  return field, width
end

-------------------------------------------------------------------------------
-- Побитовые операции
-------------------------------------------------------------------------------

-- Побитовое И.
function bit32.band(...)
  return fold(UINT32_MASK, function(a, b)
    return a & b
  end, ...)
end

-- Побитовое ИЛИ.
function bit32.bor(...)
  return fold(0, function(a, b)
    return a | b
  end, ...)
end

-- Побитовое исключающее ИЛИ.
function bit32.bxor(...)
  return fold(0, function(a, b)
    return a ~ b
  end, ...)
end

-- Побитовое НЕ.
function bit32.bnot(value)
  return trim(~value)
end

-- Проверка наличия общих установленных битов.
function bit32.btest(...)
  return bit32.band(...) ~= 0
end

-------------------------------------------------------------------------------
-- Сдвиги
-------------------------------------------------------------------------------

-- Логический сдвиг влево.
function bit32.lshift(value, displacement)
  displacement = normalizeShift(displacement)

  if displacement < 0 then
    return bit32.rshift(value, -displacement)
  end

  if displacement >= BIT_WIDTH then
    return 0
  end

  return trim(trim(value) << displacement)
end

-- Логический сдвиг вправо.
function bit32.rshift(value, displacement)
  displacement = normalizeShift(displacement)

  if displacement < 0 then
    return bit32.lshift(value, -displacement)
  end

  if displacement >= BIT_WIDTH then
    return 0
  end

  return trim(value) >> displacement
end

-- Арифметический сдвиг вправо.
function bit32.arshift(value, displacement)
  displacement = normalizeShift(displacement)

  -- Преобразуем число в 32-битное значение.
  value = trim(value)

  -- Отрицательное смещение означает сдвиг влево.
  if displacement < 0 then
    return bit32.lshift(value, -displacement)
  end

  -- Проверяем знаковый бит.
  local negative = (value & 0x80000000) ~= 0

  if displacement >= BIT_WIDTH then
    return negative and UINT32_MASK or 0
  end

  if displacement == 0 then
    return value
  end

  -- Выполняем арифметический сдвиг.
  local result = value >> displacement

  if negative then
    local fill = UINT32_MASK << (BIT_WIDTH - displacement)
    result = result | fill
  end

  return trim(result)
end

-------------------------------------------------------------------------------
-- Циклические сдвиги
-------------------------------------------------------------------------------

-- Циклический сдвиг влево.
function bit32.lrotate(value, displacement)
  displacement = normalizeShift(displacement) % BIT_WIDTH
  value = trim(value)

  if displacement == 0 then
    return value
  end

  return trim(
    (value << displacement)
    | (value >> (BIT_WIDTH - displacement))
  )
end

-- Циклический сдвиг вправо.
function bit32.rrotate(value, displacement)
  displacement = normalizeShift(displacement) % BIT_WIDTH
  value = trim(value)

  if displacement == 0 then
    return value
  end

  return trim(
    (value >> displacement)
    | (value << (BIT_WIDTH - displacement))
  )
end

-------------------------------------------------------------------------------
-- Работа с битовыми полями
-------------------------------------------------------------------------------

-- Извлечение битового поля.
function bit32.extract(value, field, width)
  local offset, bits = fieldargs(field, width)

  return trim(value) >> offset & mask(bits)
end

-- Замена битового поля.
function bit32.replace(value, replacement, field, width)
  local offset, bits = fieldargs(field, width)

  local fieldMask = mask(bits)

  value = trim(value)
  replacement = trim(replacement)

  local shiftedMask = fieldMask << offset

  return trim(
    (value & ~shiftedMask)
    | ((replacement & fieldMask) << offset)
  )
end

-------------------------------------------------------------------------------
-- Экспорт
-------------------------------------------------------------------------------

return bit32
