local M = {}

local partInventory = {}
local partsChanged = {}
local lastPartState = {}

local previewVehicle
local lastState
local lastCondition
local undoAvailable = false


local function getNodeFromSlotPath(tree, path)
  if not tree or not path then return nil end

  -- Handle empty path case
  if path == "/" then return tree end

  -- Split the path into segments
  local segments = {}
  for segment in string.gmatch(path, "[^/]+") do
    table.insert(segments, segment)
  end

  -- Navigate through the tree
  local currentNode = tree
  for _, segment in ipairs(segments) do
    if currentNode.children and currentNode.children[segment] then
      currentNode = currentNode.children[segment]
    else
      return nil -- Path not found
    end
  end

  return currentNode
end

local function getDisconnectedParts(initialRemovedNode, vehicle)
  local disconnectedParts = {}

  -- Helper function to recursively traverse the tree
  local function traverseTree(node)
    if not node then return end

    -- If this node has a part, add it to disconnectedParts
    if node.chosenPartName and node.chosenPartName ~= "" then
      for partId, inventoryPart in pairs(partInventory) do
        if inventoryPart.containingSlot == node.path and inventoryPart.location == vehicle.id then
          disconnectedParts[partId] = inventoryPart
          break
        end
      end
    end

    -- Recursively process all children
    if node.children then
      for _, childNode in pairs(node.children) do
        traverseTree(childNode)
      end
    end
  end

  -- Start traversal from the parent node
  traverseTree(initialRemovedNode)

  return disconnectedParts
end

local function removeDisconnectedParts(vehicle, removedPartId)
  local initialRemovedPart = career_modules_partInventory.getPart(vehicle.id, removedPartId)
  local initialRemovedNode = getNodeFromSlotPath(vehicle.config.partsTree, initialRemovedPart.containingSlot)

  local disconnectedParts = getDisconnectedParts(initialRemovedNode, vehicle)
  initialRemovedNode.chosenPartName = ""
  initialRemovedNode.children = {}
  for partId, part in pairs(disconnectedParts) do
    -- remove the part
    vehicle.partConditions[part.partPath] = nil
    partsChanged[partId] = part
  end
end


local function replaceVehicle(vehObj, checkUndo)
  local cActive = career_career.isActive() or false

  if cActive then
	vehObj:queueLuaCommand('extensions.careerpartrepair.save("' .. previewVehicle.vdata.vehicleDirectory .. 'removeTemp.repair.json' .. '")')
  elseif checkUndo == false then
	vehObj:queueLuaCommand('extensions.partrepair.save("' .. previewVehicle.vdata.vehicleDirectory .. 'removeTemp.repair.json' .. '")')
  end

   extensions.core_jobsystem.create(
	function (job)
	  job.sleep(0.1)

	  vehObj = vehObj or getPlayerVehicle(0)

	  local spawnOptions = {}
	  spawnOptions.config = previewVehicle.config
	  spawnOptions.keepOtherVehRotation = true
  
      core_vehicles.replaceVehicle(previewVehicle.config.model, spawnOptions, vehObj)
  
	  if cActive then
		core_vehicleBridge.executeAction(vehObj, 'initPartConditions', lastCondition, nil, nil, nil, career_modules_painting.getPrimerColor())		
		vehObj:queueLuaCommand('extensions.careerpartrepair.load("' .. previewVehicle.vdata.vehicleDirectory .. 'removeTemp.repair.json' .. '", false)')
		--queueCallbackInVehicle(vehicleObj, "career_modules_partInventory.initConditionsCallback", "partCondition.initConditions(" .. serialize(lastCondition) .. ")", career_modules_inventory.getInventoryIdFromVehicleId(vehObj:getID()))
		
		career_modules_partInventory.onPartShoppingTransactionComplete()
	  else
		--core_vehicleBridge.executeAction(vehObj, 'initPartConditions', lastState.partConditions)
		vehObj:queueLuaCommand('extensions.partrepair.load("' .. previewVehicle.vdata.vehicleDirectory .. 'removeTemp.repair.json' .. '", false)')
	  end  
      undoAvailable = true
    end
  )
end

local function updateInstalledParts(removedParts, vehID)
  local cActive = career_career.isActive() or false

  local vehObj = getObjectByID(vehID or 0) or getPlayerVehicle(0)
  local currentVehicleData = extensions.core_vehicle_manager.getVehicleData(vehObj:getID())
  previewVehicle = currentVehicleData
  lastState = deepcopy(previewVehicle)

  local careerVeh = 0
  local vehicle = {}
  if cActive then
    partInventory = career_modules_partInventory.getInventory()
  
	careerVeh = career_modules_inventory.getInventoryIdFromVehicleId(vehObj:getID())
	vehicle = career_modules_inventory.getVehicles()[careerVeh]
	lastCondition = vehicle.partConditions
  end
  
  for k, v in pairs(previewVehicle.vdata.activeParts) do
    for ka, containingSlot in pairs(removedParts) do
	  local lpath = string.sub(k, #k-#v-#containingSlot, #k-#v-1)
	  if lpath == containingSlot then
		removedParts[ka] = string.sub(k, 1, #k-#v)
		break
	  end
	end
  end

  if removedParts ~= nil then
    for _, containingSlot in pairs(removedParts) do
      local node = getNodeFromSlotPath(previewVehicle.config.partsTree, containingSlot)
      if node then
		node.chosenPartName = ""

		if cActive then
		  
		  local part = career_modules_partInventory.getPart(careerVeh, containingSlot)
		  if part ~= nil then
			partsChanged[containingSlot] = part
			removeDisconnectedParts(vehicle, containingSlot)
		  end
		end

        --extensions.hook("onPartsTreeConfigChanged", previewVehicle.config, true, node, vehID)
	  end
    end
  end
  
  lastPartState = deepcopy(partsChanged)
  if cActive then
    for k, v in pairs(partsChanged) do
	  v.location = 0
	  vehicle.changedSlots[v.containingSlot] = true
    end
  end
  partsChanged = {}

  --local additionalVehicleData = {spawnWithEngineRunning = true}
  --core_vehicle_manager.queueAdditionalVehicleData(additionalVehicleData, vehObj:getID())
  
  replaceVehicle(vehObj, false)
end

local function onVehicleSwitched()
	if undoAvailable == 2 then undoAvailable = false end
	if undoAvailable == true then undoAvailable = 2 end
end

local function undo(vehID)
  if undoAvailable == false then return end
  undoAvailable = false
  local cActive = career_career.isActive() or false
  
  local vehObj = getObjectByID(vehID or 0) or getPlayerVehicle(0)
  local currentVehicleData = extensions.core_vehicle_manager.getVehicleData(vehObj:getID())
  previewVehicle = lastState
  
  if lastState.config.model ~= currentVehicleData.config.model or lastState.config.partConfigFileName ~= currentVehicleData.config.partConfigFileName then return end

  if cActive then
	local careerVeh = career_modules_inventory.getInventoryIdFromVehicleId(vehObj:getID())
	local vehicle = career_modules_inventory.getVehicles()[careerVeh]
	partInventory = career_modules_partInventory.getInventory()
	local part

	for k, v in pairs(lastPartState) do
		part = career_modules_partInventory.getPart(0, v.containingSlot)
		if part ~= nil then
			part.location = v.location
			vehicle.changedSlots[v.containingSlot] = true
		end
	end
  end

  replaceVehicle(vehObj, true)
end

M.undo = undo
M.removeParts = updateInstalledParts
M.onVehicleSwitched = onVehicleSwitched

return M