local _, T = ...
local W = T.Widgets
local floor, min, max = math.floor, math.min, math.max

-- Keep extrema even when several weeks of scans occupy a single pixel.
local function visiblePoints(series)
    local result, i = {}, 1
    while i <= #series do
        local low, high, j = i, i, i + 1
        while j <= #series and floor(series[j].x) == floor(series[i].x) do
            if series[j].value < series[low].value then low = j end
            if series[j].value > series[high].value then high = j end
            j = j + 1
        end
        for _, k in ipairs({ i, min(low, high), max(low, high), j - 1 }) do
            if result[#result] ~= series[k] then result[#result + 1] = series[k] end
        end
        i = j
    end
    return result
end

local function nearest(points, x)
    local left, right = 1, #points
    while left < right do
        local mid = floor((left + right) / 2)
        if x > (points[mid].x + points[mid + 1].x) / 2 then
            left = mid + 1
        else
            right = mid
        end
    end
    return points[left]
end

local function move(t, parent, x, y)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
end

local function axis(price)
    if price >= 10000000000 then return ("%gMg"):format(price / 10000000000) end
    if price >= 10000000 then return ("%gkg"):format(price / 10000000) end
    if price >= 10000 then return ("%gg"):format(price / 10000) end
    if price >= 100 then return ("%gs"):format(price / 100) end
    return price .. "c"
end

-- Smallest round, whole step that fits the values with zero on a grid line.
-- Returns the step and the bottom of the axis.
local function axisStep(low, high, divisions)
    local target, unit = (high - low) * 1.05 / divisions, 1
    while unit * 10 < target do unit = unit * 10 end
    while true do
        for _, n in ipairs({ 1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 }) do
            local step = n * unit
            local bottom = floor(low / step) * step
            if step >= target and step == floor(step) and bottom + divisions * step >= high then
                return step, bottom
            end
        end
        unit = unit * 10
    end
end

local function itemTooltip(point)
    GameTooltip:AddDoubleLine("Market price", W.Money(point.value), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Listed", W.Number(point.units), 1, 1, 1, 1, 1, 1)
end

-- "depth" is the strip for quantity bars below the line. Without it there are none.
local SMALL = { x = 12, y = 66, width = 209, height = 70, depth = 19, rows = 2, columns = 2, small = true }
local LARGE = { x = 18, y = 87, width = 454, height = 150, depth = 41, rows = 4, columns = 4 }

local function makePlot(parent, layout, axisText, tooltip)
    local width, height, depth, small = layout.width, layout.height, layout.depth, layout.small
    local rows, columns = layout.rows, layout.columns
    local frame = W.Frame(parent, layout.x, layout.y, width, height + depth)
    local grid, rules = {}, {}
    for i = 0, rows do
        local y = i * height / rows
        rules[i] = W.Rect(frame, 0, y, width, 1, W.rule)
        grid[i] = W.Label(frame, width + 2, y - 9, small and 44 or 65, 18, small and 10 or 11, W.dim, "RIGHT")
    end
    local dates = {}
    for i = 0, columns do
        local x = i * width / columns
        W.Rect(frame, x, 0, 1, height + depth, { .16, .22, .25, .6 })
        local align = i == 0 and "LEFT" or i == columns and "RIGHT" or "CENTER"
        local offset = i == 0 and 0 or i == columns and 72 or 36
        dates[i] = W.Label(frame, x - offset, height + depth + 2, 72, 18, small and 10 or 11, W.dim, align)
    end
    if not small and depth > 0 then
        W.Label(frame, width + 5, height + max(5, depth - 28), 61, 20, 10, W.dim, "RIGHT", "LISTED")
    end
    local lines, bars = {}, {}
    local dot = W.Rect(frame, 0, 0, 7, 7, W.gold, "OVERLAY")
    local cross = W.Rect(frame, 0, 0, 1, height + depth, { 1, .84, .5, .7 }, "OVERLAY")
    local marker = W.Rect(frame, 0, 0, 6, 6, W.text, "OVERLAY")
    local hint = W.Label(frame, 0, height - 24, width, 18, 12, W.gold, "CENTER", "First scan recorded")
    local series, hovered

    local function clearHover()
        if hovered then GameTooltip:Hide() end
        hovered = nil
        cross:Hide()
        marker:Hide()
    end
    frame:SetScript("OnHide", clearHover)
    parent:SetScript("OnLeave", clearHover)
    parent:SetScript("OnUpdate", function()
        if not frame:IsVisible() or not frame:IsMouseOver() then
            if hovered then clearHover() end
            return
        end
        local x = GetCursorPosition() / frame:GetEffectiveScale() - frame:GetLeft()
        local point = nearest(series, x)
        if point == hovered then return end
        hovered = point
        move(cross, frame, point.x, 0)
        move(marker, frame, point.x - 3, point.y - 3)
        cross:Show()
        marker:Show()
        GameTooltip:SetOwner(frame, "ANCHOR_CURSOR")
        GameTooltip:SetText(date("%d %b %Y   %H:%M", point.time))
        tooltip(point)
        GameTooltip:Show()
    end)

    return function(points, low, high, peak)
        clearHover()
        series = points
        frame:SetShown(#series > 0)
        if #series == 0 then return end
        local first, last = series[1], series[#series]
        local span = last.time - first.time
        local step, bottom = axisStep(low, high, rows)
        local top = bottom + step * rows
        local fmt = span < 86400 and "%H:%M" or (span < columns * 86400 and "%d %H:%M" or "%d %b")
        for i = 0, rows do
            local value = top - i * step
            grid[i]:SetText(axisText(value))
            rules[i]:SetColorTexture(unpack(bottom < 0 and value == 0 and W.bronze or W.rule))
        end
        for i = 0, columns do
            local f = i / columns
            local stamp = date(fmt, floor(first.time + f * span))
            if span == 0 and f ~= .5 then stamp = "" end
            dates[i]:SetText(stamp)
        end
        hint:SetShown(#series == 1)
        for _, p in ipairs(series) do
            p.x = span == 0 and width / 2 or width * (p.time - first.time) / span
            p.y = height * (top - p.value) / (top - bottom)
        end

        local color = last.value >= first.value and W.green or W.red
        local shown = visiblePoints(series)
        local barWidth = min(small and 7 or 13, max(1, width / #shown * .58))
        for i, p in ipairs(shown) do
            local prev = shown[i - 1]
            if depth > 0 then
                local h = max(1, (depth - 7) * p.units / peak)
                local bar = bars[i] or W.Rect(frame, 0, 0, 1, 1, W.rule, "BORDER")
                bars[i] = bar
                move(bar, frame, p.x - barWidth / 2, height + depth - h)
                bar:SetSize(barWidth, h)
                if prev and p.value < prev.value then
                    bar:SetColorTexture(.69, .31, .29, .75)
                else
                    bar:SetColorTexture(.17, .57, .51, .75)
                end
                bar:Show()
            end
            if prev then
                local line = lines[i - 1] or frame:CreateLine(nil, "ARTWORK")
                lines[i - 1] = line
                line:SetColorTexture(unpack(color))
                line:SetThickness(small and 1.6 or 2.2)
                line:SetStartPoint("TOPLEFT", frame, prev.x, -prev.y)
                line:SetEndPoint("TOPLEFT", frame, p.x, -p.y)
                line:Show()
            end
        end
        for i = #shown, #lines do lines[i]:Hide() end
        for i = #shown + 1, #bars do bars[i]:Hide() end
        move(dot, frame, last.x - 3, last.y - 3)
    end
end

local function stats(parent)
    local values = {}
    W.Rect(parent, 1, 315, 552, 1, W.rule)
    for i, label in ipairs({ "RANGE LOW", "RANGE HIGH", "LISTED UNITS", "DATA POINTS" }) do
        local x = 16 + (i - 1) * 138
        if i > 1 then W.Rect(parent, x - 12, 326, 1, 32, W.rule) end
        W.Label(parent, x, 321, 110, 17, 10, W.dim, "LEFT", label)
        values[i] = W.Label(parent, x, 338, 123, 23, 14, W.text)
    end
    return function(series, low, high)
        local last = series[#series]
        values[1]:SetText(W.Money(low))
        values[2]:SetText(W.Money(high))
        values[3]:SetText(last and W.Number(last.units) or "—")
        values[4]:SetText(#series)
    end
end

function T.NewChart(parent, x, y, slot)
    local small = slot ~= nil
    local w, h = small and 274 or 554, small and 183 or 372
    local card = W.Frame(parent, x, y, w, h, "Button")
    local edge = W.Panel(card, w, h, W.rule)
    if small then
        card:SetScript("OnClick", function() T.SelectSlot(slot) end)
        card:SetScript("OnDoubleClick", function() T.SelectSlot(slot, true) end)
    end

    local empty = W.Label(card, 8, h / 2 - 36, w - 16, 25, small and 14 or 18, W.gold, "CENTER")
    local help = W.Label(card, 8, h / 2 - 4, w - 16, 25, 12, W.dim, "CENTER")
    local body = W.Frame(card, 1, 1, w - 2, h - 2)
    W.Rect(body, 0, 0, w - 2, small and 50 or 64, W.slate)
    local setIcon = W.Icon(body, small and 9 or 14, small and 10 or 11, small and 30 or 42)
    local setStar = W.Star(body, w - (small and 30 or 43), small and 14 or 18, small and 21 or 27)
    local name = W.Label(body, small and 46 or 67, 5, small and 192 or 244, 24, small and 13 or 17, W.gold)
    local price = W.Label(body, small and 46 or 309, small and 25 or 6, small and 113 or 187,
        small and 19 or 27, small and 12 or 19, W.text, small and "LEFT" or "RIGHT")
    local delta = W.Label(body, small and 155 or 305, small and 25 or 34, small and 80 or 191, 19, 12, W.dim, "RIGHT")
    local note, setStats
    if not small then
        note = W.Label(body, 67, 34, 250, 19, 12, W.dim)
        setStats = stats(body)
    end
    local plot = makePlot(card, small and SMALL or LARGE, axis, itemTooltip)
    local missing = W.Label(card, 5, h / 2, w - 10, 23, 12, W.dim, "CENTER")

    return function(visible, now)
        card:SetShown(visible)
        if not visible then return end
        local m = T.market
        local id = m.slots[slot or m.active]
        local active = not small or slot == m.active
        edge:SetColorTexture(unpack(active and W.bronze or W.rule))
        empty:SetShown(not id)
        help:SetShown(not id)
        body:SetShown(id ~= nil)
        missing:Hide()
        if not id then
            plot({})
            empty:SetText(small and ("Chart " .. slot) or "Price history")
            if small then
                help:SetText(active and "Choose an item from the list" or "Click to select this chart")
            elseif not m.last and T.ScanProgress() then
                empty:SetText("Scanning the market")
                help:SetText("Keep the auction house open while prices load.")
            elseif not m.last then
                help:SetText("Scan at the auction house or Shift-click an item to start tracking.")
            else
                help:SetText("Choose an item from your watchlist or search the market.")
            end
            return
        end
        local item = m.items[id]
        setIcon(id)
        setStar(id)
        name:SetText(T.Name(id))
        price:SetText(W.Money(item.price))
        local text, color = W.Movement(item, not small)
        delta:SetText(text)
        delta:SetTextColor(unpack(color))
        if note then
            note:SetText(item.seen and ("Market price / unit   •   " .. date("%d %b, %H:%M", item.seen)) or "No recorded buyout")
        end
        local points = T.Series(id, m.days, now)
        local low, high, peak
        for _, p in ipairs(points) do
            low = min(low or p.value, p.value)
            high = max(high or p.value, p.value)
            peak = max(peak or p.units, p.units)
        end
        plot(points, 0, high, peak)
        if setStats then setStats(points, low, high) end
        if #points == 0 then
            missing:SetText(item.price and "No scans in range. Select All." or "Waiting for a scan with this item.")
            missing:Show()
        end
    end
end

local function changeLine(label, now, base)
    local text, color = W.Change(now, base)
    GameTooltip:AddDoubleLine(label, text, .63, .72, .76, unpack(color))
end

-- Compare the scan under the cursor with its neighbor and with today.
local function scanTooltip(point)
    local scan, latest = point.scan, point.latest
    local previous = scan.previous
    GameTooltip:AddDoubleLine("Market cap", W.Gold(scan.cap), 1, .81, .39, 1, 1, 1)
    if previous then changeLine("vs previous scan", scan.cap, previous.cap) end
    if scan ~= latest then changeLine("From here to latest scan", latest.cap, scan.cap) end
    GameTooltip:AddDoubleLine("Listed units", W.Number(scan.units), .63, .72, .76, 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Prices", 1, .81, .39)
    if previous then changeLine("vs previous scan", scan.index, previous.index) end
    if scan ~= latest then changeLine("From here to latest scan", latest.index, scan.index) end
    if previous then
        GameTooltip:AddDoubleLine("Items up / down", W.Number(scan.up) .. " / " .. W.Number(scan.down),
            .63, .72, .76, 1, 1, 1)
    end
end

local function percentAxis(tenths)
    return tenths == 0 and "0%" or ("%+g%%"):format(tenths / 10)
end

local function overviewCard(parent, y, title, depth, axisText)
    local card = W.Frame(parent, 0, y, 554, 183)
    W.Panel(card, 554, 183, W.rule)
    W.Rect(card, 1, 1, 552, 50, W.slate)
    W.Label(card, 14, 4, 200, 24, 15, W.gold, "LEFT", title)
    local note = W.Label(card, 14, 27, 200, 18, 12, W.dim)
    local value = W.Label(card, 214, 3, 326, 25, 19, W.text, "RIGHT")
    local detail = W.Label(card, 214, 27, 326, 18, 12, W.dim, "RIGHT")
    local plot = makePlot(card, {
        x = 18, y = 62, width = 454, height = 95 - depth, depth = depth, rows = 4, columns = 4,
    }, axisText, scanTooltip)
    local missing = W.Label(card, 5, 100, 544, 23, 12, W.dim, "CENTER")
    return { note = note, value = value, detail = detail, plot = plot, missing = missing }
end

-- Prices and market cap share a time axis but not a scale. The cap mostly follows
-- how much is listed, so the average price change needs a chart of its own.
function T.NewOverview(parent, x, y)
    local frame = W.Frame(parent, x, y, 554, 372)
    local prices = overviewCard(frame, 0, "Average prices", 0, percentAxis)
    local cap = overviewCard(frame, 189, "Market cap", 19, axis)

    local function since(first, latest, field)
        if not first or first == latest or first == latest.previous then return "" end
        local text, color = W.Change(latest[field], first[field])
        return "   •   " .. W.Colored(text, color) .. " since " .. date("%d %b, %H:%M", first.time)
    end

    return function(visible, now)
        frame:SetShown(visible)
        if not visible then return end
        local scans, latest = T.Scans(T.market.days, now)
        local first, previous = scans[1], latest and latest.previous

        local priceText, priceColor, capChange = "—", W.dim, "First scan recorded"
        if previous then
            priceText, priceColor = W.Change(latest.index, previous.index)
            capChange = W.Colored(W.Change(latest.cap, previous.cap)) .. " vs previous scan"
        end
        prices.value:SetText(priceText)
        prices.value:SetTextColor(unpack(priceColor))
        prices.note:SetText(previous and (W.Number(latest.up) .. " items up   •   " .. W.Number(latest.down) .. " down") or "")
        prices.detail:SetText(previous and ("vs previous scan" .. since(first, latest, "index")) or "")
        cap.value:SetText(latest and W.Gold(latest.cap) or "—")
        cap.note:SetText(latest and (W.Number(latest.units) .. " units listed") or "")
        cap.detail:SetText(latest and (capChange .. since(first, latest, "cap")) or "")

        -- Prices are plotted in tenths of a percent from the first scan in range.
        -- The axis covers at least 1% each way, so tiny moves look tiny.
        local pricePoints, capPoints = {}, {}
        local low, high, capHigh, peak = -10, 10, 0, 0
        for i, scan in ipairs(scans) do
            local change = 1000 * (scan.index / first.index - 1)
            pricePoints[i] = { time = scan.time, value = change, scan = scan, latest = latest }
            capPoints[i] = { time = scan.time, value = scan.cap, units = scan.units, scan = scan, latest = latest }
            low, high = min(low, change), max(high, change)
            capHigh, peak = max(capHigh, scan.cap), max(peak, scan.units)
        end
        prices.plot(pricePoints, low, high)
        cap.plot(capPoints, 0, capHigh, peak)

        local message = "Scan at the auction house to start tracking the market."
        if latest then
            message = "No scans in range. Select All."
        elseif T.ScanProgress() then
            message = "Keep the auction house open while prices load."
        end
        for _, card in ipairs({ prices, cap }) do
            card.missing:SetText(message)
            card.missing:SetShown(#scans == 0)
        end
    end
end
