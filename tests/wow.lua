-- Narrow test double for the client surfaces the dashboard and LibAHTab use.
local mock = { regions = {}, now = 1798450000, auctions = {}, items = {}, tooltips = {}, bags = {}, requests = 0, ready = true }
local timers, events = {}, {}
local widget = {}
local function create(kind, name, parent, template, layer, level)
    local self = setmetatable({
        kind = kind, parent = parent, template = template, layer = layer, level = level,
        scripts = {}, shown = true, enabled = true, text = "",
    }, { __index = widget })
    if name then _G[name] = self end
    table.insert(mock.regions, self)
    return self
end

function mock.fire(event, ...)
    for _, frame in ipairs(events[event] or {}) do frame.scripts.OnEvent(frame, event, ...) end
end
function mock.tick(seconds)
    mock.now = mock.now + (seconds or 0)
    local old = timers
    timers = {}
    for _, timer in ipairs(old) do
        if timer.at <= mock.now then timer.run() else table.insert(timers, timer) end
    end
    for _, region in ipairs(mock.regions) do
        if region.scripts.OnUpdate and region:IsVisible() then
            region.scripts.OnUpdate(region, seconds or 0)
        end
    end
end
function mock.find(kind, text)
    for _, region in ipairs(mock.regions) do
        if region.kind == kind and region:IsVisible() and (not text or region.text == text) then return region end
    end
    error("No visible " .. kind .. " " .. (text or ""))
end
function mock.click(text)
    local button = mock.find("FontString", text).parent
    assert(button.enabled)
    button.scripts.OnClick(button)
end

function widget:RegisterEvent(name)
    events[name] = events[name] or {}
    table.insert(events[name], self)
end
function widget:SetScript(key, fn) self.scripts[key] = fn end
function widget:IsShown() return self.shown end
function widget:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function widget:IsObjectType(kind) return self.kind == kind end
function widget:SetShown(shown)
    assert(type(shown) == "boolean")
    if self.shown == shown then return end
    -- As in the client, everything inside a frame appears and disappears with it.
    local before = {}
    for i, region in ipairs(mock.regions) do before[i] = region:IsVisible() end
    self.shown = shown
    for i, was in ipairs(before) do
        local region = mock.regions[i]
        local fn = region.scripts[shown and "OnShow" or "OnHide"]
        if fn and was ~= region:IsVisible() then fn(region) end
    end
end
function widget:Show() self:SetShown(true) end
function widget:Hide() self:SetShown(false) end
function widget:SetParent(parent) self.parent = parent end
function widget:GetParent() return self.parent end
function widget:CreateTexture(name, layer, template, level)
    return create("Texture", name, self, template, layer, level)
end
function widget:CreateLine(name, layer) return create("Line", name, self, nil, layer) end
function widget:CreateFontString(name, layer, template)
    return create("FontString", name, self, template, layer)
end
function widget:SetSize(w, h)
    self.w, self.h = w, h
    if self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self, w, h) end
end
function widget:GetWidth() return self.w end
function widget:GetHeight() return self.h end
function widget:SetPoint(_, _, _, x, y) self.x, self.y = x or 0, -(y or 0) end
function widget:SetFont(_, size) self.size = size end
function widget:SetJustifyH(align) self.align = align end
function widget:SetColorTexture(...) self.color = {...} end
function widget:SetTextColor(...) self.color = {...} end
function widget:SetStartPoint(_, _, x, y) self.x, self.y = x, -y end
function widget:SetEndPoint(_, _, x, y) self.x2, self.y2 = x, -y end
function widget:SetThickness(n) self.thickness = n end
function widget:SetAtlas(atlas) self.atlas = atlas end
function widget:SetTexture(icon) self.icon = icon end
function widget:SetEnabled(enabled) self.enabled = enabled end
function widget:SetText(text, typed)
    self.text = tostring(text)
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, typed) end
end
function widget:GetText() return self.text end
-- Approximate glyph widths for layout tests, ignoring in-game color codes.
function widget:IsTruncated()
    local plain = self.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local _, glyphs = plain:gsub("[^\128-\191]", "")
    return glyphs * self.size * .5 > self.w
end
function widget:HasFocus() return mock.focus == self end
function widget:ClearFocus() if self:HasFocus() then mock.focus = nil end end
function widget:IsMouseOver() return false end

local function noop() end
for method in ([[
    SetTitle SetPortraitToAsset SetClampedToScreen SetToplevel SetMovable EnableMouse
    RegisterForDrag StartMoving StopMovingOrSizing SetWordWrap SetShadowOffset SetShadowColor
    SetJustifyV SetAutoFocus SetFontObject SetTextInsets SetMaxLetters SetTexCoord
    SetCursorPosition ClearAllPoints EnableMouseWheel SetAllPoints SetHitRectInsets
    SetDisplayMode HighlightText SetFrameStrata SetFrameLevel SetHighlightTexture
    RegisterForClicks
]]):gmatch("%S+") do widget[method] = noop end

CreateFrame = create
UIParent = create("Frame")
GameTooltip = create("Frame")
ItemRefTooltip = setmetatable(create("Frame"), { __index = GameTooltip })
-- Item tooltips run the registered post calls, as the client's tooltip pipeline does.
local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postCalls[#postCalls + 1] = fn end }
function GameTooltip:SetOwner(owner)
    self:Hide()
    self.owner, self.lines, self.processingInfo = owner, {}, nil
end
local function display(self, getterName, id, ...)
    self.processingInfo, self.lines = { getterName = getterName, getterArgs = { ... } }, {}
    self:SetText(mock.tooltips[id])
    self:Show()
    for _, call in ipairs(postCalls) do call(self, { id = id }) end
    return true
end
function GameTooltip:SetItemByID(id)
    if not mock.tooltips[id] then
        self:Hide()
        self.owner = nil
        return false
    end
    return display(self, "GetItemByID", id, id)
end
function GameTooltip:SetBagItem(bag, slot)
    local item = mock.bags[bag] and mock.bags[bag][slot]
    if not item then
        self:Hide()
        return false
    end
    return display(self, "GetBagItem", item.itemID, bag, slot)
end
-- Fill a tooltip from any other getter, with the arguments the client passes it.
function mock.showItem(tooltip, getterName, id, ...)
    return display(tooltip, getterName, id, ...)
end
function GameTooltip:AddLine(text) table.insert(self.lines, text) end
function GameTooltip:AddDoubleLine(left, right) table.insert(self.lines, left .. "=" .. right) end
Minimap = create("Minimap", nil, UIParent)
Minimap:SetSize(180, 180)
function Minimap:HookScript(key, fn) self:SetScript(key, fn) end
function Minimap:GetCenter() return 500, 300 end
function Minimap:GetEffectiveScale() return .75 end
function GetCursorPosition() return mock.cursorX, mock.cursorY end
AuctionHouseFrame = create("Frame", nil, UIParent)
AuctionHouseFrame.Tabs = { create("Button", nil, AuctionHouseFrame) }
AuctionHouseFrame:Hide()
PanelTemplates_SelectTab, PanelTemplates_DeselectTab, PanelTemplates_TabResize = noop, noop, noop
Enum = { PlayerInteractionType = { Auctioneer = 1 }, TooltipDataType = { Item = 0 } }
SlashCmdList, UISpecialFrames = {}, {}
strmatch, date = string.match, os.date
GetRealmID = function() return 7 end
GetRealmName = function() return "Stonewatch" end
-- The auctioneer's faction. Goblins have none.
mock.auctioneer = "Alliance"
UnitExists = function(unit) return unit == "npc" and mock.auctioneer ~= nil end
UnitFactionGroup = function(unit)
    if unit == "player" then return mock.player or "Alliance" end
    if mock.auctioneer ~= "Goblin" then return mock.auctioneer end
end
GetServerTime = function() return mock.now end
GetTime = function() return mock.now end
-- Every reading uses up a frame budget, so background work takes a step per tick.
local clock = 0
debugprofilestop = function() clock = clock + 100 return clock end
GetCurrentKeyBoardFocus = function() return mock.focus end
IsShiftKeyDown = function() return mock.shift ~= false end
InCombatLockdown = function() return false end
issecretvalue = function() return false end
HandleModifiedItemClick = noop
function hooksecurefunc(object, name, hook)
    if type(object) == "string" then object, name, hook = _G, object, name end
    local old = object[name]
    object[name] = function(...) old(...) hook(...) end
end
C_Timer = { After = function(delay, fn) table.insert(timers, { at = mock.now + delay, run = fn }) end }
C_Container = {
    GetContainerItemInfo = function(bag, slot) return mock.bags[bag] and mock.bags[bag][slot] end,
}
C_Item = {
    GetItemNameByID = function(id) return mock.items[id] end,
    GetItemIconByID = function(id) return id end,
    RequestLoadItemDataByID = noop,
}
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return mock.ready end,
    ReplicateItems = function() mock.requests = mock.requests + 1 end,
    GetNumReplicateItems = function() return #mock.auctions end,
    GetReplicateItemInfo = function(index)
        local a = assert(mock.auctions[index + 1])
        return mock.items[a.id], a.id, a.count, nil, nil, nil, nil, nil, nil, a.buyout,
            nil, nil, nil, nil, nil, nil, a.id, mock.items[a.id] ~= nil
    end,
}

local T = {}
for path in io.lines("WoWTrader/WoWTrader.toc") do
    path = path:gsub("\r", "")
    if path:match("%.lua$") then
        assert(loadfile("WoWTrader/" .. path:gsub("\\", "/")))("WoWTrader", T)
    end
end
mock.fire("PLAYER_LOGIN")
return mock, T
