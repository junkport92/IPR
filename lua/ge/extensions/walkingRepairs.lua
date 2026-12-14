local M = {}

local lastQ = nil
local spin = 0
local carryDist = 1.2
local grabActive = false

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

local function getCam()
  local p = core_camera and core_camera.getPosition()
  local q = core_camera and core_camera.getQuat()
  if not p or not q then return nil end
  return vec3(p), q*vec3(0,1,0), q*vec3(1,0,0), q*vec3(0,0,1)
end

local function getNodesInCluster(veh, nodeId)
  local nodes = veh:getNodeClusters()
  local targetClusterId = nodes[nodeId + 1]
  local res = {}
  for index, clusterId in ipairs(nodes) do
    if clusterId == targetClusterId then
      table.insert(res, index - 1)
    end
  end
  return res
end

local function getGrabbedNodes(carry)
  local grabbedNodes = {}
  local cdist = 0
  local cnode = nil
  local activeObj = nil

  for i = 0, be:getObjectCount()-1 do
    local obj = be:getObject(i)
	grabbedNodes[obj:getID()] = grabbedNodes[obj:getID()] or {}
    pcall(function()
      local camPos, camFwd = getCam()
      local objPos2 = obj:getPosition()
      for cid = 1, obj:getNodeCount() do
        local np = obj:getNodePosition(cid) + objPos2
        if not np then break end
 	   
        local dist = np:distance(camPos+camFwd*1)
 	   
 	   if dist <= 0.5 and (dist < cdist or cdist == 0) and ((obj:getNodeClusters()[cid+1] ~= obj:getNodeClusters()[obj:getRefNodeId()+1]) or not carry) then
          cdist = dist
          cnode = cid
          carryDist = np:distance(camPos)
		  activeObj = obj
 	   end
      end
    end)
	if cnode ~= nil and carry then grabbedNodes[obj:getID()] = getNodesInCluster(obj, cnode) end
  end
  if cnode ~= nil and carry then activeObj:queueLuaCommand("_carryNodes = " .. serialize(grabbedNodes[activeObj:getID()])) end
  return cnode, activeObj
end

local function movePart(veh, node) -- Only 1 node is needed to teleport a cluster
  local cvec = core_camera.getPosition()
  local q = core_camera.getQuat()
  if lastQ == nil then lastQ = q end
  
  local qDiff = lastQ:inversed() * q
  lastQ = q
  
  local forward = q*vec3(0,1,0)
  
  local rot = quatFromAxisAngle(q*vec3(1, 0, 0), spin)
  qDiff = qDiff * rot
  spin = 0

  local cx = cvec.x + forward.x * carryDist
  local cy = cvec.y + forward.y * carryDist
  local cz = cvec.z + forward.z * carryDist

  veh:setClusterPosRelRot(node, cx, cy, cz, qDiff.x, qDiff.y, qDiff.z, qDiff.w)
  --veh:queueLuaCommand("controller.getControllerSafe('partgrab').setCluster(".. node .. ", " .. cx .. ", " .. cy .. ", " .. cz .. ", " .. qDiff.x .. ", " ..  qDiff.y .. ", " .. qDiff.z .. ", " .. qDiff.w ..")")
  veh:applyClusterVelocityScaleAdd(node, 0, 0, 0, 0)
end

local function handleInput(dt)
  local _imgui = ui_imgui
  if _imgui then
    local _io = _imgui.GetIO()
    if _io then
      local wheel = _io.MouseWheel
      if type(wheel) == "number" and wheel ~= 0 then
        spin = spin + wheel * 0.05
      end
    end
  end
end

local function toggleGrab()
	grabActive = not grabActive
end
local function setGrab(state)
	grabActive = state or false
end

local function regenHeld()
	for i = 0, be:getObjectCount()-1 do
		local obj = be:getObject(i)
		--if obj:getID() ~= be:getPlayerVehicleID(0) then	
			local cvec = core_camera.getPosition()
			local q = core_camera.getQuat()
			
			local forward = q*vec3(0,1,0)
			
			local cx = cvec.x + forward.x * 1
			local cy = cvec.y + forward.y * 1
			local cz = cvec.z + forward.z * 1
			
	
			local ext = "partrepair"
			if career_career.isActive() then ext = "careerpartrepair" end
	
			obj:queueLuaCommand('extensions.'.. ext ..'.walkingRegen('.. cx .. ', ' .. cy .. ', ' .. cz ..')')
		--end
	end
end

local function detachPart()
	local node, obj = getGrabbedNodes(false)

	if obj ~= nil then
		local ext = "partrepair"
		if career_career.isActive() then ext = "careerpartrepair" end
		obj:queueLuaCommand('extensions.'.. ext ..'.detachPart({' .. node .. '})')
	end
end
M.detachPart = detachPart

local function attachHeld()
	for i = 0, be:getObjectCount()-1 do
		local obj = be:getObject(i)
		--if obj:getID() ~= be:getPlayerVehicleID(0) then
			local ext = "partrepair"
			if career_career.isActive() then ext = "careerpartrepair" end
	
			obj:queueLuaCommand('extensions.'.. ext ..'.carryRepair("beam")')
		--end
	end
	grabActive = false
end

local function repairHeld()
	for i = 0, be:getObjectCount()-1 do
		local obj = be:getObject(i)
		--if obj:getID() ~= be:getPlayerVehicleID(0) then
			local ext = "partrepair"
			if career_career.isActive() then ext = "careerpartrepair" end
	
			obj:queueLuaCommand('extensions.'.. ext ..'.carryRepair("repair")')
		--end
	end
	grabActive = false
end

local function stopRegen()
	for i = 0, be:getObjectCount()-1 do
		local obj = be:getObject(i)
		obj:queueLuaCommand('extensions.partregenerate.disableRegen()')
	end
end


local function ctxTranslate(value)
    if type(value) == "table" and value.txt then
        local baseTemplate = _tr and _tr(value.txt, value.txt) or value.txt
        if value.ctx and type(value.ctx) == "table" then
            for k, v in pairs(value.ctx) do
                local localizedValue = ctxTranslate(v)
                baseTemplate = string.gsub(baseTemplate, k, tostring(localizedValue))
            end
        end
        
        return baseTemplate
    else
		return _tr(value)
	end
end
local function grabDisplay()
	local node, obj = getGrabbedNodes(false)
	if obj and node then
		local vdata = core_vehicle_manager.getVehicleData(obj:getID())
		if vdata then
			local partOrg = vdata.vdata.activeParts[vdata.vdata.nodes[node].partPath]
			local partName = ctxTranslate(vdata.vdata.activePartsData[partOrg].information.name)
			guihooks.trigger("Message", {
				ttl      = 1,
				msg      = partName,
				category = "hint",
				icon     = ""
			})
		end
	end
end

local gnode = nil
local activeObject = nil
M.visualize = false
local function onUpdate(dt)
	local obj = be:getPlayerVehicle(0)
	if M.visualize then
		local cvec = core_camera.getPosition()
		local q = core_camera.getQuat()
		
		local forward = q*vec3(0,1,0)
		
		local cx = cvec.x + forward.x * carryDist
		local cy = cvec.y + forward.y * carryDist
		local cz = cvec.z + forward.z * carryDist
	
		obj:queueLuaCommand('obj.debugDrawProxy:drawSphere(0.5, vec3(' .. cx .. ', ' .. cy .. ', ' .. cz ..'), color(255, 0, 0, 128))')
	end

	handleInput(dt)
	
	if grabActive then
		if gnode == nil then
			gnode, activeObject = getGrabbedNodes(true)
		end
		if gnode ~= nil and activeObject:getNodeClusters()[gnode+1] ~= activeObject:getNodeClusters()[activeObject:getRefNodeId()+1] then movePart(activeObject, gnode) else grabActive = false end
	else
		gnode = nil
		lastQ = nil
		carryDist = 1.2
	end
end

M.onUpdate = onUpdate

M.regenHeld = regenHeld
M.repairHeld = repairHeld
M.attachHeld = attachHeld
M.stopRegen = stopRegen
M.toggleGrab = toggleGrab
M.setGrab = setGrab

return M