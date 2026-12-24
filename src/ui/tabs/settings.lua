-- Pestana: ajustes del propio menu (idioma, tecla, acento, opacidad y posicion).
local core = import('core')
local CONFIG = import('config')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local LANGUAGES = { { 'es', 'Español' }, { 'en', 'English' } }
local PLACES = { 0, 0.5, 1 }

local savePending = false -- la opacidad se guarda al soltar el deslizador, no en cada fotograma

local function general(x, y, w)
  local s = core.state.settings
  local waiting = core.state.awaitingToggleKey
  local height = 45 * 2 + 44 + 8 + (waiting and 26 or 0)
  K.card(x, y, w, height)
  local inner, right = x + 14, x + w - 14
  y = y + 4

  local cy = K.setting(I18N.get('settings.language'), inner, y, w - 28, 44)
  local language = K.segment('language', LANGUAGES, s.language, right - K.segmentWidth(LANGUAGES, 32), cy - 16, nil, 32)
  if language then
    s.language = language
    core.persistSettings()
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.toggle_key'), inner, y, w - 28, 44, waiting)
  local pressed, left = K.buttonRight('toggle_key', I18N.get(waiting and 'common.cancel' or 'common.change'), right, cy - 15, 30)
  if pressed then core.state.awaitingToggleKey = not waiting end
  K.key(s.toggleKeyName, left - 10 - K.keyWidth(s.toggleKeyName, 26), cy)
  if waiting then
    K.text(I18N.get('settings.toggle_key_prompt'), inner, y + 50, 13, C.accentHi, nil, w - 28)
    y = y + 26
    K.line(inner, y + 44, inner + w - 28, y + 44)
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.close_gas'), inner, y, w - 28, 44, true)
  if K.toggle('close_gas', s.closeOnGas, right, cy) then
    s.closeOnGas = not s.closeOnGas
    core.persistSettings()
  end
  return height
end

local function appearance(x, y, w)
  local s = core.state.settings
  local height = 45 * 2 + 108 + 8
  K.card(x, y, w, height)
  local inner, right = x + 14, x + w - 14
  y = y + 4

  local cy = K.setting(I18N.get('settings.accent'), inner, y, w - 28, 44)
  for i, a in ipairs(T.ACCENTS) do
    local cx = right - 15 - (#T.ACCENTS - i) * 38
    if K.hit('accent_' .. i, cx - 17, cy - 17, 34, 34) then
      s.accentIndex = i
      T.applyAccent(i)
      core.persistSettings()
    end
    if ui.itemHovered() then ui.setTooltip(I18N.get(a.name)) end
    ui.drawCircleFilled(vec2(cx, cy), 13, a.c, 32)
    if s.accentIndex == i then ui.drawCircle(vec2(cx, cy), 16, C.white, 32, 2) end
  end
  y = y + 45

  cy = K.setting(I18N.get('settings.opacity'), inner, y, w - 28, 44)
  local alpha, moving = K.slider('bg_alpha', s.bgAlpha, T.MIN_BG_ALPHA, 1, right - 244, cy, 190)
  K.textRight(string.format('%.0f %%', alpha * 100), right, cy, 15, C.text)
  if moving then
    s.bgAlpha, savePending = alpha, true
    T.applyBgAlpha(alpha)
  elseif savePending then
    savePending = false
    core.persistSettings()
  end
  y = y + 45

  -- Posicion: esquinas, bordes y centro. Al arrastrar el menu puede no coincidir con ninguna.
  local cellW, cellH, gap = 38, 24, 4
  local gridX, gridY = right - cellW * 3 - gap * 2, y + 14
  K.text(I18N.get('settings.position'), inner, y + 44, 15, C.text, nil, gridX - inner - 12)
  K.text(I18N.get('settings.position_hint'), inner, y + 64, 13, C.dim, nil, gridX - inner - 12)
  for row, py in ipairs(PLACES) do
    for column, px in ipairs(PLACES) do
      local cellX, cellY = gridX + (column - 1) * (cellW + gap), gridY + (row - 1) * (cellH + gap)
      local pressed, hovered = K.hit('place_' .. row .. column, cellX, cellY, cellW, cellH)
      local here = math.abs(s.posX - px) < 0.02 and math.abs(s.posY - py) < 0.02
      K.rect(cellX, cellY, cellW, cellH, here and C.accent or (hovered and C.buttonHi or C.segment), 5)
      if pressed then
        s.posX, s.posY = px, py
        core.persistSettings()
      end
    end
  end
  return height
end

local M = {}

function M.draw(x, y, w)
  y = K.heading(I18N.get('tab.settings'), nil, x, y, w) + 12
  y = y + general(x, y, w) + 12
  K.text(I18N.get('settings.appearance'), x, y + 10, 15, C.text, K.SEMIBOLD)
  y = y + 32
  return y + appearance(x, y, w)
end

function M.bar(x, cy, w)
  if K.buttonRight('settings_reset', I18N.get('settings.reset'), x + w, cy - 15, 30, { tooltip = I18N.get('settings.reset_hint') }) then
    core.resetAppearance()
    T.applyAccent(core.state.settings.accentIndex)
    T.applyBgAlpha(core.state.settings.bgAlpha)
  end
  K.text(I18N.get('settings.saved', CONFIG.version), x, cy, 13, C.dim)
end

return M
