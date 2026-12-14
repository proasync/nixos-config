-- The black screen behind the power menu's [k] (scripts/powermenu.sh), for
-- Awesome and SomeWM. Every screen turns black and stays powered. Any key or
-- mouse click brings the desktop back; moving the pointer or scrolling does not.
--
-- It hides the screen, it does not lock it: there is no password, by choice
-- (the password lock was removed 2026-12-14, docs/desktop-freeze.md).
--
-- What keeps it from trapping anyone, on X11: if another program holds the
-- keyboard when the curtain comes down (an open menu), keys go to that program
-- and Awesome 4.3 cannot tell: its grab reports success either way. So the
-- grab is renewed every second until a key has arrived through it; once the
-- other program lets go, the next key lifts the curtain. A click lifts it
-- regardless. Measured in Xvfb with rofi holding the keyboard, 2026-12-14.

local awful   = require("awful")
local gears   = require("gears")
local naughty = require("naughty")
local wibox   = require("wibox")

local curtain = {}

local boxes = {}        -- screen → its black wibox, while the curtain is down
local down = false
local armed = false     -- false for the first moment, see GRACE
local arm_timer
local regrab_timer      -- X11 only, see the top of this file
local held_notifications = false
local is_somewm = awesome.release == "somewm"

-- The key or click that chose [k] is still down when the curtain appears; if
-- it is held, it repeats. Ignore input for this long so it cannot lift the
-- curtain again.
local GRACE = 0.5

-- naughty: a property on SomeWM (AwesomeWM git API), functions on Awesome 4.3
local naughty_has_property = naughty.suspended ~= nil
local function notifications_suspended()
    if naughty_has_property then return naughty.suspended end
    return naughty.is_suspended()
end
local function suspend_notifications(on)
    if naughty_has_property then naughty.suspended = on
    elseif on then naughty.suspend()
    else naughty.resume() end
end

local function stop_timer(t)
    if t and t.started then t:stop() end
end

local function on_key(_, _, event)
    -- a key arrived, so the grab is real: no need to renew it any more
    stop_timer(regrab_timer)
    regrab_timer = nil
    if event == "press" and armed then curtain.hide() end
    -- returning nothing keeps the key from every other grabber and window
end

local function new_box()
    local surface = wibox.widget { widget = wibox.container.background, bg = "#000000" }
    surface:connect_signal("button::press", function(_, _, _, button)
        if armed and button <= 3 then curtain.hide() end    -- 4 and up: scroll wheel
    end)
    -- No `type`: SomeWM 1.4 does not draw a wibox of type "splash" (it took
    -- the clicks and stayed invisible, 2026-12-14).
    return wibox {
        ontop = true, visible = false,
        bg = "#000000", border_width = 0, widget = surface,
    }
end

-- One box per screen, each the size of its screen; called again when a
-- monitor comes, goes or changes size while the curtain is down.
local function cover_screens()
    if not down then return end
    local seen = {}
    for s in screen do
        local box = boxes[s] or new_box()
        boxes[s] = box
        seen[s] = true
        box:geometry(s.geometry)
        box.visible = true
    end
    for s, box in pairs(boxes) do
        if not seen[s] then
            box.visible = false
            boxes[s] = nil
        end
    end
end

function curtain.show()
    if down then return end
    -- Keyboard first: no black screen unless the key handler is in place. A
    -- failed attempt must be undone, or awful.keygrabber believes it still
    -- grabs.
    local ok, err = pcall(awful.keygrabber.run, on_key)
    if not ok then
        pcall(awful.keygrabber.stop, on_key)
        gears.debug.print_warning("curtain: not shown, no key handler: " .. tostring(err))
        return
    end
    down = true
    armed = false
    arm_timer = gears.timer.start_new(GRACE, function()
        armed = true
        arm_timer = nil
        return false
    end)
    if not is_somewm then
        regrab_timer = gears.timer.start_new(1, function()
            if not down then return false end
            pcall(awful.keygrabber.stop, on_key)
            pcall(awful.keygrabber.run, on_key)
            return true
        end)
    end
    -- Notifications wait until the desktop is back, unless they were already
    -- switched off: then that stays as it was.
    held_notifications = not notifications_suspended()
    if held_notifications then suspend_notifications(true) end
    cover_screens()
end

function curtain.hide()
    if not down then return end
    down = false
    armed = false
    stop_timer(arm_timer)
    stop_timer(regrab_timer)
    arm_timer, regrab_timer = nil, nil
    pcall(awful.keygrabber.stop, on_key)
    for s, box in pairs(boxes) do
        box.visible = false
        boxes[s] = nil
    end
    if held_notifications then
        held_notifications = false
        suspend_notifications(false)
    end
end

function curtain.is_down() return down end

-- The screen list is still changing while these signals run.
local function screens_changed() gears.timer.delayed_call(cover_screens) end
screen.connect_signal("added", screens_changed)
screen.connect_signal("removed", screens_changed)
screen.connect_signal("property::geometry", screens_changed)

return curtain
