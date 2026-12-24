-- Mensaje de bienvenida en el centro de la pantalla al entrar al servidor (una vez por sesion).
-- Indica la tecla configurada para abrir el menu. Desaparece al abrir el menu o tras unos segundos.
local core = import('core')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}

local WIDTH, HEIGHT = 460, 176
local DURATION = 12 -- segundos visible (sin contar el fundido)
local FADE = 0.8    -- segundos de fundido de entrada/salida

local shownAt       -- os.clock() del primer frame en pista (nil = aun no)
local closingAt     -- os.clock() en que empezo el fundido de salida
local done = false

local function content()
  local center = WIDTH / 2
  K.textCenter(I18N.get('welcome.title'), center, 32, 15, C.dim)

  local widthA, widthB = K.measure('Clipping', 36), K.measure('Point', 36)
  local x = center - (widthA + widthB) / 2
  K.text('Clipping', x, 66, 36, C.text)
  K.text('Point', x + widthA, 66, 36, C.accentHi)

  -- "Pulsa [M] para abrir el menu": la tecla se dibuja como tal en medio de la frase.
  local key = core.state.settings.toggleKeyName
  local before, after = I18N.get('welcome.key'):match('^(.-)%s*%%s%s*(.*)$')
  local beforeW, keyW, afterW = K.measure(before, 17), K.keyWidth(key, 26), K.measure(after, 17)
  x = center - (beforeW + keyW + afterW + 16) / 2
  K.text(before, x, 115, 17, C.text)
  K.key(key, x + beforeW + 8, 115)
  K.text(after, x + beforeW + keyW + 16, 115, 17, C.text)

  K.textCenter(I18N.get('welcome.note'), center, 148, 13, C.dim, nil, WIDTH - 40)
end

function M.draw()
  if done then return end
  local now = os.clock()
  if not shownAt then shownAt = now end
  -- Abrir el menu (o agotar el tiempo) inicia el fundido de salida.
  if not closingAt and (core.state.open or now - shownAt > DURATION) then closingAt = now end

  local alpha = math.min(1, (now - shownAt) / FADE)
  if closingAt then
    alpha = math.min(alpha, 1 - (now - closingAt) / FADE)
    if alpha <= 0 then done = true return end
  end

  local sw, sh = K.screenSize()
  K.setFade(alpha)
  K.window('clippingpoint/welcome', math.max(0, (sw - WIDTH) / 2), math.max(0, (sh - HEIGHT) / 2), WIDTH, HEIGHT,
      { passive = true }, content)
  K.setFade(1)
end

return M
