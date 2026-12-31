local mock, T = dofile("tests/wow.lua")
local m = T.market
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected)) end

-- The launcher starts on the lower right. Dragging uses scaled screen coordinates.
local button = WoWTraderMinimapButton
assert(button:IsVisible() and button:GetParent() == Minimap)
assert(button.x > 0 and button.y > 0) -- The mock stores positive y downwards.
button.scripts.OnEnter(button)
equal(GameTooltip:GetText(), "WoW Trader")
mock.cursorX, mock.cursorY = 500 * .75, 400 * .75
button.scripts.OnDragStart(button)
button.scripts.OnUpdate(button)
button.scripts.OnDragStop(button)
assert(not GameTooltip:IsShown() and not button.scripts.OnUpdate and not WoWTraderFrame)
assert(math.abs(WoWTraderDB.minimapAngle - math.pi / 2) < .001)
assert(math.abs(button.x) < .001)
equal(button.y, -95)
Minimap:SetSize(220, 220)
equal(button.y, -115)

local function clickCoin()
    button.scripts.OnClick(button, "LeftButton")
end
clickCoin()
assert(WoWTraderFrame:IsVisible())
assert(not mock.find("Button", "Scan market").enabled)
clickCoin()
assert(not WoWTraderFrame:IsShown())

-- Standalone, pre-scan watchlist and the normal chat focus guard.
SlashCmdList.WOWTRADER()
assert(WoWTraderFrame:IsVisible())
T.Scan()
equal(mock.requests, 0)
mock.focus = {}
HandleModifiedItemClick("|Hitem:5:0|h[Iron Bar]|h")
assert(not m.items[5])
mock.focus = nil
HandleModifiedItemClick("|Hitem:5:0|h[Iron Bar]|h")
equal(mock.find("EditBox"):GetText(), "Iron Bar")
equal(m.slots[1], 5)
local function star(id)
    for _, button in ipairs(mock.regions) do
        if button:IsVisible() and button.kind == "Button" and button.itemID == id and button.w == 21 then
            button.scripts.OnClick(button)
            return
        end
    end
    error("Missing favorite button")
end
star(5)
assert(m.favorites[5])

-- Both interaction events may fire. Create a single tab.
local function open(selectTab)
    AuctionHouseFrame:Show()
    mock.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 1)
    mock.fire("AUCTION_HOUSE_SHOW")
    mock.tick()
    local tab = LibStub("LibAHTab-1-0"):GetButton("WoWTrader")
    if selectTab then selectTab() else tab.scripts.OnClick() end
    assert(tab.frameRef:IsVisible())
end
local function close()
    mock.fire("AUCTION_HOUSE_CLOSED")
    AuctionHouseFrame:Hide()
end
open(clickCoin)
assert(not WoWTraderFrame:IsShown())
mock.ready = false
T.Scan()
equal(mock.requests, 0)
mock.ready = true
local scan = mock.find("Button", "Scan market")
scan.scripts.OnClick()
T.Scan()
equal(mock.requests, 1)
assert(not scan.enabled)
local progress = mock.find("FontString", "Waiting for the auction house").parent
local timer = mock.find("FontString", "0:00 elapsed")
local fill
for _, region in ipairs(mock.regions) do
    if region.layer == "ARTWORK" and region.parent.parent == progress then fill = region end
end
local track = fill.parent
local start, width = fill.x, fill.w
mock.tick(1)
assert(fill.x > start and fill.x + fill.w <= track.w)
equal(fill.w, width)
mock.fire("REPLICATE_ITEM_LIST_UPDATE") -- Still no data
mock.tick(6)
equal(timer:GetText(), "0:07 elapsed")
assert(not m.last and not scan.enabled)
mock.items[5] = "Iron Bar"
mock.items[6] = "Dark Iron Bar"
mock.auctions = {
    { id = 5, count = 10, buyout = 950 },
    { id = 5, count = 3, buyout = 300 },
    { id = 5, count = 1, buyout = 0 },
    { id = 6, count = 1, buyout = 9900000000 },
    { id = 7, count = 2, buyout = 600 },
    { id = 8, count = 0, buyout = 400 },
}
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
equal(m.unique, 3)
equal(m.items[5].price, 95)
equal(T.Series(5, 0, mock.now)[1].units, 13)
equal(T.Series(6, 0, mock.now)[1].value, 9900000000)
equal(m.items[5].count, 1)
equal(T.Cooldown(), 900)
assert(mock.find("FontString", "100%") and mock.find("FontString", "Scan complete   •   3 items"))
equal(fill.x, 0)
equal(fill.w, track.w)
mock.tick(4)
assert(not progress:IsVisible() and mock.find("FontString", "Next full scan"))
mock.items[7] = "Copper Bar"
mock.fire("ITEM_DATA_LOAD_RESULT", 7, true)
equal(T.Name(7), "Copper Bar")
T.Scan()
equal(mock.requests, 1)
mock.tick(T.Cooldown())

-- Another add-on requests a scan. Cache updates during and after a batch must
-- not publish the same response twice.
for i = 7, 1500 do mock.auctions[i] = { id = 5, count = 1, buyout = 91 } end
C_AuctionHouse.ReplicateItems()
assert(timer:IsVisible() and timer:GetText() == "0:00 elapsed")
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
equal(m.items[5].count, 1)
assert(mock.find("FontString", "Reading 1,000 / 1,500 auctions") and mock.find("FontString", "66%"))
equal(fill.x, 0)
equal(fill.w, track.w * 2 / 3)
mock.tick()
equal(m.items[5].count, 2)
equal(m.items[5].previous, 95)
equal(m.items[5].price, 91)
-- The price axis starts at zero and climbs in round steps.
for _, label in ipairs({ "0c", "25c", "50c", "75c", "1s" }) do mock.find("FontString", label) end
local line = mock.find("Line")
assert(math.abs(line.y - 150 * .05) < .001 and math.abs(line.y2 - 150 * .09) < .001)
mock.tick(900)
T.Scan()
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
close()
mock.tick()
assert(not progress:IsVisible() and not T.ScanProgress())
equal(m.items[5].count, 2)
mock.tick(900)
open()
T.Scan()
mock.tick(61)
assert(T.scanMessage:find("No response"))
assert(not progress:IsVisible() and scan.enabled and mock.find("FontString", T.scanMessage))
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
equal(m.items[5].count, 2)

-- Open the same dashboard offline, select a second plot, search, toggle grid.
close()
clickCoin()
assert(WoWTraderFrame:IsVisible() and mock.find("Line"))
assert(not mock.find("Button", "Scan market").enabled)
mock.click("2")
local search = mock.find("EditBox")
search:SetText("COPPER", true)
search.scripts.OnEnterPressed(search)
equal(m.slots[2], 7)
equal(m.slots[1], 5)
equal(T.Search("iron bar")[1], 5)
equal(T.Search("6")[1], 6)
equal(#T.Search("["), 0)
equal(#T.Search("", true), 1)

-- Rows show the game's own item tooltip with Trader's lines below it. Copper
-- Bar has cost the same in both scans, so it sits at its 7-day average.
local row
for _, region in ipairs(mock.regions) do
    if region:IsVisible() and region.itemID == 7 and region.UpdateTooltip then row = region end
end
local W = T.Widgets
local function traderLines(price)
    return "Trader=" .. W.Money(price), "7-day avg=" .. W.Money(price) .. "   •   " .. W.Colored("0.0%", W.dim)
end
mock.tooltips[7] = "Retrieving item information"
row.scripts.OnEnter(row)
equal(GameTooltip:GetText(), "Retrieving item information")
mock.tooltips[7] = "Copper Bar, native tooltip"
row:UpdateTooltip()
assert(GameTooltip:IsShown() and GameTooltip.owner == row)
equal(GameTooltip:GetText(), "Copper Bar, native tooltip")
equal(#GameTooltip.lines, 2)
equal(GameTooltip.lines[1], (traderLines(m.items[7].price)))
equal(GameTooltip.lines[2], select(2, traderLines(m.items[7].price)))
mock.tooltips[7] = nil -- The client knows nothing about the item.
row:UpdateTooltip()
assert(GameTooltip:IsShown() and GameTooltip.owner == row)
equal(GameTooltip:GetText(), "Copper Bar")
equal(GameTooltip.lines[2], select(2, traderLines(m.items[7].price)))
row.scripts.OnLeave(row)
assert(not GameTooltip:IsShown())
mock.click("Grid")
assert(m.grid)
mock.click("7D")
equal(m.days, 7)
mock.click("90D")
equal(m.days, 90)
mock.click("1Y")
equal(m.days, 365)
mock.click("Watchlist")
star(5)
assert(not m.favorites[5])
mock.click("Market")
mock.click("Grid")
assert(not m.grid)
SlashCmdList.WOWTRADER()

-- A first scan replaces the empty-state prompts, including when returning
-- to the Trader tab during a wait. An unsuccessful scan restores them.
local empty = T.OpenMarket({}, "7:Alliance", mock.now)
open()
local footer = mock.find("FontString", "No scans yet")
T.Scan()
assert(not footer:IsVisible())
assert(mock.find("FontString", "Scanning the market"))
assert(mock.find("FontString", "Items will appear here\nwhen the scan finishes."))
AuctionHouseFrame:SetDisplayMode("Buy")
mock.tick(3)
clickCoin()
equal(timer:GetText(), "0:03 elapsed")
mock.auctions = { { id = 5, count = 1, buyout = 0 } }
mock.fire("REPLICATE_ITEM_LIST_UPDATE")
assert(not empty.last and not progress:IsVisible() and footer:IsVisible())
assert(mock.find("FontString", "No new buyouts found."))
assert(mock.find("FontString", "Price history"))
assert(mock.find("FontString", "Your market is empty.\nVisit an auctioneer to scan."))
close()
print("PASS  login, minimap, UI, scan progress, batching, cooldown, cancellation, timeout, cache, watchlist, chart slots")

-- Small stacks below the first significant one do not set the price. These are
-- real Linen Cloth asks, in shuffled order and with expensive stragglers.
local function priceOf(asks)
    local market, snapshot = T.OpenMarket({}, "Price", mock.now), {}
    for _, ask in ipairs(asks) do T.AddListing(snapshot, 1, ask[2], ask[1] * ask[2], "Linen Cloth") end
    assert(T.Record(snapshot, mock.now, #asks))
    return market.items[1].price
end
equal(priceOf({
    { 23, 8819 }, { 17, 52 }, { 31, 4205 }, { 19, 216 }, { 21, 8000 }, { 18, 1000 }, { 20, 47 }, { 22, 1197 },
    { 24, 5119 }, { 25, 1412 }, { 26, 3 }, { 27, 289 }, { 28, 40 }, { 21, 639 }, { 29, 294 }, { 30, 560 },
    { 33, 944 }, { 34, 25 }, { 9999, 200 },
}), 21)
equal(priceOf({ { 50, 9 }, { 5, 1 } }), 5) -- Exactly 10% is significant.
equal(priceOf({ { 50, 10 }, { 5, 1 } }), 50)
equal(priceOf({ { 700, 1 } }), 700)
print("PASS  market price")

-- The market index and cap follow whole scans.
local function scanItems(items, time)
    local snapshot = {}
    for id, item in pairs(items) do T.AddListing(snapshot, id, item[2], item[1] * item[2], "Item " .. id) end
    assert(T.Record(snapshot, time, #items))
end
local function near(actual, expected) assert(math.abs(actual - expected) < .001, actual .. " ~= " .. expected) end
local saved = {}
local whole = T.OpenMarket(saved, "Index", mock.now)
local start = mock.now
equal(select("#", T.Scans(0, start)), 2)
scanItems({ { 100, 10 }, { 1000, 5 } }, start)
scanItems({ { 200, 40 }, { 1000, 5 } }, start + 3600) -- One of two items doubles.
scanItems({ [2] = { 500, 1 } }, start + 7200) -- The other halves. The first is unlisted.
scanItems({ { 100, 10 }, { 1000, 5 }, { 7, 3 } }, start + 90000) -- Back to the start, plus a new item.
local scans, latest = T.Scans(0, start + 90000)
equal(#scans, 4)
equal(scans[1].cap, 6000)
equal(scans[2].cap, 13000)
equal(scans[2].units, 45)
equal(scans[1].previous, nil)
equal(scans[2].previous, scans[1])
near(scans[1].index, 100)
near(scans[2].index, 100 * math.sqrt(2))
near(scans[3].index, 100)
near(scans[4].index, 100)
equal(scans[2].up .. "/" .. scans[2].down, "1/0")
equal(scans[4].up .. "/" .. scans[4].down, "1/1")
local recent, last = T.Scans(1, start + 90000)
equal(#recent, 3)
equal(last.time, latest.time)

-- Saved data from before scan totals existed gives the same history.
local recorded, index, known = whole.scans, whole.index, whole.known
whole.scans, whole.index, whole.known = nil, nil, nil
T.OpenMarket(saved, "Index", start + 90000)
equal(whole.scans, recorded)
near(whole.index, index)
equal(whole.known, known)
equal(known, 3)

-- The overview shares the range buttons and hands over to the item charts.
SlashCmdList.WOWTRADER()
mock.now = start + 90000
mock.click("Overview")
assert(whole.overview and mock.find("FontString", "Average prices") and mock.find("FontString", "Market cap"))
assert(mock.find("FontString", "18 units listed") and mock.find("FontString", "1 items up   •   1 down"))
equal(T.Widgets.Gold(11803811612), "1,180,381|cffffd065g|r")
for _, text in ipairs({ "0%", "+45%" }) do mock.find("FontString", text) end
local plot = mock.find("FontString", "+45%").parent
plot.IsMouseOver = function() return true end
plot.GetEffectiveScale, plot.GetLeft = function() return 1 end, function() return 0 end
mock.cursorX = 454 * 3600 / 90000
plot.parent.scripts.OnUpdate(plot.parent)
local tip = table.concat(GameTooltip.lines, "\n")
assert(tip:find("Market cap=1|cffffd065g|r 30|cffc0d0e0s|r\nvs previous scan=+116.7%\n", 1, true), tip)
assert(tip:find("From here to latest scan=-53.7%", 1, true), tip)
assert(tip:find("Prices\nvs previous scan=+41.4%\nFrom here to latest scan=-29.3%\nItems up / down=1 / 0", 1, true), tip)
plot.IsMouseOver = nil
mock.click("Item 2")
assert(not whole.overview and whole.slots[1] == 2)
mock.click("Overview")
mock.click("Grid")
assert(whole.grid and not whole.overview)
mock.click("Overview")
mock.click("Grid")
assert(whole.grid and not whole.overview)
mock.click("Overview")
mock.click("3")
assert(whole.active == 3 and not whole.overview)
mock.click("Overview")
mock.now = start + 5 * 86400
mock.click("1D")
assert(mock.find("FontString", "No scans in range. Select All."))
T.OpenMarket({}, "Empty", mock.now).overview = true
T.Refresh()
assert(mock.find("FontString", "Scan at the auction house to start tracking the market."))
SlashCmdList.WOWTRADER()
print("PASS  market index, market cap, backfill, overview")

-- Keep every scan for 30 days, daily medians to 90 days and weekly ones to a year.
local DAY = 86400
local db = {}
local start = math.floor(mock.now / (7 * DAY)) * 7 * DAY
local market = T.OpenMarket(db, "A", start)
local function login(db, now)
    local market = T.OpenMarket(db, "A", now)
    T.Thin(market, now)
    mock.tick()
    mock.tick()
    equal(market.thinned, now)
    return market
end
local function record(time, dense, sparse)
    local snapshot = {}
    T.AddListing(snapshot, 1, dense, dense * dense, "Dense")
    if sparse then T.AddListing(snapshot, 2, 1, sparse, "Sparse") end
    assert(T.Record(snapshot, time, 2))
end
-- Three scans a day, with an outlier in the evening. Item 2 sells out on day 13.
for day = 0, 39 do
    for i, price in ipairs({ 11 + day, 10 + day, 900 }) do
        record(start + day * DAY + i * 6 * 3600, price, i == 1 and day < 13 and 20 + day or nil)
    end
end
local now = start + 40 * DAY
equal(market.items[1].count, 120) -- Scans never thin the history.
local before = market.items[1].history
login(db, start + 30 * DAY + 3600)
equal(market.items[1].history, before)
market = login(db, now)
equal(market.items[1].count, 10 + 30 * 3)
local points = T.Series(1, 0, now)
equal(#points, market.items[1].count)
equal(points[1].value, 11)
equal(points[1].units, 11)
equal(points[1].time, start + 12 * 3600)
equal(points[10].value, 20)
equal(points[11].time, start + 10 * DAY + 6 * 3600)
equal(#T.Series(1, 1, now), 3)
equal(market.items[2].count, 13)
equal(T.Widgets.Movement(market.items[2]), "Unlisted")

-- Logging in every day gives the same history as one login after a long break.
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end
local away = copy(db)
T.Thin(T.OpenMarket(away, "A", start + 120 * DAY), start + 120 * DAY) -- Log out after the first item.
equal(away.markets.A.thinned, now)
away = copy(away)
mock.tick() -- The abandoned run finishes on the old tables.
mock.tick()
login(away, start + 200 * DAY + 8 * 3600)
for day = 41, 200 do login(db, start + day * DAY + day % 24 * 3600) end
for id = 1, 2 do
    equal(market.items[id].history, away.markets.A.items[id].history)
    equal(market.items[id].count, away.markets.A.items[id].count)
    equal(#T.Series(id, 0, now), away.markets.A.items[id].count)
end
equal(market.items[1].count, 6) -- 40 days touch six weeks.
equal(T.Series(1, 0, now)[1].value, 14)

-- After a year, only the last ten points of each item remain.
for week = 30, 45 do record(start + week * 7 * DAY, week) end
market = login(db, start + 900 * DAY)
equal(market.items[1].count, 10)
equal(T.Series(1, 0, now)[1].value, 36)
equal(#T.Scans(0, now), 136) -- Scan totals are never thinned.
assert(not T.Record({}, start + 999 * DAY, 0))
T.ToggleFavorite(2)
market.slots[3] = 2
assert(not next(T.OpenMarket(db, "B", now).items))
market = login(db, start + 1000 * DAY)
assert(market.favorites[2] and market.slots[3] == 2)
print("PASS  retention, sparse listings, realm isolation, persistence")

dofile("tests/scan.lua")
dofile("tests/tooltip.lua")
dofile("tests/houses.lua")
