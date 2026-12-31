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

-- Stack size behind a tooltip, by the client getter that filled it. The getter's
-- own arguments are passed on. Anything else, such as a chat link, is one item.
local stacks = {
    -- Bags, bank and warband bank.
    GetBagItem = function(bag, slot)
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info and info.stackCount
    end,
    GetInventoryItem = function(unit, slot) return GetInventoryItemCount(unit, slot) end,
    GetGuildBankItem = function(tab, slot) return (select(2, GetGuildBankItemInfo(tab, slot))) end,
    GetLootItem = function(slot) return (select(3, GetLootSlotInfo(slot))) end,
    GetLootRollItem = function(roll) return (select(3, GetLootRollItemInfo(roll))) end,
    GetInboxItem = function(mail, slot) return (select(4, GetInboxItem(mail, slot or 1))) end,
    GetSendMailItem = function(slot) return (select(4, GetSendMailItem(slot))) end,
    GetTradePlayerItem = function(slot) return (select(3, GetTradePlayerItemInfo(slot))) end,
    GetTradeTargetItem = function(slot) return (select(3, GetTradeTargetItemInfo(slot))) end,
    GetMerchantItem = function(slot)
        local info = C_MerchantFrame.GetItemInfo(slot)
        return info and info.stackCount
    end,
    GetBuybackItem = function(slot) return (select(4, GetBuybackItemInfo(slot))) end,
    GetQuestItem = function(kind, index) return (select(3, GetQuestItemInfo(kind, index))) end,
    GetQuestLogItem = function(kind, index, quest)
        local read = kind == "choice" and GetQuestLogChoiceInfo or GetQuestLogRewardInfo
        return (select(3, read(index, quest)))
    end,
}

-- The client calls this each time it fills an item tooltip. Bags refill theirs
-- several times a second, so the lines follow Shift while the mouse stays put.
function T.PriceTooltip(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    -- The client can hide values from add-ons in combat. They cannot be looked up.
    if issecretvalue(data.id) then return end
    local count
    if IsShiftKeyDown() then
        local info = tooltip.processingInfo
        local stack = info and stacks[info.getterName]
        count = stack and stack(unpack(info.getterArgs))
    end
    T.AddPrices(tooltip, data.id, math.max(count or 1, 1))
end
