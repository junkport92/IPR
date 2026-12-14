local M = {}

local function isRally()
	local found = false
	for k, v in pairs(extensions) do
		if k == "gameplay_rallyLoop" then found = true break end
	end
	return found
end

local function rallyRepairPenalty(penalty)
	local vehicle = be:getPlayerVehicle(0)
	local position = vehicle:getPosition()

	local manager = extensions.gameplay_rallyloop.getManager()
	local currentEvent = (manager.events and manager.events[manager.nextEventIndex] or nil)
	local position = vehicle:getPosition()

	manager.eventLog:addItem(currentEvent, manager.clock, 'recovery', {position = {x = position.x, y = position.y, z = position.z}, penaltyAmount = penalty, hitBudget = false})
end

local function handleRepairCost(repairCost)
	if isRally() then
		local vehicleCosts = core_vehicle_manager.getVehicleData(be:getPlayerVehicle(0):getID())
		local vehicleCost = 0
		for k, va in pairs(vehicleCosts.vdata.activePartsData) do
			vehicleCost = vehicleCost + (va.information.value or 0)
		end
	
		local ratio = repairCost / (vehicleCost * 0.1)
		local penalty = 120 * ratio
		rallyRepairPenalty(math.floor(penalty))
	end
end


M.rallyRepairPenalty = rallyRepairPenalty
M.handleRepairCost = handleRepairCost

return M