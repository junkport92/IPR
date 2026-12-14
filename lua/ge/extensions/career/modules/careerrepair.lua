local M = {}

local cachedVehicles = {}
local shoppingCache = false
local lastObjId = {}

local lastSavePath = nil

function getSegment(path)
    local cleaned = path:gsub("[/\\]+$", "")
    return cleaned:match("([^/\\]+)$")
end

local function onCareerActive(active)
	if active then print("TESTING") end
end

local function cacheVehicles()
	local saveSlot, savePath = career_saveSystem.getCurrentProfile()
	for k, tid in pairs(career_modules_inventory.getVehicles()) do
		if tid and tid.owned then
			local vid = career_modules_inventory.getVehicleIdFromInventoryId(k)
			if vid ~= nil then
				print("Saving Vehicle Cache: " .. k)
				local vehObj = getObjectByID(vid)
				vehObj:queueLuaCommand('extensions.careerpartrepair.save("' ..savePath .. '/career/vehicles/damage/' .. k .. '.damage.cache.json")')
				vehObj:queueLuaCommand('extensions.careerpartrepair.save("' ..savePath .. '/career/vehicles/damage/' .. k .. '.damage.shopcache.json")')
				cachedVehicles[k] = true
			end
		end
	end
end

local function cacheShopVehicles(vid)
	local saveSlot, savePath = career_saveSystem.getCurrentProfile()
	for k, tid in pairs(career_modules_inventory.getVehicles()) do
		if tid and tid.owned then
			local vid = career_modules_inventory.getVehicleIdFromInventoryId(k)
			if vid ~= nil then
				print("Saving Vehicle Shop Cache: " .. k)
				local vehObj = getObjectByID(vid)
				vehObj:queueLuaCommand('extensions.careerpartrepair.save("' ..savePath .. '/career/vehicles/damage/' .. k .. '.damage.shopcache.json")')
				shoppingCache = true
			end
		end
	end
end

local function saveVehicles()
	local saveSlot, savePath = career_saveSystem.getCurrentProfile()
	for k, tid in pairs(career_modules_inventory.getVehicles()) do
		if tid and tid.owned then
			local vid = career_modules_inventory.getVehicleIdFromInventoryId(k)
			if vid ~= nil then
				print("Saving Loaded Vehicle: " .. k)
				local vehObj = getObjectByID(vid)
				vehObj:queueLuaCommand('extensions.careerpartrepair.save("' ..savePath .. '/career/vehicles/damage/' .. k .. '.damage.save.json")')
			else
				if cachedVehicles[k] == true then
					print("Saving Unloaded Vehicle Cache: " .. k)
					local data = jsonReadFile(lastSavePath .. '/career/vehicles/damage/' .. k .. '.damage.cache.json')
					jsonWriteFile(savePath .. '/career/vehicles/damage/' .. k .. '.damage.cache.json', data, true)
					jsonWriteFile(savePath .. '/career/vehicles/damage/' .. k .. '.damage.save.json', data, true)
				else
					print("Saving Unloaded Vehicle: " .. k)
					local data = jsonReadFile(lastSavePath .. '/career/vehicles/damage/' .. k .. '.damage.save.json') or {}
					jsonWriteFile(savePath .. '/career/vehicles/damage/' .. k .. '.damage.save.json', data, true)
				end
			end
		end
	end
end

local function loadVehiclesDamage()
	for k, va in pairs(career_modules_inventory.getVehicles()) do
		local vid = career_modules_inventory.getVehicleIdFromInventoryId(k)
		if vid then table.insert(lastObjId, vid) end
	end
end

local lastRemoved = nil
local function loadVehicleDamage(vid)
	local tid = career_modules_inventory.getInventoryIdFromVehicleId(vid)
	local temp = career_modules_inventory.getVehicle(tid)
	
	if tid == lastRemoved then
		lastRemoved = nil
		return
	end
	
	if temp and temp.owned then
		local saveSlot, savePath = career_saveSystem.getCurrentProfile()
		print("Updating Owned Vehicle: " .. tid)
		local vehObj = getObjectByID(vid)
		
		local saveType = "save"
		if cachedVehicles[tid] == true then saveType = "cache" print("Loaded Vehicle Cache") end
		--vehObj:queueLuaCommand('extensions.careerpartrepair.load("' ..savePath .. '/career/vehicles/damage/' .. tid .. '.damage.'.. saveType ..'.json")')

		extensions.core_jobsystem.create(
			function (job)
				local vehObj = getObjectByID(vid)
				vehObj:queueLuaCommand('extensions.careerpartrepair.load("' ..savePath .. '/career/vehicles/damage/' .. tid .. '.damage.'.. saveType ..'.json", false)')
				job.sleep(0.1)
			end
		)
	end
end

local function removeVehicleDamage(tid)
	local saveSlot, savePath = career_saveSystem.getCurrentProfile()
	jsonWriteFile(savePath .. '/career/vehicles/damage/' .. tid .. '.damage.cache.json', {}, true)
	cachedVehicles[tid] = true
	lastRemoved = tid
	print("Removed Vehicle Damage for: " .. tid)
end


local function onSaveCurrentProfile(savePath, vehiclesThumbnailUpdate)
	print("saveTest")
	
	local nsaveSlot, nsavePath = career_saveSystem.getCurrentProfile()
	lastSavePath = nsavePath
end

local function onSaveFinished()
	saveVehicles()
	cacheVehicles()
	shoppingCache = false
end

local function onInventoryPreRemoveVehicleObject(inventoryId, vehicleId)
	print("Vehicle Pre Remove Test")
end

local function onVehicleRemoved(inventoryId)
	print("Vehicle Post Remove Test")
	removeVehicleDamage(inventoryId)
end

local function onVehicleAdded(inventoryId)
	print("Vehicle Added Test")
	removeVehicleDamage(inventoryId)
end

local function onSpawnCCallback(objId)
	if career_career.isActive() then
		print("Vehicle Callback Test: " .. objId)
		table.insert(lastObjId, objId)
	end
end

local currentVehicle = nil
local function onUpdate(dtReal, dtSim, dtRaw)
	if career_career.isActive() then
		for k, vid in pairs(lastObjId) do
			if career_modules_partShopping.isShoppingSessionActive() then
				if vid == career_modules_inventory.getVehicleIdFromInventoryId(currentVehicle) then
					local saveSlot, savePath = career_saveSystem.getCurrentProfile()
					local tid = career_modules_inventory.getInventoryIdFromVehicleId(vid)
					local vehObj = getObjectByID(vid)
			
					local repairParts = ''
					local shopCart = career_modules_partShopping.getShoppingCart()
					local replaced = ''
					for k, va in pairs(shopCart.partsIn) do
						if va.partCondition and va.partCondition.odometer == 0 then
							if replaced ~= '' then replaced = replaced .. ", " end
							replaced = replaced .. '"' .. k .. '"'
							print("replacing " .. k)
						end
						if repairParts ~= '' then
							repairParts = repairParts .. ', '
						end
						local part = getSegment(k)
						if string.find(k, "suspension") then part = string.match(k:lower(), "[^/]*suspension[^/]*") end
						repairParts = repairParts .. '"' .. part .. '"'
					end
					vehObj:queueLuaCommand('extensions.careerpartrepair.loadParts("' ..savePath .. '/career/vehicles/damage/' .. tid .. '.damage.shopcache.json", {'.. repairParts ..'}, false, {'.. replaced ..'})')
				end
			else
				loadVehicleDamage(vid)
			end
	
			lastObjId[k] = nil
		end
	end
end

local function onExitVehicleInventory()
	print("Exit Vehicle Inventory Test Callback")
end

local function onComputerMenuOpened()
	print("Computer Menu Opened Callback")
	if shoppingCache == false then
		cacheVehicles()
	else
		shoppingCache = false
	end
end

local function onPartShoppingPartInstalled(part)

end

local function onPartShoppingStarted()
	--cacheShopVehicles()
	shoppingCache = true
	
    currentVehicle = career_modules_inventory.getCurrentVehicle()
    if not currentVehicle then
      currentVehicle = career_modules_inventory.getInventoryIdsInClosestGarage(true)
    end
	print(currentVehicle)
end

local function onPartShoppingTransactionComplete()
	print("Part Shopping Transaction Callback Test")
end

local function onRepairInGarage(tid)
	print("Insurance Claim Callback Test")
	removeVehicleDamage(tid)
end

local function onVehiclePaintingUiOpened()
	shoppingCache = true
end

local function onCareerTuningStarted()
	shoppingCache = true
end

local function onMissionStartWithFade()
	print("Mission Start Test Callback")
	cacheVehicles()
end

local function onAnyMissionChanged(state, mission, userSettings)
	print("Mission Changed Callback Test: " .. state)
	if state == "stopped" then loadVehiclesDamage() end
end

local function onMissionLoaded()
	print("Mission Loaded Callback Test")
end

local function partConditionsNeedRepair()
	return false
end
local function getBrokenPartsThreshold()
	return 0
end


local function saveDamageState(inventoryId, saveFile, removeVehicle)	
	if removeVehicle then
		local vehId = career_modules_inventory.getVehicleIdFromInventoryId(inventoryId)
		local object = be:getObjectByID(vehId)
		if object then object:delete() end
	end
end

local tempFunc = nil
local function onInit()
	tempFunc = career_modules_painting.apply
	local function apply()
		tempFunc()
		--print("applied paint")
		local inventoryId = career_modules_inventory.getInventoryIdsInClosestGarage(true)
		local vehicle = career_modules_inventory.getVehicles()[inventoryId]
		local vehObj = getObjectByID(career_modules_inventory.getVehicleIdFromInventoryId(inventoryId))
		--vehObj:queueLuaCommand("extensions.partCondition.setAllPartPaints(" .. serialize(vehicle.config.paints) .. ", 0)")

		extensions.core_jobsystem.create(
			function (job)
				job.sleep(1)
				local vehObj = getObjectByID(career_modules_inventory.getVehicleIdFromInventoryId(inventoryId))
				vehObj:queueLuaCommand("extensions.partCondition.setAllPartPaints(" .. serialize(vehicle.config.paints) .. ", 0)")
				--print("applied paint again")
			end
		)
	end
	career_modules_painting.apply = apply

	career_modules_valueCalculator.partConditionsNeedRepair = partConditionsNeedRepair
	career_modules_valueCalculator.getBrokenPartsThreshold = getBrokenPartsThreshold
	
	if career_modules_damageManager ~= nil then -- RLS Fix
		career_modules_damageManager.loadDamageState = nop
		career_modules_damageManager.saveDamageState = saveDamageState
	end
end
M.onInit = onInit

M.onMissionStartWithFade = onMissionStartWithFade
M.onAnyMissionChanged = onAnyMissionChanged
M.onMissionLoaded = onMissionLoaded



M.onCareerActive = onCareerActive
M.onSaveCurrentProfile = onSaveCurrentProfile
M.onInventoryPreRemoveVehicleObject = onInventoryPreRemoveVehicleObject
M.onVehicleRemoved = onVehicleRemoved
M.onVehicleAdded = onVehicleAdded
M.onUpdate = onUpdate
M.onExitVehicleInventory = onExitVehicleInventory
M.onComputerMenuOpened = onComputerMenuOpened

M.onSpawnCCallback = onSpawnCCallback
M.onSaveFinished = onSaveFinished

M.onPartShoppingPartInstalled = onPartShoppingPartInstalled
M.onPartShoppingStarted = onPartShoppingStarted
M.onPartShoppingTransactionComplete = onPartShoppingTransactionComplete

M.onRepairInGarage = onRepairInGarage
M.onVehiclePaintingUiOpened = onVehiclePaintingUiOpened
M.onCareerTuningStarted = onCareerTuningStarted

return M