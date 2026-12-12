-- Master Mono Anzeige (Hintergrund-Version)
-- Laeuft unsichtbar im Hintergrund. Sobald der Master-Track auf Mono
-- geschaltet wird, erscheint ein rotes Fenster mit "MONO".
-- Bei Stereo verschwindet das Fenster automatisch wieder.

-- Command-ID der Aktion "Master track: Toggle stereo/mono (L+R)".
local MONO_ACTION_ID = 40917

local W, H = 260, 110
local window_open = false
local dismissed = false

-- Ab Reaper 7: Erneutes Starten des Scripts beendet es (Ein/Aus-Schalter).
if reaper.set_action_options then
  reaper.set_action_options(1 | 4)
end

local function open_window()
  gfx.init("Master Mono", W, H, 0)
  gfx.setfont(1, "Arial", 56, string.byte("b"))
  window_open = true
end

local function close_window()
  gfx.quit()
  window_open = false
end

local function draw()
  gfx.set(0.75, 0.1, 0.1, 1)
  gfx.rect(0, 0, gfx.w, gfx.h, 1)
  gfx.set(1, 1, 1, 1)
  local text = "MONO"
  local tw, th = gfx.measurestr(text)
  gfx.x = (gfx.w - tw) / 2
  gfx.y = (gfx.h - th) / 2
  gfx.drawstr(text)
  gfx.update()
end

local function loop()
  local is_mono = reaper.GetToggleCommandState(MONO_ACTION_ID) == 1

  if is_mono then
    if not window_open and not dismissed then open_window() end
    if window_open then
      draw()
      -- Fenster von Hand geschlossen: erst beim naechsten Mono-Wechsel wieder oeffnen
      if gfx.getchar() < 0 then
        window_open = false
        dismissed = true
      end
    end
  else
    dismissed = false
    if window_open then close_window() end
  end

  reaper.defer(loop)
end

reaper.atexit(function()
  if window_open then gfx.quit() end
  if reaper.set_action_options then reaper.set_action_options(8) end
end)

loop()