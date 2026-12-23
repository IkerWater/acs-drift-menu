-- Ventanas de la competicion que ve cualquier jugador aunque el menu este cerrado:
-- invitacion (unirse / rechazar), avisos de las decisiones del juez, semaforo de salida y podio.
local comp = import('features/competition')
local mapvote = import('features/mapvote')
local T = import('ui/theme')
local I18N = import('i18n')
local C, smallText, sectionTitle, styledButton = T.C, T.smallText, T.sectionTitle, T.styledButton

local M = {}
local data = comp.data

local LIGHT_OFF = rgbm(0.18, 0.05, 0.05, 1)
local LIGHT_RED = rgbm(1.00, 0.15, 0.12, 1)
local LIGHT_GO = rgbm(0.25, 0.95, 0.40, 1)
local MEDALS = {
  rgbm(1.00, 0.80, 0.20, 1), -- oro
  rgbm(0.80, 0.82, 0.86, 1), -- plata
  rgbm(0.80, 0.50, 0.25, 1), -- bronce
}

local function screenSize()
  local ok, info = pcall(ac.getUI)
  if ok and info and info.windowSize and info.windowSize.x > 0 then
    return info.windowSize.x, info.windowSize.y
  end
  return 1920, 1080
end

local function window(id, pos, size, border, bg, fn)
  ui.pushStyleColor(ui.StyleColor.WindowBg, bg or C.bg)
  ui.pushStyleColor(ui.StyleColor.Border, border or C.accent)
  ui.pushStyleVar(ui.StyleVar.WindowRounding, 12)
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(14, 10))
  ui.toolWindow(id, pos, size, false, true, fn)
  ui.popStyleVar(2)
  ui.popStyleColor(2)
end

local function centeredText(text, width, y, color, size)
  if size and ui.dwriteTextAligned then
    ui.setCursor(vec2(0, y))
    ui.dwriteTextAligned(text, size, ui.Alignment.Center, ui.Alignment.Center, vec2(width, size * 1.4), false, color)
    return
  end
  ui.setCursor(vec2((width - T.textWidth(text)) / 2, y))
  ui.textColored(text, color)
end

-- ------------------------------------------------------------------ invitacion
local function drawInvite(sw)
  if not comp.showInvite() then return end
  local width, height, margin = 370, 150, 32
  -- Debajo de la votacion de circuito si hay una abierta (misma esquina).
  local status = mapvote.data.status
  local top = margin + ((status and status.active) and 200 or 0)
  window('clippingpoint/comp_invite', vec2(math.max(margin, sw - width - margin), top), vec2(width, height), nil, nil, function()
    sectionTitle(I18N.get('comp.invite_title'), C.accentHi)
    smallText(I18N.get('comp.invite_text', comp.judgeName()), C.text)
    ui.dummy(vec2(0, 6))
    local w = (ui.availableSpaceX() - 6) / 2
    if styledButton(I18N.get('comp.join') .. '##invite_join', vec2(w, 34), true, comp.busy()) then comp.join() end
    ui.sameLine(0, 6)
    if styledButton(I18N.get('comp.decline') .. '##invite_decline', vec2(w, 34), false, comp.busy()) then comp.decline() end
  end)
end

-- ------------------------------------------------------------------ avisos
local NOTICE_W, NOTICE_H, NOTICE_GAP = 480, 40, 6

local function drawNotices(sw)
  local list = data.notices
  if #list == 0 then return end
  local height = #list * (NOTICE_H + NOTICE_GAP) - NOTICE_GAP + 20
  local pos = vec2((sw - NOTICE_W) / 2, 24)
  ui.pushStyleColor(ui.StyleColor.WindowBg, rgbm(0, 0, 0, 0))
  ui.pushStyleColor(ui.StyleColor.Border, rgbm(0, 0, 0, 0))
  ui.pushStyleVar(ui.StyleVar.WindowPadding, vec2(0, 0))
  ui.toolWindow('clippingpoint/comp_notices', pos, vec2(NOTICE_W, height), false, true, function()
    local now = os.clock()
    for n, item in ipairs(list) do
      local y = (n - 1) * (NOTICE_H + NOTICE_GAP)
      -- Entra y sale con un fundido corto.
      local left = item.time - (now - item.at)
      local fade = math.max(0, math.min(1, (now - item.at) / 0.2, left / 0.5))
      local bg = rgbm(C.bg.r, C.bg.g, C.bg.b, math.max(C.bg.mult, 0.85) * fade)
      local border = item.mine and C.accentHi or C.accent
      ui.drawRectFilled(vec2(0, y), vec2(NOTICE_W, y + NOTICE_H), bg, 10)
      ui.drawRect(vec2(0, y), vec2(NOTICE_W, y + NOTICE_H), rgbm(border.r, border.g, border.b, border.mult * fade), 10, nil, item.mine and 2 or 1)
      -- Barra de acento a la izquierda, como las secciones del menu.
      ui.drawRectFilled(vec2(0, y), vec2(5, y + NOTICE_H), rgbm(border.r, border.g, border.b, fade), 10)
      local color = item.mine and C.accentHi or C.text
      ui.pushClipRect(vec2(12, y), vec2(NOTICE_W - 10, y + NOTICE_H), true)
      ui.setCursor(vec2(16, y + (NOTICE_H - 18) / 2))
      ui.textColored(item.text, rgbm(color.r, color.g, color.b, fade))
      ui.popClipRect()
    end
  end)
  ui.popStyleVar(1)
  ui.popStyleColor(2)
end

-- ------------------------------------------------------------------ semaforo
-- 1 s de "preparados" con las luces apagadas, una luz roja por segundo y GO en verde.
local function drawLights(sw, sh)
  local l = data.lights
  if not l then return end
  local t = os.clock() - l.goAt -- negativo antes del GO
  if t < -4 then return end
  local width, height = 360, 150
  local pos = vec2((sw - width) / 2, sh * 0.22)
  local go = t >= 0
  window('clippingpoint/comp_lights', pos, vec2(width, height), go and LIGHT_GO or C.accent, nil, function()
    local title
    if go then
      title = I18N.get('comp.lights_go')
    elseif t < -3 then
      title = I18N.get('comp.lights_ready')
    else
      title = tostring(math.ceil(-t))
    end
    local r, gap = 22, 30
    local cy = 50
    local total = 3 * r * 2 + 2 * gap
    local x0 = (width - total) / 2 + r
    for n = 1, 3 do
      local on = go or t >= -3 + (n - 1)
      local color = go and LIGHT_GO or (on and LIGHT_RED or LIGHT_OFF)
      ui.drawCircleFilled(vec2(x0 + (n - 1) * (2 * r + gap), cy), r, color, 32)
    end
    centeredText(title, width, 92, go and LIGHT_GO or C.text, 30)
    local who = comp.name(l.a)
    if l.b ~= 0 then who = who .. '  ·  ' .. comp.name(l.b) end
    centeredText(who, width, 128, C.dim)
  end)
end

-- ------------------------------------------------------------------ podio
local function drawPodium(sw, sh)
  if not comp.podiumVisible() then return end
  local podium = data.state and data.state.bracket and data.state.bracket.podium or {}
  if #podium == 0 then return end
  local width, height = 420, 210
  window('clippingpoint/comp_podium', vec2((sw - width) / 2, sh * 0.18), vec2(width, height), C.accentHi, nil, function()
    centeredText(I18N.get('comp.podium_title'), width, 8, C.accentHi, 26)
    for n = 1, 3 do
      local id = podium[n]
      if id and id ~= 0 then
        local y = 56 + (n - 1) * 46
        ui.drawCircleFilled(vec2(60, y + 16), 15, MEDALS[n], 24)
        ui.setCursor(vec2(55, y + 7))
        ui.textColored(tostring(n), rgbm(0.1, 0.1, 0.1, 1))
        ui.setCursor(vec2(90, y + 4))
        ui.pushFont(ui.Font.Title)
        ui.textColored(comp.name(id), comp.isMe(id) and C.accentHi or C.text)
        ui.popFont()
      end
    end
  end)
end

function M.draw()
  local sw, sh = screenSize()
  drawInvite(sw)
  drawLights(sw, sh)
  drawPodium(sw, sh)
  drawNotices(sw)
end

return M
