--[[

     Awesome WM configuration template
     https://github.com/awesomeWM
     Freedesktop : https://github.com/lcpz/awesome-freedesktop
     Copycats themes : https://github.com/lcpz/awesome-copycats
     lain : https://github.com/lcpz/lain

--]]

-- {{{ Required libraries
local awesome, client, mouse, screen = awesome, client, mouse, screen
local ipairs, string, os, tostring    = ipairs, string, os, tostring

--https://awesomewm.org/doc/api/documentation/05-awesomerc.md.html
-- Standard awesome library
local gears                                               = require("gears") --Utilities such as color parsing and objects
local awful                                               = require("awful") --Everything related to window managment
require("awful.autofocus")
-- Widget and layout library
local wibox                          = require("wibox")

-- Theme handling library
local beautiful                      = require("beautiful")

-- Notification library
local naughty                        = require("naughty")
naughty.config.defaults['icon_size'] = 100

local lain                           = require("lain")
local freedesktop                    = require("freedesktop")

-- Enable hotkeys help widget for VIM and other apps
-- when client with a matching name is opened:
local hotkeys_popup                  = require("awful.hotkeys_popup").widget
require("awful.hotkeys_popup.keys")
local my_table = gears.table
local dpi      = require("beautiful.xresources").apply_dpi
local hostname = io.popen("uname -n"):read("*l")

-- SomeWM (Wayland, modules/somewm.nix) runs this same file: it falls back to
-- ~/.config/awesome/rc.lua. Under it, X11-only parts are skipped and the
-- Wayland replacement sits next to each one. Awesome 4.3 reports its codename.
local is_somewm = awesome.release == "somewm"
if is_somewm then
    -- X11 gets these from Nix (services.xserver.xkb, services.libinput).
    awful.input.xkb_layout = "us"   -- Mod+space switches, like setxkbmap below
    awful.input.tap_to_click = 1
    -- SomeWM reads ~/.Xresources too, where the laptop's Xft.dpi 160 is for X11.
    -- Here the output scale (configs/<host>/somewm.lua) already enlarges
    -- everything, so Lua-side sizes stay at 96 or they would be scaled twice.
    require("beautiful.xresources").set_dpi(96)
    awful.screen.connect_for_each_screen(function(s) s.dpi = 96 end)

    -- Windows glide to their new place when the tiling changes (layout
    -- switch, window opened or closed, resize, swap). 0.25 s, about what
    -- Raven2cz uses (0.1 s was so short it read as a flicker). Set
    -- duration = 0 to go back to instant. Workspace switches stay instant.
    -- SomeWM 1.4's carousel animates its own scrolling (it has
    -- carousel.scroll_duration), and both would move the same windows, so
    -- there the animation is off in carousel. This handler is connected
    -- before layout_animation's own "arrange" handler, so it decides per
    -- screen just before that one runs. From 2.x the carousel scrolls through
    -- layout_animation itself, so it stays on.
    local layout_anim
    local car = awful.layout.suit.carousel
    if car and car.scroll_duration then
        screen.connect_signal("arrange", function(s)
            if not layout_anim then return end
            local l = awful.layout.get(s)
            layout_anim.enabled = l ~= car and l ~= car.vertical
        end)
    end
    layout_anim = require("somewm.layout_animation")
    layout_anim.duration = 0.25
end



-- {{{ Error handling and notification popups
if is_somewm then
    -- Awesome's newer naughty API, which SomeWM 1.4 already has. SomeWM 2.x
    -- removed naughty.notify and the built-in popup, so without the
    -- request::display handler no notification would show at all (apps',
    -- errors). naughty itself turns startup errors and debug::error into
    -- request::display_error.
    naughty.connect_signal("request::display_error", function(message, startup)
        naughty.notification {
            urgency = "critical",
            title   = "Oops, an error happened" .. (startup and " during startup!" or "!"),
            message = message,
        }
    end)
    naughty.connect_signal("request::display", function(n)
        naughty.layout.box { notification = n }
    end)
else
    -- Awesome 4.3: popups are built in; only errors need handling here.
    -- Check if awesome encountered an error during startup and fell back to
    -- another config (This code will only ever execute for the fallback config)
    if awesome.startup_errors then
        naughty.notify({
            preset = naughty.config.presets.critical,
            title = "Oops, there were errors during startup!",
            text = awesome.startup_errors
        })
    end

    -- Handle runtime errors after startup
    local in_error = false
    awesome.connect_signal("debug::error", function(err)
        if in_error then return end
        in_error = true

        naughty.notify({
            preset = naughty.config.presets.critical,
            title = "Oops, an error happened!",
            text = tostring(err)
        })
        in_error = false
    end)
end
-- }}}

-- {{{ Autostart windowless processes
local function run_once(cmd_arr)
    for _, cmd in ipairs(cmd_arr) do
        awful.spawn.with_shell(string.format("pgrep -u $USER -fx '%s' > /dev/null || (%s)", cmd, cmd))
    end
end

-- entries must be comma-separated; unclutter is X11-only (SomeWM: skipped)
run_once(is_somewm and { "blueman-applet" } or { "unclutter -root", "blueman-applet" })

-- Load external configuration files
local home_dir = os.getenv("HOME")
local config_dir = home_dir .. "/.config/awesome/"

local themes = {
    "proasync", --1
}

-- choose your theme here
local chosen_theme = themes[1]

local theme_path = string.format("%s/.config/awesome/themes/%s/theme.lua", os.getenv("HOME"), chosen_theme)

-- modkey or mod4 = super key
local modkey                       = "Mod4"
local altkey                       = "Mod1"
local ctrlKey                      = "Control"

-- Personal variables
local browser1                     = "google-chrome-stable -no-default-browser-check"
local editorgui                    = "code"
local filemanager                  = "thunar"
local terminal                     = "alacritty"

awful.layout.layouts               = {
    awful.layout.suit.tile,
    awful.layout.suit.floating,
    awful.layout.suit.tile.left,
    awful.layout.suit.tile.bottom,
    awful.layout.suit.tile.top,
    awful.layout.suit.max,
    awful.layout.suit.magnifier,
    awful.layout.suit.fair,             -- equal-size grid (4 windows = 2x2)
    awful.layout.suit.fair.horizontal,
    awful.layout.suit.spiral,
    awful.layout.suit.spiral.dwindle,
}
-- SomeWM's carousel: niri-style scrolling columns. Keys: see "Carousel" below.
-- Awesome 4.3 has no carousel, so the list there stays as above.
local carousel = awful.layout.suit.carousel
if carousel then table.insert(awful.layout.layouts, carousel) end
-- Three-finger touchpad swipe pans the carousel view (does nothing in other layouts).
if carousel then carousel.make_gesture_binding() end
local function in_carousel()
    return carousel ~= nil and awful.layout.get(awful.screen.focused()) == carousel
end
-- niri's consume-or-expel: a window alone in its column joins the column on
-- that side; a window stacked with others gets a column of its own. Windows in
-- one column share x and width.
local function carousel_consume_or_expel(dir)
    local c = client.focus
    if not c or not in_carousel() then return end
    local g, n = c:geometry(), 0
    for _, o in ipairs(c.screen.tiled_clients) do
        local og = o:geometry()
        if og.x == g.x and og.width == g.width then n = n + 1 end
    end
    if n > 1 then carousel.expel_window() else carousel.push_window(dir) end
end

local tagnames                     = { "➊", "➋", "➌", "➍", "➎", "➏", "➐", "➑", "➒" }
awful.layout.suit.tile.left.mirror = true


local taglist_buttons                  = my_table.join(
    awful.button({}, 1, function(t) t:view_only() end),
    awful.button({ modkey }, 1, function(t)
        if client.focus then
            client.focus:move_to_tag(t)
        end
    end),
    awful.button({}, 3, awful.tag.viewtoggle),
    awful.button({ modkey }, 3, function(t)
        if client.focus then
            client.focus:toggle_tag(t)
        end
    end),
    awful.button({}, 4, function(t) awful.tag.viewnext(t.screen) end),
    awful.button({}, 5, function(t) awful.tag.viewprev(t.screen) end)
)

local tasklist_buttons                 = my_table.join(
    awful.button({}, 1, function(c)
        if c == client.focus then
            c.minimized = true
        else
            -- Without this, the following
            -- :isvisible() makes no sense
            c.minimized = false
            if not c:isvisible() and c.first_tag then
                c.first_tag:view_only()
            end
            -- This will also un-minimize
            -- the client, if needed
            client.focus = c
            c:raise()
        end
    end),
    awful.button({}, 3, function()
        local instance = nil

        return function()
            if instance and instance.wibox.visible then
                instance:hide()
                instance = nil
            else
                instance = awful.menu.clients({ theme = { width = dpi(250) } })
            end
        end
    end),
    awful.button({}, 4, function() awful.client.focus.byidx(1) end),
    awful.button({}, 5, function() awful.client.focus.byidx(-1) end)
)

-- Load the theme once, here. (It used to load twice; lain attaches each
-- widget's poll to a shared timer on every load, so every widget polled twice.)
beautiful.init(theme_path)
-- }}}



-- {{{ Menu
local myawesomemenu = {
    { "hotkeys", function() return false, hotkeys_popup.show_help end },
}

local mymainmenu = freedesktop.menu.build({
    before = {
        { "Awesome", myawesomemenu },
    },
    after = {
        { "Terminal", terminal },
        { "Log out",  function() awesome.quit() end },
        { "Sleep",    "systemctl suspend" },
        { "Restart",  "systemctl reboot" },
        { "Shutdown", "systemctl poweroff" },
    }
})

-- No borders when rearranging only 1 non-floating or maximized client
screen.connect_signal("arrange", function(s)
    local only_one = #s.tiled_clients == 1
    for _, c in pairs(s.clients) do
        if c._no_border then   -- e.g. Flameshot's overlay (configs/default/rules.lua)
            c.border_width = 0
        elseif only_one and not c.floating or c.maximized then
            c.border_width = dpi(2)
        else
            c.border_width = beautiful.border_width
        end
    end
end)

--Create a wibox for each screen and add it. The theme gets these values
-- here (they used to travel in awful.util, which SomeWM 2.x removed).
local screen_cfg = {
    terminal         = terminal,
    tagnames         = tagnames,
    taglist_buttons  = taglist_buttons,
    tasklist_buttons = tasklist_buttons,
}
awful.screen.connect_for_each_screen(function(s)
    beautiful.at_screen_connect(s, screen_cfg)
    s.systray = wibox.widget.systray()
    s.systray.visible = true
end)
-- }}}

-- {{{ Mouse bindings
root.buttons(my_table.join(
    awful.button({}, 3, function() mymainmenu:toggle() end),
    awful.button({}, 4, awful.tag.viewnext),
    awful.button({}, 5, awful.tag.viewprev)
))
-- }}}
-- Keyboard map changer
kbdcfg = {}
kbdcfg.cmd = "setxkbmap"
kbdcfg.layout = { { "us", "" }, { "se", "" } }
kbdcfg.current = 1 -- us is our default layout
kbdcfg.switch = function()
    kbdcfg.current = kbdcfg.current % #(kbdcfg.layout) + 1
    local t = kbdcfg.layout[kbdcfg.current]
    if is_somewm then
        awful.input.xkb_layout = t[1]   -- setxkbmap only reaches X11
    else
        os.execute(kbdcfg.cmd .. " " .. t[1] .. " " .. t[2])
    end
    if beautiful.set_keyboard_layout then beautiful.set_keyboard_layout(t[1]) end
end

-- Screens by position: left to right (then top to bottom), wrapping around.
-- Screen numbers follow the order screens were created, and under SomeWM that
-- changes whenever a monitor drops out and returns (screen-restore.lua), so
-- "next by number" flipped direction (2026-10-21). Position never does.
local function screen_beside(s, step)
    local list = {}
    for o in screen do list[#list + 1] = o end
    table.sort(list, function(a, b)
        if a.geometry.x ~= b.geometry.x then return a.geometry.x < b.geometry.x end
        return a.geometry.y < b.geometry.y
    end)
    for i, o in ipairs(list) do
        if o == s then return list[(i - 1 + step) % #list + 1] end
    end
    return s
end

-- Move a window to the screen beside it; focus and the pointer go with it, so
-- the same key moves it on (sloppy focus would hand focus to whatever window is
-- under the pointer). Delayed: the layout places the window first.
local function move_beside(c, step)
    local s = screen_beside(c.screen, step)
    if s == c.screen then return end
    c:move_to_screen(s)
    gears.timer.delayed_call(function()
        if not c.valid then return end
        local g = c:geometry()
        mouse.coords({ x = g.x + g.width / 2, y = g.y + g.height / 2 }, true)
        client.focus = c
        c:raise()
    end)
end

-- rofi (launcher, power menu) is an overlay on Wayland, not a window. Once one
-- stayed open under SomeWM with Escape going to the window behind it
-- (2026-10-21; not reproduced since), so it can always be closed: its key
-- toggles it, and a click on a window closes it (clientbuttons), as rofi
-- itself does under X11.
local function rofi_toggle(cmd)
    awful.spawn.with_shell("pkill -x rofi || " .. cmd)
end

local function rofi_open()
    if not is_somewm or not layer_surface then return false end
    for _, l in ipairs(layer_surface.get() or {}) do
        if l.namespace == "rofi" then return true end
    end
    return false
end

-- {{{ Key bindings
globalkeys = my_table.join(

-- {{{ Personal keybindings

-- super + ...
    awful.key({ modkey }, "space", function() kbdcfg.switch() end),
    awful.key({ modkey }, "c", function() awful.screen.focused().quake:toggle() end,
        { description = "drop-down terminal", group = "launcher" }),
    -- X11 needs the laptop panel's big sizes, which SomeWM scales itself
    -- (why two files: ~/.config/rofi/launcher.rasi).
    awful.key({ modkey }, "r", function()
            rofi_toggle("rofi -show drun -theme ~/.config/rofi/" .. (is_somewm and "launcher.rasi" or "launcher-x11.rasi"))
        end,
        { description = "rofi launcher (again: close it)", group = "super" }),
    awful.key({ modkey }, "v", function() awful.spawn("pavucontrol") end,
        { description = "pulseaudio control", group = "super" }),
    -- Flameshot in both. X11: its legacy X11 grabber (home.nix sets
    -- useX11LegacyScreenshot). SomeWM: the Screenshot portal, i.e.
    -- xdg-desktop-portal-wlr running grim; its overlay is placed by a rule in
    -- configs/default/rules.lua.
    awful.key({ modkey }, "p", function() awful.spawn("flameshot gui") end,
        { description = "screenshot (flameshot)", group = "super" }),
    awful.key({ modkey }, "x", function() rofi_toggle("~/.config/awesome/scripts/powermenu.sh") end,
        { description = "power menu (again: close it)", group = "hotkeys" }),
    awful.key({ modkey }, "Escape", function()
            if is_somewm then   -- no xkill on Wayland: click a window to kill it
                mousegrabber.run(function(m)
                    if not m.buttons[1] then return true end
                    local c = mouse.current_client
                    if c then c:kill() end
                    return false
                end, "pirate")
            else
                awful.spawn("xkill")
            end
        end,
        { description = "Kill proces", group = "hotkeys" }),

    -- super + shift + ...
    awful.key({ modkey, "Shift" }, "Return", function() awful.spawn(filemanager) end),
    awful.key({ modkey, "Shift" }, "p", function()
            if not is_somewm then awful.spawn.with_shell("~/.config/awesome/scripts/picom-restart.sh") end
        end,
        { description = "restart picom (screen frozen, cursor moves)", group = "hotkeys" }),
    awful.key({ modkey, "Shift" }, "d",
        function()
            awful.spawn(string.format(
                "dmenu_run -i -nb '#6ffccb' -nf '#373c3d' -sb '#373c3d' -sf '#6ffccb' -fn NotoMonoRegular:bold:pixelsize=24",
                beautiful.bg_normal, beautiful.fg_normal, beautiful.bg_focus, beautiful.fg_focus))
        end,
        { description = "show dmenu", group = "hotkeys" }),

    -- ctrl + shift + ...
    awful.key({ ctrlKey, "Shift" }, "Escape", function() awful.spawn("alacritty -e htop") end,
        { description = "task manager (htop)", group = "hotkeys" }),


    -- Hotkeys Awesome

    awful.key({ modkey, }, "w", hotkeys_popup.show_help,
        { description = "show help", group = "awesome" }),

    -- Tag browsing with modkey
    awful.key({ modkey, }, "Left", awful.tag.viewprev,
        { description = "view previous", group = "tag" }),
    awful.key({ modkey, }, "Right", awful.tag.viewnext,
        { description = "view next", group = "tag" }),
    -- Tag browsing alt + tab
    awful.key({ altkey, }, "Tab", awful.tag.viewnext,
        { description = "view next", group = "tag" }),
    awful.key({ altkey, "Shift" }, "Tab", awful.tag.viewprev,
        { description = "view previous", group = "tag" }),

    -- Tag browsing modkey + tab
    awful.key({ modkey, }, "Tab", awful.tag.viewnext,
        { description = "view next", group = "tag" }),
    awful.key({ modkey, "Shift" }, "Tab", awful.tag.viewprev,
        { description = "view previous", group = "tag" }),


    -- By direction client focus (vim HJKL)
    awful.key({ modkey }, "j",
        function()
            awful.client.focus.global_bydirection("down")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus down", group = "client" }),
    awful.key({ modkey }, "k",
        function()
            awful.client.focus.global_bydirection("up")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus up", group = "client" }),
    awful.key({ modkey }, "h",
        function()
            awful.client.focus.global_bydirection("left")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus left", group = "client" }),
    awful.key({ modkey }, "l",
        function()
            awful.client.focus.global_bydirection("right")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus right", group = "client" }),


    -- By direction client focus with arrows
    awful.key({ ctrlKey, modkey }, "Down",
        function()
            awful.client.focus.global_bydirection("down")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus down", group = "client" }),
    awful.key({ ctrlKey, modkey }, "Up",
        function()
            awful.client.focus.global_bydirection("up")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus up", group = "client" }),
    awful.key({ ctrlKey, modkey }, "Left",
        function()
            awful.client.focus.global_bydirection("left")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus left", group = "client" }),
    awful.key({ ctrlKey, modkey }, "Right",
        function()
            awful.client.focus.global_bydirection("right")
            if client.focus then client.focus:raise() end
        end,
        { description = "focus right", group = "client" }),


    -- Layout manipulation
    awful.key({ modkey, "Shift" }, "j", function() awful.client.swap.byidx(1) end,
        { description = "swap with next client by index", group = "client" }),
    awful.key({ modkey, "Shift" }, "k", function() awful.client.swap.byidx(-1) end,
        { description = "swap with previous client by index", group = "client" }),
    awful.key({ modkey, }, "u", awful.client.urgent.jumpto,
        { description = "jump to urgent client", group = "client" }),
    awful.key({ ctrlKey, }, "Tab",
        function()
            awful.client.focus.history.previous()
            if client.focus then
                client.focus:raise()
            end
        end,
        { description = "go back", group = "client" }),

    -- Show/Hide Wibox
    awful.key({ modkey }, "b", function()
            for s in screen do
                s.mywibox.visible = not s.mywibox.visible
                if s.mybottomwibox then
                    s.mybottomwibox.visible = not s.mybottomwibox.visible
                end
            end
        end,
        { description = "toggle wibox", group = "awesome" }),

    -- Show/Hide Systray
    awful.key({ modkey }, "-", function()
        awful.screen.focused().systray.visible = not awful.screen.focused().systray.visible
    end, { description = "Toggle systray visibility", group = "awesome" }),

    -- Show/Hide Systray
    awful.key({ modkey }, "KP_Subtract", function()
        awful.screen.focused().systray.visible = not awful.screen.focused().systray.visible
    end, { description = "Toggle systray visibility", group = "awesome" }),


    -- On the fly useless gaps change
    awful.key({ altkey, "Shift" }, "j", function() lain.util.useless_gaps_resize(1) end,
        { description = "increment useless gaps", group = "tag" }),
    awful.key({ altkey, "Shift" }, "k", function() lain.util.useless_gaps_resize(-1) end,
        { description = "decrement useless gaps", group = "tag" }),

    -- Dynamic tagging
    awful.key({ modkey, "Shift" }, "n", function() lain.util.add_tag() end,
        { description = "add new tag", group = "tag" }),
    awful.key({ modkey, "Control" }, "r", function() lain.util.rename_tag() end,
        { description = "rename tag", group = "tag" }),
    awful.key({ modkey, "Shift" }, "Left", function() lain.util.move_tag(-1) end,
        { description = "move tag to the left", group = "tag" }),
    awful.key({ modkey, "Shift" }, "Right", function() lain.util.move_tag(1) end,
        { description = "move tag to the right", group = "tag" }),
    awful.key({ modkey, "Shift" }, "y", function() lain.util.delete_tag() end,
        { description = "delete tag", group = "tag" }),

    -- Standard program
    awful.key({ modkey, }, "Return", function() awful.spawn(terminal) end,
        { description = terminal, group = "super" }),
    awful.key({ modkey, "Shift" }, "r", awesome.restart,
        { description = "reload awesome", group = "awesome" }),

    -- Screens
    -- Screen focus (Super+,/. — matching Hyprland), by position (screen_beside)
    awful.key({ modkey, }, ",", function() awful.screen.focus(screen_beside(awful.screen.focused(), -1)) end,
        { description = "focus the screen to the left", group = "screens" }),
    awful.key({ modkey, }, ".", function() awful.screen.focus(screen_beside(awful.screen.focused(), 1)) end,
        { description = "focus the screen to the right", group = "screens" }),
    -- super + ... function keys
    awful.key({ modkey }, "F1", function() awful.spawn(browser1) end,
        { description = browser1, group = "function keys" }),
    awful.key({ modkey }, "F2", function() awful.spawn(editorgui) end,
        { description = "run gui editor", group = "function keys" }),
    awful.key({ modkey }, "F3", function() awful.spawn("teams-for-linux") end,
        { description = "teams-for-linux", group = "function keys" }),
    awful.key({ modkey }, "F4", function() awful.spawn("dbeaver") end,
        { description = "dbeaver", group = "function keys" }),
    awful.key({ modkey }, "F5", function() awful.spawn("gimp") end,
        { description = "gimp", group = "function keys" }),
    awful.key({ modkey }, "F6", function() awful.spawn("inkscape") end,
        { description = "inkscape", group = "function keys" }),
    -- Layout resize (Super+Ctrl+HJKL — matching Hyprland)
    awful.key({ modkey, "Control" }, "h", function()
            if in_carousel() then carousel.adjust_column_width(-0.05) else awful.tag.incmwfact(-0.05) end
        end,
        { description = "narrower: master width (carousel: column)", group = "layout" }),
    awful.key({ modkey, "Control" }, "l", function()
            if in_carousel() then carousel.adjust_column_width(0.05) else awful.tag.incmwfact(0.05) end
        end,
        { description = "wider: master width (carousel: column)", group = "layout" }),
    -- Carousel (SomeWM): niri's keys where free. Keycodes for =, [ and ] so
    -- they are the same keys on the us and se layouts (se puts ´, å, ¨ there).
    awful.key({ modkey, "Shift" }, "h", function()
            if in_carousel() then carousel.move_column(-1) else awful.client.swap.global_bydirection("left") end
        end,
        { description = "move left (carousel: column)", group = "layout" }),
    awful.key({ modkey, "Shift" }, "l", function()
            if in_carousel() then carousel.move_column(1) else awful.client.swap.global_bydirection("right") end
        end,
        { description = "move right (carousel: column)", group = "layout" }),
    awful.key({ modkey }, "#21", function() if in_carousel() then carousel.cycle_column_width() end end,
        { description = "carousel: column width 1/3, 1/2, 2/3, full", group = "layout" }),
    awful.key({ modkey }, "#34", function() carousel_consume_or_expel(-1) end,
        { description = "carousel: into left column / own column", group = "layout" }),
    awful.key({ modkey }, "#35", function() carousel_consume_or_expel(1) end,
        { description = "carousel: into right column / own column", group = "layout" }),
    awful.key({ modkey }, "Home", function() if in_carousel() then carousel.focus_first_column() end end,
        { description = "carousel: first column", group = "layout" }),
    awful.key({ modkey }, "End", function() if in_carousel() then carousel.focus_last_column() end end,
        { description = "carousel: last column", group = "layout" }),
    awful.key({ modkey, "Control" }, "k", function() awful.tag.incnmaster(1, nil, true) end,
        { description = "increase master clients", group = "layout" }),
    awful.key({ modkey, "Control" }, "j", function() awful.tag.incnmaster(-1, nil, true) end,
        { description = "decrease master clients", group = "layout" }),
    -- Toggle layout (Super+Shift+S — matching Hyprland)
    awful.key({ modkey, "Shift" }, "s", function() awful.layout.inc(1) end,
        { description = "next layout", group = "layout" }),
    awful.key({ altkey, }, "space", function() awful.layout.inc(1) end,
        { description = "next layout", group = "layout" }),

    awful.key({ modkey, "Control" }, "n",
        function()
            local c = awful.client.restore()
            -- Focus restored client
            if c then
                client.focus = c
                c:raise()
            end
        end,
        { description = "restore minimized", group = "client" }),

    -- Brightness (brightnessctl)
    awful.key({}, "XF86MonBrightnessUp", function() os.execute("brightnessctl set +10%") end,
        { description = "+10%", group = "hotkeys" }),
    awful.key({}, "XF86MonBrightnessDown", function() os.execute("brightnessctl set 10%-") end,
        { description = "-10%", group = "hotkeys" }),

    -- ALSA volume control
    awful.key({}, "XF86AudioRaiseVolume",
        function()
            os.execute(string.format("amixer -q set %s 1%%+", beautiful.volume.channel))
            beautiful.volume.update()
        end),
    awful.key({}, "XF86AudioLowerVolume",
        function()
            os.execute(string.format("amixer -q set %s 1%%-", beautiful.volume.channel))
            beautiful.volume.update()
        end),
    awful.key({}, "XF86AudioMute",
        function()
            os.execute(string.format("amixer -q set %s toggle",
                beautiful.volume.togglechannel or beautiful.volume.channel))
            beautiful.volume.update()
        end),
    awful.key({ ctrlKey, "Shift" }, "m",
        function()
            os.execute(string.format("amixer -q set %s 100%%", beautiful.volume.channel))
            beautiful.volume.update()
        end),
    awful.key({ ctrlKey, "Shift" }, "0",
        function()
            os.execute(string.format("amixer -q set %s 0%%", beautiful.volume.channel))
            beautiful.volume.update()
        end),


    awful.key({ altkey }, "x",
        function()
            awful.prompt.run {
                prompt       = "Run Lua code: ",
                textbox      = awful.screen.focused().mypromptbox.widget,
                exe_callback = function(s) return assert(load(s))() end,  -- was awful.util.eval
                history_path = gears.filesystem.get_cache_dir() .. "/history_eval"
            }
        end,
        { description = "lua execute prompt", group = "awesome" })
)

clientkeys = my_table.join(
    awful.key({ altkey, "Shift" }, "m", lain.util.magnify_client,
        { description = "magnify client", group = "client" }),
    awful.key({ modkey, }, "f",
        function(c)
            c.fullscreen = not c.fullscreen
            c:raise()
        end,
        { description = "toggle fullscreen", group = "client" }),
    -- Titlebars are off by default (rules: titlebars_enabled = false). toggle
    -- builds this window's titlebar on first use (request::titlebars below).
    awful.key({ modkey, "Shift" }, "t", function(c) awful.titlebar.toggle(c) end,
        { description = "toggle titlebar", group = "client" }),
    awful.key({ modkey, }, "q", function(c) c:kill() end,
        { description = "close", group = "super" }),
    awful.key({ modkey, }, "m", function(c)
        c._user_maximized = not c.maximized
        c.maximized = not c.maximized
        c:raise()
    end,
        { description = "toggle maximize", group = "client" }),
    awful.key({ modkey, "Shift" }, "space", function(c) c.floating = not c.floating end,
        { description = "toggle floating", group = "client" }),
    -- The master is the first visible client (awful.client.getmaster, gone in SomeWM 2.x).
    awful.key({ modkey, "Control" }, "Return", function(c) c:swap(awful.client.visible(awful.screen.focused())[1]) end,
        { description = "move to master", group = "client" }),
    -- Move window to screen (Super+Shift+,/. — matching Hyprland), by position
    awful.key({ modkey, "Shift" }, ",", function(c) move_beside(c, -1) end,
        { description = "move to the screen to the left", group = "client" }),
    awful.key({ modkey, "Shift" }, ".", function(c) move_beside(c, 1) end,
        { description = "move to the screen to the right", group = "client" })
)

-- Bind all key numbers to tags.
-- Be careful: we use keycodes to make it works on any keyboard layout.
-- This should map on the top row of your keyboard, usually 1 to 9.
for i = 1, 9 do
    -- Hack to only show tags 1 and 9 in the shortcut window (mod+s)
    local descr_view, descr_toggle, descr_move, descr_toggle_focus
    if i == 1 or i == 9 then
        descr_view = { description = "view tag #", group = "tag" }
        descr_toggle = { description = "toggle tag #", group = "tag" }
        descr_move = { description = "move focused client to tag #", group = "tag" }
        descr_toggle_focus = { description = "toggle focused client on tag #", group = "tag" }
    end
    globalkeys = my_table.join(globalkeys,
        -- View tag only.
        awful.key({ modkey }, "#" .. i + 9,
            function()
                local screen = awful.screen.focused()
                local tag = screen.tags[i]
                if tag then
                    tag:view_only()
                end
            end,
            descr_view),
        -- Toggle tag display.
        awful.key({ modkey, "Control" }, "#" .. i + 9,
            function()
                local screen = awful.screen.focused()
                local tag = screen.tags[i]
                if tag then
                    awful.tag.viewtoggle(tag)
                end
            end,
            descr_toggle),
        -- Move client to tag.
        awful.key({ modkey, "Shift" }, "#" .. i + 9,
            function()
                if client.focus then
                    local tag = client.focus.screen.tags[i]
                    if tag then
                        client.focus:move_to_tag(tag)
                        tag:view_only()
                    end
                end
            end,
            descr_move),
        -- Toggle tag on focused client.
        awful.key({ modkey, "Control", "Shift" }, "#" .. i + 9,
            function()
                if client.focus then
                    local tag = client.focus.screen.tags[i]
                    if tag then
                        client.focus:toggle_tag(tag)
                    end
                end
            end,
            descr_toggle_focus)
    )
end

clientbuttons = gears.table.join(
    awful.button({}, 1, function(c)
        if rofi_open() then awful.spawn({ "pkill", "-x", "rofi" }, false) end
        c:emit_signal("request::activate", "mouse_click", { raise = true })
    end),
    awful.button({ modkey }, 1, function(c)
        c:emit_signal("request::activate", "mouse_click", { raise = true })
        awful.mouse.client.move(c)
    end),
    awful.button({ modkey }, 3, function(c)
        c:emit_signal("request::activate", "mouse_click", { raise = true })
        awful.mouse.client.resize(c)
    end)
)

-- Set keys
root.keys(globalkeys)
-- }}}

-- {{{ Signals
-- Signal function to execute when a new client appears. SomeWM 2.x only
-- emits "request::manage" (1.4 has it too); Awesome 4.3 only "manage".
client.connect_signal(is_somewm and "request::manage" or "manage", function(c)
    -- Set the windows at the slave,
    -- i.e. put it at the end of others instead of setting it master.
    -- if not awesome.startup then awful.client.setslave(c) end

    if awesome.startup and
        not c.size_hints.user_position
        and not c.size_hints.program_position then
        -- Prevent clients from being unreachable after screen count changes.
        awful.placement.no_offscreen(c)
    end

end)

-- Prevent apps from self-maximizing (e.g. Chrome restoring its state)
-- Super+m still works because it toggles the property after this check
client.connect_signal("property::maximized", function(c)
    if c.maximized and not c._user_maximized then
        c.maximized = false
        c.maximized_horizontal = false
        c.maximized_vertical = false
    end
end)

-- Add a titlebar if titlebars_enabled is set to true in the rules.
client.connect_signal("request::titlebars", function(c)
    -- Custom
    if beautiful.titlebar_fun then
        beautiful.titlebar_fun(c)
        return
    end

    -- Default
    -- buttons for the titlebar
    local buttons = my_table.join(
        awful.button({}, 1, function()
            c:emit_signal("request::activate", "titlebar", { raise = true })
            awful.mouse.client.move(c)
        end),
        awful.button({}, 3, function()
            c:emit_signal("request::activate", "titlebar", { raise = true })
            awful.mouse.client.resize(c)
        end)
    )

    awful.titlebar(c, { size = dpi(21) }):setup {
        { -- Left
            awful.titlebar.widget.iconwidget(c),
            buttons = buttons,
            layout  = wibox.layout.fixed.horizontal
        },
        {     -- Middle
            { -- Title
                align  = "center",
                widget = awful.titlebar.widget.titlewidget(c)
            },
            buttons = buttons,
            layout  = wibox.layout.flex.horizontal
        },
        { -- Right
            awful.titlebar.widget.floatingbutton(c),
            awful.titlebar.widget.maximizedbutton(c),
            awful.titlebar.widget.stickybutton(c),
            awful.titlebar.widget.ontopbutton(c),
            awful.titlebar.widget.closebutton(c),
            layout = wibox.layout.fixed.horizontal()
        },
        layout = wibox.layout.align.horizontal
    }
end)

-- Keyboard layout already configured above (line 265-273)

-- Enable sloppy focus, so that focus follows mouse.
client.connect_signal("mouse::enter", function(c)
    c:emit_signal("request::activate", "mouse_enter", { raise = false })
end)

client.connect_signal("focus", function(c) c.border_color = beautiful.border_focus end)
client.connect_signal("unfocus", function(c) c.border_color = beautiful.border_normal end)

-- }}}

-- Load per-host rules and autostart, fall back to default; returns what the file returns
local function load_config(name)
    local host_path = config_dir .. "configs/" .. hostname .. "/" .. name
    local default_path = config_dir .. "configs/default/" .. name
    local f = io.open(host_path, "r")
    if f then
        f:close()
        return dofile(host_path)
    end
    return dofile(default_path)
end

load_config("rules.lua")
load_config("autostart.lua")
local somewm_host = {}
if is_somewm then
    somewm_host = load_config("somewm.lua") or {}    -- Wayland output layout; idle_off below
    require("screen-restore")    -- windows back to a monitor that returns (screen-restore.lua)
end

-- Autostart applications

if not is_somewm then
    -- picom is the X11 compositor; SomeWM composites itself
    awful.spawn.with_shell("pgrep -u $USER -x picom > /dev/null || $HOME/.config/awesome/scripts/picom-restart.sh")
    -- Nothing locks the screen, by choice: no automatic lock and, since
    -- 2026-12-14, no password lock at all. The power menu's k gives a black
    -- screen that any key lifts (curtain.lua). Never start xss-lock here: it
    -- runs its locker whenever X's screensaver activates, and the X server
    -- activates it when DPMS turns the screens off, `xset s off` or not. That
    -- locked the laptop after 10 idle minutes (2026-12-10; measured,
    -- docs/desktop-freeze.md).
    -- Screens still turn off after 10 min idle (DPMS). The pkill stops an
    -- xss-lock started by an older version of this file.
    awful.spawn.with_shell("xset s off; xset dpms 600 600 600; pkill -u $USER -x xss-lock")
else
    -- Portals (screen sharing, file pickers) are D-Bus/systemd services, not
    -- children of this process: hand them this session's variables, then
    -- restart the portal frontend so it reads them (it may still be running
    -- from an X11 session) and drop backends started with the old ones.
    -- xdg-desktop-portal also requires graphical-session.target (Requisite=),
    -- which a plain `somewm` never starts; NixOS's X11 login starts the same
    -- fake target. The session script in modules/somewm.nix undoes it all on exit.
    awful.spawn.with_shell("dbus-update-activation-environment --systemd"
        .. " WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE NIXOS_OZONE_WL;"
        .. " systemctl --user start nixos-fake-graphical-session.target;"
        .. " systemctl --user stop xdg-desktop-portal-gtk.service xdg-desktop-portal-wlr.service;"
        .. " systemctl --user restart xdg-desktop-portal.service")
    -- Wayland counterparts of numlockx and the feh wallpaper; scripts shared with niri
    awesome._set_keyboard_setting("numlock", true)
    awful.spawn.with_shell("$HOME/.config/wm-scripts/wallpaper-restore.sh")
    -- Idle: screens off after 10 min, back on at input. Nothing locks, as
    -- under X11 above, so swayidle gets no lock command. Restarted on every
    -- (re)load so changed options take effect. A host's somewm.lua may return
    -- idle_off, the outputs to switch off (default all); work-desktop leaves
    -- one on.
    local off = "--off '*'"
    if somewm_host.idle_off then
        off = "--off " .. table.concat(somewm_host.idle_off, " --off ")
    end
    awful.spawn.with_shell("pkill -u $USER -x swayidle; swayidle -w"
        .. [[ timeout 600 "wlopm ]] .. off .. [[" resume "wlopm --on '*'"]])
end
