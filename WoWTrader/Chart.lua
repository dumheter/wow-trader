local _, T = ...
local W = T.Widgets
local floor, min, max = math.floor, math.min, math.max

-- Keep extrema even when several weeks of scans occupy a single pixel.
local function visiblePoints(series)
    local result, i = {}, 1
    while i <= #series do
        local low, high, j = i, i, i + 1
        while j <= #series and floor(series[j].x) == floor(series[i].x) do
            if series[j].price < series[low].price then low = j end
            if series[j].price > series[high].price then high = j end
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
    if price >= 10000000 then return ("%gkg"):format(price / 10000000) end
    if price >= 10000 then return ("%gg"):format(price / 10000) end
    if price >= 100 then return ("%gs"):format(price / 100) end
    return price .. "c"
end

-- Smallest round step, in whole copper, that fits the price above a zero baseline.
local function axisStep(high, divisions)
    local target, unit = high * 1.05 / divisions, 1
    while unit * 10 < target do unit = unit * 10 end
    for _, n in ipairs({ 1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 }) do
        local step = n * unit
        if step >= target and step == floor(step) then return step end
    end
end

local function makePlot(parent, small)
    local width, height = small and 209 or 454, small and 70 or 150
    local depth = small and 19 or 41
    local frame = W.Frame(parent, small and 12 or 18, small and 66 or 87, width, height + depth)
    local divisions = small and 2 or 4
    local grid = {}
    for i = 0, divisions do
        local y = i * height / divisions
        W.Rect(frame, 0, y, width, 1, W.rule)
        grid[i] = W.Label(frame, width + 2, y - 9, small and 44 or 65, 18, small and 10 or 11, W.dim, "RIGHT")
    end
    local dates = {}
    for i = 0, divisions do
        local x = i * width / divisions
        W.Rect(frame, x, 0, 1, height + depth, { .16, .22, .25, .6 })
        local align = i == 0 and "LEFT" or i == divisions and "RIGHT" or "CENTER"
        local offset = i == 0 and 0 or i == divisions and 72 or 36
        dates[i] = W.Label(frame, x - offset, height + depth + 2, 72, 18, small and 10 or 11, W.dim, align)
    end
    if not small then
        W.Label(frame, width + 5, height + 13, 61, 20, 10, W.dim, "RIGHT", "LISTED")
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
        GameTooltip:AddDoubleLine("Market price", W.Money(point.price), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Listed", W.Number(point.units), 1, 1, 1, 1, 1, 1)
        GameTooltip:Show()
    end)

    return function(points, high, peak)
        clearHover()
        series = points
        frame:SetShown(#series > 0)
        if #series == 0 then return end
        local first, last = series[1], series[#series]
        local span = last.time - first.time
        local step = axisStep(high, divisions)
        local top = step * divisions
        local fmt = span < 86400 and "%H:%M" or (span < divisions * 86400 and "%d %H:%M" or "%d %b")
        for i = 0, divisions do
            local f = i / divisions
            grid[i]:SetText(axis(top - i * step))
            local stamp = date(fmt, floor(first.time + f * span))
            if span == 0 and f ~= .5 then stamp = "" end
            dates[i]:SetText(stamp)
        end
        hint:SetShown(#series == 1)
        for _, p in ipairs(series) do
            p.x = span == 0 and width / 2 or width * (p.time - first.time) / span
            p.y = height * (1 - p.price / top)
        end

        local color = last.price >= first.price and W.green or W.red
        local shown = visiblePoints(series)
        local barWidth = min(small and 7 or 13, max(1, width / #shown * .58))
        for i, p in ipairs(shown) do
            local prev = shown[i - 1]
            local h = max(1, (depth - 7) * p.units / peak)
            local bar = bars[i] or W.Rect(frame, 0, 0, 1, 1, W.rule, "BORDER")
            bars[i] = bar
            move(bar, frame, p.x - barWidth / 2, height + depth - h)
            bar:SetSize(barWidth, h)
            if prev and p.price < prev.price then
                bar:SetColorTexture(.69, .31, .29, .75)
            else
                bar:SetColorTexture(.17, .57, .51, .75)
            end
            bar:Show()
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
    for i, label in ipairs({ "RANGE LOW", "RANGE HIGH", "LISTED UNITS", "SCANS" }) do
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
    local plot = makePlot(card, small)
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
            low = min(low or p.price, p.price)
            high = max(high or p.price, p.price)
            peak = max(peak or p.units, p.units)
        end
        plot(points, high, peak)
        if setStats then setStats(points, low, high) end
        if #points == 0 then
            missing:SetText(item.price and "No scans in range. Select All." or "Waiting for a scan with this item.")
            missing:Show()
        end
    end
end
