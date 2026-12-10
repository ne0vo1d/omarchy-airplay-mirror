-- Hyprland window rules for the UxPlay mirror window (Omarchy Lua config).
--
-- Copy these lines into ~/.config/hypr/hyprland.lua (below the Omarchy
-- defaults), or save this file as ~/.config/hypr/airplay-receiver.lua and add
-- require("hypr.airplay-receiver") to hyprland.lua.
--
-- PLACEHOLDER MATCH: the class and title of the UxPlay waylandsink window
-- have not been checked yet. During the Phase 0 spike, start a mirror and run
--   hyprctl clients
-- then replace the match below with the real class or title.
local airplay_receiver = { title = "^(UxPlay.*|.*Omarchy)$" }

-- Pick one of the two layouts and leave the other commented out.

-- 1. Floating window, centred, 1280x720.
o.window(airplay_receiver, { float = true, center = true, size = { 1280, 720 } })

-- 2. Fullscreen on its own workspace.
-- o.window(airplay_receiver, { workspace = "9", fullscreen = true })

-- Keep the screen awake while something is being mirrored.
o.window(airplay_receiver, { idle_inhibit = "focus" })
