-- Ventanas de la competicion que ve cualquier jugador aunque el menu este cerrado:
-- invitacion (participar / ahora no), avisos de las decisiones del juez, semaforo de salida y podio.
local comp = import('features/competition')
local T = import('ui/theme')
local K = import('ui/kit')
local I18N = import('i18n')
local C = T.C

local M = {}
local data = comp.data

-- ------------------------------------------------------------------ invitacion
local INVITE_W = 440

local function drawInvite()
  if not comp.showInvite() then return end
  local text = I18N.get('comp.invite_text', comp.judgeName())
  local textH = K.wrapHeight(text, INVITE_W - 40, 15)
  local height = 108 + textH
  local x, y = K.placeRight(INVITE_W, height)
  K.window('clippingpoint/comp_invite', x, y, INVITE_W, height, nil, function()
    K.edge(height, C.accent)
    K.text(I18N.get('comp.invite_title'), 22, 27, 19, C.text, K.SEMIBOLD, INVITE_W - 40)
    K.wrap(text, 22, 44, INVITE_W - 40, 15, C.dim)
    local half, top = (INVITE_W - 50) / 2, 58 + textH
    if K.button('invite_join', I18N.get('comp.join'), 22, top, half, 36, { kind = 'primary', disabled = comp.busy() }) then comp.join() end
    if K.button('invite_decline', I18N.get('comp.decline'), 32 + half, top, half, 36, { disabled = comp.busy() }) then comp.decline() end
  end)
end

-- ------------------------------------------------------------------ avisos
local NOTICE_W, NOTICE_H, NOTICE_GAP = 480, 40, 6

local function drawNotices()
  local list = data.notices
  if #list == 0 then return end
  local height = #list * (NOTICE_H + NOTICE_GAP) - NOTICE_GAP
  local x, y = K.placeCenter(NOTICE_W, height)
  local clear = rgbm(0, 0, 0, 0)
  K.window('clippingpoint/comp_notices', x, y, NOTICE_W, height, { bg = clear, border = clear, passive = true }, function()
    local now = os.clock()
    for n, item in ipairs(list) do
      local top = (n - 1) * (NOTICE_H + NOTICE_GAP)
      -- Entra y sale con un fundido corto.
      local left = item.time - (now - item.at)
      K.setFade(math.max(0, math.min(1, (now - item.at) / 0.2, left / 0.5)))
      K.rect(0, top, NOTICE_W, NOTICE_H, rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.85)), 10)
      if item.mine then K.rect(0, top, NOTICE_W, NOTICE_H, C.accentStrong, 10) end
      K.outline(0, top, NOTICE_W, NOTICE_H, item.mine and C.accentHi or C.border, 10, item.mine and 2 or 1)
      K.text(item.text, 18, top + NOTICE_H / 2, 15, C.text, item.mine and K.SEMIBOLD or nil, NOTICE_W - 36)
    end
    K.setFade(1)
  end)
end

-- ------------------------------------------------------------------ semaforo
-- 1 s de "preparados" con las luces apagadas, una luz roja por segundo y salida en verde.
local LIGHTS_W, LIGHTS_H = 440, 192
local LIGHT_OFF, LIGHT_RED, LIGHT_GO = T.hex('33191b'), T.hex('ff2b2b'), T.hex('40f266')

-- "Lidera X" o "Persigue X" a partir de left. Devuelve la x final.
local function drawRole(role, name, left)
  left = left + K.text(role, left, 163, 17, C.dim) + 6
  return left + K.text(name, left, 163, 17, C.text, K.SEMIBOLD, 130)
end

local function drawLights(sw, sh)
  local l = data.lights
  if not l then return end
  local t = os.clock() - l.goAt -- negativo antes de la salida
  if t < -4 then return end
  local go = t >= 0
  K.window('clippingpoint/comp_lights', (sw - LIGHTS_W) / 2, sh * 0.185, LIGHTS_W, LIGHTS_H,
      { border = go and LIGHT_GO or C.border, passive = true }, function()
    local center = LIGHTS_W / 2
    for n = 1, 3 do
      local on = t >= -3 + (n - 1)
      ui.drawCircleFilled(vec2(center + (n - 2) * 90, 52), 32, go and LIGHT_GO or (on and LIGHT_RED or LIGHT_OFF), 48)
    end
    local title = tostring(math.ceil(-t))
    if go then title = I18N.get('comp.lights_go') elseif t < -3 then title = I18N.get('comp.lights_ready') end
    K.textCenter(title, center, 119, 44, go and LIGHT_GO or C.text, K.BOLD, LIGHTS_W - 40)

    local first = K.fit(comp.name(l.a), 130, 17, K.SEMIBOLD)
    if l.b == 0 then
      K.textCenter(first, center, 163, 17, C.text, K.SEMIBOLD)
      return
    end
    local second = K.fit(comp.name(l.b), 130, 17, K.SEMIBOLD)
    local leads, chases = I18N.get('comp.leads'), I18N.get('comp.chases')
    local total = K.measure(leads, 17) + K.measure(first, 17, K.SEMIBOLD) + K.measure(chases, 17)
        + K.measure(second, 17, K.SEMIBOLD) + 12 + 18
    drawRole(chases, second, drawRole(leads, first, center - total / 2) + 18)
  end)
end

-- ------------------------------------------------------------------ podio
local PODIUM_W, PODIUM_H = 520, 226
-- De izquierda a derecha: segundo, primero y tercero.
local STEPS = {
  { place = 2, height = 84, color = T.hex('ccd0d8') },
  { place = 1, height = 120, color = T.hex('ffcc33') },
  { place = 3, height = 60, color = T.hex('cc8040') },
}

local function drawPodium(sw, sh)
  if not comp.podiumVisible() then return end
  local podium = data.state and data.state.bracket and data.state.bracket.podium or {}
  if #podium == 0 then return end
  K.window('clippingpoint/comp_podium', (sw - PODIUM_W) / 2, sh * 0.15, PODIUM_W, PODIUM_H, { passive = true }, function()
    K.textCenter(I18N.get('comp.podium_title'), PODIUM_W / 2, 32, 24, C.text, K.SEMIBOLD)
    local width = (PODIUM_W - 68) / 3
    for n, step in ipairs(STEPS) do
      local id = podium[step.place]
      if id and id ~= 0 then
        local x, top = 24 + (n - 1) * (width + 10), PODIUM_H - step.height
        K.textCenter(comp.name(id), x + width / 2, top - 18, 17, comp.isMe(id) and C.accentHi or C.text, K.SEMIBOLD, width)
        ui.drawRectFilled(vec2(x, top), vec2(x + width, PODIUM_H), step.color, 8, ui.CornerFlags and ui.CornerFlags.Top or nil)
        K.textCenter(tostring(step.place), x + width / 2, top + 26, 32, C.capText, K.BOLD)
      end
    end
  end)
end

function M.draw()
  local sw, sh = K.screenSize()
  drawInvite()
  drawLights(sw, sh)
  drawPodium(sw, sh)
  drawNotices()
end

return M
