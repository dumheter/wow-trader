local addonName, T = ...
local tabs = LibStub("LibAHTab-1-0")
local coinIcon = "Interface\\Icons\\INV_Misc_Coin_01"
local window, page

local function attachTab()
    if page or not T.atAuction or not AuctionHouseFrame then return end
    page = CreateFrame("Frame", nil, AuctionHouseFrame)
    page:Hide()
    page:SetAllPoints(AuctionHouseFrame)
    page:SetScript("OnShow", function(self)
        if window then window:Hide() end
        T.Mount(self)
    end)
    tabs:CreateTab(addonName, page, "Trader", "WoW Trader")
end

local function openAuctionHouse()
    T.EnterAuctionHouse()
    -- The auction UI is load-on-demand and can initialize later in this event.
    C_Timer.After(0, attachTab)
end

local function toggle()
    if T.atAuction and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        attachTab()
        tabs:SetSelected(addonName)
    elseif window and window:IsShown() then
        window:Hide()
    else
        if not window then
            window = CreateFrame("Frame", "WoWTraderFrame", UIParent, "PortraitFrameTemplate")
            window:Hide()
            window:SetSize(800, 516)
            window:SetPoint("CENTER")
            window:SetTitle("WoW Trader")
            window:SetPortraitToAsset(coinIcon)
            window:SetClampedToScreen(true)
            window:SetToplevel(true)
            window:SetMovable(true)
            window:EnableMouse(true)
            window:RegisterForDrag("LeftButton")
            window:SetScript("OnDragStart", window.StartMoving)
            window:SetScript("OnDragStop", window.StopMovingOrSizing)
            window:SetScript("OnShow", T.Mount)
            table.insert(UISpecialFrames, "WoWTraderFrame")
        end
        window:Show()
    end
end

local function createMinimapButton()
    local button = CreateFrame("Button", "WoWTraderMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture(coinIcon)
    icon:SetTexCoord(.05, .95, .05, .95)
    -- The tracking ring occupies the top-left portion of Blizzard's texture.
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local function place()
        local angle = T.db.minimapAngle or -math.pi / 4
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER",
            math.cos(angle) * (Minimap:GetWidth() / 2 + 5),
            math.sin(angle) * (Minimap:GetHeight() / 2 + 5))
    end
    local function drag()
        local x, y = GetCursorPosition()
        local cx, cy = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        T.db.minimapAngle = math.atan2(y / scale - cy, x / scale - cx)
        place()
    end
    local function stopDrag(self)
        self:SetScript("OnUpdate", nil)
    end
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", drag)
    end)
    button:SetScript("OnDragStop", stopDrag)
    button:SetScript("OnHide", stopDrag)
    button:SetScript("OnClick", toggle)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("WoW Trader")
        GameTooltip:AddLine(T.atAuction and "Click to open the Trader tab." or "Click to toggle the Trader window.", 1, 1, 1)
        GameTooltip:AddLine("Drag to move around the minimap.", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Minimap:HookScript("OnSizeChanged", place)
    place()
end

local function shiftClick(link, location)
    if issecretvalue(link) or type(link) ~= "string" or not IsShiftKeyDown() then return end
    if not T.SearchLink(link) then return end

    -- A secure post-hook leaves Blizzard's return value alone. If this exact
    -- bag click also opened the split dialog, dismiss that dialog next frame.
    if location and location.IsBagAndSlot and location:IsBagAndSlot() and not InCombatLockdown() then
        local bag, slot = location:GetBagAndSlot()
        C_Timer.After(0, function()
            local owner = StackSplitFrame and StackSplitFrame.owner
            if owner and StackSplitFrame:IsShown() and owner.GetBagID
                and owner:GetBagID() == bag and owner:GetID() == slot and not InCombatLockdown() then
                StackSplitFrame:Hide()
            end
        end)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        WoWTraderDB = WoWTraderDB or {}
        local key = GetRealmID() .. ":" .. (UnitFactionGroup("player") or "Neutral")
        local now = GetServerTime()
        T.Thin(T.OpenMarket(WoWTraderDB, key, now), now)
        SLASH_WOWTRADER1 = "/trader"
        SLASH_WOWTRADER2 = "/wowtrader"
        SlashCmdList.WOWTRADER = toggle
        createMinimapButton()
        hooksecurefunc("HandleModifiedItemClick", shiftClick)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, T.PriceTooltip)
        hooksecurefunc(C_AuctionHouse, "ReplicateItems", T.RequestObserved)
        for _, name in ipairs({
            "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_DISABLED",
            "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "REPLICATE_ITEM_LIST_UPDATE",
            "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
            "ITEM_DATA_LOAD_RESULT",
        }) do
            self:RegisterEvent(name)
        end
        T.ResolveNames()
    elseif event == "AUCTION_HOUSE_SHOW" then
        openAuctionHouse()
    elseif event == "AUCTION_HOUSE_CLOSED" or event == "AUCTION_HOUSE_DISABLED"
        or event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
        T.LeaveAuctionHouse()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if (...) == Enum.PlayerInteractionType.Auctioneer then openAuctionHouse() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if (...) == Enum.PlayerInteractionType.Auctioneer then T.LeaveAuctionHouse() end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        T.ReplicateUpdate()
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        T.ItemLoaded(...)
    end
end)
