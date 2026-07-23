-- Clock: an analogue face with a digital line, and a month calendar behind the same
-- toolbar.
--
-- Both views read the same timestamp, so they can never disagree about what day it is.
-- The API reports UTC and nothing else -- there is no timezone call in any of the three
-- languages -- so the offset is a setting rather than something guessed here.

local ui = require("widgets")
local dates = require("dates")

local view = "clock"          -- "clock" or "calendar"
local shown_year, shown_month -- the month the calendar is looking at
local prefs = { twelve_hour = false, default_view = "clock", offset_minutes = 0, seconds = true }

local function load_prefs()
    local ok, format = pcall(retros.setting, "hour_format")
    prefs.twelve_hour = ok and format == "12"
    local got, default_view = pcall(retros.setting, "default_view")
    prefs.default_view = (got and default_view) or "clock"
    local had, offset = pcall(retros.setting, "utc_offset")
    prefs.offset_minutes = (had and tonumber(offset)) or 0
    local shows, seconds = pcall(retros.setting, "show_seconds")
    prefs.seconds = not shows or seconds ~= "false"
end

local function now()
    return dates.split(retros.now_unix() + prefs.offset_minutes * 60)
end

function init()
    load_prefs()
    view = prefs.default_view
    local t = now()
    shown_year, shown_month = t.year, t.month
    retros.set_title("Clock")
end

function on_event(event)
    if event == "setting" then load_prefs() end
end

-- ------------------------------------------------------------------ analogue --

--- A filled disc, drawn as one horizontal run per scanline. There is no circle in the
--- drawing API, and a ring of pixels would leave the face transparent.
local function disc(cx, cy, r, color)
    for dy = -r, r do
        local half = math.floor(math.sqrt(math.max(0, r * r - dy * dy)))
        retros.draw_rect(cx - half, cy + dy, half * 2 + 1, 1, color)
    end
end

local function hand(cx, cy, turns, length, color, thick)
    -- Turns start at 12 o'clock and run clockwise, which is the opposite of the maths
    -- convention, hence the -pi/2 and the sign on y.
    local angle = turns * 2 * math.pi - math.pi / 2
    local tx, ty = math.floor(math.cos(angle) * length), math.floor(math.sin(angle) * length)
    retros.draw_line(cx, cy, cx + tx, cy + ty, color)
    -- The hour hand is drawn three times, one pixel apart: at this size a one-pixel line
    -- is indistinguishable from the minute hand, and a clock whose two hands look alike
    -- cannot be read at a glance.
    if thick then
        retros.draw_line(cx + 1, cy, cx + tx + 1, cy + ty, color)
        retros.draw_line(cx, cy + 1, cx + tx, cy + ty + 1, color)
    end
end

local function draw_face(x, y, w, h, t)
    local r = math.floor(math.min(w, h) / 2) - 1
    if r < 8 then return end
    local cx, cy = x + math.floor(w / 2), y + math.floor(h / 2)

    disc(cx, cy, r, ui.color.field)
    disc(cx, cy, r - 1, ui.color.field)
    for i = 0, 11 do
        local angle = i / 12 * 2 * math.pi - math.pi / 2
        -- The quarter hours are longer: at this size a ring of identical dots reads as
        -- decoration rather than as a scale.
        local inner = (i % 3 == 0) and 0.80 or 0.88
        retros.draw_line(
            cx + math.floor(math.cos(angle) * r * inner),
            cy + math.floor(math.sin(angle) * r * inner),
            cx + math.floor(math.cos(angle) * r * 0.95),
            cy + math.floor(math.sin(angle) * r * 0.95),
            ui.color.text)
    end

    local hours = (t.hour % 12 + t.minute / 60) / 12
    hand(cx, cy, hours, r * 0.5, ui.color.text, true)
    hand(cx, cy, (t.minute + t.second / 60) / 60, r * 0.75, ui.color.text)
    if prefs.seconds then
        hand(cx, cy, t.second / 60, r * 0.85, ui.color.accent)
    end
    retros.draw_rect(cx - 1, cy - 1, 3, 3, ui.color.text)
end

local function digital_line(t)
    local hour, suffix = dates.clock_hour(t.hour, prefs.twelve_hour)
    local text = prefs.seconds
        and string.format("%02d:%02d:%02d", hour, t.minute, t.second)
        or string.format("%02d:%02d", hour, t.minute)
    return text .. suffix
end

local function date_line(t)
    return string.format("%s %d %s %d", dates.WEEKDAYS[t.weekday], t.day,
                         dates.MONTHS[t.month], t.year)
end

local function draw_clock(x, y, w, h, t)
    local lines = ui.char_h * 2 + 6
    draw_face(x, y, w, h - lines, t)

    local digital = digital_line(t)
    ui.label(x + math.floor((w - ui.text_width(digital)) / 2), y + h - lines, digital)
    local date = ui.ellipsize(date_line(t), w)
    ui.label(x + math.floor((w - ui.text_width(date)) / 2), y + h - lines + ui.char_h + 2,
             date, ui.color.text_muted)
end

-- ------------------------------------------------------------------ calendar --

local function draw_calendar(x, y, w, h, t)
    local row_h = ui.char_h + 4
    -- Wide enough that ui.button's own ellipsizing does not eat a one-character label.
    local button = ui.char_w + 10

    if ui.button(x, y, button, row_h, "<") then
        shown_year, shown_month = dates.step_month(shown_year, shown_month, -1)
    end
    if ui.button(x + w - button, y, button, row_h, ">") then
        shown_year, shown_month = dates.step_month(shown_year, shown_month, 1)
    end
    local caption = dates.MONTHS[shown_month] .. " " .. shown_year
    ui.label_v(x + math.floor((w - ui.text_width(caption)) / 2), y, row_h,
               ui.ellipsize(caption, w - 2 * button - 8))

    local grid_y = y + row_h + 2
    local grid_h = h - (grid_y - y)
    if grid_h < row_h * 2 then return end
    ui.field(x, grid_y, w, grid_h)

    local cell_w = math.floor((w - 4) / 7)
    local cell_h = math.max(ui.char_h, math.floor((grid_h - 4) / 7))
    local ox = x + 2 + math.floor((w - 4 - cell_w * 7) / 2)

    -- Rows are as tall as the window allows, so everything inside one is centred rather
    -- than sitting at its top edge with the highlight stretching away below it.
    local function cell_text(cx, cy, text, color)
        retros.draw_text(cx + math.floor((cell_w - ui.text_width(text)) / 2),
                         cy + math.floor((cell_h - ui.char_h) / 2), text, color)
    end

    for i, name in ipairs(dates.WEEKDAYS) do
        cell_text(ox + (i - 1) * cell_w, grid_y + 2, name, ui.color.text_muted)
    end

    local first = dates.weekday(shown_year, shown_month, 1)
    local count = dates.days_in_month(shown_year, shown_month)
    for day = 1, count do
        local index = first + day - 2
        local col, row = index % 7, math.floor(index / 7)
        local cx = ox + col * cell_w
        local cy = grid_y + 2 + (row + 1) * cell_h
        if cy + cell_h <= grid_y + grid_h then
            local today = day == t.day and shown_month == t.month and shown_year == t.year
            if today then
                retros.draw_rect(cx, cy, cell_w, cell_h, ui.color.selection)
            end
            cell_text(cx, cy, tostring(day),
                      today and ui.color.selection_text or ui.color.field_text)
        end
    end
end

-- --------------------------------------------------------------------- frame --

function tick()
    ui.begin_frame()
    local w, h = retros.window_size()
    retros.clear(ui.color.face)
    local t = now()

    if ui.mouse.right_pressed then
        ui.open_menu(ui.mouse.x, ui.mouse.y, {
            { label = "Clock", id = "clock", enabled = view ~= "clock" },
            { label = "Calendar", id = "calendar", enabled = view ~= "calendar" },
            "-",
            { label = "Today", id = "today" },
            { label = "Copy the time", id = "copy" },
        })
    end

    local pad = 4
    local bar_h = ui.char_h + 6
    -- Wide enough for the longer of the two labels: a toolbar reading "Cale.." is worse
    -- than one that takes a few more pixels.
    local tab_w = math.min(ui.text_width("Calendar") + 12, math.floor((w - 2 * pad - 2) / 2))
    if ui.button(pad, pad, tab_w, bar_h, "Clock", { held = view == "clock" }) then
        view = "clock"
    end
    if ui.button(pad + tab_w + 2, pad, tab_w, bar_h, "Calendar", { held = view == "calendar" }) then
        view = "calendar"
    end

    -- The title carries the time too, so a minimized clock is still a clock.
    retros.set_title("Clock - " .. digital_line(t))

    local body_y = pad + bar_h + pad
    local body_h = h - body_y - pad
    if body_h > ui.char_h * 2 then
        if view == "calendar" then
            draw_calendar(pad, body_y, w - 2 * pad, body_h, t)
        else
            draw_clock(pad, body_y, w - 2 * pad, body_h, t)
        end
    end

    local chosen = ui.end_frame(w, h)
    if chosen == "clock" or chosen == "calendar" then
        view = chosen
    elseif chosen == "today" then
        shown_year, shown_month = t.year, t.month
        view = "calendar"
    elseif chosen == "copy" then
        retros.clipboard_set(digital_line(t) .. " " .. date_line(t))
    end
end
