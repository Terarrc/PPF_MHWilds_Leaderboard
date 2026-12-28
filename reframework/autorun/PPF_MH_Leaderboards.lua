-- Credits to Wesslen for the original mod. 
-- user page : https://www.nexusmods.com/profile/wesslen/mods?gameId=6993
-- mod used template: https://www.nexusmods.com/monsterhunterwilds/mods/1921?tab=description

local _ = _
local re = re
local sdk = sdk
local imgui = imgui
local table = table
local string = string
local tostring = tostring
local tonumber = tonumber
local type = type
local pairs = pairs
local next = next
local json = json
local math = math
local os = os

local tableInsert = table.insert
local tableConcat = table.concat
local stringFind = string.find
local stringMatch = string.match
local stringGMatch = string.gmatch
local stringGSub = string.gsub

local mathMin = math.min
local mathMax = math.max
local mathSqrt = math.sqrt
local mathCeil = math.ceil
local mathFloor = math.floor

local currentQuestInfo = nil
local hasRecordedCurrentQuest = false
local wasQuestTargetCaptured = false

local logFilename = "PPFLeaderboard-log.json"

local getGuiMessageFunc = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
local getGuiMessageGuidByNameFunc = sdk.find_type_definition("via.gui.message"):get_method("getGuidByName")
local getEnemyNameFunc3 = sdk.find_type_definition("app.EnemyDef"):get_method("Name(app.EnemyDef.ID, app.EnemyDef.ROLE_ID, app.EnemyDef.LEGENDARY_ID)")
local createQuestTitleMessageFunc = sdk.find_type_definition("app.MessageUtil"):get_method("createQuestTitleMessage(ace.cGUIMessageInfo)")

function makeEnumTables(enumTypeName)
	local typeDef = sdk.find_type_definition(enumTypeName)
	local nameToValue = {}
	local valueToName = {}
	for i, field in ipairs(typeDef:get_fields()) do
		if field:is_static() then
			local name = field:get_name()
			local value = field:get_data(nil)
			nameToValue[name] = value
			valueToName[value] = name
		end
	end
	return valueToName, nameToValue
end

local enemyIdToName, enemyNameToId = makeEnumTables("app.EnemyDef.ID")
local missionTypeIdToName, missionTypeNameToId = makeEnumTables("app.MissionTypeList.TYPE")
local enemyStateIdToName, enemyStateNameToId = makeEnumTables("app.cQuestDirector.EM_STATE")

local weaponTypesByIndex = {}
local weaponTypesByID = {}
local function initWeaponType(index_, id_, artianModel_, name_)
	local t = {
		index = index_, 
		id = id_,
		artianModel = artianModel_,
		dataMember = "_" .. name_,
		name = name_,
	}
	weaponTypesByIndex[index_] = t
	weaponTypesByID[id_] = t
end
initWeaponType(0,  "GS",  100003, "LongSword"	)
initWeaponType(1,  "SnS", 100003, "ShortSword"	)
initWeaponType(2,  "DB",  100004, "TwinSword"	)
initWeaponType(3,  "LS",  100003, "Tachi"		)
initWeaponType(4,  "Ha",  100002, "Hammer"		)
initWeaponType(5,  "HH",  100003, "Whistle"		)
initWeaponType(6,  "La",  100003, "Lance"		)
initWeaponType(7,  "GL",  100001, "GunLance"	)
initWeaponType(8,  "SA",  100003, "SlashAxe"	)
initWeaponType(9,  "CB",  100002, "ChargeAxe"	)
initWeaponType(10, "IG",  100003, "Rod"			)
initWeaponType(11, "Bow", 100003, "Bow"			)
initWeaponType(12, "HBG", 100001, "HeavyBowgun"	)
initWeaponType(13, "LBG", 100004, "LightBowgun"	)

local function resolveMsgTags(text)
	return stringGSub(text, "<REF ([%w_]+)>", function(match)
		local guid = getGuiMessageGuidByNameFunc(nil, match)
		local str = getGuiMessageFunc(nil, guid)
		return str ~= '' and str
	end)
end

local function resolveGuiMsg(msg, enemyNames)
	local text = createQuestTitleMessageFunc(nil, msg)
	if enemyNames then
		for id, name in pairs(enemyNames) do
			text = stringGSub(text, '<EMID ' .. id .. '[ A-Z]*>', name)
		end
	end
	text = resolveMsgTags(text)
	return text
end

local function getPlayerNameFromInfo(playerInfo)
	local playerContextHolder = playerInfo and playerInfo:get_Valid() and playerInfo:get_ContextHolder()
	local playerContext = playerContextHolder and playerContextHolder:get_Pl()
	local playerName = playerContext and playerContext:get_PlayerName()
	return playerName
end

local function getPlayerPrimaryWeaponFromInfo(playerInfo)
	local playerChar = playerInfo:get_Character()
	local playerWeapon = playerChar:get_Weapon()
	return playerWeapon
end

local function getPlayerSecondaryWeaponFromInfo(playerInfo)
	local playerChar = playerInfo:get_Character()
	local playerWeapon = playerChar:get_ReserveWeapon()
	return playerWeapon
end

local function getEnemyId4(e)
	if type(e) == 'table' then
		return e.difficulty .. '+' .. e.id .. 'R' .. e.role .. 'L' .. e.legendary
	else
		return e
	end
end

local function getEnemyComponents(e)
	if type(e) == 'string' then
		local dif, id, role, leg = stringMatch(e, "(%d+)%+(%d+)R(%d+)L(%d+)")
		return tonumber(dif), tonumber(id), tonumber(role), tonumber(leg)
	else
		return e.difficulty, e.id, e.role, e.legendary
	end
end

local enemyNameCache = {}
local function getEnemyName(e)
	local id4 = getEnemyId4(e)

	local name = enemyNameCache[id4]
	if name then return name end

	local dif, id, role, leg = getEnemyComponents(e)
	name = getGuiMessageFunc(nil, getEnemyNameFunc3(nil, id, role, leg))
	enemyNameCache[id4] = name
	return name
end

local PlayerManager = nil
local function getPlayerManager() -- Get PlayerManager
	if not PlayerManager then
		PlayerManager = sdk.get_managed_singleton("app.PlayerManager")
	end
	return PlayerManager
end

local MissionManager = nil
local function getMissionManager() -- Get MissionManager
	if not MissionManager then
		MissionManager = sdk.get_managed_singleton("app.MissionManager")
	end
	return MissionManager
end

local function getQuestDirector() -- Get QuestDirector from MissionManager
	local missionManager = getMissionManager()
	return missionManager and missionManager:get_QuestDirector()
end

local function collectQuestInfo(allowQuestless, questData) -- Collect every info on the current quest

    local quest = {} -- general variable where all the data is stored

	local director = getQuestDirector()
	if not director then return end

	questData = questData or director:get_QuestData()
	if not questData and not allowQuestless then return end

	local playerManager = getPlayerManager()

	if questData then
		local enemyIds = questData:getTargetEmId()
		local roleIds = questData:getTargetEmRoleId()
		local legendaryIds = questData:getTargetEmLegendaryId()
		local difficultyGrades = questData:getTargetEmDifficulityGrade()
		
		local enemyNames = {}
		if enemyIds then
			for i = 0, enemyIds:get_Count() - 1 do
				local emid = enemyIds:get_Item(i)
				local roleid = roleIds:get_Item(i)
				local legendaryid = legendaryIds:get_Item(i)
				local difficulty = difficultyGrades:get_Item(i)
	
				local id4 = difficulty .. '+' .. emid .. 'R' .. roleid .. 'L' .. legendaryid
				enemyNames[enemyIdToName[emid] .. "_target_" .. (i + 1)] = getEnemyName(id4)
			end
		end
        quest.monsters = enemyNames
        quest.id = questData:get_MissionId()
		quest.title = questData and resolveGuiMsg(questData:get_TitleText(), enemyNames)
        quest.level = questData:getQuestLv()
        quest.type = questData:get_MissionType() -- need to find out what types correspond to what
        quest.time = director:get_QuestElapsedTime()
        if wasQuestTargetCaptured then 
            quest.method = "Capture"
        else
            quest.method = "Slay"
        end
	end

	local players = nil
	local weapons = nil
	local numPlayers = playerManager and playerManager:get_InstancedPlayerNum() or 0
	for i = 0, numPlayers - 1 do
		local instancedPlayer = playerManager:getInstancedPlayer(i) -- getInstancedPlayer and getMasterPlayer both return app.cPlayerManageInfo
		local name = getPlayerNameFromInfo(instancedPlayer)
		players = players and (players .. "," .. name) or name
	
		-- weapon
		local primaryWeapon = getPlayerPrimaryWeaponFromInfo(instancedPlayer)
		local secondaryWeapon = getPlayerSecondaryWeaponFromInfo(instancedPlayer)

		local primaryType = primaryWeapon and tonumber(primaryWeapon._WpType)
		local secondaryType = secondaryWeapon and tonumber(secondaryWeapon._WpType)

		local primary = weaponTypesByIndex[primaryType]
		local secondary = weaponTypesByIndex[secondaryType]

		weapons = weapons and (weapons .. "," .. primary.id) or primary.id
		weapons = weapons and (weapons .. "," .. secondary.id) or secondary.id
	end
	quest.players = players
	quest.weapons = weapons

	return quest
end

local function startQuest(questData)
	hasRecordedCurrentQuest = false
	wasQuestTargetCaptured = false
	currentQuestInfo = nil
end

local function cancelQuest()
	if not currentQuestInfo then return end
	currentQuestInfo = nil
end

local function saveLog()
	local t = {}
	t.quest = currentQuestInfo
	json.dump_file(logFilename, t)
end

local function recordSuccessQuest()
	if hasRecordedCurrentQuest then return end

	local questInfo = collectQuestInfo()
	if not questInfo then return end
	if not questInfo.time or questInfo.time <= 1 then return end

	currentQuestInfo = questInfo
	hasRecordedCurrentQuest = true

    saveLog()
end

-- ######### --
-- # hooks # --
-- ######### --

-- Quest Success
sdk.hook(
	sdk.find_type_definition("app.cQuestSuccessFreePlayTime"):get_method("enter()"),
	function(args)
		recordSuccessQuest()
	end
)
sdk.hook(
	sdk.find_type_definition("app.cQuestSuccessShowingBefore"):get_method("enter()"),
	function(args)
		-- recordSuccessQuest() -- we send the Json on the other script there
	end
)

-- Quest cancels / failure
sdk.hook(
	sdk.find_type_definition("app.cQuestCancel"):get_method("enter()"),
	function(args)
		cancelQuest()
	end
)
sdk.hook(
	sdk.find_type_definition("app.cQuestDirector"):get_method("requestQuestCancel(System.Boolean, System.Boolean, System.Boolean, System.Boolean)"),
	function(args)
		cancelQuest()
	end
)
sdk.hook(
	sdk.find_type_definition("app.cQuestFailed"):get_method("enter()"),
	function(args)
		cancelQuest()
	end
)

-- quest start
sdk.hook(
	sdk.find_type_definition("app.cQuestPlaying"):get_method("enter()"),
	function(args)
		startQuest()
	end
)

-- Capture detection
sdk.hook(
	sdk.find_type_definition("app.cQuestDirector"):get_method("notifyEmStateChange(app.cQuestDirector.EM_STATE, app.cEnemyBrowser)"),
	function(args)
		local state = sdk.to_int64(args[3])

		if state == enemyStateNameToId.CAPTURE then
			local browser = sdk.to_managed_object(args[4])
			local targetAccessKey = browser:get_ThisTargetAccessKey()
			if targetAccessKey then
				local director = getQuestDirector()
				if director and director:isQuestTarget(targetAccessKey) then
					wasQuestTargetCaptured = true
				end
			end
		end
	end
)

