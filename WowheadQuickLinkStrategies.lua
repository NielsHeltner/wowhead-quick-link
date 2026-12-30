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
-- Midnight: some values are secret (in combat, in instances), and testing or comparing one throws
local function IsSecret(value)
    return issecretvalue and issecretvalue(value)
end

local function CheckFrameName(name, data)
    if not name or not data.focus or not data.focus.GetName or not data.focus:GetName() then return false end
    return string.find(data.focus:GetName(), name)
end

-- Aura data can be secret in combat, so read it inside pcall and fail quietly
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
        if not IsSecret(id) and id and linkType then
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


-- Armory and Raider.IO realm slugs: lowercase, spaces as hyphens, apostrophes and hyphens dropped
-- ("Lightning's Blade" -> lightnings-blade). Unit names drop spaces ("Area52"), so for other realms word
-- breaks are guessed from capitals and digits, which turns Azjol-Nerub into azjol-nerub.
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


-- Bonus IDs pick the exact item version (item level, upgrade track, sockets...). Field 13 of the item
-- string is their count, and the IDs follow it: https://warcraft.wiki.gg/wiki/ItemLink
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


local linkTypes = {
    item = "item",
    spell = "spell",
    enchant = "spell",
    mount = "spell",
    quest = "quest",
    questie = "quest",
    achievement = "achievement",
    currency = "currency",
}


local function GetNpcFromGuid(guid)
    if IsSecret(guid) or type(guid) ~= "string" then return end
    local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)") or guid:match("^Vehicle%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if id then return id, "npc" end
end


local function GetFromAnyLink(link)
    if IsSecret(link) or type(link) ~= "string" then return end
    link = link:match("|H(.-)|h") or link
    local linkType, id = link:match("^(%a+):(%d+)")
    if linkType == "item" then
        return id .. GetItemVariant(link), "item"
    end
    if linkType == "battlepet" then
        return select(4, C_PetJournal.GetPetInfoBySpeciesID(tonumber(id))), "npc"
    end
    if linkTypes[linkType] then
        return id, linkTypes[linkType]
    end
    local recipeID = link:match("^trade:[^:]+:(%d+)")
    if recipeID then return recipeID, "spell" end
    local guid = link:match("^unit:([^:|]+)")
    if guid then return GetNpcFromGuid(guid) end
end


local function GetFromLink(link)
    if not link then return end
    local _, _, linkType, id = link:find("%|?H?(%a+):(%d+)")
    if linkType == "azessence" then return id end
    if linkType == "questie" then return id, "quest" end
    if linkType == "item" then
        id = id .. GetItemVariant(link)
    end
    return id, linkType
end


-- ItemRefTooltip (a clicked chat link) stays open, so it only counts under the mouse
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


local hoveredChatLink, hoveredChatFrame
if EventRegistry and EventRegistry.RegisterCallback then
    local owner = {}
    EventRegistry:RegisterCallback("ChatFrame.OnHyperlinkEnter", function(_, chatFrame, link)
        hoveredChatLink, hoveredChatFrame = link, chatFrame
    end, owner)
    EventRegistry:RegisterCallback("ChatFrame.OnHyperlinkLeave", function()
        hoveredChatLink, hoveredChatFrame = nil, nil
    end, owner)
end


function strategies.wowhead.GetHyperlinkFromChat()
    if not hoveredChatFrame or not hoveredChatFrame:IsMouseOver() then return end
    return GetFromAnyLink(hoveredChatLink)
end


function strategies.wowhead.GetHyperlinkFromTooltip(data)
    for _, tooltip in ipairs(GetActiveTooltipStates(data)) do
        if tooltip.hyperlink then
            return GetFromAnyLink(tooltip.hyperlink)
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


-- On retail and MoP Classic a tooltip's data says what it shows, which covers any frame, other addons'
-- too. Items are left to GetItemFromTooltip (it keeps bonus IDs), units to the NPC and Armory strategies.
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
    if data.focus.data.objectData then return data.focus.data.objectData.id, "object" end
end

function strategies.wowhead.GetRuneEnchantmentFromRuneFocus(data)
    if not (IsClassic() and CheckFrameName("EngravingFrameScrollFrameButton%d+", data)) then return end
    local abilityID = data.focus.skillLineAbilityID
    -- no direct lookup from skillLineAbilityID to the rune's spell, so search all runes
    for _, category in ipairs(C_Engraving.GetRuneCategories(true, true)) do
        for _, rune in ipairs(C_Engraving.GetRunesForCategory(category, true)) do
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

    -- left to GetTradingPostActivityFromTracker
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
    local _, unit, tooltipGuid = data.tooltip:GetUnit()
    if IsSecret(unit) then return end
    if not unit then return GetNpcFromGuid(tooltipGuid) end
    local guid = UnitGUID(unit)
    if IsSecret(guid) or not guid then return end
    return select(6, strsplit("-", guid)), "npc"
end


local function GetTooltipTitle(tooltip)
    local line = tooltip.TextLeft1 or (tooltip.GetName and tooltip:GetName() and _G[tooltip:GetName() .. "TextLeft1"])
    local title = line and line:GetText()
    if IsSecret(title) or type(title) ~= "string" then return end
    title = title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    title = title:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|n.*", ""):gsub("\n.*", "")
    title = title:gsub("^%s+", ""):gsub("%s+$", "")
    if title ~= "" then return title end
end


local titleTooltipTypes = {}
for _, typeName in ipairs({ "Macro", "PetAction", "Flyout", "Totem" }) do
    local dataType = Enum and Enum.TooltipDataType and Enum.TooltipDataType[typeName]
    if dataType then titleTooltipTypes[dataType] = true end
end


function strategies.wowhead.GetSpellOrItemFromTooltipTitle(data)
    if not data.tooltip or not data.tooltip.GetTooltipData then return end
    local tooltipData = data.tooltip:GetTooltipData()
    if not tooltipData or IsSecret(tooltipData.type) or not titleTooltipTypes[tooltipData.type] then return end
    local title = GetTooltipTitle(data.tooltip)
    if not title then return end
    local spell = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(title)
    if spell and spell.spellID then return spell.spellID, "spell" end
    local itemID = C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(title)
    if itemID then return itemID, "item" end
end


local idFields = {
    { "quest", "questID", "questId" },
    { "item", "itemID", "itemId" },
    { "spell", "recipeID", "recipeId", "spellID", "spellId" },
    { "npc", "npcID", "npcId", "creatureID", "creatureId" },
    { "object", "objectID", "objectId" },
    { "achievement", "achievementID", "achievementId" },
    { "currency", "currencyID", "currencyId" },
    { "faction", "factionID", "factionId" },
}
local linkFields = { "link", "itemLink", "hyperlink", "spellLink", "questLink" }
local nestedFields = { "info", "data", "recipeInfo", "elementData" }


local function GetFromFields(source, depth)
    if IsSecret(source) or type(source) ~= "table" then return end
    for _, field in ipairs(linkFields) do
        local id, linkType = GetFromAnyLink(source[field])
        if id then return id, linkType end
    end
    for _, fields in ipairs(idFields) do
        for i = 2, #fields do
            local value = source[fields[i]]
            if not IsSecret(value) then
                local id = (type(value) == "number" or type(value) == "string") and tonumber(value)
                if id and id > 0 then return id, fields[1] end
            end
        end
    end
    if depth == 0 then return end
    for _, field in ipairs(nestedFields) do
        local id, linkType = GetFromFields(source[field], depth - 1)
        if id then return id, linkType end
    end
end


local function GetElementData(frame)
    if not frame or type(frame.GetElementData) ~= "function" then return end
    return frame:GetElementData()
end


local function GetFromFrameFields(frame)
    local ok, id, linkType = pcall(function()
        local id, linkType = GetFromFields(frame, 2)
        if id then return id, linkType end
        return GetFromFields(GetElementData(frame), 2)
    end)
    if ok and id then return id, linkType end
end


local function GetFocusParent(data)
    local parent = data.focus.GetParent and data.focus:GetParent()
    if not parent or parent == UIParent or parent == WorldFrame or parent:IsForbidden() then return end
    return parent
end


function strategies.wowhead.GetFromFocusFields(data)
    return GetFromFrameFields(data.focus)
end


function strategies.wowhead.GetFromParentFields(data)
    local parent = GetFocusParent(data)
    if not parent then return end
    return GetFromFrameFields(parent)
end


function strategies.wowhead.GetQuestFromBtWQuests(data)
    local item = data.focus.item
    if type(item) ~= "table" or type(item.GetType) ~= "function" or type(item.GetID) ~= "function" then return end
    local ok, itemType, id = pcall(function() return item:GetType(), item:GetID() end)
    if not ok or type(id) ~= "number" then return end
    if itemType == "quest" or itemType == "npc" or itemType == "object" then return id, itemType end
end


local function IsPlayerTooltip(tooltip)
    if not tooltip.GetUnit then return false end
    local _, unit, guid = tooltip:GetUnit()
    if IsSecret(unit) or IsSecret(guid) then return true end
    if type(guid) == "string" then return guid:find("^Player%-") ~= nil end
    if not unit then return false end
    local isPlayer = UnitIsPlayer(unit)
    return IsSecret(isPlayer) or isPlayer
end


local function GetSearchTitle(data)
    if data.tooltip then
        if IsPlayerTooltip(data.tooltip) then return end
        local title = GetTooltipTitle(data.tooltip)
        if title then return title end
    end
    if type(data.focus.tooltipTitle) == "string" and not IsSecret(data.focus.tooltipTitle) then
        return data.focus.tooltipTitle
    end
    local ok, elementData = pcall(GetElementData, data.focus)
    if ok and type(elementData) == "table" and elementData.bossID and type(elementData.name) == "string" then
        return elementData.name
    end
end


local function GetWowheadSearchUrl(dataSources)
    local title = GetSearchTitle(dataSources)
    if not title or title == "" then return end
    local query = title:gsub("[^%w%-_%.~ ]", function(char)
        return string.format("%%%02X", char:byte())
    end):gsub(" +", "+")
    return "Wowhead Search",
        string.format(nameSpace.baseWowheadUrl, WowheadQuickLinkCfg.prefix, "search?q", query, WowheadQuickLinkCfg.suffix)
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
    local petId = data.focus.petID
    if not petId and data.focus.GetParent then
        local parent = data.focus:GetParent()
        petId = parent and parent.petID
    end
    if not petId then return end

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
-- tooltipSourceIndex is only set while a wardrobe tooltip shows.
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
    if not IsRetail() or not data.focus.factionID then return end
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

-- First match wins; pairs() order isn't stable. Tooltip units go last, as a unit tooltip is the
-- likeliest to be fading from something else.
local strategyOrder = {
    wowhead = {
        "GetHyperlinkFromChat",
        -- specific frames
        "GetQuestFromQuestieTracker",
        "GetQuestFromQuestieFrame",
        "GetQuestFromBtWQuests",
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
        "GetSpellOrItemFromTooltipTitle",
        -- frames with a generic field
        "GetQuestFromFocus",
        "GetSpellFromFocus",
        "GetToyCollectionItemFromFocus",
        "GetFromFocusFields",
        -- units in the tooltip
        "GetNpcFromTooltip",
        "GetFromParentFields",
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
        -- assert also returns the message, which table.insert would take as a position
        local strategy = assert(strategies[group][name], "strategyOrder lists an unknown strategy: " .. name)
        table.insert(orderedStrategies[group], strategy)
    end
    for name in pairs(strategies[group]) do
        assert(tContains(names, name), "strategy missing from strategyOrder: " .. name)
    end
end

-- Wowhead first, the Armory only when nothing on Wowhead matched
nameSpace.strategies = { GetWowheadUrl, GetWowheadAzEsUrl, GetWowheadTradingPostActivityUrl, GetArmoryUrl, GetWowheadSearchUrl }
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
