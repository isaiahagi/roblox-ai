--!strict
-- Number and time formatting shared by the server (notifications) and the client (UI).
-- Pure Luau: no Roblox globals, so it can be unit tested outside Studio.

local Format = {}

-- "1.50" -> "1.5", "2.00" -> "2", "100" stays "100"
local function stripZeros(text: string): string
	if string.find(text, ".", 1, true) then
		text = string.gsub(text, "0+$", "")
		text = string.gsub(text, "%.$", "")
	end
	return text
end

local SUFFIXES = {
	"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No",
	"Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg",
}

-- 1234 -> "1.23K", 15 -> "15", 0.5 -> "0.5"
function Format.number(value: number): string
	if value ~= value then
		return "0"
	end
	if value == math.huge then
		return "∞"
	end
	local negative = value < 0
	local n = math.abs(value)
	local text: string
	if n < 1000 then
		if n < 10 and n ~= math.floor(n) then
			text = stripZeros(string.format("%.1f", math.floor(n * 10) / 10))
		else
			text = tostring(math.floor(n))
		end
	else
		local index = math.floor(math.log10(n) / 3)
		if index >= #SUFFIXES then
			text = string.format("%.2e", n)
		else
			local scaled = n / 10 ^ (index * 3)
			-- Round down so "999.99K" never displays as "1000K".
			if scaled >= 100 then
				text = string.format("%d", math.floor(scaled))
			elseif scaled >= 10 then
				text = string.format("%.1f", math.floor(scaled * 10) / 10)
			else
				text = string.format("%.2f", math.floor(scaled * 100) / 100)
			end
			text = stripZeros(text) .. SUFFIXES[index + 1]
		end
	end
	return if negative then "-" .. text else text
end

-- 3725 -> "1h 2m", 65 -> "1m 5s", 9 -> "9s"
function Format.duration(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local h = s // 3600
	local m = (s % 3600) // 60
	local r = s % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	elseif m > 0 then
		return string.format("%dm %ds", m, r)
	end
	return string.format("%ds", r)
end

-- 0.153 -> "15%"
function Format.percent(fraction: number): string
	return string.format("%d%%", math.floor(fraction * 100 + 0.5))
end

-- 1.25 -> "x1.25", 2 -> "x2"
function Format.multiplier(value: number): string
	return "x" .. stripZeros(string.format("%.2f", value))
end

return Format
