-- @description Meter-Bridge: Standard-Theme und "Dr. Schulz 800"
-- @autho Michael Mammut mit Support von Claude Code
-- @version 1.6
-- @about
--   Eigenes Fenster mit Master-VU, Master-Segmentanzeige und Pegelanzeigen
--   aller Spuren. Clip-Anzeige mit Totenkopf (Clip bleibt stehen bis Reset).
--   Tasten: T = Theme wechseln, O = horizontal/vertikal, R = Clips zuruecksetzen,
--           Esc = schließen. Rechtsklick = Clips zuruecksetzen. Mausrad = scrollen.

----------------------------------------------------------------------------
-- Einstellungen
----------------------------------------------------------------------------
local SCRIPT  = "MK_MeterBridge"
local VU_REF  = -18    -- 0 VU entspricht -18 dBFS (Kalibrierung der VU-Meter)
local SEG_MIN = -48    -- unterstes Segment in dBFS
local FALL    = 20     -- Ruecklauf der Segmentanzeige in dB pro Sekunde
local VU_TIME = 0.3    -- VU-Ballistik in Sekunden (klassisch 300 ms)

----------------------------------------------------------------------------
-- Gespeicherte Einstellungen
----------------------------------------------------------------------------
local function getS(k, d)
  local v = reaper.GetExtState(SCRIPT, k)
  if v == "" then return d end
  return v
end
local function setS(k, v) reaper.SetExtState(SCRIPT, k, tostring(v), true) end

local theme  = getS("theme", "reaper")   -- "reaper" oder "tape"
local orient = getS("orient", "h")       -- "h" oder "v"
local scroll = 0

----------------------------------------------------------------------------
-- Grafik-Helfer
----------------------------------------------------------------------------
local floor = math.floor

-- Retina / HiDPI: alles wird in logischen Punkten gerechnet und hier
-- auf echte Bildschirmpixel umgerechnet (SC = 2 auf Retina-Displays).
local SC = 1
local function GW() return gfx.w / SC end
local function GH() return gfx.h / SC end

local function setc(hex, a)
  gfx.set(((hex >> 16) & 255) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255, a or 1)
end

-- gefuelltes Rechteck mit pixelgenauen Kanten (ohne Farbe setzen)
local function frect(x, y, w, h)
  local x1, y1 = floor(x * SC + 0.5), floor(y * SC + 0.5)
  local x2, y2 = floor((x + w) * SC + 0.5), floor((y + h) * SC + 0.5)
  gfx.rect(x1, y1, math.max(1, x2 - x1), math.max(1, y2 - y1), 1)
end

local function rect(x, y, w, h, hex, a)
  setc(hex, a)
  frect(x, y, w, h)
end

local function box(x, y, w, h, hex)
  setc(hex)
  local t = math.max(1, floor(SC))
  frect(x, y, w, t / SC)
  frect(x, y + h - t / SC, w, t / SC)
  frect(x, y, t / SC, h)
  frect(x + w - t / SC, y, t / SC, h)
end

local function ln(x1, y1, x2, y2)
  gfx.line(x1 * SC, y1 * SC, x2 * SC, y2 * SC, 1)
end

local function circ(x, y, r, fill)
  gfx.circle(x * SC, y * SC, r * SC, fill or 0, 1)
end

local function tri(...)
  local p = { ... }
  for i = 1, #p do p[i] = p[i] * SC end
  gfx.triangle(table.unpack(p))
end

-- senkrechter Farbverlauf von Farbe a (oben) nach Farbe b (unten)
local function grad(x, y, w, h, a, b)
  local ph = math.max(1, floor(h * SC))
  local ar, ag, ab = ((a >> 16) & 255) / 255, ((a >> 8) & 255) / 255, (a & 255) / 255
  local br, bg, bb = ((b >> 16) & 255) / 255, ((b >> 8) & 255) / 255, (b & 255) / 255
  gfx.gradrect(floor(x * SC + 0.5), floor(y * SC + 0.5), floor(w * SC + 0.5), ph, ar, ag, ab, 1,
    0, 0, 0, 0, (br - ar) / ph, (bg - ag) / ph, (bb - ab) / ph, 0)
end

-- align: 0 links, 1 horizontal zentriert, 2 rechts, +4 vertikal zentriert
local FONT = (reaper.GetOS():match("OSX") or reaper.GetOS():match("mac")) and "Helvetica Neue" or "Arial"
local function txt(s, x, y, w, h, hex, size, align, bold)
  gfx.setfont(1, FONT, floor(math.max(7, size) * SC + 0.5), bold and 98 or 0)
  setc(hex)
  gfx.x, gfx.y = floor(x * SC + 0.5), floor(y * SC + 0.5)
  gfx.drawstr(s, align or 0, floor((x + w) * SC + 0.5), floor((y + h) * SC + 0.5))
end

local function thickLine(x1, y1, x2, y2, t)
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 0.001 then return end
  local hw = (t or 1) / 2
  if hw * SC <= 0.6 then ln(x1, y1, x2, y2) return end
  local nx, ny = -dy / len * hw, dx / len * hw
  tri(x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny)
  -- weiche Kanten: Randlinien mit Antialiasing
  ln(x1 + nx, y1 + ny, x2 + nx, y2 + ny)
  ln(x1 - nx, y1 - ny, x2 - nx, y2 - ny)
end

local function skull(cx, cy, s, fg, bg)
  setc(fg)
  circ(cx, cy - s * 0.08, s * 0.34, 1, 1)
  frect(cx - s * 0.19, cy + s * 0.1, s * 0.38, s * 0.24)
  setc(bg)
  local er = math.max(1, s * 0.08)
  circ(cx - s * 0.13, cy - s * 0.06, er, 1, 1)
  circ(cx + s * 0.13, cy - s * 0.06, er, 1, 1)
  tri(cx, cy + s * 0.05, cx - s * 0.05, cy + s * 0.15, cx + s * 0.05, cy + s * 0.15)
  ln(cx - s * 0.06, cy + s * 0.22, cx - s * 0.06, cy + s * 0.34)
  ln(cx + s * 0.06, cy + s * 0.22, cx + s * 0.06, cy + s * 0.34)
end

local function skullBadge(cx, cy, d)
  setc(0xE5322D, 0.35); circ(cx, cy, d / 2 + 2, 1, 1)
  setc(0x2A0B0A);       circ(cx, cy, d / 2, 1, 1)
  skull(cx, cy, d * 0.8, 0xFF3B30, 0x2A0B0A)
end

local function fmtDb(db)
  if db < -99 then return "-inf" end
  return string.format("%+.1f", db)
end

----------------------------------------------------------------------------
-- Pegel lesen
----------------------------------------------------------------------------
local meters = {}

local function lin2db(x)
  if x < 0.0000001 then return -150 end
  return 20 * math.log(x, 10)
end

local function updateMeter(tr, dt)
  local g = reaper.GetTrackGUID(tr)
  local m = meters[g]
  if not m then
    m = { pk = { -150, -150 }, vu = { -30, -30 }, max = { -150, -150 }, clip = { false, false } }
    meters[g] = m
  end
  local k = math.min(1, dt / VU_TIME)
  for c = 1, 2 do
    local p = reaper.Track_GetPeakInfo(tr, c - 1)
    local db = lin2db(p)
    if p > 1.0 then m.clip[c] = true end
    if db > m.pk[c] then m.pk[c] = db else m.pk[c] = math.max(db, m.pk[c] - FALL * dt) end
    if db > m.max[c] then m.max[c] = db end
    m.vu[c] = m.vu[c] + ((db - VU_REF) - m.vu[c]) * k
  end
  return m
end

local function resetClips()
  for _, m in pairs(meters) do
    m.clip = { false, false }
    m.max = { -150, -150 }
  end
end

local function collect(dt)
  local list = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local _, name = reaper.GetTrackName(tr)
    local m = updateMeter(tr, dt)
    local c = reaper.GetTrackColor(tr)
    local hex = 0x9AA0A8
    if c ~= 0 then
      local r, g, b = reaper.ColorFromNative(c)
      hex = (r << 16) | (g << 8) | b
    end
    local folder = reaper.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH") == 1
    local recv = reaper.GetTrackNumSends(tr, -1) > 0
    list[#list + 1] = { nr = i + 1, name = name, m = m, color = hex, bus = folder or recv,
                        tr = tr, sel = reaper.IsTrackSelected(tr) }
  end
  return list
end

----------------------------------------------------------------------------
-- Segmentanzeigen
----------------------------------------------------------------------------
local function segCol(top)
  if top <= -18 then return 0x2FBF4A, 0x173A20
  elseif top <= -6 then return 0xF2D024, 0x3A3413
  elseif top <= -3 then return 0xF28C1E, 0x3D2810
  else return 0xE5322D, 0x3D1514 end
end

local function hbar(x, y, w, h, db, n)
  local gap = 2
  local sw = (w - gap * (n - 1)) / n
  local step = -SEG_MIN / n
  for i = 0, n - 1 do
    local top = SEG_MIN + (i + 1) * step
    local on, off = segCol(top)
    local x1 = floor(x + i * (sw + gap))
    local x2 = floor(x + i * (sw + gap) + sw)
    rect(x1, y, math.max(1, x2 - x1), h, (db >= top - step) and on or off)
  end
end

local function vbar(x, y, w, h, db, n)
  local gap = 2
  local sh = (h - gap * (n - 1)) / n
  local step = -SEG_MIN / n
  for i = 0, n - 1 do
    local top = SEG_MIN + (i + 1) * step
    local on, off = segCol(top)
    local yb = y + h - i * (sh + gap)
    local y1 = floor(yb - sh)
    rect(x, y1, w, math.max(1, floor(yb) - y1), (db >= top - step) and on or off)
  end
end

local function clipBox(x, y, w, h, clip)
  if clip then
    rect(x, y, w, h, 0xB3201B)
    box(x, y, w, h, 0xFF5A52)
    skull(x + w / 2, y + h / 2, math.min(w, h) * 0.85, 0xFFFFFF, 0xB3201B)
  else
    rect(x, y, w, h, 0x24272C)
    box(x, y, w, h, 0x3A3E46)
    txt("CLIP", x, y, w, h, 0x8A9099, math.min(10, h * 0.55), 5, true)
  end
end

----------------------------------------------------------------------------
-- VU-Meter (klassisch und Bandmaschine)
----------------------------------------------------------------------------
local STY = {
  classic = {
    VW = 320, VH = 200, CX = 160, CY = 190, R = 140,
    tOut = 140, tIn = 126, lbl = 157, lblC = 160, needle = 150,
    vals = { -20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3 },
    angs = { -48, -32, -22, -14, -4, 3, 10, 18, 28, 38, 48 },
    labs = { "20", "10", "7", "5", "3", "2", "1", "0", "+1", "+2", "+3" },
    small = { 1, 2, 4, 8, 11 },
  },
  tape = {
    VW = 360, VH = 160, CX = 180, CY = 268, R = 192,
    tOut = 204, tIn = 190, lbl = 218, lblC = 226, needle = 210,
    vals = { -20, -10, -7, -5, -3, -1, 0, 1, 2, 3 },
    angs = { -36, -22, -15, -9, -2, 7, 12, 19, 26, 33 },
    labs = { "-20", "-10", "-7", "-5", "-3", "-1", "0", "+1", "+2", "+3" },
    small = { 1, 2, 4, 7, 10 },
  },
}

local function vuAng(S, v)
  local vals, angs = S.vals, S.angs
  if v <= vals[1] then return angs[1] - math.min(6, (vals[1] - v) * 0.5) end
  if v >= vals[#vals] then return angs[#angs] + math.min(6, (v - vals[#vals]) * 2) end
  for i = 1, #vals - 1 do
    if v <= vals[i + 1] then
      return angs[i] + (v - vals[i]) / (vals[i + 1] - vals[i]) * (angs[i + 1] - angs[i])
    end
  end
  return 0
end

-- Bandmaschinen-VU nach Vorbild klassischer Studio-VU-Meter:
-- flacher Skalenbogen, duenne Striche nach aussen, roter Balken mit
-- gleichmaessiger Breite, Prozentskala innen, Nadeldrehpunkt unter der Skala.
local TAPE = {
  VW = 360, VH = 160, CX = 215, CY = 670, R = 600,
  db    = { -20, -10, -7, -5, -3, -1, 0, 1, 2, 3 },
  xs    = {  53,  81, 114, 140, 173, 219, 244, 277, 305, 331 },
  labs  = { "-20", "-10", "-7", "-5", "-3", "-1", "0", "+1", "+2", "+3" },
  minor = { -6, -4, -2, -0.5 },
  small = { 1, 3, 5, 7, 10 },
  pivot = { 190, 215 },
}

local function tapeX(v)
  local d, xs = TAPE.db, TAPE.xs
  if v <= d[1] then return math.max(38, xs[1] - (d[1] - v) * 1.5) end
  if v >= d[#d] then return math.min(348, xs[#xs] + (v - d[#d]) * 8) end
  for i = 1, #d - 1 do
    if v <= d[i + 1] then
      return xs[i] + (v - d[i]) / (d[i + 1] - d[i]) * (xs[i + 1] - xs[i])
    end
  end
  return xs[#xs]
end

local function tapeAng(v)
  return math.deg(math.asin((tapeX(v) - TAPE.CX) / TAPE.R))
end

local function drawTapeVU(x, y, w, h, v, clip, compact)
  local T = TAPE
  local s = math.min(w / T.VW, h / T.VH)
  local ox = x + (w - T.VW * s) / 2
  local oy = y + (h - T.VH * s) / 2
  local function V(px, py) return ox + px * s, oy + py * s end
  local function P(a, r)
    local rad = math.rad(a)
    return V(T.CX + r * math.sin(rad), T.CY - r * math.cos(rad))
  end
  local ink, red = 0x1C1A16, 0xF0391E

  -- Rahmen und Skalenflaeche
  rect(x - 3, y - 3, w + 6, h + 6, 0x0D0D0C)
  grad(x, y, w, h, 0xF6ECC6, 0xE5D39C)

  local aStart, aZero, aEnd = tapeAng(-21), tapeAng(0), tapeAng(3)

  -- roter Balken (gleich breit, Enden radial)
  local band = 19
  setc(red)
  local n = 16
  local poly = {}
  for k = 0, n do
    local px, py = P(aZero + (aEnd - aZero) * k / n, T.R)
    poly[#poly + 1] = px; poly[#poly + 1] = py
  end
  for k = n, 0, -1 do
    local px, py = P(aZero + (aEnd - aZero) * k / n, T.R - band)
    poly[#poly + 1] = px; poly[#poly + 1] = py
  end
  tri(table.unpack(poly))

  -- schwarzer Skalenbogen bis 0
  setc(ink)
  local lw = math.max(1, 1.4 * s)
  local px, py = P(aStart, T.R)
  for k = 1, 30 do
    local a = aStart + (aZero - aStart) * k / 30
    local qx, qy = P(a, T.R)
    thickLine(px, py, qx, qy, lw)
    px, py = qx, qy
  end

  -- Hauptstriche: duenn, vom Bogen nach aussen
  local tw = math.max(1, (compact and 3 or 1.6) * s)
  for _, d in ipairs(T.db) do
    local a = tapeAng(d)
    local x1, y1 = P(a, T.R)
    local x2, y2 = P(a, T.R + 18)
    setc(d > 0 and red or ink)
    thickLine(x1, y1, x2, y2, tw)
  end
  do
    setc(ink)
    for _, d in ipairs(T.minor) do
      local a = tapeAng(d)
      local x1, y1 = P(a, T.R)
      local x2, y2 = P(a, T.R + 10)
      thickLine(x1, y1, x2, y2, math.max(1, 1.2 * s))
    end
  end

  -- dB-Zahlen
  local idx = {}
  if compact then idx = T.small else for i = 1, #T.db do idx[#idx + 1] = i end end
  local fs = (compact and 26 or 15) * s
  if fs >= 7 then
    for _, i in ipairs(idx) do
      local lx, ly = P(tapeAng(T.db[i]), T.R + (compact and 36 or 30))
      txt(T.labs[i], lx - 40, ly - fs / 2 - 1, 80, fs + 2, T.db[i] > 0 and red or ink, fs, 5, compact)
    end
  end

  do
    -- Prozentskala innen mit Punkten (Zahlen nur, wenn gross genug)
    local fp = compact and 0 or 11 * s
    local pct = { { "0", -22 }, { "20", -14 }, { "40", -8 }, { "60", -4.4 }, { "80", -1.9 }, { "100", 0 } }
    for _, p in ipairs(pct) do
      local a = tapeAng(p[2])
      local dx, dy = P(a, T.R - 5)
      setc(ink); circ(dx, dy, math.max(0.8, 1.2 * s), 1)
      if fp >= 7 then
        local lx, ly = P(a, T.R - 17)
        txt(p[1], lx - 20, ly - fp / 2, 40, fp + 2, ink, fp, 5, false)
      end
    end
    local fv = 20 * s
    if fv >= 8 then
      local vx, vy = V(18, 10)
      txt("VU", vx, vy, 80, fv + 2, ink, fv, 0, false)
      if not clip then
        local rx, ry = V(342, 10)
        txt("VU", rx - 80, ry, 80, fv + 2, red, fv, 2, false)
      end
    end
  end

  -- Nadel: Drehpunkt unterhalb der Skala
  local tx, ty = P(tapeAng(v), T.R + 22)
  local pvx, pvy = V(T.pivot[1], T.pivot[2])
  local byy = oy + T.VH * s
  local t = (byy - pvy) / (ty - pvy)
  local bxx = pvx + (tx - pvx) * t
  setc(0x14110D)
  thickLine(bxx, byy, tx, ty, math.max(1, (compact and 2.5 or 1.5) * s))

  -- Totenkopf bei Clipping
  if clip then
    local d = math.max(10, math.min(w, h) * (compact and 0.36 or 0.18))
    skullBadge(x + w - d / 2 - 4, y + d / 2 + 4, d)
  end
end

local function drawVU(x, y, w, h, v, ch, clip, kind, compact)
  if kind == "tape" then return drawTapeVU(x, y, w, h, v, clip, compact) end
  local S = STY[kind]
  local tape = (kind == "tape")
  local s = math.min(w / S.VW, h / S.VH)
  local ox = x + (w - S.VW * s) / 2
  local oy = y + (h - S.VH * s) / 2
  local function P(a, r)
    local rad = math.rad(a)
    return ox + (S.CX + r * math.sin(rad)) * s, oy + (S.CY - r * math.cos(rad)) * s
  end
  local ink = tape and 0x1E1A14 or 0x2B2620
  local red = tape and 0xE0442A or 0xC8322B
  local function isRed(val) if tape then return val > 0 end return val >= 0 end

  -- Skalenflaeche
  if tape then
    rect(x - 3, y - 3, w + 6, h + 6, 0x0D0D0C)
    grad(x, y, w, h, 0xFFDEA8, 0xEBAA64)
  else
    rect(x - 2, y - 2, w + 4, h + 4, 0x3A3E46)
    rect(x, y, w, h, 0xF1E6CC)
  end

  -- Skalenbogen bis 0 VU
  local aZero = vuAng(S, 0)
  local aEnd = S.angs[#S.angs]
  setc(ink)
  local px, py = P(S.angs[1] - (tape and 3 or 0), S.R)
  for a = S.angs[1] - (tape and 3 or 0) + 1, aZero do
    local qx, qy = P(a, S.R)
    ln(px, py, qx, qy, 1)
    px, py = qx, qy
  end

  -- roter Bereich ab 0 VU
  setc(red)
  local steps = 10
  for k = 0, steps - 1 do
    local a1 = aZero + (aEnd - aZero) * k / steps
    local a2 = aZero + (aEnd - aZero) * (k + 1) / steps
    local r0 = tape and S.R or (S.R - 9)
    local w1 = tape and (3 + k * 1.1) or 6
    local w2 = tape and (3 + (k + 1) * 1.1) or 6
    local x1, y1 = P(a1, r0)
    local x2, y2 = P(a2, r0)
    local x3, y3 = P(a2, r0 + w2)
    local x4, y4 = P(a1, r0 + w1)
    tri(x1, y1, x2, y2, x3, y3, x4, y4)
  end

  -- Striche
  local tw = math.max(1, (compact and 4 or 2) * s)
  for i, val in ipairs(S.vals) do
    local a = S.angs[i]
    local x1, y1 = P(a, S.tOut)
    local x2, y2 = P(a, S.tIn)
    setc(isRed(val) and red or ink)
    thickLine(x1, y1, x2, y2, tw)
  end

  -- Zahlen
  local idx = {}
  if compact then idx = S.small else for i = 1, #S.vals do idx[#idx + 1] = i end end
  local fs = (compact and 28 or (tape and 15 or 13)) * s
  if fs >= 7 then
    for _, i in ipairs(idx) do
      local lx, ly = P(S.angs[i], compact and S.lblC or S.lbl)
      txt(S.labs[i], lx - 40, ly - fs / 2 - 2, 80, fs + 4, isRed(S.vals[i]) and red or ink, fs, 5, true)
    end
  end

  if not compact then
    if tape then
      local fp = 11 * s
      if fp >= 7 then
        local pct = { { "0", -26 }, { "20", -14 }, { "40", -8 }, { "60", -4.4 }, { "80", -1.9 }, { "100", 0 } }
        for _, p in ipairs(pct) do
          local lx, ly = P(vuAng(S, p[2]), S.R - 16)
          txt(p[1], lx - 20, ly - fp / 2, 40, fp + 2, ink, fp, 5, false)
        end
      end
      txt("VU", x + 14 * s, y + 6 * s, 60, 16 * s, ink, 13 * s, 0, false)
      txt("VU", x + w - 14 * s - 60, y + 6 * s, 60, 16 * s, red, 13 * s, 2, false)
    else
      txt("VU", ox + 110 * s, oy + 128 * s, 100 * s, 30 * s, ink, 22 * s, 5, true)
    end
  end
  if ch and ch ~= "" then
    txt(ch, x + 6, y + h - 20 * s - 6, 40, 20 * s, 0x5C554A, math.max(8, 16 * s), 0, true)
  end

  -- Nadel
  local na = vuAng(S, v)
  local tx, ty = P(na, S.needle)
  local bx, by
  if tape then
    local rb = (S.CY - S.VH) / math.cos(math.rad(na))
    bx, by = P(na, rb)
  else
    bx, by = P(na, 0)
  end
  setc(0x14110D)
  thickLine(bx, by, tx, ty, math.max(1, (compact and 4 or 2.2) * s))
  if not tape then
    setc(0x2B2620)
    circ(ox + S.CX * s, oy + S.CY * s, math.max(2, 9 * s), 1, 1)
  end

  -- Totenkopf bei Clipping
  if clip then
    local d = math.max(10, math.min(w, h) * (compact and 0.36 or 0.18))
    skullBadge(x + w - d / 2 - 4, y + d / 2 + 4, d)
  end
end

----------------------------------------------------------------------------
-- Knoepfe
----------------------------------------------------------------------------
local buttons, lastButtons = {}, {}

local function button(x, y, w, h, label, active, fn)
  rect(x, y, w, h, active and 0x4A4F58 or 0x24272C)
  box(x, y, w, h, 0x4A4F58)
  txt(label, x, y, w, h, active and 0xFFFFFF or 0xC9CDD3, 12, 5, true)
  buttons[#buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

-- unsichtbare Klickflaeche
local function hit(x, y, w, h, fn)
  buttons[#buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

-- Klick auf ein Meter waehlt den Track aus.
-- Cmd/Strg oder Shift + Klick: zur Auswahl hinzufuegen / entfernen.
local function selectTrack(tr, mods)
  mods = mods or 0
  if (mods & 4) == 4 or (mods & 8) == 8 then
    reaper.SetTrackSelected(tr, not reaper.IsTrackSelected(tr))
  else
    reaper.SetOnlyTrackSelected(tr)
  end
  reaper.Main_OnCommand(40913, 0) -- Track: ausgewaehlte Tracks in den sichtbaren Bereich scrollen
  reaper.UpdateArrange()
end

local function selFrame(x, y, w, h)
  box(x - 2, y - 2, w + 4, h + 4, 0xFFFFFF)
  box(x - 1, y - 1, w + 2, h + 2, 0xFFFFFF)
end

local function toggleDock()
  local d = gfx.dock(-1)
  if (d & 1) == 1 then gfx.dock(0) else gfx.dock(1) end
end

local function toolbar(y, withOrient)
  local pad = 12
  local x = pad
  button(x, y, 90, 26, "Standard", theme == "reaper", function() theme = "reaper"; setS("theme", theme) end); x = x + 90
  button(x, y, 130, 26, "Dr. Schulz 800", theme == "tape", function() theme = "tape"; setS("theme", theme) end); x = x + 142
  if withOrient then
    button(x, y, 90, 26, "Horizontal", orient == "h", function() orient = "h"; setS("orient", orient); scroll = 0 end); x = x + 90
    button(x, y, 80, 26, "Vertikal", orient == "v", function() orient = "v"; setS("orient", orient); scroll = 0 end); x = x + 92
  end
  local W = GW()
  button(W - pad - 80, y, 80, 26, "Andocken", false, toggleDock)
  button(W - pad - 80 - 8 - 130, y, 130, 26, "Clip zurücksetzen", false, resetClips)
end

----------------------------------------------------------------------------
-- Spuren: REAPER-Theme
----------------------------------------------------------------------------
local function clampScroll(contentH, viewH)
  scroll = math.max(0, math.min(scroll, math.max(0, contentH - viewH)))
end

local function scrollbar(top, bottom, contentH)
  local viewH = bottom - top
  if contentH <= viewH then return end
  local W = GW()
  local th = math.max(20, viewH * viewH / contentH)
  local ty = top + (viewH - th) * scroll / (contentH - viewH)
  rect(W - 6, top, 4, viewH, 0x24272C)
  rect(W - 6, ty, 4, th, 0x6A707A)
end

local function drawTracksH(tracks, top, bottom)
  local W, pad, rowH = GW(), 12, 24
  local bx = pad + 156
  local bw = W - 2 * pad - 156 - 8 - 32 - 8 - 54
  local marks = { -48, -36, -24, -18, -12, -6, -3, 0 }
  for _, d in ipairs(marks) do
    local mx = bx + (d - SEG_MIN) / -SEG_MIN * bw
    txt(tostring(d), mx - 20, top, 40, 14, 0x9AA0A8, 10, 1, false)
  end
  txt("SPUR", pad + 40, top, 100, 14, 0x9AA0A8, 10, 0, true)
  top = top + 18
  local contentH = #tracks * rowH
  clampScroll(contentH, bottom - top)
  for i, t in ipairs(tracks) do
    local ry = top + (i - 1) * rowH - scroll
    if ry >= top and ry + rowH <= bottom then
      local m = t.m
      local clip = m.clip[1] or m.clip[2]
      local bg = clip and 0x2E1517 or (t.bus and 0x252A33 or ((i % 2 == 0) and 0x202227 or 0x1C1E22))
      rect(pad, ry, W - 2 * pad - 8, rowH - 2, bg)
      txt(tostring(t.nr), pad, ry, 24, rowH - 2, 0x9AA0A8, 11, 6, false)
      rect(pad + 30, ry + 4, 4, rowH - 10, t.color)
      txt(t.bus and (t.name .. "  [BUS]") or t.name, pad + 40, ry, 110, rowH - 2, t.sel and 0xFFFFFF or 0xC9CDD3, 12, 4, true)
      hbar(bx, ry + 4, bw, 7, m.pk[1], 48)
      hbar(bx, ry + 13, bw, 7, m.pk[2], 48)
      clipBox(bx + bw + 8, ry + 2, 32, 18, clip)
      local mx = math.max(m.max[1], m.max[2])
      txt(fmtDb(mx), bx + bw + 48, ry, 54, rowH - 2, clip and 0xFF5A52 or 0xD6D9DE, 11, 6, true)
      if t.sel then box(pad, ry, W - 2 * pad - 8, rowH - 2, 0xFFFFFF) end
      local trk = t.tr
      hit(pad, ry, W - 2 * pad - 8, rowH - 2, function(mods) selectTrack(trk, mods) end)
    end
  end
  scrollbar(top, bottom, contentH)
end

local function drawTracksV(tracks, top, bottom)
  local W, pad, gap = GW(), 12, 6
  local sw = 46
  local cols = math.max(1, floor((W - 2 * pad - 8 + gap) / (sw + gap)))
  sw = (W - 2 * pad - 8 - gap * (cols - 1)) / cols
  local sh = 236
  local rows = math.ceil(#tracks / cols)
  local contentH = rows * (sh + 10)
  clampScroll(contentH, bottom - top)
  for i, t in ipairs(tracks) do
    local c = (i - 1) % cols
    local r = (i - 1) // cols
    local x = pad + c * (sw + gap)
    local yy = top + r * (sh + 10) - scroll
    if yy >= top and yy + sh <= bottom then
      local m = t.m
      local clip = m.clip[1] or m.clip[2]
      rect(x, yy, sw, sh, clip and 0x2E1517 or (t.bus and 0x252A33 or 0x1C1E22))
      clipBox(x + 3, yy + 3, sw - 6, 18, clip)
      local mw = (sw - 6 - 2) / 2
      vbar(x + 3, yy + 26, mw, 150, m.pk[1], 24)
      vbar(x + 3 + mw + 2, yy + 26, mw, 150, m.pk[2], 24)
      local mx = math.max(m.max[1], m.max[2])
      txt(fmtDb(mx), x, yy + 180, sw, 12, clip and 0xFF5A52 or 0xD6D9DE, 10, 1, true)
      rect(x + 3, yy + 196, sw - 6, 3, t.color)
      txt(t.name, x + 2, yy + 203, sw - 4, 13, 0xC9CDD3, 10, 1, true)
      txt(t.bus and (t.nr .. " BUS") or tostring(t.nr), x, yy + 218, sw, 12, 0x9AA0A8, 10, 1, false)
      if t.sel then selFrame(x, yy, sw, sh) end
      local trk = t.tr
      hit(x, yy, sw, sh, function(mods) selectTrack(trk, mods) end)
    end
  end
  scrollbar(top, bottom, contentH)
end

local function drawReaper(master, tracks)
  local W, H, pad = GW(), GH(), 12
  rect(0, 0, W, H, 0x121316)
  local y = pad
  local m = master

  -- Master-VU
  local vw = (W - 3 * pad) / 2
  local vh = math.min((vw - 16) * 200 / 320, 260)
  for c = 1, 2 do
    local x = pad + (c - 1) * (vw + pad)
    rect(x, y, vw, vh + 16, 0x2A2D33)
    drawVU(x + 8, y + 8, vw - 16, vh, m.vu[c], c == 1 and "L" or "R", m.clip[c], "classic", false)
    if reaper.IsTrackSelected(reaper.GetMasterTrack(0)) then selFrame(x, y, vw, vh + 16) end
    hit(x, y, vw, vh + 16, function(mods) selectTrack(reaper.GetMasterTrack(0), mods) end)
  end
  y = y + vh + 16 + pad

  -- Master-Segmente
  local bx = pad + 22
  local bw = W - 2 * pad - 22 - 8 - 40 - 8 - 70
  rect(pad - 4, y - 6, W - 2 * pad + 8, 28 * 2 + 26, 0x1C1E22)
  for c = 1, 2 do
    txt(c == 1 and "L" or "R", pad, y, 18, 20, 0x9AA0A8, 13, 4, true)
    hbar(bx, y, bw, 20, m.pk[c], 32)
    clipBox(bx + bw + 8, y - 2, 40, 24, m.clip[c])
    txt(fmtDb(m.max[c]), bx + bw + 56, y, 70, 20, m.clip[c] and 0xFF5A52 or 0xD6D9DE, 13, 6, true)
    y = y + 28
  end
  for _, d in ipairs({ -48, -36, -24, -18, -12, -6, -3, 0 }) do
    local mx = bx + (d - SEG_MIN) / -SEG_MIN * bw
    txt(tostring(d), mx - 20, y, 40, 14, 0x9AA0A8, 10, 1, false)
  end
  y = y + 26

  toolbar(y, true)
  y = y + 38

  txt("KANÄLE", pad, y, 200, 16, 0xD6D9DE, 12, 0, true)
  txt(#tracks .. " Spuren", W - pad - 200, y, 200, 16, 0x9AA0A8, 11, 2, false)
  y = y + 22

  if orient == "v" then drawTracksV(tracks, y, H - pad) else drawTracksH(tracks, y, H - pad) end
end

----------------------------------------------------------------------------
-- Theme 2: Dr. Schulz 800
----------------------------------------------------------------------------
local function drawTape(master, tracks)
  local W, H, pad = GW(), GH(), 12
  rect(0, 0, W, H, 0x4A4B48)
  grad(0, 0, W, 10, 0xE3E3DE, 0xA6A7A2)
  local y = 22
  local m = master

  -- Groesse der VU-Zellen (Master und Spuren gleich gross)
  local gap = 10
  local cwid = 165
  local cols = math.max(1, floor((W - 2 * pad - 8 + gap) / (cwid + gap)))
  cwid = (W - 2 * pad - 8 - gap * (cols - 1)) / cols
  local vh2 = (cwid - 6) * 4 / 9
  local cellH = vh2 + 6 + 20

  -- Obere Reihe: Position/Zeit | Master L | Master R | Status
  local rightW = 160
  local cw = math.max(170, W - 2 * pad - 2 * (cwid + gap) - gap - rightW)

  local ps = reaper.GetPlayState()
  local playing = (ps & 1) == 1
  local pos = playing and reaper.GetPlayPosition() or reaper.GetCursorPosition()
  local primary = reaper.format_timestr_pos(pos, "", -1)
  local secondary = reaper.format_timestr_pos(pos, "", 0)
  local num, den, bpm = reaper.TimeMap_GetTimeSigAtTime(0, pos)

  rect(pad, y, cw, cellH, 0x0E0706)
  box(pad, y, cw, cellH, 0x1A1A18)
  local big = math.min(34, cw / 6.5)
  txt("POSITION", pad + 12, y + 6, cw - 24, 12, 0xB36A5E, 10, 0, true)
  txt(primary, pad + 12, y + 18, cw - 24, big + 6, 0xFF3B22, big, 4, true)
  txt("ZEIT", pad + 12, y + cellH - 36, cw - 24, 12, 0xB36A5E, 10, 0, true)
  txt(secondary, pad + 12, y + cellH - 24, cw - 24, 20, 0xFF3B22, math.min(20, big * 0.65), 4, true)

  local vx = pad + cw + gap
  local masterTr = reaper.GetMasterTrack(0)
  local mSel = reaper.IsTrackSelected(masterTr)
  for c = 1, 2 do
    local x = vx + (c - 1) * (cwid + gap)
    drawVU(x + 3, y + 3, cwid - 6, vh2, m.vu[c], "", m.clip[c], "tape", true)
    rect(x, y + vh2 + 8, cwid, 17, m.clip[c] and 0x7A1E18 or (mSel and 0x5E605B or 0x1A1A19))
    txt(c == 1 and "MASTER L" or "MASTER R", x + 4, y + vh2 + 8, cwid - 8, 17, 0xE4E4E0, 12, 4, true)
    if mSel then selFrame(x, y, cwid, cellH - 1) end
    hit(x, y, cwid, cellH, function(mods) selectTrack(masterTr, mods) end)
  end

  local rx = vx + 2 * (cwid + gap)
  local rw = W - pad - rx
  local lamp, state = 0x2A2A28, "STOP"
  if (ps & 4) == 4 then lamp, state = 0xFF3B30, "REC"
  elseif (ps & 2) == 2 then lamp, state = 0xF2B21E, "PAUSE"
  elseif playing then lamp, state = 0x3DDC5A, "PLAY" end
  txt(state, rx, y + 2, rw - 20, 16, 0xE4E4E0, 12, 4, true)
  setc(lamp); circ(rx + rw - 8, y + 10, 6, 1)
  txt(string.format("%.1f BPM", bpm), rx, y + 22, rw, 16, 0xE4E4E0, 12, 4, false)
  txt(string.format("%d/%d", num, den), rx, y + 38, rw, 16, 0xE4E4E0, 12, 4, false)
  rect(rx, y + cellH - 38, rw, 22, 0x1A1A19)
  txt("DR. SCHULZ 800", rx, y + cellH - 38, rw, 22, 0xD9D9D5, 13, 5, true)
  txt("TAPE RECORDER", rx, y + cellH - 14, rw, 12, 0xE4E4E0, 9, 1, true)
  y = y + cellH + pad

  toolbar(y, false)
  y = y + 38

  -- Spur-VUs
  local rows = math.ceil(#tracks / cols)
  local contentH = rows * (cellH + gap)
  local top, bottom = y, H - pad
  clampScroll(contentH, bottom - top)
  for i, t in ipairs(tracks) do
    local c = (i - 1) % cols
    local r = (i - 1) // cols
    local x = pad + c * (cwid + gap)
    local yy = top + r * (cellH + gap) - scroll
    if yy >= top and yy + cellH <= bottom then
      local tm = t.m
      local clip = tm.clip[1] or tm.clip[2]
      drawVU(x + 3, yy + 3, cwid - 6, vh2, math.max(tm.vu[1], tm.vu[2]), "", clip, "tape", true)
      local plate = clip and 0x7A1E18 or (t.sel and 0x5E605B or (t.bus and 0x2E3A4A or 0x1A1A19))
      rect(x, yy + vh2 + 8, cwid, 17, plate)
      txt(t.nr .. "  " .. t.name, x + 4, yy + vh2 + 8, cwid - 8, 17, t.sel and 0xFFFFFF or 0xE4E4E0, 12, 4, true)
      if t.sel then selFrame(x, yy, cwid, cellH - 1) end
      local trk = t.tr
      hit(x, yy, cwid, cellH, function(mods) selectTrack(trk, mods) end)
    end
  end
  scrollbar(top, bottom, contentH)
end

----------------------------------------------------------------------------
-- Hauptschleife
----------------------------------------------------------------------------
local lastT = reaper.time_precise()
local prevCap = 0

local function loop()
  SC = (gfx.ext_retina and gfx.ext_retina > 0) and gfx.ext_retina or 1
  local ch = gfx.getchar()
  if ch < 0 or ch == 27 then return end
  if ch == string.byte("t") or ch == string.byte("T") then
    theme = (theme == "reaper") and "tape" or "reaper"; setS("theme", theme); scroll = 0
  elseif ch == string.byte("o") or ch == string.byte("O") then
    orient = (orient == "h") and "v" or "h"; setS("orient", orient); scroll = 0
  elseif ch == string.byte("r") or ch == string.byte("R") then
    resetClips()
  end

  local now = reaper.time_precise()
  local dt = math.min(0.2, now - lastT)
  lastT = now

  local master = updateMeter(reaper.GetMasterTrack(0), dt)
  local tracks = collect(dt)

  local cap = gfx.mouse_cap
  if (prevCap & 1) == 1 and (cap & 1) == 0 then
    for _, b in ipairs(lastButtons) do
      if (gfx.mouse_x / SC) >= b.x and (gfx.mouse_x / SC) <= b.x + b.w and (gfx.mouse_y / SC) >= b.y and (gfx.mouse_y / SC) <= b.y + b.h then
        b.fn(prevCap)
        break
      end
    end
  end
  if (prevCap & 2) == 2 and (cap & 2) == 0 then resetClips() end
  prevCap = cap

  if gfx.mouse_wheel ~= 0 then
    scroll = math.max(0, scroll - gfx.mouse_wheel / 120 * 48)
    gfx.mouse_wheel = 0
  end

  buttons = {}
  if theme == "tape" then drawTape(master, tracks) else drawReaper(master, tracks) end
  lastButtons = buttons

  gfx.update()
  reaper.defer(loop)
end

local dock = tonumber(getS("dock", "0")) or 0
local wx = tonumber(getS("x", "100")) or 100
local wy = tonumber(getS("y", "100")) or 100
local ww = tonumber(getS("w", "780")) or 780
local wh = tonumber(getS("h", "1000")) or 1000

gfx.ext_retina = 1
gfx.init("Meter-Bridge", ww, wh, dock, wx, wy)

reaper.atexit(function()
  local d, x, y, w, h = gfx.dock(-1, 0, 0, 0, 0)
  setS("dock", d); setS("x", x); setS("y", y); setS("w", w); setS("h", h)
  gfx.quit()
end)

loop()
