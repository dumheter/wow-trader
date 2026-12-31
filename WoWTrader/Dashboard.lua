local _, T = ...
local W = T.Widgets
local ROWS = 8
local ui

local function drawCharts()
    local m, now = T.market, GetServerTime()
    local overview = m.overview == true
    local grid = m.grid == true and not overview
    ui.overviewTab:Select(overview)
    ui.overview(overview, now)
    ui.grid:Select(grid)
    ui.large(not grid and not overview, now)
    for i = 1, 4 do
        ui.slots[i]:Select(i == m.active and not overview)
        ui.charts[i](grid, now)
    end
    for days, button in pairs(ui.ranges) do button:Select(m.days == days) end
end

local function drawList()
    local pages = math.max(1, math.ceil(#ui.results / ROWS))
    ui.page = math.max(1, math.min(ui.page, pages))
    ui.pageLabel:SetText(ui.page .. " / " .. pages)
    ui.prev:SetEnabled(ui.page > 1)
    ui.next:SetEnabled(ui.page < pages)
    ui.watch:Select(ui.onlyFavorites)
    ui.market:Select(not ui.onlyFavorites)
    local selected = not T.market.overview and T.market.slots[T.market.active]
    for i, draw in ipairs(ui.rows) do
        draw(ui.results[(ui.page - 1) * ROWS + i], selected)
    end
    ui.help:SetShown(#ui.results == 0)
    if ui.onlyFavorites then
        ui.help:SetText("Star an item in Market\nto add it here.")
    elseif ui.search:GetText() ~= "" then
        ui.help:SetText("No matching items.\nTry a name or item ID,\nor Shift-click an item.")
    elseif T.ScanProgress() then
        ui.help:SetText("Items will appear here\nwhen the scan finishes.")
    else
        ui.help:SetText("Your market is empty.\nVisit an auctioneer to scan.")
    end
end

local function filter()
    ui.results = T.Search(ui.search:GetText(), ui.onlyFavorites)
    drawList()
end

local function assign(id)
    if not id then return end
    ui.search:ClearFocus()
    T.market.slots[T.market.active] = id
    T.market.overview = false
    drawCharts()
    drawList()
end

function T.SelectSlot(slot, expand)
    ui.search:ClearFocus()
    T.market.active = slot
    T.market.overview = false
    if expand then T.market.grid = false end
    drawCharts()
    drawList()
end

local function setSearch(text, favorites)
    ui.page, ui.onlyFavorites = 1, favorites
    ui.search:SetText(text)
    ui.search:SetCursorPosition(0)
    ui.search:ClearFocus()
    filter()
end

function T.SearchLink(link)
    if not ui or not ui.frame:IsVisible() then return end
    local focus = GetCurrentKeyBoardFocus()
    if focus and focus ~= ui.search then return end
    local id = tonumber(link:match("|Hitem:(%d+)") or link:match("^item:(%d+)"))
    if not id or id <= 0 then return end
    local name = C_Item.GetItemNameByID(id) or link:match("%[(.-)%]")
    T.Remember(id, name, C_Item.GetItemIconByID(id))
    setSearch(name or tostring(id), false)
    assign(id)
    return true
end

local function makeSearch(frame)
    local box = W.Frame(frame, 55, 1, 263, 29, "EditBox")
    ui.search = box
    W.Panel(box, 263, 29)
    W.Atlas(box, 5, 5, 19, 19, "common-search-magnifyingglass")
    local placeholder = W.Label(box, 29, 1, 222, 27, 12, W.dim, "LEFT", "Item name, ID or Shift-click")
    local clear = W.Button(box, 237, 4, 21, 21, function() setSearch("", false) end)
    W.Atlas(clear, 1, 1, 19, 19, "common-search-clearbutton")
    clear:Hide()
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlight")
    box:SetTextInsets(29, 26, 0, 0)
    box:SetMaxLetters(120)
    box:SetScript("OnTextChanged", function(self, user)
        local text = self:GetText()
        placeholder:SetShown(text == "" and not self:HasFocus())
        clear:SetShown(text ~= "")
        if not user then return end
        if text:find("|Hitem:", 1, true) and T.SearchLink(text) then return end
        ui.onlyFavorites, ui.page = false, 1
        filter()
    end)
    box:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
        placeholder:Hide()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0)
        placeholder:SetShown(self:GetText() == "")
    end)
    box:SetScript("OnEnterPressed", function(self)
        if ui.results[1] then assign(ui.results[1]) else self:ClearFocus() end
    end)
    box:SetScript("OnEscapePressed", function() setSearch("", false) end)
end

-- The game's own item tooltip, with Trader's price lines added by the tooltip hook.
local function showItem(row)
    local id = row.itemID
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(id)
    if not GameTooltip:IsShown() then
        -- The client hides the tooltip when it has no data for an item.
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetText(T.Name(id))
        T.AddPrices(GameTooltip, id, 1)
    end
    GameTooltip:Show()
end

local function makeRow(parent, index)
    local row = W.Button(parent, 1, 34 + (index - 1) * 43, 224, 43, function(self) assign(self.itemID) end)
    local bg = W.Rect(row, 0, 0, 224, 43, W.selected)
    local marker = W.Rect(row, 0, 0, 2, 43, W.gold, "BORDER")
    W.Rect(row, 0, 42, 224, 1, W.rule, "BORDER")
    local icon = W.Icon(row, 8, 6, 31)
    local name = W.Label(row, 47, 3, 148, 18, 12, W.text)
    local price = W.Label(row, 47, 21, 108, 17, 11, W.dim)
    local change = W.Label(row, 150, 21, 66, 17, 11, W.dim, "RIGHT")
    local star = W.Star(row, 197, 1, 21)
    row:SetScript("OnEnter", showItem)
    -- GameTooltip calls this on its owner while shown. It fills in item data that
    -- arrives late, follows page turns and reacts to the compare key.
    row.UpdateTooltip = showItem
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return function(id, selected)
        row:SetShown(id ~= nil)
        if not id then return end
        row.itemID = id
        local item = T.market.items[id]
        bg:SetShown(id == selected)
        marker:SetShown(id == selected)
        name:SetText(T.Name(id))
        name:SetTextColor(unpack(id == selected and W.gold or W.text))
        icon(id)
        star(id)
        price:SetText(W.Money(item.price))
        local text, color = W.Movement(item)
        change:SetText(text)
        change:SetTextColor(unpack(color))
    end
end

local function makeList(frame)
    local list = W.Frame(frame, 0, 37, 226, 413)
    W.Panel(list, 226, 413)
    ui.watch = W.Tab(list, 1, 1, 112, 31, "Watchlist", function() setSearch("", true) end)
    ui.market = W.Tab(list, 114, 1, 111, 31, "Market", function() setSearch("", false) end)
    ui.help = W.Label(list, 6, 133, 214, 95, 12, W.dim, "CENTER")
    ui.help:SetWordWrap(true)
    for i = 1, ROWS do ui.rows[i] = makeRow(list, i) end
    local function turn(step)
        ui.page = ui.page + step
        drawList()
    end
    ui.pageLabel = W.Label(list, 41, 381, 144, 28, 12, W.dim, "CENTER")
    ui.prev = W.Tab(list, 6, 383, 32, 24, "<", function() turn(-1) end)
    ui.next = W.Tab(list, 188, 383, 32, 24, ">", function() turn(1) end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) turn(delta > 0 and -1 or 1) end)
end

local function makeCharts(frame)
    local bar = W.Frame(frame, 234, 37, 554, 33)
    W.Panel(bar, 554, 33)
    ui.overviewTab = W.Tab(bar, 3, 3, 76, 27, "Overview", function()
        T.market.overview = true
        drawCharts()
        drawList()
    end)
    ui.overview = T.NewOverview(frame, 234, 78)
    W.Label(bar, 91, 0, 42, 33, 11, W.dim, "LEFT", "CHART")
    for i = 1, 4 do
        ui.slots[i] = W.Tab(bar, 135 + (i - 1) * 29, 3, 27, 27, i, function() T.SelectSlot(i) end)
        ui.charts[i] = T.NewChart(frame, 234 + ((i - 1) % 2) * 280, 78 + math.floor((i - 1) / 2) * 189, i)
    end
    -- Coming from the overview, this shows the grid instead of toggling it.
    ui.grid = W.Tab(bar, 251, 3, 48, 27, "Grid", function()
        T.market.grid = T.market.overview or not T.market.grid
        T.market.overview = false
        drawCharts()
        drawList()
    end)
    for i, days in ipairs({ 1, 7, 30, 90, 365, 0 }) do
        local text = days == 0 and "All" or days == 365 and "1Y" or days .. "D"
        ui.ranges[days] = W.Tab(bar, 311 + (i - 1) * 40, 3, 38, 27, text, function()
            T.market.days = days
            drawCharts()
        end)
    end
    ui.large = T.NewChart(frame, 234, 78)
end

local function makeProgress(frame)
    local width, segment = 324, 64
    local panel = W.Frame(frame, 331, 1, width, 29)
    local label = W.Label(panel, 0, 0, 244, 18, 12, W.gold)
    local detail = W.Label(panel, 244, 0, 80, 18, 12, W.text, "RIGHT")
    local track = W.Frame(panel, 0, 21, width, 5)
    W.Rect(track, -1, -1, width + 2, 7, W.ink)
    W.Rect(track, 0, 0, width, 5, W.rule, "BORDER")
    local fill = W.Rect(track, 0, 0, segment, 5, W.gold, "ARTWORK")

    -- The auction house sends the total with its reply. Until then, sweep a
    -- fixed-size segment back and forth without suggesting a completion rate.
    track:SetScript("OnUpdate", function()
        local elapsed, _, total = T.ScanProgress()
        if not elapsed or total then return end
        local x = (width - segment) * (1 - math.cos(elapsed * 2.5)) / 2
        fill:SetPoint("TOPLEFT", track, "TOPLEFT", x, 0)
    end)

    return function(elapsed, read, total, complete)
        panel:SetShown(elapsed ~= nil or complete)
        if not panel:IsShown() then return end
        local color = complete and W.green or W.gold
        label:SetTextColor(unpack(color))
        fill:SetColorTexture(unpack(color))
        if not complete and not total then
            label:SetText("Waiting for the auction house")
            detail:SetText(("%d:%02d elapsed"):format(math.floor(elapsed / 60), elapsed % 60))
            fill:SetSize(segment, 5)
            return
        end
        fill:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
        if complete then
            local count = T.house.unique
            label:SetText("Scan complete   •   " .. W.Number(count) .. (count == 1 and " item" or " items"))
            detail:SetText("100%")
            fill:SetSize(width, 5)
        else
            label:SetText(("Reading %s / %s auctions"):format(W.Number(read), W.Number(total)))
            detail:SetText(math.floor(100 * read / total) .. "%")
            fill:SetSize(math.max(1, width * read / total), 5)
        end
    end
end

function T.UpdateStatus()
    if not ui or not ui.frame:IsVisible() then return end
    local elapsed, read, total = T.ScanProgress()
    local seconds = T.Cooldown()
    local complete = T.scanCompletedAt ~= nil and GetTime() - T.scanCompletedAt < 4
    ui.progress(elapsed, read, total, complete)
    ui.status:SetShown(not elapsed and not complete)
    local message, color = "Ready to scan", W.green
    local button = "Scan market"
    if not T.atAuction then
        message, color = "Visit an auctioneer to scan", W.dim
    elseif elapsed then
        button = "Scanning..."
    elseif seconds > 0 then
        message, color = "Next full scan", W.dim
        button = ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
    end
    ui.status:SetText(T.scanMessage or message)
    ui.status:SetTextColor(unpack(T.scanMessage and W.gold or color))
    ui.scan:SetEnabled(T.atAuction == true and not elapsed and seconds == 0)
    ui.scan:SetText(button)
end

-- The player's own auction house, the neutral one, and the other faction's if an
-- alt has scanned it.
local function makeHouses(frame)
    local own = UnitFactionGroup("player") or "Neutral"
    local factions = { own }
    for _, faction in ipairs({ "Alliance", "Horde", "Neutral" }) do
        if faction ~= own and (faction == "Neutral" or T.FindMarket(faction)) then
            factions[#factions + 1] = faction
        end
    end
    for i, faction in ipairs(factions) do
        local label = faction == "Neutral" and "Shared" or faction
        ui.houses[faction] = W.Tab(frame, (i - 1) * 76, 454, 74, 22, label, function()
            T.ShowMarket(faction)
            T.Refresh()
        end)
    end
end

-- Give the two changes their own space. A long date or auction count must
-- never push the market cap percentage off the end of the line.
local function drawFooter()
    local m = T.market
    ui.last:SetShown(m.last ~= nil or not T.ScanProgress())
    ui.prices:SetText("")
    ui.cap:SetText("")
    if not m.last then
        ui.last:SetText("No scans yet")
        return
    end
    local summary = date("%d %b, %H:%M", m.last)
    -- Unknown for a scan that was moved here from another market.
    if m.listings then summary = summary .. "  •  " .. W.Number(m.listings) .. " auctions" end
    ui.last:SetText("Last scan  " .. summary)
    if ui.last:IsTruncated() then ui.last:SetText(summary) end
    local _, scan = T.Scans(0, m.last)
    local previous = scan and scan.previous
    if previous then
        ui.prices:SetText("Prices " .. W.Colored(W.Change(scan.index, previous.index)))
        local change = W.Colored(W.Change(scan.cap, previous.cap))
        ui.cap:SetText("Market cap " .. change)
        if ui.cap:IsTruncated() then ui.cap:SetText("Cap " .. change) end
    else
        ui.cap:SetText(W.Number(m.unique) .. (m.unique == 1 and " item" or " items"))
    end
end

function T.Refresh()
    if not ui or not ui.frame:IsVisible() then return end
    for faction, tab in pairs(ui.houses) do tab:Select(T.FindMarket(faction) == T.market) end
    drawFooter()
    T.UpdateStatus()
    filter()
    drawCharts()
end

-- One set of widgets for the native auction tab and the movable window.
function T.Mount(host)
    if not ui then
        local frame = W.Frame(host, 6, 29, 788, 480)
        ui = {
            frame = frame, page = 1, onlyFavorites = next(T.market.favorites) ~= nil,
            rows = {}, slots = {}, charts = {}, ranges = {}, houses = {},
        }
        makeSearch(frame)
        makeList(frame)
        makeCharts(frame)
        ui.progress = makeProgress(frame)
        ui.status = W.Label(frame, 322, 1, 334, 29, 12, W.dim, "RIGHT")
        ui.scan = W.Frame(frame, 666, 1, 122, 29, "Button", "UIPanelButtonTemplate")
        ui.scan:SetScript("OnClick", T.Scan)
        makeHouses(frame)
        ui.last = W.Label(frame, 234, 453, 278, 25, 12, W.dim)
        ui.prices = W.Label(frame, 520, 453, 108, 25, 12, W.dim, "RIGHT")
        ui.cap = W.Label(frame, 638, 453, 145, 25, 12, W.dim, "RIGHT")
        frame:SetScript("OnHide", function()
            ui.search:ClearFocus()
            -- Item tooltips follow T.market. Go back to the prices that apply here.
            T.market = T.house
        end)
        local elapsed = 0
        frame:SetScript("OnUpdate", function(_, dt)
            elapsed = elapsed + dt
            if elapsed >= .25 then
                elapsed = 0
                T.UpdateStatus()
            end
        end)
    elseif ui.frame:GetParent() ~= host then
        ui.frame:ClearAllPoints()
        ui.frame:SetParent(host)
        ui.frame:SetPoint("TOPLEFT", host, "TOPLEFT", 6, -29)
    end
    T.Refresh()
end
