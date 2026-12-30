local addonName, nameSpace = ...
local IsClassic, IsBCC, IsMop, IsForever = nameSpace.IsClassic, nameSpace.IsBCC, nameSpace.IsMop, nameSpace.IsForever

-- retail, and the fallback for versions not listed below
nameSpace.baseWowheadUrl = "https://%swowhead.com/%s=%s%s"
if IsClassic() then
    nameSpace.baseWowheadUrl = "https://%swowhead.com/classic/%s=%s%s"
end
if IsBCC() then
    nameSpace.baseWowheadUrl = "https://%swowhead.com/tbc/%s=%s%s"
end
if IsMop() then
    nameSpace.baseWowheadUrl = "https://%swowhead.com/mop-classic/%s=%s%s"
end
if IsForever() then
    nameSpace.baseWowheadUrl = "https://%swowhead.com/forever/%s=%s%s"
end

nameSpace.baseWowheadAzEsUrl = "https://%swowhead.com/azerite-essence/%s%s"
nameSpace.baseWowheadTradingPostActivityUrl = "https://%swowhead.com/trading-post-activity/%s%s"
nameSpace.baseArmoryUrl = "https://worldofwarcraft.com/%s/character/%s/%s"
nameSpace.baseRaiderIoUrl = "https://raider.io/characters/%s/%s/%s"

local popupName = "WowheadQuickLinkUrl"
local popupText = "%s Link\nCTRL-C to copy"


local function ShowUrlPopup(header, url)
    StaticPopup_Show(popupName, header, nil, url)
end


local function CreateUrl(dataSources, strategies)
    for _, strategy in ipairs(strategies) do
        local header, url = strategy(dataSources)
        if header and url then
            ShowUrlPopup(header, url)
            return
        end
    end
end

-- A fading tooltip still reports what it showed: since 12.1, hovering a target-frame buff leaves
-- GameTooltip fading with the target's unit, giving an Armory link instead of the spell.
local function IsTooltipStale(tooltip)
    if not tooltip:IsShown() then return true end
    local ok, owner = pcall(tooltip.GetOwner, tooltip)
    if not ok or not owner or owner == UIParent or owner == WorldFrame then return false end
    local okMouseOver, isMouseOver = pcall(owner.IsMouseOver, owner)
    return okMouseOver and not isMouseOver
end

local otherTooltips = {}
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, function(tooltip)
        otherTooltips[tooltip] = true
    end)
end


local function IsHoveredTooltip(tooltip)
    if tooltip == GameTooltip or tooltip == ItemRefTooltip then return false end
    if tooltip:IsForbidden() or not tooltip:IsVisible() then return false end
    if not (tooltip.GetItem and tooltip.GetSpell and tooltip.GetUnit and tooltip.GetOwner) then return false end
    local name = tooltip:GetName()
    if name and name:find("Shopping") then return false end
    local owner = tooltip:GetOwner()
    return owner and owner ~= UIParent and owner ~= WorldFrame and owner:IsMouseOver()
end


local function GetOtherTooltip()
    for tooltip in pairs(otherTooltips) do
        local ok, isHovered = pcall(IsHoveredTooltip, tooltip)
        if ok and isHovered then return tooltip end
    end
end


local function GetDataSources()
    local focus = {}
    local foci = GetMouseFoci()
    -- a forbidden frame's fields can't be read
    if foci[1] and not foci[1]:IsForbidden() then
        focus = foci[1]
    end
    local tooltip = GameTooltip
    if IsTooltipStale(tooltip) then
        tooltip = GetOtherTooltip()
    end
    return {focus = focus, tooltip = tooltip}
end


function RunWowheadQuickLink()
    CreateUrl(GetDataSources(), nameSpace.strategies)
end


function RunAlternativeQuickLink()
    CreateUrl(GetDataSources(), nameSpace.altStrategies)
end


local function HidePopup(editBox)
    editBox:GetParent():Hide()
end

-- The popup frames are shared and their edit box scripts never reset, so don't replace them:
-- use the dialog's keys, and hook Ctrl+C only for ours.
local hookedEditBoxes = {}
local function HookCopyToClose(editBox)
    if hookedEditBoxes[editBox] then return end
    hookedEditBoxes[editBox] = true
    editBox:HookScript("OnKeyUp", function(editBox, key)
        if editBox:GetParent().which ~= popupName then return end
        if
            (IsControlKeyDown() and key == "C")
            or (IsKeyDown("C") and (key == "LCTRL" or key == "RCTRL"))
        then
            HidePopup(editBox)
        end
    end)
end

StaticPopupDialogs[popupName] = {
    text = popupText,
    button1 = "Close",
    OnShow = function(self, data)
        -- EditBox on retail, editBox on older clients
        local editBox = self.EditBox or self.editBox
        if not editBox then return end

        HookCopyToClose(editBox)
        editBox:SetText(data)
        editBox:HighlightText()
    end,
    EditBoxOnEnterPressed = HidePopup,
    EditBoxOnEscapePressed = HidePopup,
    hasEditBox = true,
    -- no limit, or the shared edit box keeps the last dialog's
    maxLetters = 0,
    editBoxWidth = 240,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}
