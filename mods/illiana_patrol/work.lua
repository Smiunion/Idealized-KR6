local config = require("mods.illiana_patrol.config")
local Work = {}

local function clock()
	return love and love.timer and love.timer.getTime and love.timer.getTime() or os.clock()
end

function Work.begin(owner, store)
	owner.work_store, owner.work_tick = store, store.tick_ts
	owner.work_deadline = clock() + config.planning_budget_ms / 1000
end

function Work.start(fn)
	local job = {}
	job.checkpoint = function()
		if clock() >= job.deadline then coroutine.yield() end
	end
	job.co = coroutine.create(function() return fn(job.checkpoint) end)
	return job
end

-- All planners share the same budget. A checkpoint yields between small
-- units of work, never from a native game coroutine or a render callback.
function Work.step(owner, store, job)
	if owner.work_store ~= store or owner.work_tick ~= store.tick_ts then Work.begin(owner, store) end
	job.deadline = owner.work_deadline
	if clock() >= job.deadline then return false end
	local ok, result = coroutine.resume(job.co)
	if not ok then
		print("[Illiana Patrol] Planning failed: " .. tostring(result))
		return true, nil
	end
	return coroutine.status(job.co) == "dead", result
end

return Work
