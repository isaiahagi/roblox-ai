--!strict
-- Client bootstrap: controllers are initialised, then started, in order.

local Controllers = script:WaitForChild("Controllers")

local order = {
	"State",
	"InputController",
	"WorkstationVisuals",
	"CharacterAnimator",
	"AudioController",
	"UIController",
}

local loaded = {}
for _, name in order do
	loaded[name] = require(Controllers:WaitForChild(name)) :: any
end
for _, name in order do
	if loaded[name].init then
		loaded[name].init()
	end
end
for _, name in order do
	if loaded[name].start then
		task.spawn(loaded[name].start)
	end
end
