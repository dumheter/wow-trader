local _, T = ...
local W = T.Widgets
local DAYS = 7

-- Two lines for any item tooltip: the latest market price, and the mean of the
-- last seven days with the price's distance from it. Both are per unit, or for
-- count items.
function T.AddPrices(tooltip, id, count)
    local item = T.market.items[id]
    if not item or not item.price then return end
    local suffix = count > 1 and " x" .. count or ""
    local price = W.Money(item.price * count)
    if item.seen < T.market.last then
        price = price .. "   •   " .. W.Colored("Unlisted", W.dim)
    end
    tooltip:AddDoubleLine("Trader" .. suffix, price, unpack(W.gold), 1, 1, 1)
    local average = T.Average(id, DAYS, GetServerTime())
    if not average then return end
    local change, color = W.Change(item.price, average)
    tooltip:AddDoubleLine("7-day avg" .. suffix, W.Money(average * count) .. "   •   " .. W.Colored(change, color),
        unpack(W.dim), 1, 1, 1)
end

-- The client calls this for every tooltip that shows an item, several times a
-- second while it is shown and again whenever a modifier key changes. Holding
-- Shift over a stack in the bags then shows both prices for the whole stack.
function T.PriceTooltip(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local count = 1
    if IsShiftKeyDown() then
        local info = tooltip.processingInfo
        if info and info.getterName == "GetBagItem" then
            count = C_Container.GetContainerItemInfo(info.getterArgs[1], info.getterArgs[2]).stackCount
        end
    end
    T.AddPrices(tooltip, data.id, count)
end
