--Modified code from "Beam Regenerator Mod"

local M = {}

local regenTimer = 0
local regenTime = 15
local regenRate = 0.05
local regenProgress = 0
local repairErrorMargin = 0.0015
local regenActive = false
local regenBeamCache = {}
local regenBeamStates = {}

local partState = {}
local partBeamCount = {}
local repairCost = 1
local lastCost = 0
local totalCost = 0
local vehicleCost = 0

local function getPartOrigin(path)
    local segments = {}
    for segment in path:gmatch("[^/]+") do
        table.insert(segments, segment)
    end

    if #segments >= 2 then
        return segments[#segments - 1], segments[#segments]
    else
        return nil
    end
end

local function getBeamPartOrigin(beam, getEndNode)
  local partOrigin = nil
  if not getEndNode then
    partOrigin = getPartOrigin(v.data.nodes[beam.id1].partPath)
  else
    partOrigin = getPartOrigin(v.data.nodes[beam.id2].partPath)
  end
  return partOrigin or ""
end

local function validRegenPart(partName)
  local isValid = true
  local po = (partName or ""):lower()
  --if string.find(po, "driveshaft") or string.find(po,"coilover") or string.find(po,"suspension") or  string.find(po,"steering") or  string.find(po,"swaybar") or  string.find(po,"brake") or string.find(po,"spring") or string.find(po,"wheel") then isValid = false end
  if string.find(po, "driveshaft") or string.find(po,"coilover") or string.find(po,"_strut_") or string.find(po,"brake") or string.find(po,"spring") or string.find(po,"wheel") then isValid = false end
  return isValid
end

local function isSuspension(partName)
  local isValid = false
  local po = partName:lower()
  if string.find(po,"coilover") or string.find(po,"suspension") or  string.find(po,"steering") or  string.find(po,"swaybar") or string.find(po,"spring") then isValid = true end
  return isValid
end

local function regenerate(parts, cheats, pos, dist)
  if regenActive ~= false then
	regenActive = false
	return
  end
  regenBeamCache = {}

  if cheats == false then
    regenTime = 30--15
    regenRate = 0.025--0.05
    repairErrorMargin = 0.0035--0.0015
	repairCost = 1
  else
    regenTime = 15
    regenRate = 0.05
    repairErrorMargin = 0.0015
	repairCost = 0
  end

  regenTimer = 0
  
  --build the cache
  partBeamCount = {}
  partState = {}
  for k,beam in pairs(v.data.beams) do 
    local beamOrg, beamPart = getPartOrigin(beam.partPath)
    --do some checks
    --local isValid = validRegenPart(getBeamPartOrigin(beam,false)) and validRegenPart(getBeamPartOrigin(beam,true)) and (beam.beamType == "|NORMAL" or beam.beamType == "|BOUNDED")
    -- Got beamtypes from BeamNG.drive\lua\vehicle\jbeam, checking if beam is NORMAL or BOUNDED
	local org1, org2 = getBeamPartOrigin(beam,true), getBeamPartOrigin(beam,false)
    --local isValid = validRegenPart(org2) and validRegenPart(org1) and validRegenPart(getPartOrigin(beam.partPath)) and (beam.beamType == 0 or beam.beamType == 2)
    local isValid = validRegenPart(getPartOrigin(beam.partPath)) and (beam.beamType == 0 or beam.beamType == 2)
	if beam.beamPrecompressionTime ~= nil then isValid = false end
	
	local isFound = false
	for ka, va in pairs(parts) do
		--if org1 == va or org2 == va then
		if beamOrg == va then
			isFound = true
		end
	end

	if pos ~= nil then
		local bdist1, bdist2 = obj:getNodePosition(beam.id1)+obj:getPosition(), obj:getNodePosition(beam.id2)+obj:getPosition()
		if bdist1:distance(pos) > dist and bdist2:distance(pos) > dist then
			goto next
		end
		isFound = true
	end

	if beamOrg == nil or beamPart == nil then isValid = false end

	if type(beam.breakGroup) == "string" and string.find(beam.breakGroup, "hinge") then isValid = false end
	
    if not isFound or not isValid or obj:beamIsBroken(beam.cid) then goto next end --skip!

  --no idea, copied from old mod
    obj:setBeamSpringDamp(beam.cid, beam.beamSpring or -1, beam.beamDamp or -1, beam.springExpansion or -1, beam.dampExpansion or -1)
	
    --get beam length, check if this is a 'weird' beam?
    local currentLengthRatio = obj:getBeamLengthRefRatio(beam.cid)
    if currentLengthRatio < 0.001 then goto next end
    
    --check if this is a 0 length beam
    local currentLength = obj:getBeamLength(beam.cid)
    if currentLength < 0.001 then goto next end
    
    --add to cache
    table.insert(regenBeamCache, beam)

    local currentLengthRatio = obj:getBeamLengthRefRatio(beam.cid)
    local currentLength = obj:getBeamLength(beam.cid)
    local targetLength = (currentLength / currentLengthRatio)
	local repairRatio = (math.abs(targetLength - currentLength) / targetLength)
	partState[beamPart] = (partState[beamPart] or 0) + repairRatio
	partBeamCount[beamPart] = (partBeamCount[beamPart] or 0) + 1
	
    ::next::
  end
  
  for k, va in pairs(partState) do
    partState[k] = va / partBeamCount[k]
  end
  
  regenActive = true
  extensions.partrepair.save("regenerate.advsave.json")
  lastCost = 0
  totalCost = 0  
end

local lcost = 0
local function doRegen(dt)
    local timeScaledRate = (regenRate * bullettime.get()) * dt
    local numFull = 0
    local numTotal = 0
	
	local regPartCost = {}
    for k,beam in pairs(regenBeamCache) do
	  local _, beamOrg = getPartOrigin(beam.partPath)
      --is this beam already done?
      --if regenBeamStates[beam.cid] ~= nil and regenBeamStates[beam.cid] == true then 
        --numTotal = numTotal + 1 
        --numFull = numFull + 1
        --goto next 
      --end 
      
      --add one to the total calculations
      numTotal = numTotal + 1
	        
      --change length if we need to
      local currentLengthRatio = obj:getBeamLengthRefRatio(beam.cid)
      local currentLength = obj:getBeamLength(beam.cid)
      local targetLength = (currentLength / currentLengthRatio)
      local remainingLengthChange = math.abs(targetLength - currentLength)
      --local lengthScaledRate = math.min(timeScaledRate / targetLength, math.abs(1 - currentLengthRatio))
      local lengthScaledRate = math.min((math.min((regenTimer+5) / regenTime, 1)*timeScaledRate) / targetLength, math.abs(1 - currentLengthRatio))
	  
	  local repairRatio = remainingLengthChange / targetLength
	  regPartCost[beamOrg] = (regPartCost[beamOrg] or 0) + repairRatio

      --are we done repairing this beam?
      if remainingLengthChange < math.max(repairErrorMargin, 0) then--, repairErrorMargin * (regenTime / 30)) then
      --if repairRatio < repairErrorMargin then
        regenBeamStates[beam.cid] = true
        numFull = numFull + 1
        goto next
      end
      
      --repair this beam!
      if currentLength < targetLength then
        obj:setBeamLengthRefRatio(beam.cid,currentLengthRatio + lengthScaledRate)
      else
        obj:setBeamLengthRefRatio(beam.cid,currentLengthRatio - lengthScaledRate)
      end
      
      ::next::
    end
	
    regenProgress = numFull / numTotal
    if numFull == numTotal then 
      --M.sendState()
      regenActive = false 
      --material.reset()
    end
	
	totalCost = 0
	vehicleCost = 0
	for k, va in pairs(regPartCost) do
		regPartCost[k] = va / partBeamCount[k]
		if v.data.activePartsData[k] ~= nil then
			regPartCost[k] = (partState[k] - regPartCost[k]) * v.data.activePartsData[k].information.value * 3
			totalCost = math.max(totalCost + regPartCost[k], 0)
			vehicleCost = vehicleCost + v.data.activePartsData[k].information.value
		else
			print(k)
		end
	end
	
	if lcost ~= totalCost then
		guihooks.trigger("IPRregUpdate", {data=totalCost})
	end
	lcost = totalCost
end

local function updateGFX(dt)
	if regenActive == true then
		doRegen(dt)
		if regenTimer > regenTime then regenActive = false end
		regenTimer = regenTimer + dt
	elseif totalCost > 0 then
		if repairCost > 0 then
			local rounded = math.floor(totalCost*100)*0.01
			obj:queueGameEngineLua('if career_career.isActive() then career_modules_payment.pay({money={amount=' .. rounded .. '}}, {tags={"repair"},label="Repair Costs"}) end')
			obj:queueGameEngineLua('if career_career.isActive() then guihooks.trigger("toastrMsg", {type="success", title="$' .. rounded .. ' Repair", msg=""}) end')
			lastCost = totalCost
			totalCost = 0
		end
		obj:queueGameEngineLua('extensions.rally_rallyRepair.handleRepairCost('..totalCost..')')
		lastCost = totalCost
		totalCost = 0		
	end
end

local function undo()
  regenActive = false
  totalCost = 0
  extensions.partrepair.load("regenerate.advsave.json")
  if lastCost > 0 then
	local rounded = math.floor(lastCost*100)*0.01
	obj:queueGameEngineLua('if career_career.isActive() then career_modules_playerAttributes.addAttributes({money=' .. rounded .. '}, {tags={"repair"},label="Refunded Repair"}) end')
	obj:queueGameEngineLua('if career_career.isActive() then guihooks.trigger("toastrMsg", {type="success", title="$' .. rounded .. ' Refunded", msg=""}) end')
	lastCost = 0
  end
end

local function disableRegen()
	regenActive = false
end

local function onReset()
  regenActive = false
  regenTime = 0
  
  regenBeamStates = {}
  regenBeamCache = {}
end
M.onReset = onReset

M.disableRegen = disableRegen
M.updateGFX = updateGFX
M.regenerate = regenerate
M.undo = undo
return M