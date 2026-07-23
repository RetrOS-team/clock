-- Calendar arithmetic.
--
-- The API hands out a Unix timestamp and a UTC ISO string and nothing else -- no
-- timezone, no locale, no month lengths -- so the day-to-date conversion has to happen
-- somewhere. It happens here, away from the drawing, because "which weekday does this
-- month start on" is a question with a right answer that is worth being able to read.

local dates = {}

dates.MONTHS = {
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
}

-- Sunday first, matching the desktop this system is modelled on.
dates.WEEKDAYS = { "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa" }

--- Days since 1970-01-01 for a civil date. Hinnant's algorithm, the same one the core
--- uses in the other direction, so the two agree on every leap year.
function dates.days_from_civil(y, m, d)
    y = (m <= 2) and (y - 1) or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m > 2) and (m - 3) or (m + 9)
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

function dates.civil_from_days(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524)
        - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = (mp < 10) and (mp + 3) or (mp - 9)
    return (m <= 2) and (y + 1) or y, m, d
end

--- 1 = Sunday. 1970-01-01 was a Thursday, which is where the +4 comes from.
function dates.weekday(y, m, d)
    return (dates.days_from_civil(y, m, d) + 4) % 7 + 1
end

function dates.days_in_month(y, m)
    local next_y, next_m = y, m + 1
    if next_m > 12 then next_y, next_m = y + 1, 1 end
    return dates.days_from_civil(next_y, next_m, 1) - dates.days_from_civil(y, m, 1)
end

--- Split a Unix timestamp, already shifted by the user's offset, into its parts.
function dates.split(unix)
    local days = math.floor(unix / 86400)
    local secs = unix - days * 86400
    local y, m, d = dates.civil_from_days(days)
    return {
        year = y, month = m, day = d,
        hour = math.floor(secs / 3600),
        minute = math.floor(secs % 3600 / 60),
        second = math.floor(secs % 60),
        weekday = (days + 4) % 7 + 1,
    }
end

function dates.step_month(y, m, delta)
    m = m + delta
    while m > 12 do y, m = y + 1, m - 12 end
    while m < 1 do y, m = y - 1, m + 12 end
    return y, m
end

--- Hours as the user asked to see them: `(shown_hour, suffix)`.
function dates.clock_hour(hour, twelve_hour)
    if not twelve_hour then return hour, "" end
    local suffix = (hour < 12) and " AM" or " PM"
    local shown = hour % 12
    if shown == 0 then shown = 12 end
    return shown, suffix
end

return dates
