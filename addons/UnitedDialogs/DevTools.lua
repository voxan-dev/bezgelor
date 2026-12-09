local MAJOR, MINOR = "Jos_eu:DevTools", 1
local Lib = Apollo.GetPackage("Jos_eu:DevTools") and Apollo.GetPackage("Jos_eu:DevTools").tPackage or {}
if Lib and (Lib._VERSION or 0) >= MINOR then
	return -- no upgrade is needed
end

local type, tostring = type, tostring
local getmetatable, pairs, select = getmetatable, pairs, select

Lib._VERSION = MINOR

local t2s, o2s, mt2s, explode, PrintObj, SPrint, CPrint

function Lib:OnLoad()
	Lib.t2s = t2s
	Lib.o2s = o2s
	Lib.mt2s = mt2s
	Lib.explode = explode
	Lib.PrintObj = PrintObj
	Lib.SPrint = SPrint
	Lib.CPrint = CPrint
end

function Lib:OnDependencyError(strDep, strError)
  return false
end

Apollo.RegisterPackage(Lib, MAJOR, MINOR, {})


t2s =  function (tbl, depth, indent)
  if not depth then depth = 1 end
	if not indent then indent = 0 end
	local formatting = string.rep("  ", indent)
	local result = ""
  for k, v in pairs(tbl) do
    result = result..formatting..k .. ": "..o2s(v, depth-1, indent+1).."\n"
  end
	return result
end

mt2s =  function (tbl, depth, indent)
  if not depth then depth = 1 end
	if not indent then indent = 0 end
	local formatting = string.rep("  ", indent)
	local result = ""
  for k, v in pairs(getmetatable(tbl)) do
    result = result..formatting..k .. ": "..o2s(v, depth-1, indent+1).."\n"
  end
	return result
end
 
o2s = function (obj, depth, indent)
	if not depth then depth = 1 end
	if not indent then indent = 0 end
	local result = ""
	if obj then
		if type(obj) == 'userdata' then
			result = result..tostring(obj)
			if depth > 0 then
				result = result.."\n"..mt2s(obj, depth-1, indent+1)
			end
		elseif type(obj) == 'table' then
			result = result..tostring(obj)
			if depth > 0 then
				result = result.."\n"..t2s(obj, depth-1, indent+1)
			end
		else
			local s = tostring(obj)
			if string.len(s) > 20 then
				result = result..string.sub(s, 1, 50).."..."
			else
				result = result..s
			end
		end
	else
		result = result.."nil"
	end
	return result.."\n"
end

explode = function(str, sep, limit)
	if not sep or sep == "" then return false end
	if not str then return false end
	limit = limit or 2048
	if limit == 0 or limit == 1 then return {str},1 end

	local r = {}
	local n, init = 0, 1

	while true do
		local s,e = string.find(str, sep, init, true)
		if not s then break end
		r[#r+1] = string.sub(str, init, s - 1)
		init = e + 1
		n = n + 1
		if n == limit - 1 then break end
	end

	if init <= string.len(str) then
		r[#r+1] = string.sub(str, init)
	else
		r[#r+1] = ""
	end
	n = n + 1

	if limit < 0 then
		for i=n, n + limit + 1, -1 do r[i] = nil end
		n = n + limit
	end

	return r, n
end

SPrint = function(...)
	Print(string.format(select(1, ...)))
end

PrintObj = function(obj, depth)
	Print(o2s(obj, depth))
end

CPrint = function(strMessage)
	ChatSystemLib.PostOnChannel(ChatSystemLib.ChatChannel_Command, strMessage, "")
end
