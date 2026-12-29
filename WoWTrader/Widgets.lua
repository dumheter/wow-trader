local _, T = ...
local W = {}
T.Widgets = W

W.gold = { 1, .81, .39 }
W.text = { .95, .94, .88 }
W.dim = { .63, .72, .76 }
W.bronze = { .49, .37, .20 }
W.rule = { .19, .25, .28 }
W.green = { .33, .91, .69 }
W.red = { 1, .43, .36 }
W.ink = { .034, .065, .087 }
W.slate = { .07, .117, .15 }
W.selected = { .12, .26, .32 }
W.highlight = { .9, .76, .46, .10 }

function W.Place(region, parent, x, y, width, height)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    region:SetSize(width, height)
    return region
end

function W.Frame(parent, x, y, width, height, kind, template)
    return W.Place(CreateFrame(kind or "Frame", nil, parent, template), parent, x, y, width, height)
end

function W.Rect(parent, x, y, width, height, color, layer, level)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, level or 0)
    W.Place(t, parent, x, y, width, height)
    t:SetColorTexture(unpack(color))
    return t
end

function W.Panel(parent, width, height, border)
    local edge = W.Rect(parent, 0, 0, width, height, border or W.bronze, "BACKGROUND", -3)
    W.Rect(parent, 1, 1, width - 2, height - 2, W.ink, "BACKGROUND", -2)
    return edge
end

function W.Atlas(parent, x, y, width, height, atlas)
    local t = W.Place(parent:CreateTexture(nil, "ARTWORK"), parent, x, y, width, height)
    t:SetAtlas(atlas)
    return t
end

function W.Label(parent, x, y, width, height, size, color, align, text)
    local label = W.Place(parent:CreateFontString(nil, "OVERLAY", "GameFontNormal"), parent, x, y, width, height)
    label:SetFont(STANDARD_TEXT_FONT, size, "")
    label:SetTextColor(unpack(color))
    label:SetJustifyH(align or "LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    label:SetShadowOffset(1, -1)
    label:SetShadowColor(0, 0, 0, .9)
    label:SetText(text or "")
    return label
end

function W.Button(parent, x, y, width, height, click)
    local b = W.Frame(parent, x, y, width, height, "Button")
    W.Rect(b, 0, 0, width, height, W.highlight, "HIGHLIGHT")
    b:SetScript("OnClick", click)
    return b
end

function W.Tab(parent, x, y, width, height, text, click)
    local b = W.Button(parent, x, y, width, height, click)
    local bg = W.Rect(b, 0, 0, width, height, W.slate)
    local accent = W.Rect(b, 0, height - 2, width, 2, W.gold, "BORDER")
    local label = W.Label(b, 1, 0, width - 2, height, 12, W.text, "CENTER", text)
    function b:Select(active)
        bg:SetColorTexture(unpack(active and W.selected or W.slate))
        label:SetTextColor(unpack(active and W.gold or W.text))
        accent:SetShown(active == true)
    end
    b:Select(false)
    return b
end

function W.Icon(parent, x, y, size)
    W.Rect(parent, x, y, size, size, W.bronze, "BORDER")
    local t = W.Place(parent:CreateTexture(nil, "ARTWORK"), parent, x + 1, y + 1, size - 2, size - 2)
    t:SetTexCoord(.07, .93, .07, .93)
    return function(id)
        t:SetTexture(T.market.items[id].icon or C_Item.GetItemIconByID(id) or 134400)
    end
end

function W.Star(parent, x, y, size)
    local b = W.Button(parent, x, y, size, size, function(self)
        T.ToggleFavorite(self.itemID)
        T.Refresh()
        GameTooltip:Hide()
    end)
    local icon = W.Atlas(b, 0, 0, size, size, "auctionhouse-icon-favorite")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T.market.favorites[self.itemID] and "Remove from watchlist" or "Add to watchlist")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return function(id)
        b.itemID = id
        icon:SetAtlas(T.market.favorites[id] and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
    end
end

function W.Money(copper)
    if not copper then return "—" end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "|cffffd065g|r" end
    if s > 0 then parts[#parts + 1] = s .. "|cffc0d0e0s|r" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "|cfff09b66c|r" end
    return table.concat(parts, " ")
end

-- Whole gold, for totals where silver and copper are noise.
function W.Gold(copper)
    if copper < 1000000 then return W.Money(copper) end
    return W.Number(math.floor(copper / 10000 + .5)) .. "|cffffd065g|r"
end

function W.Change(now, base)
    local percent = 100 * (now - base) / base
    if math.abs(percent) < .05 then return "0.0%", W.dim end
    return ("%+.1f%%"):format(percent), percent > 0 and W.green or W.red
end

function W.Colored(text, color)
    return ("|cff%02x%02x%02x%s|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, text)
end

function W.Movement(item, detail)
    local price, base = item.price, item.previous
    if price and item.seen < T.market.last then
        return detail and "Unlisted in last scan" or "Unlisted", W.dim
    end
    if not price or not base then return "—", W.dim end
    local text, color = W.Change(price, base)
    if detail then text = text .. "  vs previous price" end
    return text, color
end

function W.Number(n)
    local s = tostring(n)
    return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
