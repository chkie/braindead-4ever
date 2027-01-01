-- SPDX-License-Identifier: GPL-3.0-or-later
-- Route corrections of 2027-01-01 (player reports and the start check), against the compiled Horde route.
local wow = require("spec.helpers.wow")

describe("Route corrections of 2027-01-01", function()
	local ns
	setup(function()
		wow.reset({})
		ns = wow.loadFiles({
			"Braindead4Ever/Routes/Routes.lua",
			"Braindead4Ever/Routes/Data_Horde.lua",
		})
	end)

	-- the elements of the character's route: { verb, id, key } in order
	local function elements(race, class, mod)
		local out = {}
		for _, e in ipairs(ns.Routes.Steps("Horde", "speed", race, class)) do
			if e.module == mod then
				for _, el in ipairs(e.step) do
					if ns.Routes.Applies(el, race, class) then
						out[#out + 1] = { el[1], el[2], e.step.id }
					end
				end
			end
		end
		return out
	end
	local function at(list, verb, id)
		local hits = {}
		for i, x in ipairs(list) do
			if x[1] == ns.Routes.VERB[verb] and x[2] == id then
				hits[#hits + 1] = i
			end
		end
		return hits
	end

	it("skyborne shaman: Call of Earth (92466, level 4) comes after the hearthstone and the step to level 4", function()
		local list = elements(96, 7, "h-v1-s09-2521")
		local accept, goal, turnin = at(list, "ACCEPT", 92466), at(list, "COMPLETE", 92466), at(list, "TURNIN", 92466)
		assert.are.same({ 1, 1, 1 }, { #accept, #goal, #turnin })
		local hs, level = nil, nil
		for i, x in ipairs(list) do
			if x[1] == ns.Routes.VERB.HS and not hs then
				hs = i
			elseif x[1] == ns.Routes.VERB.XP and x[2] == 4 and not level then
				level = i
			end
		end
		assert.is_true(hs < level and level < accept[1] and accept[1] < goal[1] and goal[1] < turnin[1])
		-- the two hand-ins before it bring the level
		assert.is_true(at(list, "TURNIN", 92469)[1] < level and at(list, "TURNIN", 93552)[1] < level)
	end)

	it("the other skyborne classes do not get these steps", function()
		for _, class in ipairs({ 1, 3, 4, 11 }) do
			local list = elements(96, class, "h-v1-s09-2521")
			assert.are.same({}, at(list, "ACCEPT", 92466))
			assert.are.equal(1, #at(list, "TURNIN", 92469))
		end
	end)

	it(
		"Orc warlock: the trainer at level 8 teaches Bane of Agony (980), Drain Soul (1120) follows from level 10",
		function()
			local list = elements(2, 9, "h-v1-s02-1411")
			for _, x in ipairs(list) do
				if x[1] == ns.Routes.VERB.LEARN and x[3] == "s141" then
					assert.are.equal(980, x[2])
				end
			end
			assert.is_true(#at(list, "LEARN", 980) >= 1)
			assert.is_true(at(list, "LEARN", 980)[1] < at(list, "LEARN", 1120)[1])
		end
	)

	it("Stranglethorn step 130 (level 37) says in German what to do", function()
		local found
		for _, st in ipairs(ns.Routes.Load("Horde").modules["h-v1-08-1434"].steps) do
			for _, el in ipairs(st) do
				if el[1] == ns.Routes.VERB.TEXT then
					assert.are.equal("s130", st.id) -- the only step of this zone with a text of ours
					found = el[2]
				end
			end
		end
		assert.are.equal("v08-s130-z1", found)
	end)
end)
