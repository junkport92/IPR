local M = {}


local function fixPartCondition(vehId, partPath)

end

local function onVehicleSwitched()
	guihooks.trigger('RepairVehicleChange')
end

local function enableCheats()
	guihooks.trigger("RepairCheatsEnabled")
end
local function disableCheats()
	guihooks.trigger("RepairCheatsDisabled")
end

M.onVehicleSwitched = onVehicleSwitched
M.enableCheats = enableCheats
M.disableCheats = disableCheats
M.fixPartCondition = fixPartCondition



local vehsPartsData = {}
local vehManager = extensions.core_vehicle_manager
local function getVehData(inVehID)
  local vehObj = inVehID and getObjectByID(inVehID) or getPlayerVehicle(0)
  if not vehObj then return end
  local vehID = vehObj:getID()

  local vehData = vehManager.getVehicleData(vehID)
  if not vehData then return end

  if not vehsPartsData[vehID] then
    local partsHighlighted = {}
    local partsHighlightedIdxs = {}
    local partNameToIdx = {}

    -- A local helper function to recurse through the 'children'.
    local function recGetPart(node, outPartsHighlighted, outPartsHighlightedIdxs, outPartNameToIdx)
      if node.partPath then
        outPartsHighlighted[node.partPath] = true
      end
      -- Recurse on any further children.
      if node.children then
        for _, childNode in pairs(node.children) do
          recGetPart(childNode, outPartsHighlighted, outPartsHighlightedIdxs, outPartNameToIdx)
        end
      end
    end

    recGetPart(vehData.config.partsTree or {}, partsHighlighted, partsHighlightedIdxs, partNameToIdx)
    local partsSorted = tableKeysSorted(partsHighlighted)

    for k, partName in ipairs(partsSorted) do
      partsHighlighted[partName] = true
      table.insert(partsHighlightedIdxs, k)
      partNameToIdx[partName] = k
    end

    vehsPartsData[vehID] = {
      vehName = vehObj:getJBeamFilename(),
      alpha = 1,
      partsSorted = partsSorted,
      partsHighlighted = partsHighlighted,
      partsHighlightedIdxs = partsHighlightedIdxs,
      partNameToIdx = partNameToIdx,
    }
  end

  return vehObj, vehData, vehID, vehsPartsData[vehID]
end

-- Actually sets transparency of meshes related to parts
local function setPartsMeshesAlpha(vehObj, vdata, partNames, alpha, notSelectedAlpha)
  vehObj:setMeshAlpha(notSelectedAlpha or 0, "", false)

  if vdata.flexbodies then
    for _, flexbody in pairs(vdata.flexbodies) do
      if flexbody.mesh and flexbody.mesh ~= "" and flexbody.meshLoaded then
        if partNames[flexbody.partPath] then
          if not vehObj:setMeshAlpha(alpha, flexbody.mesh, false) then
            log('W', 'mesh', 'flexbody unable to set mesh alpha: ' ..  dumps{'mesh: ', flexbody.mesh, 'alpha: ', alpha, 'existing alpha: ', vehObj:getMeshAlpha(flexbody.mesh)})
          else
            --print('flexbody set mesh alpha: ' .. flexbody.mesh .. ' to ' .. alpha)
          end
        else
          --log('W', '', 'part not highlighted: ' .. tostring(flexbody.partPath))
        end
      end
    end
  end
  if vdata.props then
    for _, prop in pairs(vdata.props) do
      if prop.mesh and prop.mesh ~= "" and prop.mesh ~= "SPOTLIGHT" and prop.mesh ~= "POINTLIGHT" then
        if partNames[prop.partPath] then
          if not vehObj:setMeshAlpha(alpha, prop.mesh, false) then
            log('W', 'mesh', 'prop unable to set mesh alpha: ' ..  dumps{'mesh: ', prop.mesh, 'alpha: ', alpha, 'existing alpha: ', vehObj:getMeshAlpha(prop.mesh)})
          else
            --print('prop set mesh alpha: ' .. prop.mesh .. ' to ' .. alpha)
          end
        else
          --log('W', '', 'part not highlighted: ' .. tostring(prop.partPath))
        end
      end
    end
  end
  vehObj:queueLuaCommand(string.format('bdebug.setPartsSelected(%s)', serialize(partNames)))
end

-- selecting refers to hovering over a part in the UI (only temporary)
-- If inVehID is nil, it uses player vehicle
local function selectParts(parts, inVehID)
  local vehObj, vehData, vehID, partsData = getVehData(inVehID)
  if not vehObj then return end
  local temp = {}
  for k, v in pairs(parts) do
	temp[v] = true
  end
  
  local clear = 0.2
  if #parts == 0 then clear = 1 end
  
  setPartsMeshesAlpha(vehObj, vehData.vdata, temp, partsData.alpha, clear)
end
M.selectParts = selectParts

local function onVehicleColorChanged(objID, index, paint)
	local ext = "extensions.partrepair."
	if career_career.isActive() then ext = "extensions.careerpartrepair." end
	local vehObj = getObjectByID(objID)
	vehObj:queueLuaCommand(ext .. 'setPaints(' .. serialize(paint) .. ', ' .. index .. ')')
end

M.onVehicleColorChanged = onVehicleColorChanged

return M