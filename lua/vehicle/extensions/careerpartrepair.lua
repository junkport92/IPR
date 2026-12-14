local M = {}

M.autosave = false
local saveFormat = "partGroup" -- Generic save format name for validation

local taskArgs = {} -- Queued arguements for next task

local brokenBeams = {} -- Queued beams to be broken
local deformedBeams = {} -- Queued beams to be deformed

local partPrecomp = nil -- cache for precompression modification

-- Helper Functions

local function fixPartCondition(pinfo, partname)	
    if pinfo.integrityValue then
      if pinfo.integrityValue == 0 then
        -- reset the paint
        if pinfo.visualState then
          if pinfo.visualState.paint and pinfo.visualState.paint.originalPaints then
            if false then--data.paintRepair then
              pinfo.visualState = {paint = {originalPaints = pinfo.visualState.paint.originalPaints}}
            else
              local numberOfPaints = tableSize(pinfo.visualState.paint.originalPaints)
              pinfo.visualState = {paint = {originalPaints = {}}}
            end
            pinfo.visualState.paint.odometer = 0
          else
            -- if we dont have a replacement paint, just set visualState to nil
            pinfo.visualState = nil
            pinfo.visualValue = 1
          end
        end
      end

	  if partname == "n2o_bottle" then pinfo.integrityState = nil end
      if pinfo.integrityState and pinfo.integrityState.energyStorage then
        -- keep the fuel level
        for _, tankData in pairs(pinfo.integrityState.energyStorage) do
          for attributeName, value in pairs(tankData) do
            if attributeName ~= "storedEnergy" then
              tankData[attributeName] = nil
            end
          end
        end
      else
        pinfo.integrityState = nil
      end
      pinfo.integrityValue = 1
    end
end

local partOrg, lastPart = nil, nil
local function getPartOrigin(path)
	local second = nil
    for segment in path:gmatch("[^/]+") do
		second = partOrg
		partOrg = lastPart
		lastPart = segment
    end
	return partOrg, second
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

local function equalVec(v1, v2)
	local tx = v1.x - v2.x
	local ty = v1.y - v2.y
	local tz = v1.z - v2.z
	if math.abs(tx + ty + tz) < 0.000000001 then return true else return false end
end

-----------------------------------------------------------------------------------

local function save(filename)
  -- Set default filename if left blank
  if filename == nil then
	local pconfig = v.config.partConfigFilename
	pconfig = pconfig:gsub("%.pc$", "")
	filename = pconfig .. ".advsave.json"
  end

  local save = {}
  save.format = saveFormat
  save.model = v.data.model
  save.vars = v.userVars
  save.vehicleDirectory = v.data.vehicleDirectory
  save.nodeCount = tableSizeC(v.data.nodes)
  save.beamCount = tableSizeC(v.data.beams)
  save.hydros = {}
  
  --save.energyStorage = energyStorage.onSerialize() -- Disabled in Career Mode
  
  --partCondition.ensureConditionsInit() -- Disabled in Career Mode
  save.partConditions = serialize(partCondition.getConditions())

  save.position = {}
  save.position.vpos = obj:getPosition()
  save.position.dir = vec3(obj:getDirectionVector()):normalized()
  save.position.up = vec3(obj:getDirectionVectorUp()):normalized()
  save.position.rot = quatFromDir(-save.position.dir, save.position.up)
  
  for k, h in pairs(hydros.hydros) do
	local temp = {}
	temp.state = h.state
	temp.partPath = h.partPath
	save.hydros[k] = temp
  end

  save.parts = {}

  -- Serialize nodes
  local partCount = {}
  for _, node in pairs(v.data.nodes) do
    local partOrigin = getPartOrigin(node.partPath)
	save.parts[node.partPath] = save.parts[node.partPath] or {}
	local partSave = save.parts[node.partPath]
	partSave.nodes = partSave.nodes or {}
  
    local d = {obj:getNodePosition(node.cid):toTable()}
	table.insert(d, obj:getOriginalNodePositionRelative(node.cid):toTable())
    if math.abs(obj:getOriginalNodeMass(node.cid) - obj:getNodeMass(node.cid)) > 0.1 then
      table.insert(d, obj:getNodeMass(node.cid))
    end
	
	if node.name == nil then -- If node is unnamed then use a temporary name based on node count (mostly accurate, only seems to trigger on tires)
		partCount[partOrigin] = partCount[partOrigin] or 1000
		partSave.nodes[partOrigin .. partCount[partOrigin]] = d
		partCount[partOrigin] = partCount[partOrigin] + 1
	else
		partSave.nodes[node.name] = d
	end
  end

  -- Serialize beams
  for _, beam in pairs(v.data.beams) do
	local partOrigin = getPartOrigin(beam.partPath)
	save.parts[beam.partPath] = save.parts[beam.partPath] or {}
	local partSave = save.parts[beam.partPath]
    partSave.beams = partSave.beams or {}
  
    local d = {
      obj:getBeamRestLength(beam.cid),
      obj:beamIsBroken(beam.cid),
      obj:getBeamDeformation(beam.cid),
	  obj:getBeamLength(beam.cid)
    }
	if v.data.nodes[beam.id1].name ~= nil and v.data.nodes[beam.id2].name ~= nil then
		local bid = v.data.nodes[beam.id1].name..","..v.data.nodes[beam.id2].name .. "," .. beam.beamType .. "," .. beam.beamPrecompression .. "," .. obj:getBeamRefLength(beam.cid)
		
		partSave.beams[bid] = d

	end
  end
  if filename ~= false then
	jsonWriteFile(filename, save, true)
  else
	return save
  end
end


local function loadSecondStage(save, parts, dtype, aggressive)
  brokenBeams = {}
  deformedBeams = {}

  save.partConditions = deserialize(save.partConditions)
  if not save.partConditions then save.partConditions = nil end

  for ka, va in pairs(save.partConditions) do
	local found = false
	for kb, vb in pairs(v.data.activeParts) do
		if ka == kb then found = true end
	end
	if not found then save.partConditions[ka] = nil end
  end

  -- Disabled for Career Mode
  --for k, f in pairs(save.energyStorage or {}) do
  --  if energyStorage.getStorage(k) ~= nil and energyStorage.getStorage(k).setRemainingVolume ~= nil then energyStorage.getStorage(k):setRemainingVolume(f.remainingVolume) end
  --end
  if save.model ~= v.data.model then return end -- Invalid save prevention
  
  for k, h in pairs(save.hydros or {}) do
	local found = false
	if type(h) == "table" then
		local partOrigin = getPartOrigin(h.partPath)
		for _, par in pairs(parts) do
			if partOrigin == par then
				found = true
			end
			if dtype == "deep" then -- "Deep" option repairs all child parts
				if string.find(h.partPath:lower(), par:lower()) then found = true end
			end
		end
		if not found then -- Reset hydros when a part is repaired
			if hydros.hydros[k] ~= nil then hydros.hydros[k].state = h.state end
		end
	end
  end

  -- Set suspension for repair if any child parts are selected (wheels, halfshafts...)
  local spart = false
  for ka, va in pairs(v.data.activeParts) do
	for _, par in pairs(parts) do
		local porg = getPartOrigin(ka)
		if porg == par and string.find(ka, "suspension") and (not string.find(ka, "shaft")) then spart = string.match(ka:lower(), "[^/]*suspension[^/]*") end
	end
  end

  local fixNodes = {} -- Cache for nodes connected to beams for the "Aggressive Fix" option to fix
  
  -- Apply beam deformation
  for k, vb in pairs(v.data.beams) do
	local partOrigin = getPartOrigin(vb.partPath)
	local damageBeam = true -- Flag for if a beam is to be deformed/broken on load
	
	local connectingBeam = getBeamPartOrigin(vb, false) ~= getBeamPartOrigin(vb, true)
	
	-- Search for matching parts
    local found = false
	local ffix = false -- Flag for Career part condition fix
	for _, par in pairs(parts) do
	  local beamOrg = getBeamPartOrigin(vb, false) == par or getBeamPartOrigin(vb, true) == par
	  if beamOrg or partOrigin == par then
	    found = true
		ffix = true
	  end
	  if vb.breakGroup ~= nil and type(vb.breakGroup) == "string" and string.find(par:lower(), vb.breakGroup:lower()) then
		ffix = true
		found = true
	  end
	  if dtype == "deep" then
		if string.find(vb.partPath:lower(), par:lower()) then found = true end
	  end
	  if spart and string.find(vb.partPath:lower(), spart:lower()) then  -- Repair entire suspension if any subpart is selected
		found = true
		if taskArgs.beamFix then found = false end -- Disables Attach Mode for suspension parts
	  end
	end
	if found then damageBeam = false end
	
	
	if (not found) or taskArgs.beamFix then -- Apply deformation if part is not selected for repair, or if the "Attach" mode is active
	  local cid = "null"
	  if v.data.nodes[vb.id1].name ~= nil and v.data.nodes[vb.id2].name ~= nil then
	    cid = v.data.nodes[vb.id1].name..","..v.data.nodes[vb.id2].name .. "," .. vb.beamType .. "," .. vb.beamPrecompression .. "," .. obj:getBeamRefLength(vb.cid) -- Alternative CID method using beam data for identification (only ~99% accurate)

	    local beam = false
		local temp = save.parts[vb.partPath]
		if temp ~= nil then beam = temp.beams[cid] end
	    if beam then
		  local vbLength = obj:getBeamRestLength(vb.cid)
          if true then
			local diff = math.abs(obj:getBeamLength(vb.cid) - (beam[4] or 0))
			if diff > 0.5 then damageBeam = true end -- If beam length difference in "Attach" mode is too large then break the beam anyways
			
			if damageBeam or (not connectingBeam) then
				obj:setBeamLength(vb.cid, beam[1]) -- Beam is damage and only retains rest length
			elseif beam[4] ~= nil then
				obj:setBeamLength(vb.cid, beam[4]) -- Beam is "Attached" and inherits previous length
			end
            if beam[2] == true and damageBeam then
              obj:breakBeam(vb.cid) -- C++ call to mark the beam as broken immediately as otherwise "phantom" forces are introduced
			  brokenBeams[vb.cid] = true -- Marks the beam to be broken in lua on next frame (prevents issues with broken materials)
            end
            if (beam[3] > 0 or beam[2]) and damageBeam then
			  local temp = beam[1]-vbLength
			  if math.abs(temp) > 0.000000001 and ((not connectingBeam) or diff > 0.5) then -- Only apply deformation on non connecting beams, this helps parts not immediately break when repaired but may also cause issues in the future
				deformedBeams[vb.cid] = beam[3] -- Marks the beam to call the deform trigger on next frame (prevents issues with damage tracker)
			  end
            end
	      end
        end
 	  end
	  if vb.beamPrecompressionTime ~= nil then
		vb.beamPrecompressionTime = 0.00001 -- Forces beamPrecompression to be applied instantly on loaded beams (prevents issues with suspension breaking)
	  end
	elseif vb.beamType ~= 7 then
		if type(vb.beamPrecompressionTime) == "number" and vb.beamPrecompressionTime > 0 and partPrecomp[vb.cid] ~= nil then
			vb.beamPrecompressionTime = partPrecomp[vb.cid].beamPrecompressionTime -- Resets beamPrecompression values if beam is repaired
		end
		
		-- Cache nodes for "Aggressive Fix" option
		fixNodes[vb.id1] = true
		fixNodes[vb.id2] = true
		
		--if ffix then -- Career part condition repair
		--	if save.partConditions ~= nil and taskArgs.fixCondition == nil then
		--		--print("repaired " .. vb.partPath)
		--		fixPartCondition(save.partConditions[vb.partPath], partOrigin)
		--	end
		--end
	end
  end

  -- Apply node deformation
  local count = {}
  for k, node in pairs(v.data.nodes) do
    local partOrigin = getPartOrigin(node.partPath) or "nil"
	local pf = false
	local pfix = false
	
	-- Search for matching parts
    for _, par in pairs(parts) do
	  if partOrigin == par then pf = true end
	  if dtype == "deep" then
		if string.find(node.partPath:lower(), par:lower()) then pfix = true end
      end
	  if aggressive and fixNodes[node.cid] then pfix = true end
	  if spart and string.find(node.partPath:lower(), spart:lower()) then -- Repair entire suspension if any subpart is selected
		pfix = true
		if taskArgs.beamFix then pfix = false end -- Disables Attach Mode for suspension parts
	end
    end

    if (not (pf or pfix)) or taskArgs.beamFix then -- Apply node deformation if part is not selected for repair, or if the "Attach" mode is active
      count[partOrigin] = count[partOrigin] or 1000
  	  local found = false
      local ka = node.name
	  if save.parts[node.partPath] ~= nil then
	    local va = save.parts[node.partPath].nodes[node.name] -- Default part node
	    local vb = save.parts[node.partPath].nodes[partOrigin .. count[partOrigin]] -- Fallback part node (unnamed node)
	    if va or vb then
	      if va and equalVec(vec3(va[2]), obj:getOriginalNodePositionRelative(node.cid)) then
            obj:setNodePosition(node.cid, vec3(va[1]))
            if #va > 2 then
              obj:setNodeMass(node.cid, va[3])
            end
	      elseif vb and equalVec(vec3(vb[2]), obj:getOriginalNodePositionRelative(node.cid)) then
            obj:setNodePosition(node.cid, vec3(vb[1]))
            if #vb > 2 then
              obj:setNodeMass(node.cid, vb[3])
            end
	        found = true
	      end
        end
        if found then count[partOrigin] = count[partOrigin] + 1 end
	  end
	--elseif pf then
	--	if save.partConditions ~= nil and taskArgs.fixCondition == nil then -- Career part condition repair
	--		--print("repaired " .. node.partPath)
	--		fixPartCondition(save.partConditions[node.partPath], partOrigin)
	--	end
	end
  end

  for ka, va in pairs(v.data.activeParts) do
	local found = false
    for kb, vb in pairs(parts) do
	  if va == vb then found = true end
	end
	if found and save.partConditions ~= nil and taskArgs.fixCondition == nil and not taskArgs.beamFix then fixPartCondition(save.partConditions[ka], partOrigin) end
  end

  obj:commitLoad()
end

local lastDamage = 0
local safeReset = nil

local function updateGFX(dt)
	-- Queued actions from previous frame
	if taskArgs.attach == 2 then
		M.fixBeams(taskArgs.parts, taskArgs.type, taskArgs.aggressive) -- Attach beams on fix
		taskArgs.attach = false
	end

	if taskArgs.stage == true then
		taskArgs.stage = false

		-- Init part conditions
		if taskArgs.data.partConditions ~= nil and taskArgs.fixCondition == nil then
			partCondition.initConditions(taskArgs.data.partConditions)
		end
		taskArgs.fixCondition = nil
		
		-- Break cached beams
		for ka, va in pairs(brokenBeams) do
			obj:breakBeam(ka)
			onBeamBroke(ka)
		end
		brokenBeams = {}
		
		-- Deform cached beams
		for ka, va in pairs(deformedBeams) do
			onBeamDeformed(ka, va)
		end
		deformedBeams = {}
		
		-- Reset advanced couplers (door latches) to prevent them from getting stuck open
		for ka, va in pairs(controller.getAllControllers()) do
			if va.typeName == "advancedCouplerControl" and va.reset ~= nil then va.reset() end
		end
			
		if taskArgs.save == true then
			taskArgs.save = false
			save(taskArgs.filename)
		end
		
		if taskArgs.attach == true then taskArgs.attach = 2 end -- Queue beam attachment for next frame, part of "Attach on Fix" option
		
		if taskArgs.safer then safeReset = 0 end
	elseif safeReset ~= nil then -- Trigger safe teleport shortly after repair to prevent detection issues
		safeReset = safeReset + dt
		if safeReset > 0.25 then
			local vid = obj:getId()
			obj:queueGameEngineLua("spawn.safeTeleport(getObjectByID("..vid.."), getObjectByID("..vid.."):getPosition(), quatFromDir(getObjectByID("..vid.."):getDirectionVector()), nil, nil, nil, nil, false )")
			safeReset = nil
		end
	end
	
	-- Send damage state to gui
	local getDam = beamstate.damage
	if getDam ~= lastDamage then
		guihooks.trigger('damageUpdate')
		lastDamage = getDam
	end
end

local function onReset()
	if taskArgs.active == false then
		if partPrecomp ~= nil then v.data.beams = deepcopy(partPrecomp) end -- Restore precompression values
		partPrecomp = nil
	elseif taskArgs.active == true then
		if partPrecomp == nil then partPrecomp = deepcopy(v.data.beams) end -- Cache precompression values
		if taskArgs.data.partConditions ~= nil and taskArgs.data.model == v.data.model and taskArgs.fixCondition == nil then -- Career Changes
			partCondition.setResetSnapshotKey()
			partCondition.reset()
		end
		taskArgs.active = false
		taskArgs.stage = true
		loadSecondStage(taskArgs.data, taskArgs.parts, taskArgs.type, taskArgs.aggressive)

	end
end


--Repair handler functions

local function fixPart(parts, dtype, aggressive, safer, attach)
	if taskArgs.active ~= true then
		local filename = v.data.vehicleDirectory .. "/vehicle.repair.json"
		save(filename)
	
		local data = jsonReadFile(filename)
		if data then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = parts or {} -- List of parts to be selected
			taskArgs.active = true -- Flag to set the system as active
			taskArgs.data = data -- Save data for the deformation state
			taskArgs.type = dtype or true -- Repair type
			taskArgs.aggressive = aggressive -- Aggressive fix option
			taskArgs.safer = safer or false -- Safe reset option
			taskArgs.beamFix = false -- Fix just beam states
			taskArgs.attach = attach or false -- Fix beam states after repair
			obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
		end
	end
end

local function fixBeams(parts, dtype, aggressive, safer)
	if taskArgs.active ~= true then
		local filename = v.data.vehicleDirectory .. "/vehicle.repair.json"
	
		local data
		if taskArgs.attach ~= 2 then save(filename) data = jsonReadFile(filename) else data = save(false) end
		if data and next(data) ~= nil then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = parts or {}
			taskArgs.active = true
			taskArgs.data = data
			taskArgs.type = false
			--taskArgs.fixCondition = false
			taskArgs.aggressive = aggressive
			taskArgs.safer = safer or false
			taskArgs.beamFix = true
			obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
			taskArgs.attach = false
		end
	end
end

local function loadParts(filename, parts, safer, fixCondition) -- Career Function
	if taskArgs.active ~= true then
		if filename == nil then
			local pconfig = v.config.partConfigFilename
			pconfig = pconfig:gsub("%.pc$", "")
			filename = pconfig .. ".advsave.json"
		end
	
		local data = jsonReadFile(filename)
		if data and next(data) ~= nil then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = parts
			taskArgs.active = true
			taskArgs.fixCondition = fixCondition or {}
			taskArgs.data = data
			taskArgs.type = "deep"
			taskArgs.aggressive = false
			taskArgs.safer = safer or false
			taskArgs.beamFix = false
			taskArgs.attach = false
			obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
		end
	end
end

local function load(filename, safer)
	if taskArgs.active ~= true then
		if filename == nil then
			local pconfig = v.config.partConfigFilename
			pconfig = pconfig:gsub("%.pc$", "")
			filename = pconfig .. ".advsave.json"
		end
	
		local data = nil
		if type(filename) == "string" then data = jsonReadFile(filename) else data = filename end
		if data and next(data) ~= nil then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = {}
			taskArgs.active = true
			taskArgs.data = data
			taskArgs.type = "deep"
			taskArgs.aggressive = false
			taskArgs.safer = safer or false
			taskArgs.beamFix = false
			obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
			taskArgs.attach = false
		end
	end
end

local function loadNext(filename, safer)
	if taskArgs.active ~= true then
		if filename == nil then
			local pconfig = v.config.partConfigFilename
			pconfig = pconfig:gsub("%.pc$", "")
			filename = pconfig .. ".advsave.json"
		end
	
		local data = jsonReadFile(filename)
		if data and next(data) ~= nil then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = {}
			taskArgs.active = true
			taskArgs.data = data
			taskArgs.type = "deep"
			taskArgs.aggressive = false
			taskArgs.safer = safer or false
			taskArgs.beamFix = false
			--obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			--obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
			taskArgs.attach = false
		end
	end
end

local function undo()
	if taskArgs.active ~= true then
		local filename = v.data.vehicleDirectory .. "/vehicle.repair.json"
		local data = jsonReadFile(filename)
		if data and next(data) ~= nil then
			if data.format ~= saveFormat then return end
			local vpos = obj:getPosition()
			local dir = data.position.dir
			local up = data.position.up
			local rot = data.position.rot
			taskArgs.parts = parts or {}
			taskArgs.active = true
			taskArgs.data = data
			taskArgs.type = "deep"
			taskArgs.aggressive = false
			taskArgs.safer = false
			taskArgs.beamFix = false
			obj:queueGameEngineLua("vehicleSetPositionRotation("..obj:getId()..","..vpos.x..","..vpos.y..","..vpos.z..","..rot.x..","..rot.y..","..rot.z..","..rot.w..")")
			obj:queueGameEngineLua("getObjectByID(" .. obj:getId() .. "):" .. "resetBrokenFlexMesh()")
			taskArgs.attach = false
		end
	end
end

local function refuel()
	for k, f in pairs(energyStorage.getStorages()) do
		if f.setRemainingRatio ~= nil then f:setRemainingRatio(1) end
	end
end

local function walkingRegen(x, y, z)
	extensions.partregenerate.regenerate({}, true, vec3(x,y,z), 0.5)
end

local function carryRepair(rtype)
	if  _carryNodes then
		local partName = {}
		for ka, va in pairs(_carryNodes) do
			local partOrigin = getPartOrigin(v.data.nodes[va].partPath)
			table.insert(partName, partOrigin)
		end

		if next(partName) ~= nil then
			if rtype == "beam" then
				M.fixBeams(partName)
			end
			if rtype == "repair" then
				M.fixPart(partName, false, false, false, true)
			end
		end
		--extensions.partregenerate.regenerate(partName, true)
	end
end

local function onExtensionLoaded()
	if extensions.individualRepair ~= nil then -- RLS Fix
		extensions.individualRepair.loadDamageData = nop
		extensions.individualRepair.saveDamageData = nop
	end

	if extensions.overhaulDamageState ~= nil then -- RLS Fix
		extensions.overhaulDamageState.loadDamageData = nop
		extensions.overhaulDamageState.saveDamageData = nop
	end
end

M.onExtensionLoaded = onExtensionLoaded

local function detachPart(parts)
	local filename = v.data.vehicleDirectory .. "/vehicle.repair.json"
	save(filename)

	for _, b in pairs(v.data.beams) do
	    local partOrg1 = getBeamPartOrigin(b, false)
	    local partOrg2 = getBeamPartOrigin(b, true)
		for ka, va in pairs(parts) do
			if type(va) == "number" then va = getPartOrigin(v.data.nodes[va].partPath) end
			local connected = (va == partOrg1 and va == partOrg2)
			local node1 = v.data.nodes[b.id1]
			local node2 = v.data.nodes[b.id2]
			local found = (string.find(node1.partPath, va) or string.find(node2.partPath, va)) and not connected
			
			if string.find(b.partPath, "wheeldata") then found = false end
			if (string.find(node1.partPath, va) and string.find(node2.partPath, va)) then found = false end
			--if (found and detachGroupCache[va] and not (b.disableMeshBreaking or disableTriangleBreaking or b.beamStrength == math.huge)) or (b.breakGroup ~= nil and getPartOrigin(b.partPath) == va) then
			if (found and not (b.disableMeshBreaking or disableTriangleBreaking or b.beamStrength == math.huge)) or (b.breakGroup ~= nil and getPartOrigin(b.partPath) == va) then
				obj:breakBeam(b.cid)
			end
		end
	end
	
	for cid, n in pairs(v.data.nodes) do
		for ka, va in pairs(parts) do
			if (n.couplerTag or n.tag) and va == getPartOrigin(n.partPath) then
				obj:detachCoupler(cid, math.huge)
			end
		end
	end
end
M.detachPart = detachPart

M.walkingRegen = walkingRegen
M.carryRepair = carryRepair

local paintCache = deepcopy(v.config.paints)
local function setPaints(paints, index)
	paintCache[index] = paints
	partCondition.setAllPartPaints(paintCache, 0)
end
M.setPaints = setPaints

M.save = save
M.load = load
M.loadNext = loadNext
M.undo = undo
M.refuel = refuel
M.fixPart = fixPart
M.fixBeams = fixBeams
M.onReset = onReset
M.updateGFX = updateGFX
M.loadParts = loadParts

return M