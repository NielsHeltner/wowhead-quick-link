local addonName, nameSpace = ...
local IsClassic, IsBCC, IsMop, IsForever = nameSpace.IsClassic, nameSpace.IsBCC, nameSpace.IsMop, nameSpace.IsForever

-- the regular site, also for any game version without its own section below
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

-- A tooltip that is fading out still reports what it last showed. Since 12.1 the target frame's
-- buffs and debuffs use their own tooltip that addons can't read, so hovering one leaves
-- GameTooltip fading out with the target's unit, which would give an Armory link instead.
local function IsTooltipStale(tooltip)
    if not tooltip:IsShown() then return true end
    local ok, owner = pcall(tooltip.GetOwner, tooltip)
    if not ok or not owner or owner == UIParent or owner == WorldFrame then return false end
    local okMouseOver, isMouseOver = pcall(owner.IsMouseOver, owner)
    return okMouseOver and not isMouseOver
end

local function GetDataSources()
    local focus = {}
    local foci = GetMouseFoci()
    -- addon code can't read the fields of a forbidden frame, so treat one as nothing under the mouse
    if foci[1] and not foci[1]:IsForbidden() then
        focus = foci[1]
    end
    local tooltip = GameTooltip
    if IsTooltipStale(tooltip) then
        tooltip = nil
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

-- Blizzard's popups (StaticPopup1-4) are shared by every dialog and their edit box scripts are never
-- reset, so replacing them would break later popups (e.g. Enter in "type DELETE to confirm"). Enter and
-- Escape go through the dialog's own keys below, and closing on Ctrl+C is a hook that only acts on ours.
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
    -- no limit, as URLs can be long, and the edit box may still have the limit of the last dialog that used it
    maxLetters = 0,
    editBoxWidth = 240,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}
