local addonName, nameSpace = ...
local IsRetail, IsClassic, IsBCC, IsMop, IsForever = nameSpace.IsRetail, nameSpace.IsClassic, nameSpace.IsBCC, nameSpace.IsMop, nameSpace.IsForever
local strategies = {
    wowhead = {},
    wowheadAzEs = {},
    wowheadTradingPostActivity = {},
    armory = {}
}
-- filled in at the end of the file from strategyOrder
local orderedStrategies = {}
local tooltipStates = {}
local function IsSecret(value)
    return issecretvalue and issecretvalue(value)
end

local function CheckFrameName(name, data)
    if not name or not data.focus or not data.focus.GetName or not data.focus:GetName() then return false end
    return string.find(data.focus:GetName(), name)
end

-- In combat, aura data can be secret, and touching it from addon code throws. The tooltip hook
-- runs on every tooltip refresh, so do the whole read inside pcall and give up quietly instead.
local function GetAuraSpellId(getAuraData, ...)
    local ok, spellId = pcall(function(...)
        local aura = getAuraData(...)
        if aura and not IsSecret(aura.spellId) then
            return aura.spellId
        end
    end, ...)
    if ok then return spellId end
end

local regions = {
    [1] = "us",
    [2] = "kr",
    [3] = "eu",
    [4] = "tw",
    [5] = "cn"
}


local function GetWowheadUrl(dataSources)
    for _, strategy in ipairs(orderedStrategies.wowhead) do
        local id, linkType = strategy(dataSources)
        if id and linkType then
            local typeStr
            if linkType == "npc" then
                typeStr = linkType:upper()
            else
                typeStr = linkType:sub(1, 1):upper() .. linkType:sub(2)
            end
            return "Wowhead " .. typeStr,
                string.format(nameSpace.baseWowheadUrl, WowheadQuickLinkCfg.prefix, linkType, id, WowheadQuickLinkCfg.suffix)
        end
    end
end


local function GetWowheadAzEsUrl(dataSources)
    for _, strategy in ipairs(orderedStrategies.wowheadAzEs) do
        local id = strategy(dataSources)
        if id then
            return "Wowhead Azerite Essence",
                string.format(nameSpace.baseWowheadAzEsUrl, WowheadQuickLinkCfg.prefix, id, WowheadQuickLinkCfg.suffix)
        end
    end
end

local function GetWowheadTradingPostActivityUrl(dataSources)
    for _, strategy in ipairs(orderedStrategies.wowheadTradingPostActivity) do
        local id = strategy(dataSources)
        if id then
            return "Wowhead Trading Post Activity",
                string.format(nameSpace.baseWowheadTradingPostActivityUrl, WowheadQuickLinkCfg.prefix, id, WowheadQuickLinkCfg.suffix)
        end
    end
end

local function GetArmoryUrl(dataSources)
    if IsRetail() and not IsForever() then
        for _, strategy in ipairs(orderedStrategies.armory) do
            local _, locale, realm, name = strategy(dataSources)
            if locale and realm and name then
                return "Armory", string.format(nameSpace.baseArmoryUrl, locale, realm, name)
            end
        end
    end
end


local function GetRaiderIoUrl(dataSources)
    if IsRetail() and not IsForever() then
        for _, strategy in ipairs(orderedStrategies.armory) do
            local region, _, realm, name = strategy(dataSources)
            if region and realm and name then
                return "Raider.IO", string.format(nameSpace.baseRaiderIoUrl, region, realm, name)
            end
        end
    end
end


-- Armory and Raider.IO URLs use the realm's slug: lowercase, spaces as hyphens, apostrophes and hyphens
-- dropped ("Area 52" -> area-52, "Lightning's Blade" -> lightnings-blade, "Azjol-Nerub" -> azjolnerub).
-- Unit names carry the realm without spaces or hyphens ("Area52", "Lightning'sBlade", "AzjolNerub"). For
-- the player's own realm the real name is known; for others, word breaks are guessed from capitals and
-- digits, which can't tell a hyphen from a space, so a realm like Azjol-Nerub comes out as azjol-nerub.
local function GetRealmSlug(realm)
    if not realm or realm == "" or realm == GetNormalizedRealmName() then
        realm = GetRealmName()
    else
        -- a capital after a lowercase letter starts a new word, but not after an apostrophe (Kel'Thuzad)
        realm = realm:gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("(%d)(%a)", "%1 %2")
    end
    realm = realm:gsub("['%-]", ""):gsub("%s+", "-")
    return realm:lower()
end


local function GetFromNameAndRealm(name, realm)
    realm = GetRealmSlug(realm)
    local region = GetCurrentRegion()
    local locale = GetLocale()
    local isEu = region == 3
    if isEu and locale == "enUS" then
        locale = "enGB"
    end
    locale = locale:sub(1, 2) .. "-" .. locale:sub(3)
    return regions[region], locale, realm, name
end


function strategies.armory.GetArmoryFromTooltip(data)
    if not data.tooltip then return end
    -- in instances unit info can be secret, and testing a secret value throws, so check for that first
    local _, unit = data.tooltip:GetUnit()
    if IsSecret(unit) or not unit then return end
    local isPlayer = UnitIsPlayer(unit)
    if IsSecret(isPlayer) or not isPlayer then return end
    local name, realm = UnitFullName(unit)
    if IsSecret(name) or IsSecret(realm) or not name then return end
    return GetFromNameAndRealm(name, realm)
end


function strategies.armory.GetArmoryFromLfgLeader(data)
    if not data.focus.resultID then return end
    local info = C_LFGList.GetSearchResultInfo(data.focus.resultID)
    -- the leader's name can be missing, e.g. while the listing is still loading
    local leader = info and info.leaderName
    if IsSecret(leader) or not leader then return end
    return GetFromNameAndRealm(strsplit("-", leader))
end


function strategies.armory.GetArmoryFromLfgApplicant(data)
    if not data.focus.memberIdx or not data.focus.GetParent then return end
    local parent = data.focus:GetParent()
    if not parent or not parent.applicantID then return end
    local applicant = C_LFGList.GetApplicantMemberInfo(parent.applicantID, data.focus.memberIdx)
    if IsSecret(applicant) or not applicant then return end
    return GetFromNameAndRealm(strsplit("-", applicant))
end


-- Bonus IDs decide which version of an item a link is (item level, upgrade track, sockets, tertiary
-- stats...), so pass them on for Wowhead to show that exact version. In an item string, field 13 is
-- the number of bonus IDs and the bonus IDs follow it: https://warcraft.wiki.gg/wiki/ItemLink
local function GetItemVariant(link)
    if not IsRetail() or IsForever() then return "" end
    local itemString = link:match("item:([^|]+)")
    if not itemString then return "" end
    local fields = { strsplit(":", itemString) }
    local numBonusIDs = tonumber(fields[13]) or 0
    local bonusIDs = {}
    for i = 14, 13 + numBonusIDs do
        if tonumber(fields[i]) then
            table.insert(bonusIDs, fields[i])
        end
    end
    if #bonusIDs == 0 then return "" end
    return "&bonus=" .. table.concat(bonusIDs, ":")
end


local function GetFromLink(link)
    if not link then return end
    local _, _, linkType, id = link:find("%|?H?(%a+):(%d+):")
    if linkType == "azessence" then return id end
    if linkType == "questie" then return id, "quest" end
    if linkType == "item" then
        id = id .. GetItemVariant(link)
    end
    return id, linkType
end


-- The hooked state of the tooltips that describe what the mouse is on. ItemRefTooltip, the window a
-- clicked chat link opens, stays open, so it only counts while the mouse is over it. GameTooltip counts
-- unless GetDataSources found it stale.
local function GetActiveTooltipStates(data)
    local states = {}
    if ItemRefTooltip:IsShown() and ItemRefTooltip:IsMouseOver() and tooltipStates[ItemRefTooltip] then
        table.insert(states, tooltipStates[ItemRefTooltip])
    end
    if data.tooltip and tooltipStates[data.tooltip] then
        table.insert(states, tooltipStates[data.tooltip])
    end
    return states
end


function strategies.wowhead.GetHyperlinkFromTooltip(data)
    for _, tooltip in ipairs(GetActiveTooltipStates(data)) do
        if tooltip.hyperlink then
            return GetFromLink(tooltip.hyperlink)
        end
    end
end


function strategies.wowhead.GetAuraFromTooltip(data)
    for _, tooltip in ipairs(GetActiveTooltipStates(data)) do
        if tooltip.aura then
            return tooltip.aura, "spell"
        end
    end
end


function strategies.wowhead.GetAuraFromInstanceID(data)
    if not data.focus.auraInstanceID then return end
    -- party and raid frame buffs keep the unit on the unit frame they belong to
    local parent = data.focus.GetParent and data.focus:GetParent()
    local unit = data.focus.unit or (parent and parent.displayedUnit)
    if not unit then return end
    local spellId = GetAuraSpellId(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, data.focus.auraInstanceID)
    if not spellId then return end
    return spellId, "spell"
end


function strategies.wowhead.GetItemFromTooltip(data)
    if not data.tooltip then return end
    local _, link = data.tooltip:GetItem()
    return GetFromLink(link)
end


function strategies.wowhead.GetSpellFromTooltip(data)
    if not data.tooltip then return end
    return select(2, data.tooltip:GetSpell()), "spell"
end


-- On retail and MoP Classic, a tooltip carries data saying what it shows (type) and its ID. Reading that
-- covers any frame that shows a GameTooltip, including other addons' frames, without knowing the frame.
-- Items are left to GetItemFromTooltip, which uses the item link and keeps its bonus IDs. Units are left
-- to the NPC and Armory strategies. Types come from the TooltipDataType enum in Blizzard's lua:
-- https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_APIDocumentationGenerated/TooltipInfoSharedDocumentation.lua
local tooltipDataHandlers = {}
do
    local function AddHandler(typeName, handler)
        local dataType = Enum and Enum.TooltipDataType and Enum.TooltipDataType[typeName]
        if dataType then tooltipDataHandlers[dataType] = handler end
    end
    local function WithType(linkType)
        return function(tooltipData) return tooltipData.id, linkType end
    end

    AddHandler("Spell", WithType("spell"))
    AddHandler("UnitAura", WithType("spell"))
    AddHandler("Currency", WithType("currency"))
    AddHandler("Achievement", WithType("achievement"))
    AddHandler("Quest", WithType("quest"))
    AddHandler("Toy", WithType("item"))
    AddHandler("Mount", function(tooltipData)
        return select(2, C_MountJournal.GetMountInfoByID(tooltipData.id)), "spell"
    end)
    -- the ID of a pet in the pet journal is its pet GUID, Wowhead lists pets by their NPC
    AddHandler("CompanionPet", function(tooltipData)
        if type(tooltipData.id) ~= "string" then return end
        local speciesID = C_PetJournal.GetPetInfoByPetID(tooltipData.id)
        if not speciesID then return end
        return select(4, C_PetJournal.GetPetInfoBySpeciesID(speciesID)), "npc"
    end)
    -- world objects such as chests, herbs and ore: the ID is the sixth part of the GUID, like for NPCs
    AddHandler("Object", function(tooltipData)
        local guid = tooltipData.guid
        if type(guid) ~= "string" or not guid:find("^GameObject%-") then return end
        return select(6, strsplit("-", guid)), "object"
    end)
end

function strategies.wowhead.GetFromTooltipData(data)
    if not (IsRetail() or IsMop()) or not data.tooltip or not data.tooltip.GetTooltipData then return end
    -- in combat the data can be secret, and touching secret values from addon code throws
    local ok, id, linkType = pcall(function()
        local tooltipData = data.tooltip:GetTooltipData()
        if not tooltipData or IsSecret(tooltipData.type) or IsSecret(tooltipData.id) or IsSecret(tooltipData.guid) then return end
        local handler = tooltipDataHandlers[tooltipData.type]
        if not handler then return end
        return handler(tooltipData)
    end)
    if not ok or not id then return end
    return id, linkType
end


-- gets achievement link from the main achievements window
function strategies.wowhead.GetAchievementFromFocus(data)
    -- retail uses DateCompleted, classic uses dateCompleted
    if not data.focus.id or not (data.focus.DateCompleted or data.focus.dateCompleted) then return end
    return data.focus.id, "achievement"
end


-- gets achievement link when using Krowi's Achievement Filter
function strategies.wowhead.GetKrowisAchievementFromFocus(data)
    if not data.focus.Achievement or not data.focus.Achievement.Id then return end
    return data.focus.Achievement.Id, "achievement"
end


function strategies.wowhead.GetQuestFromFocus(data)
    if not data.focus.questID then return end
    return data.focus.questID, "quest"
end

function strategies.wowhead.GetFromMistsWatchTitleFocus(data)
    if not (IsMop() and data.focus.index and data.focus.type) then return end
    if data.focus.type == "QUEST" then
        local logIndex = GetQuestIndexForWatch(data.focus.index)
        local questID = select(8, GetQuestLogTitle(logIndex))
        if questID == 0 then return end
        return questID, "quest"
    elseif data.focus.type == "ACHIEVEMENT" then
        return data.focus.index, "achievement"
    end
end

function strategies.wowhead.GetQuestFromClassicLogTitleFocus(data)
    if not ((IsClassic() or IsBCC()) and CheckFrameName("QuestLogTitle%d+", data) and not data.focus.isHeader) then return end
    local questIndex = data.focus:GetID()
    local _, _, _, _, _, _, _, questID = GetQuestLogTitle(questIndex)
    if questID == 0 then return end
    return questID, "quest"
end

-- Since Questie 12.16.0 on Forever, a secure button sits over the hovered tracker line and takes the
-- mouse focus from it. The button is anchored to the line it covers.
local function GetQuestieTrackerLine(focus)
    if focus.GetName and focus:GetName() == "Questie_QuestLogButton" then
        local _, line = focus:GetPoint(1)
        return line
    end
    return focus
end

function strategies.wowhead.GetQuestFromQuestieTracker(data)
    if not (IsClassic() or IsBCC() or IsMop() or IsForever()) then return end
    local line = GetQuestieTrackerLine(data.focus)
    if not (line and type(line.Quest) == "table") then return end
    return line.Quest.Id, "quest"
end

function strategies.wowhead.GetQuestFromQuestieFrame(data)
    if not ((IsClassic() or IsBCC() or IsMop() or IsForever()) and CheckFrameName("QuestieFrame%d+", data)) then return end
    if type(data.focus.data) ~= "table" then return end
    if data.focus.data.QuestData then return data.focus.data.QuestData.Id, "quest" end
    if data.focus.data.npcData then return data.focus.data.npcData.id, "npc" end
end

function strategies.wowhead.GetRuneEnchantmentFromRuneFocus(data)
    if not (IsClassic() and CheckFrameName("EngravingFrameScrollFrameButton%d+", data)) then return end
    local abilityID = data.focus.skillLineAbilityID

    -- loop through all runes to find the one with the matching skillLineAbilityID
    for _, category in ipairs(C_Engraving.GetRuneCategories(true, true)) do
        for _, rune in ipairs(C_Engraving.GetRunesForCategory(category, true)) do

            -- return the first spell ID from the list, couldn't find a better way to convert the skillLineAbilityID
            -- to the rune
            if rune.skillLineAbilityID == abilityID and #rune.learnedAbilitySpellIDs > 0 then
                return rune.learnedAbilitySpellIDs[1], "spell"
            end
        end
    end
end

function strategies.wowhead.GetTrackerFromFocus(data)
    if not data.focus.GetParent then return end

    local parent = data.focus:GetParent()
    if not parent or not parent.parentModule then return end
    local name = parent.parentModule:GetName()

    if parent.poiQuestID then
        return parent.poiQuestID, "quest"
    end

    if name == "BonusObjectiveTracker" then
        return parent.id, "quest"
    end

    -- handled in GetTradingPostActivityFromTracker because i'm still not refactoring this right now
    if name == "MonthlyActivitiesObjectiveTracker" then
        return
    end

    if name == "ProfessionsRecipeTracker" then
        return parent.id, "spell"
    end

    if name == "AchievementObjectiveTracker" or
        -- support Kaliel's Tracker
        (data.focus.module and data.focus.module.friendlyName == "ACHIEVEMENT_TRACKER_MODULE") then
        return parent.id, "achievement"
    end
end


-- the quest list next to the world map
function strategies.wowhead.GetQuestFromRetailQuestLog(data)
    if not IsRetail() or not data.focus.info or not data.focus.info.questID then return end
    return data.focus.info.questID, "quest"
end


function strategies.wowhead.GetNpcFromTooltip(data)
    if not data.tooltip then return end
    local _, unit = data.tooltip:GetUnit()
    if IsSecret(unit) or not unit then return end
    local guid = UnitGUID(unit)
    if IsSecret(guid) or not guid then return end
    return select(6, strsplit("-", guid)), "npc"
end


-- any frame that carries a spellID, such as mounts in the mount journal
function strategies.wowhead.GetSpellFromFocus(data)
    if not data.focus.spellID then return end
    return data.focus.spellID, "spell"
end


function strategies.wowhead.GetLearntMountFromFocus(data)
    if not data.focus.mountID then return end
    return select(2, C_MountJournal.GetMountInfoByID(data.focus.mountID)), "spell"
end


function strategies.wowhead.GetBattlePetFromFocus(data)
    if not IsRetail() then return end

    if not (data and data.focus) then return end
    if not data.focus.petID then
        if not (data.focus.GetParent and type(data.focus.GetParent) == "function") then return end
        local parent = data.focus:GetParent()
        if not (parent and parent.petID) then return end
    end

    local petId = data.focus.petID or data.focus:GetParent().petID
    local id
    if type(petId) == "string" then
        id = select(11, C_PetJournal.GetPetInfoByPetID(petId))
    else
        id = select(4, C_PetJournal.GetPetInfoBySpeciesID(petId))
    end
    return id, "npc"
end


function strategies.wowhead.GetBattlePetFromFloatingTooltip(data)
    if not data.focus.speciesID then return end
    return select(4, C_PetJournal.GetPetInfoBySpeciesID(data.focus.speciesID)), "npc"
end


function strategies.wowhead.GetBattlePetFromAuctionHouse(data)
    local row = data.focus.GetRowData and data.focus:GetRowData()
    local itemKey = data.focus.itemKey or (row and row.itemKey)
    if not itemKey then return end
    return select(4, C_PetJournal.GetPetInfoBySpeciesID(itemKey.battlePetSpeciesID)), "npc"
end


function strategies.wowhead.GetItemFromAuctionHouseClassic(data)
    if not (IsClassic() or IsBCC() or IsMop()) then return end
    -- the row, or a part of it such as the item's icon
    local parent = data.focus.GetParent and data.focus:GetParent()
    local index = data.focus.itemIndex or (parent and parent.itemIndex)
    if not index then return end
    local link = GetAuctionItemLink("list", index)
    local id, linkType = GetFromLink(link)
    if linkType == "battlepet" then
        id = select(4, C_PetJournal.GetPetInfoBySpeciesID(id))
        linkType = "npc"
    end
    return id, linkType
end


function strategies.wowhead.GetToyCollectionItemFromFocus(data)
    if not data.focus.itemID then return end
    return data.focus.itemID, "item"
end


-- The wardrobe (Blizzard_Collections) loads when first opened, so WardrobeCollectionFrame can be missing.
-- Outside the wardrobe tooltipSourceIndex is nil, so these only act while a wardrobe tooltip is shown.
local function GetWardrobeTooltipSourceIndex()
    return WardrobeCollectionFrame and WardrobeCollectionFrame.tooltipSourceIndex
end


function strategies.wowhead.GetTransmogCollectionItemFromFocus(data)
    local selectedStyle = GetWardrobeTooltipSourceIndex()
    if not data.focus.visualInfo or not selectedStyle then return end
    local appearanceSources = CollectionWardrobeUtil.GetSortedAppearanceSources(data.focus.visualInfo.visualID)
    if not appearanceSources then return end

    -- the same index Blizzard's tooltip uses when cycling through the sources
    local source = appearanceSources[CollectionWardrobeUtil.GetValidIndexForNumSources(selectedStyle, #appearanceSources)]
    if not source then return end
    return source.itemID, "item"
end


function strategies.wowhead.GetTransmogSetItemFromFocus(data)
    local selectedStyle = GetWardrobeTooltipSourceIndex()
    if not data.focus.sourceID or not selectedStyle then return end
    local appearanceInfo = C_TransmogCollection.GetAppearanceInfoBySource(data.focus.sourceID)
    if not appearanceInfo then return end
    local selectedAppearance = appearanceInfo.appearanceID

    local appearanceSources = C_TransmogCollection.GetAppearanceSources(selectedAppearance)
    if not appearanceSources then return end
    CollectionWardrobeUtil.SortSources(appearanceSources, selectedAppearance, data.focus.sourceID)

    -- the same index Blizzard's tooltip uses when cycling through the sources
    local source = appearanceSources[CollectionWardrobeUtil.GetValidIndexForNumSources(selectedStyle, #appearanceSources)]
    if not source then return end
    return source.itemID, "item"
end


function strategies.wowhead.GetRecipeFromFocus(data)
    if not data.focus.tradeSkillInfo then return end
    return data.focus.tradeSkillInfo.recipeID, "spell"
end


function strategies.wowhead.GetRetailFactionFromFocus(data)
    if not IsRetail() or not data.focus or not data.focus.factionID then return end
    return data.focus.factionID, "faction"
end


function strategies.wowhead.GetClassicMistsFactionFromFocus(data)
    if IsRetail() or not data.focus.index or not data.focus.standingText then return end
    return select(14, GetFactionInfo(data.focus.index)), "faction"
end


function strategies.wowhead.GetRetailCurrencyInTabFromFocus(data)
    if not IsRetail() or not data.focus.elementData or not data.focus.elementData.currencyID then return end
    return data.focus.elementData.currencyID, "currency"
end


function strategies.wowhead.GetClassicMistsCurrencyInTabFromFocus(data)
    if IsRetail() then return end
    -- the row, or a part of it such as the currency's icon
    local row = data.focus
    if row.isUnused == nil then
        row = data.focus.GetParent and data.focus:GetParent()
        if not row or row.isUnused == nil then return end
    end
    if not row.index then return end
    local link = C_CurrencyInfo.GetCurrencyListLink(row.index)
    return GetFromLink(link)
end


function strategies.wowhead.GetCurrencyInVendorFromFocus(data)
    if not data.focus.itemLink then return end
    return GetFromLink(data.focus.itemLink)
end


function strategies.wowhead.GetCurrencyInVendorBottomFromFocus(data)
    if not data.focus.currencyID then return end
    return data.focus.currencyID, "currency"
end

function strategies.wowhead.GetConduitFromTree(data)
    if not data.focus.GetConduitID or data.focus:GetConduitID() == 0 then return end
    local conduitID = data.focus:GetConduitID()
    local conduitData = C_Soulbinds.GetConduitCollectionData(conduitID)
    if not conduitData then return end
    return conduitData.conduitItemID, "item"
end

function strategies.wowhead.GetConduitFromList(data)
    if not data.focus.conduitData then return end
    return data.focus.conduitData.conduitItemID, "item"
end


function strategies.wowheadAzEs.GetAzEsFromNeckList(data)
    if not data.focus.essenceID then return end
    return data.focus.essenceID
end


function strategies.wowheadAzEs.GetAzEsFromNeckSlot(data)
    if not data.focus.milestoneID then return end
    return C_AzeriteEssence.GetMilestoneEssence(data.focus.milestoneID)
end


function strategies.wowheadAzEs.GetAzEsHyperlinkFromTooltip(data)
    for _, tooltip in ipairs(GetActiveTooltipStates(data)) do
        if tooltip.hyperlink then
            local id, linkType = GetFromLink(tooltip.hyperlink)
            if id and not linkType then
                return id
            end
        end
    end
end

function strategies.wowheadTradingPostActivity.GetTradingPostActivity(data)
    if not IsRetail() or not (data.focus.activityName and data.focus.requirementsList) then return end
    return data.focus.id
end

function strategies.wowheadTradingPostActivity.GetTradingPostActivityFromTracker(data)
    if not data.focus.GetParent then return end

    local parent = data.focus:GetParent()
    if (parent and parent.parentModule and parent.parentModule:GetName() == "MonthlyActivitiesObjectiveTracker" and parent.id) then return parent.id end
end

-- Strategies are tried in this order and the first one that finds something wins. A plain pairs() over
-- the strategy tables would visit them in hash order, which shifts whenever one is added or renamed.
-- Strategies for a specific frame under the mouse come first, then what the tooltip shows, then frames
-- that merely carry a generic field such as itemID. NPCs from the tooltip come last, as a unit tooltip is
-- the one most likely to still be fading out from something else.
local strategyOrder = {
    wowhead = {
        -- specific frames
        "GetQuestFromQuestieTracker",
        "GetQuestFromQuestieFrame",
        "GetFromMistsWatchTitleFocus",
        "GetQuestFromClassicLogTitleFocus",
        "GetRuneEnchantmentFromRuneFocus",
        "GetTrackerFromFocus",
        "GetQuestFromRetailQuestLog",
        "GetAchievementFromFocus",
        "GetKrowisAchievementFromFocus",
        "GetAuraFromInstanceID",
        "GetLearntMountFromFocus",
        "GetBattlePetFromFocus",
        "GetBattlePetFromFloatingTooltip",
        "GetBattlePetFromAuctionHouse",
        "GetItemFromAuctionHouseClassic",
        "GetTransmogCollectionItemFromFocus",
        "GetTransmogSetItemFromFocus",
        "GetRecipeFromFocus",
        "GetRetailFactionFromFocus",
        "GetClassicMistsFactionFromFocus",
        "GetRetailCurrencyInTabFromFocus",
        "GetClassicMistsCurrencyInTabFromFocus",
        "GetCurrencyInVendorFromFocus",
        "GetCurrencyInVendorBottomFromFocus",
        "GetConduitFromTree",
        "GetConduitFromList",
        -- what the tooltip shows
        "GetHyperlinkFromTooltip",
        "GetItemFromTooltip",
        "GetAuraFromTooltip",
        "GetSpellFromTooltip",
        "GetFromTooltipData",
        -- frames with a generic field
        "GetQuestFromFocus",
        "GetSpellFromFocus",
        "GetToyCollectionItemFromFocus",
        -- units in the tooltip
        "GetNpcFromTooltip",
    },
    wowheadAzEs = {
        "GetAzEsFromNeckList",
        "GetAzEsFromNeckSlot",
        "GetAzEsHyperlinkFromTooltip",
    },
    wowheadTradingPostActivity = {
        "GetTradingPostActivity",
        "GetTradingPostActivityFromTracker",
    },
    armory = {
        "GetArmoryFromLfgLeader",
        "GetArmoryFromLfgApplicant",
        "GetArmoryFromTooltip",
    },
}

for group, names in pairs(strategyOrder) do
    orderedStrategies[group] = {}
    for _, name in ipairs(names) do
        table.insert(orderedStrategies[group], assert(strategies[group][name], "strategyOrder lists an unknown strategy: " .. name))
    end
    for name in pairs(strategies[group]) do
        assert(tContains(names, name), "strategy missing from strategyOrder: " .. name)
    end
end

-- Wowhead first, the Armory only when nothing on Wowhead matched
nameSpace.strategies = { GetWowheadUrl, GetWowheadAzEsUrl, GetWowheadTradingPostActivityUrl, GetArmoryUrl }
nameSpace.altStrategies = { GetRaiderIoUrl }


local function HookTooltip(tooltip)
    tooltipStates[tooltip] = {}
    hooksecurefunc(tooltip, "SetHyperlink", function(tooltip, hyperlink)
        if IsSecret(hyperlink) then return end
        tooltipStates[tooltip].hyperlink = hyperlink
    end)

    if IsRetail() and tooltip.SetRecipeReagentItem then
        hooksecurefunc(tooltip, "SetRecipeReagentItem", function(tooltip, recipeId, reagentIndex)
            if C_TradeSkillUI.GetRecipeReagentItemLink then
                tooltipStates[tooltip].hyperlink = C_TradeSkillUI.GetRecipeReagentItemLink(recipeId, reagentIndex)
            end
        end)
    end

    if tooltip.SetUnitAura then hooksecurefunc(tooltip, "SetUnitAura", function(tooltip, unit, index, filter)
        if IsRetail() then
            tooltipStates[tooltip].aura = GetAuraSpellId(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
        else
            tooltipStates[tooltip].aura = select(10, UnitAura(unit, index, filter))
        end
    end) end

    -- party and raid frames, nameplates and many unit frame addons show auras by their instance ID
    for _, method in ipairs({ "SetUnitAuraByAuraInstanceID", "SetUnitBuffByAuraInstanceID", "SetUnitDebuffByAuraInstanceID" }) do
        if tooltip[method] then hooksecurefunc(tooltip, method, function(tooltip, unit, auraInstanceID)
            tooltipStates[tooltip].aura = GetAuraSpellId(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, auraInstanceID)
        end) end
    end

    tooltip:HookScript("OnTooltipCleared", function(tooltip)
        tooltipStates[tooltip] = {}
    end)
end

local eventHookFrame = CreateFrame("Frame")
eventHookFrame:RegisterEvent("PLAYER_ENTERING_WORLD")

eventHookFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" then
        -- this event fires on every loading screen, but hooks stack, so only hook once
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        HookTooltip(GameTooltip)
        HookTooltip(ItemRefTooltip)
    end
end)
