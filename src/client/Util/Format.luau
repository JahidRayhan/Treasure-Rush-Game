--!strict
local Format = {}

function Format.Number(n: number): string
	local s = tostring(math.floor(math.max(0, n) + 0.5))
	local withCommas = string.gsub(string.reverse(s), "(%d%d%d)", "%1,")
	local out = string.reverse(withCommas)
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

function Format.PrettyName(name: string): string
	local pretty = string.gsub(name, "(%l)(%u)", "%1 %2")
	return pretty
end

function Format.Duration(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", total // 60, total % 60)
end

return Format
