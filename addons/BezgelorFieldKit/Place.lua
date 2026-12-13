-----------------------------------------------------------------------------------------------
-- Bezgelor Field Kit: the Place window.
--
-- Put a unit of the zone (a console, a button, a prop, a creature) somewhere while you watch, and
-- copy where it stands. The unit is your target, or one picked from the list of those near you
-- (a ring on the ground and an invisible unit cannot be targeted). Each button moves or turns it
-- by a step: x, y and z in metres, yaw, pitch and roll in degrees. "To me" puts it where you
-- stand. The box at the bottom holds the unit's place as one line, to paste into a data file
-- (JSON, degrees) or a script (Elixir, radians).
--
-- The same as typing /c place ...; the server checks every request against your account's
-- permissions (world.scripts) and notes each placing in .tmp/places/world-<id>.json.
--
-- Opened with /fk place.
-----------------------------------------------------------------------------------------------

require "Window"

local FK = FieldKitCore
local FieldKit = FK.Addon

local function number(wnd, nDefault)
	local n = tonumber((wnd:GetText() or ""):match("^%s*([%d%.]+)%s*$"))
	if n and n > 0 then
		return n
	end
	return nDefault
end

local function unitLine(tUnit)
	local strDist = tUnit.distance and string.format("  %.1f m", tUnit.distance) or ""
	return string.format("%s (%d)%s", tUnit.name or "?", tUnit.creature_id or 0, strDist)
end

-- What the Selected line says of a unit the server answered with.
local function unitText(tUnit)
	local p = tUnit.position or { 0, 0, 0 }
	local strMode = tUnit.mode == "free" and "free (tipped: the client shows pitch and roll)" or "walk (upright)"
	return string.format("%s (creature %d), unit %s\nat %.2f  %.2f  %.2f\nyaw %.1f   pitch %.1f   roll %.1f\nmovement: %s",
		tUnit.name or "?", tUnit.creature_id or 0, tostring(tUnit.guid or "?"),
		p[1] or 0, p[2] or 0, p[3] or 0, tUnit.yaw or 0, tUnit.pitch or 0, tUnit.roll or 0, strMode)
end
FK.PlaceUnitText = unitText

function FieldKit:PlaceOpen()
	if not self.xmlDoc then
		return
	end
	if not self.wndPlace or not self.wndPlace:IsValid() then
		self.wndPlace = Apollo.LoadForm(self.xmlDoc, "PlaceForm", nil, self)
		self.tPlaceNear = {}
		self.tPlaceCopy = nil
		self.strPlaceFormat = "json"
		self.tPlaceNudges = {}
		self.bPlaceNudging = false
	end
	self:LinkStartWhenReady()
	self.wndPlace:Invoke()
	self.wndPlace:ToFront()
	self:PlaceStatus(self.link and self.link:IsOnline() and "Target a unit, or press Units near me." or "Connecting to the server…")
end

function FieldKit:OnPlaceClose()
	if self.wndPlace then
		self.wndPlace:Close()
	end
end

function FieldKit:PlaceFind(strName)
	return self.wndPlace:FindChild("Body"):FindChild(strName)
end

function FieldKit:PlaceStatus(strText)
	if self.wndPlace and self.wndPlace:IsValid() then
		self:PlaceFind("Status"):SetText(strText or "")
	end
end

function FieldKit:PlaceRequest(args, fnDone)
	if not (self.link and self.link:IsOnline()) then
		self:PlaceStatus("The server is not connected.")
		return
	end
	self.link:Request("place", args, function(tReply)
		if not self.wndPlace or not self.wndPlace:IsValid() then
			return
		end
		if tReply.ok then
			self:PlaceShow(tReply.data or {}, tReply.lines)
			if fnDone then
				fnDone(tReply.data or {})
			end
		else
			local tError = tReply.error or {}
			self:PlaceStatus(tError.message or "That did not work.")
		end
	end)
end

-- What an answer shows: a unit's state and its copy lines, the units near you, or what was placed in this world.
function FieldKit:PlaceShow(tData, tLines)
	if tData.kind == "unit" and tData.unit then
		self.tPlaceUnit = tData.unit
		self:PlaceFind("Selected"):SetText(unitText(tData.unit))
		self:PlaceCopy(tData.copy)
		self:PlaceStatus("Ready.")
	elseif tData.kind == "near" then
		self.tPlaceNear = tData.units or {}
		self:PlaceFill()
		self:PlaceStatus(#self.tPlaceNear == 0 and "No units that near." or string.format("%d units near you. Pick one.", #self.tPlaceNear))
	elseif tData.kind == "list" then
		self:PlaceCopy(tData.copy)
		self:PlaceFind("Selected"):SetText(string.format("%d units placed in this world (the box lists them).", tData.count or 0))
		self:PlaceStatus("Ready.")
	elseif tLines and tLines[1] then
		self:PlaceStatus(tLines[1])
	end
end

function FieldKit:PlaceCopy(tCopy)
	self.tPlaceCopy = tCopy or self.tPlaceCopy
	local wnd = self:PlaceFind("CopyText")
	wnd:SetText(self.tPlaceCopy and self.tPlaceCopy[self.strPlaceFormat] or "")
end

-- Select the whole line, so Ctrl+C takes it (the client has no clipboard call for add-ons).
function FieldKit:PlaceSelect()
	local wnd = self:PlaceFind("CopyText")
	wnd:SetFocus()
	if wnd.SetSel then
		wnd:SetSel(0, string.len(wnd:GetText() or ""))
	end
end

function FieldKit:PlaceFormat(strFormat)
	self.strPlaceFormat = strFormat
	self:PlaceCopy()
	self:PlaceSelect()
end

function FieldKit:OnPlaceCopyJson() self:PlaceFormat("json") end
function FieldKit:OnPlaceCopyElixir() self:PlaceFormat("elixir") end

-----------------------------------------------------------------------------------------------
-- The units near you, and your target
-----------------------------------------------------------------------------------------------

function FieldKit:PlaceFill()
	local wndList = self:PlaceFind("UnitList")
	wndList:DestroyChildren()
	for i, tRow in ipairs(self.tPlaceNear) do
		local wnd = Apollo.LoadForm(self.xmlDoc, "PlaceRow", wndList, self)
		wnd:SetText(unitLine(tRow))
		wnd:SetData(i)
	end
	wndList:ArrangeChildrenVert(0)
end

function FieldKit:OnPlaceNear()
	self:PlaceStatus("Looking…")
	self:PlaceRequest({ ["do"] = "near", metres = number(self:PlaceFind("Radius"), 30) })
end

function FieldKit:OnPlaceRow(wndHandler, wndControl)
	if wndHandler ~= wndControl then
		return
	end
	for _, wnd in ipairs(wndControl:GetParent():GetChildren()) do
		if wnd ~= wndControl then
			wnd:SetCheck(false)
		end
	end
	local tRow = self.tPlaceNear[wndControl:GetData()]
	if tRow then
		self:PlaceRequest({ ["do"] = "pick", unit = tRow.guid })
	end
end

-- Your own target again, in place of a unit picked from the list.
function FieldKit:OnPlaceTarget()
	for _, wnd in ipairs(self:PlaceFind("UnitList"):GetChildren()) do
		wnd:SetCheck(false)
	end
	self:PlaceRequest({ ["do"] = "unpick" }, function()
		self:PlaceRequest({ ["do"] = "show" })
	end)
end

function FieldKit:OnPlaceShow()
	self:PlaceRequest({ ["do"] = "show" })
end

function FieldKit:OnPlaceHere()
	self:PlaceRequest({ ["do"] = "here" })
end

function FieldKit:OnPlaceList()
	self:PlaceRequest({ ["do"] = "list" })
end

-----------------------------------------------------------------------------------------------
-- Move and turn
-----------------------------------------------------------------------------------------------

-- The game lets an add-on send about 100 bytes a second, so one nudge is on its way at a time:
-- presses of the same axis and way meanwhile are added up and go as one when it is answered.
local ktTurns = { yaw = true, pitch = true, roll = true }
local knMaxStep = 1000 -- the server's limit

function FieldKit:PlaceNudge(strAxis, nWay)
	local nBy = (ktTurns[strAxis] and number(self:PlaceFind("Angle"), 15) or number(self:PlaceFind("Step"), 0.5)) * nWay
	local tQueue = self.tPlaceNudges
	local tLast = tQueue[#tQueue]
	if tLast and tLast.axis == strAxis and (tLast.by > 0) == (nBy > 0) then
		tLast.by = math.max(-knMaxStep, math.min(knMaxStep, tLast.by + nBy))
	else
		tQueue[#tQueue + 1] = { axis = strAxis, by = nBy }
	end
	if not self.bPlaceNudging then
		self:PlaceNudgeNext()
	else
		self:PlaceStatus(string.format("Moving... (%d waiting)", #tQueue))
	end
end

function FieldKit:PlaceNudgeNext()
	local tNext = table.remove(self.tPlaceNudges, 1)
	if not tNext then
		self.bPlaceNudging = false
		return
	end
	if not (self.link and self.link:IsOnline()) then
		self.tPlaceNudges = {}
		self.bPlaceNudging = false
		self:PlaceStatus("The server is not connected.")
		return
	end
	self.bPlaceNudging = true
	self.link:Request("place", { ["do"] = "nudge", axis = tNext.axis, by = tNext.by }, function(tReply)
		self.bPlaceNudging = false
		if not self.wndPlace or not self.wndPlace:IsValid() then
			return
		end
		if tReply.ok then
			self:PlaceShow(tReply.data or {}, tReply.lines)
			self:PlaceNudgeNext()
		else
			self.tPlaceNudges = {}
			local tError = tReply.error or {}
			self:PlaceStatus(tError.message or "That did not work.")
		end
	end)
end

-- One handler per button, written out so the checks (and Errors.lua's guard) see each.
function FieldKit:OnPlace_x_plus() self:PlaceNudge("x", 1) end
function FieldKit:OnPlace_x_minus() self:PlaceNudge("x", -1) end
function FieldKit:OnPlace_y_plus() self:PlaceNudge("y", 1) end
function FieldKit:OnPlace_y_minus() self:PlaceNudge("y", -1) end
function FieldKit:OnPlace_z_plus() self:PlaceNudge("z", 1) end
function FieldKit:OnPlace_z_minus() self:PlaceNudge("z", -1) end
function FieldKit:OnPlace_yaw_plus() self:PlaceNudge("yaw", 1) end
function FieldKit:OnPlace_yaw_minus() self:PlaceNudge("yaw", -1) end
function FieldKit:OnPlace_pitch_plus() self:PlaceNudge("pitch", 1) end
function FieldKit:OnPlace_pitch_minus() self:PlaceNudge("pitch", -1) end
function FieldKit:OnPlace_roll_plus() self:PlaceNudge("roll", 1) end
function FieldKit:OnPlace_roll_minus() self:PlaceNudge("roll", -1) end
