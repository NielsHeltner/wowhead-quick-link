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
local isMac = IsMacClient and IsMacClient()
local popupText = "%s Link\n" .. (isMac and "CMD-C" or "CTRL-C") .. " to copy"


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

local function GetDataSources()
    local focus = {}
    local foci = GetMouseFoci()
    -- a forbidden frame's fields can't be read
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

-- The popup frames are shared and their edit box scripts never reset, so don't replace them:
-- use the dialog's keys, and hook Ctrl+C only for ours.
local hookedEditBoxes = {}
local function HookEditBox(editBox)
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
    editBox:HookScript("OnTextChanged", function(editBox)
        local dialog = editBox:GetParent()
        if dialog.which ~= popupName or not dialog:IsShown() then return end
        if dialog.data and editBox:GetText() ~= dialog.data then
            editBox:SetText(dialog.data)
            editBox:HighlightText()
        end
    end)
    if not isMac then return end
    editBox:HookScript("OnKeyDown", function(editBox, key)
        if editBox:GetParent().which ~= popupName then return end
        if key == "C" and IsMetaKeyDown() then
            C_Timer.After(0.1, function()
                if editBox:GetParent().which == popupName then
                    HidePopup(editBox)
                end
            end)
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

        HookEditBox(editBox)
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
