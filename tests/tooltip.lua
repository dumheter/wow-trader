-- Item tooltips anywhere in the game carry Trader's price and its 7-day average.
WoWTraderDB, LibStub, WoWTraderFrame = nil, nil, nil
local mock, T = dofile("tests/wow.lua")
local W, m = T.Widgets, T.market
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected)) end
local function rounded(x) return math.floor(x + .5) end
local DAY, HOUR = 86400, 3600
local start = mock.now
local function scan(time, id, price)
    local snapshot = {}
    T.AddListing(snapshot, id, 10, price * 10, "Item " .. id)
    assert(T.Record(snapshot, time, 1))
end

-- Each price counts for the time until the next scan, so a day with many scans
-- weighs no more than a day with one.
scan(start, 1, 100)
equal(T.Average(1, 7, start), 100) -- A scan made right now is the whole window.
equal(T.Average(1, 7, start + HOUR), 100)
scan(start + 2 * HOUR, 1, 200)
equal(T.Average(1, 7, start + 3 * HOUR), rounded((100 * 2 + 200 * 1) / 3))
equal(T.Average(1, 7, start + 10 * HOUR), rounded((100 * 2 + 200 * 8) / 10))
scan(start + 10 * HOUR, 1, 60)
-- The scan before a window sets the price until the first scan in it.
equal(T.Average(1, 1, start + DAY + 8 * HOUR), rounded((200 * 2 + 60 * 22) / 24))
equal(T.Average(1, 1, start + DAY + 9 * HOUR), rounded((200 * 1 + 60 * 23) / 24))
-- Without a scan inside the window there is no average.
equal(T.Average(1, 1, start + 2 * DAY), nil)
equal(T.Average(1, 7, start + 10 * HOUR + 8 * DAY), nil)
scan(start + 3 * DAY, 1, 150)
equal(T.Average(1, 7, start + 3 * DAY + 6 * HOUR), rounded((100 * 2 + 200 * 8 + 60 * 62 + 150 * 6) / 78))
print("PASS  7-day average weighs each price by its time, and needs a scan in the window")

-- Hovering a stack in the bags.
mock.shift = false
mock.now = start + 3 * DAY + 6 * HOUR
local average = rounded((100 * 2 + 200 * 8 + 60 * 62 + 150 * 6) / 78)
local change, color = W.Change(150, average)
equal(change, "+82.9%")
assert(color == W.green)
mock.tooltips[1] = "Sample Ore\nCrafting Reagent"
mock.bags[0] = { { itemID = 1, stackCount = 17 } }
local button = CreateFrame("Button")
local function hover()
    GameTooltip:SetOwner(button)
    assert(GameTooltip:SetBagItem(0, 1))
end
local function lines(suffix, count)
    return "Trader" .. suffix .. "=" .. W.Money(150 * count),
        "7-day avg" .. suffix .. "=" .. W.Money(average * count) .. "   •   " .. W.Colored(change, color)
end
hover()
equal(GameTooltip:GetText(), "Sample Ore\nCrafting Reagent")
equal(#GameTooltip.lines, 2)
equal(GameTooltip.lines[1], (lines("", 1)))
equal(GameTooltip.lines[2], (select(2, lines("", 1))))

-- Shift shows both prices for the whole stack. The tooltip is rebuilt, so the
-- lines follow the key while the mouse stays put.
mock.shift = true
hover()
equal(GameTooltip.lines[1], "Trader x17=" .. W.Money(150 * 17))
equal(GameTooltip.lines[2], "7-day avg x17=" .. W.Money(average * 17) .. "   •   " .. W.Colored(change, color))
mock.bags[0][1].stackCount = 1
hover()
equal(GameTooltip.lines[1], (lines("", 1))) -- A single item is not a stack.
mock.shift = false
hover()
equal(GameTooltip.lines[1], (lines("", 1)))

-- Shift on any other item tooltip, here a chat link, keeps the unit price.
mock.shift = true
ItemRefTooltip:SetOwner(button)
assert(ItemRefTooltip:SetItemByID(1))
equal(#ItemRefTooltip.lines, 2)
equal(ItemRefTooltip.lines[1], (lines("", 1)))
equal(ItemRefTooltip.lines[2], (select(2, lines("", 1))))

-- Stacks outside the bags. Each function returns its count where the client does.
local function at(position, ...)
    local expected = { ... }
    return function(...)
        for i = 1, #expected do equal((select(i, ...)), expected[i]) end
        local values = {}
        for i = 1, position - 1 do values[i] = "not the count" end
        values[position] = 6
        return unpack(values)
    end
end
GetInventoryItemCount = at(1, "player", 18)
GetGuildBankItemInfo = at(2, 1, 2)
GetLootSlotInfo, GetLootRollItemInfo = at(3, 4), at(3, 5)
GetInboxItem, GetSendMailItem = at(4, 3, 1), at(4, 2)
GetTradePlayerItemInfo, GetTradeTargetItemInfo = at(3, 1), at(3, 2)
GetBuybackItemInfo, GetQuestItemInfo = at(4, 7), at(3, "reward", 1)
GetQuestLogChoiceInfo, GetQuestLogRewardInfo = at(3, 1, 55), at(3, 2, 55)
C_MerchantFrame = { GetItemInfo = function(slot) equal(slot, 9) return { stackCount = 6 } end }
local places = {
    { "GetInventoryItem", "player", 18 }, { "GetGuildBankItem", 1, 2 }, { "GetLootItem", 4 },
    { "GetLootRollItem", 5 }, { "GetInboxItem", 3 }, { "GetInboxItem", 3, 1 }, { "GetSendMailItem", 2 },
    { "GetTradePlayerItem", 1 }, { "GetTradeTargetItem", 2 }, { "GetMerchantItem", 9 }, { "GetBuybackItem", 7 },
    { "GetQuestItem", "reward", 1 }, { "GetQuestLogItem", "choice", 1, 55 }, { "GetQuestLogItem", "reward", 2, 55 },
}
for _, place in ipairs(places) do
    for _, shift in ipairs({ true, false }) do
        mock.shift = shift
        mock.showItem(GameTooltip, place[1], 1, unpack(place, 2))
        local price, mean = lines(shift and " x6" or "", shift and 6 or 1)
        equal(GameTooltip.lines[1], price)
        equal(GameTooltip.lines[2], mean)
    end
end
mock.shift = true
GetInventoryItemCount = function() return 0 end -- Worn gear has no stack.
mock.showItem(GameTooltip, "GetInventoryItem", 1, "player", 1)
equal(GameTooltip.lines[1], (lines("", 1)))
C_MerchantFrame.GetItemInfo = function() end -- The slot was emptied.
mock.showItem(GameTooltip, "GetMerchantItem", 1, 9)
equal(GameTooltip.lines[1], (lines("", 1)))
issecretvalue = function(value) return value == 1 end
mock.showItem(GameTooltip, "GetMerchantItem", 1, 9)
equal(#GameTooltip.lines, 0)
issecretvalue = function() return false end

-- Comparison and other add-ons' tooltips are left alone.
local other = setmetatable(CreateFrame("Frame"), { __index = GameTooltip })
other:SetOwner(button)
assert(other:SetBagItem(0, 1))
equal(#other.lines, 0)

-- An item missing from the last scan keeps its last price, marked unlisted.
scan(mock.now, 2, 400)
hover()
equal(GameTooltip.lines[1], "Trader=" .. W.Money(150) .. "   •   " .. W.Colored("Unlisted", W.dim))
equal(GameTooltip.lines[2], (select(2, lines("", 1))))

-- An item scanned just now is at its own average.
mock.tooltips[2] = "Item 2"
GameTooltip:SetOwner(button)
assert(GameTooltip:SetItemByID(2))
equal(#GameTooltip.lines, 2)
equal(GameTooltip.lines[1], "Trader=" .. W.Money(400))
equal(GameTooltip.lines[2], "7-day avg=" .. W.Money(400) .. "   •   " .. W.Colored("0.0%", W.dim))

-- Unknown items, and items only seen by Shift-click, add nothing.
mock.tooltips[9], mock.bags[0][2] = "Unknown", { itemID = 9, stackCount = 5 }
assert(GameTooltip:SetBagItem(0, 2))
equal(GameTooltip:GetText(), "Unknown")
equal(#GameTooltip.lines, 0)
T.Remember(9, "Unknown", 9)
assert(GameTooltip:SetBagItem(0, 2))
equal(#GameTooltip.lines, 0)

-- A later scan at a lower price shows the fall from the average in red.
mock.now = mock.now + HOUR
scan(mock.now, 1, 50)
hover()
equal(T.Average(1, 7, mock.now), 83)
equal(GameTooltip.lines[1], "Trader=" .. W.Money(50))
local fall, red = W.Change(50, 83)
equal(fall, "-39.8%")
assert(red == W.red)
equal(GameTooltip.lines[2], "7-day avg=" .. W.Money(83) .. "   •   " .. W.Colored(fall, red))

-- No scan in the last seven days leaves the price without an average.
mock.now = start + 12 * DAY
hover()
equal(#GameTooltip.lines, 1)
equal(GameTooltip.lines[1], "Trader=" .. W.Money(50))
print("PASS  item tooltips show the Trader price and 7-day average, for the stack with Shift")
