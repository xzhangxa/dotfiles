-- Enable natural touchpad scrolling.
hl.config({
  input = {
    touchpad = {
      natural_scroll = true,
    },
  },
})

-- Personal gestures: three fingers operate on the active window, four fingers
-- perform global actions. Replace only the affected Omarchy defaults.
local function replace_gesture(fingers, direction, action)
  hl.gesture({ fingers = fingers, direction = direction, action = "unset" })
  hl.gesture({ fingers = fingers, direction = direction, action = action })
end

local function fullscreen_up()
  local window = hl.get_active_window()
  if not window then return end

  hl.dispatch(hl.dsp.window.fullscreen({
    mode = "fullscreen",
    action = "set",
    window = window,
  }))
end

local function fullscreen_down_or_minimize()
  local window = hl.get_active_window()
  if not window then return end

  if (window.fullscreen or 0) ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen({
      mode = window.fullscreen == 1 and "maximized" or "fullscreen",
      action = "unset",
      window = window,
    }))
  else
    hl.exec_cmd("omarchy-hyprland-window-minimize")
  end
end

-- Move the active window to the neighbouring workspace.
replace_gesture(3, "left", function() hl.dispatch(hl.dsp.window.move({ workspace = "r-1" })) end)
replace_gesture(3, "right", function() hl.dispatch(hl.dsp.window.move({ workspace = "r+1" })) end)

-- Enter fullscreen; pull down to restore it or minimize a normal window.
replace_gesture(3, "up", fullscreen_up)
replace_gesture(3, "down", fullscreen_down_or_minimize)

-- Open the app grid or the Omarchy menu, closing the opposite overlay first.
local function overlay_open(namespace)
  for _, layer in ipairs(hl.get_layers()) do
    if layer.namespace == namespace and layer.mapped ~= false then return true end
  end
  return false
end

local function four_up()
  if overlay_open("omarchy-menu") then
    hl.dispatch(hl.dsp.global("omarchy:menu.root"))
  else
    hl.exec_cmd("omarchy-shell -q omarchy.dock apps")
  end
end

local function four_down()
  if overlay_open("omarchy-dock-apps") then
    hl.exec_cmd("omarchy-shell -q omarchy.dock apps")
  else
    hl.dispatch(hl.dsp.global("omarchy:menu.root"))
  end
end

hl.gesture({ fingers = 4, direction = "up", action = four_up })
replace_gesture(4, "down", four_down)
replace_gesture(4, "left", function() hl.dispatch(hl.dsp.focus({ workspace = "r+1" })) end)
replace_gesture(4, "right", function() hl.dispatch(hl.dsp.focus({ workspace = "r-1" })) end)
