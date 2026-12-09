-----------------------------------------------------------------------------------------------
-- Bezgelor Field Kit: the builder window.
--
-- Place and move NPCs and objects while standing next to them: scan the units around you, pick
-- one (or your target), move it forward, back, left, right, up or down by a step, turn it, make it
-- face you, remove it, or find a creature or object and place it where you stand. Undo takes
-- back the last change. The same as typing /c build ...; the server checks every request against
-- your account's permissions (content.view to look, content.edit to change) and writes each change
-- to the server's own spawns at once, so the unit moves in front of you.
--
-- Opened with /fk build.
-----------------------------------------------------------------------------------------------

require "Window"
require "GameLib"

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
	local strState = (tUnit.state and tUnit.state ~= "") and (", " .. tUnit.state) or ""
	local strDist = tUnit.distance and string.format("  %.1f m", tUnit.distance) or ""
	return string.format("%s (%d%s)%s", tUnit.name or "?", tUnit.creature_id or 0, strState, strDist)
end

function FieldKit:BuilderOpen()
	if not self.xmlDoc then
		return
	end
	if not self.wndBuilder or not self.wndBuilder:IsValid() then
		self.wndBuilder = Apollo.LoadForm(self.xmlDoc, "BuilderForm", nil, self)
		self.tBuilderUnits = {}
		self.tBuilderFound = {}
	end
	self:LinkStartWhenReady()
	self.wndBuilder:Invoke()
	self.wndBuilder:ToFront()
	self:BuilderStatus(self.link and self.link:IsOnline() and "Scan to see the units around you." or "Connecting to the server…")
end

function FieldKit:OnBuilderClose()
	if self.wndBuilder then
		self.wndBuilder:Close()
	end
end

function FieldKit:BuilderFind(strName)
	return self.wndBuilder:FindChild(strName)
end

function FieldKit:BuilderStatus(strText)
	if self.wndBuilder then
		self:BuilderFind("Status"):SetText(strText or "")
	end
end

function FieldKit:BuilderError(tReply)
	local tError = tReply.error or {}
	self:BuilderStatus(tError.message or "That did not work.")
end

function FieldKit:BuilderRequest(op, args, fnDone)
	if not (self.link and self.link:IsOnline()) then
		self:BuilderStatus("The server is not connected.")
		return
	end
	self.link:Request(op, args, function(tReply)
		if not self.wndBuilder or not self.wndBuilder:IsValid() then
			return
		end
		if tReply.ok then
			local tData = tReply.data or {}
			if type(tData.unit) == "table" then
				self.tBuilderServerRef = tData.unit.ref
			end
			fnDone(tData, tReply)
		else
			self:BuilderError(tReply)
		end
	end)
end

-----------------------------------------------------------------------------------------------
-- Lists
-----------------------------------------------------------------------------------------------

function FieldKit:BuilderFill(strList, tRows, fnText, strKind)
	local wndList = self:BuilderFind(strList)
	wndList:DestroyChildren()
	for i, tRow in ipairs(tRows) do
		local wnd = Apollo.LoadForm(self.xmlDoc, "BuilderRow", wndList, self)
		wnd:SetText(fnText(tRow))
		wnd:SetData({ kind = strKind, index = i })
	end
	wndList:ArrangeChildrenVert(0)
end

function FieldKit:OnBuilderRow(wndHandler, wndControl)
	if wndHandler ~= wndControl then
		return
	end
	local tData = wndControl:GetData() or {}
	for _, wnd in ipairs(wndControl:GetParent():GetChildren()) do
		if wnd ~= wndControl then
			wnd:SetCheck(false)
		end
	end
	if tData.kind == "unit" then
		self:BuilderSelect(self.tBuilderUnits[tData.index])
	elseif tData.kind == "found" then
		self.tBuilderPick = self.tBuilderFound[tData.index]
		if self.tBuilderPick then
			self:BuilderStatus(string.format("To place: %s (%d). Stand where it should go and press Place.",
				self.tBuilderPick.name or "?", self.tBuilderPick.id or 0))
		end
	end
end

function FieldKit:BuilderSelect(tUnit)
	self.tBuilderSelected = tUnit
	local wnd = self:BuilderFind("Selected")
	if not tUnit then
		wnd:SetText("Nothing selected")
		return
	end
	local p = tUnit.position or { 0, 0, 0 }
	wnd:SetText(string.format("%s  at %.1f %.1f %.1f", unitLine(tUnit), p[1] or 0, p[2] or 0, p[3] or 0))
end

-- Put a changed unit (the server's answer) in the list and keep it selected.
function FieldKit:BuilderChanged(tUnit, strWhat)
	if not tUnit then
		self:BuilderSelect(nil)
		self:BuilderStatus(strWhat)
		return
	end
	for i, t in ipairs(self.tBuilderUnits) do
		if self.tBuilderSelected and t == self.tBuilderSelected then
			tUnit.distance = t.distance
			self.tBuilderUnits[i] = tUnit
			local wndRow = self:BuilderFind("UnitList"):GetChildren()[i]
			if wndRow then
				wndRow:SetText(unitLine(tUnit))
			end
		end
	end
	self:BuilderSelect(tUnit)
	self:BuilderStatus(strWhat)
end

-----------------------------------------------------------------------------------------------
-- Scan and select
-----------------------------------------------------------------------------------------------

function FieldKit:OnBuilderScan(fnThen)
	local nRadius = number(self:BuilderFind("Radius"), 30)
	self:BuilderStatus("Scanning…")
	self:BuilderRequest("build.scan", { radius = nRadius }, function(tData)
		self.tBuilderUnits = tData.units or {}
		self:BuilderFill("UnitList", self.tBuilderUnits, unitLine, "unit")
		self:BuilderStatus(string.format("%d units within %d m.", #self.tBuilderUnits, tData.radius or nRadius))
		if type(fnThen) == "function" then
			fnThen()
		end
	end)
end

-- The scan entry nearest the target unit's position (the client does not know the creature id).
function FieldKit:OnBuilderTarget()
	local unit = GameLib.GetTargetUnit and GameLib.GetTargetUnit()
	if not unit then
		self:BuilderStatus("Target a unit first.")
		return
	end
	local tPos = unit:GetPosition()
	local strName = unit:GetName()
	local function pick()
		local tBest, nBest
		for i, t in ipairs(self.tBuilderUnits) do
			local p = t.position or {}
			local nD = ((p[1] or 0) - tPos.x) ^ 2 + ((p[2] or 0) - tPos.y) ^ 2 + ((p[3] or 0) - tPos.z) ^ 2
			if t.name ~= strName then
				nD = nD + 100 -- a unit of the target's name wins over a nearer one of another name
			end
			if not nBest or nD < nBest then
				tBest, nBest = i, nD
			end
		end
		if not tBest then
			self:BuilderStatus("Your target is not in the scan. Scan with a larger radius.")
			return
		end
		local rows = self:BuilderFind("UnitList"):GetChildren()
		for i, wnd in ipairs(rows) do
			wnd:SetCheck(i == tBest)
		end
		self:BuilderSelect(self.tBuilderUnits[tBest])
		self:BuilderStatus("Selected your target.")
	end
	self:OnBuilderScan(pick)
end

-----------------------------------------------------------------------------------------------
-- Move, turn, face, remove, undo
-----------------------------------------------------------------------------------------------

-- The game lets an add-on send about 100 bytes a second, so a nudge is kept short: the unit is
-- named only when it is not the one the server already has selected, and while one nudge is on
-- its way, further presses are added up and go as one when it is answered.
local ktTurns = { yaw_left = true, yaw_right = true, pitch_up = true, pitch_down = true, roll_left = true, roll_right = true }
local knMaxStep, knMaxAngle = 50, 180 -- the server's limits (Builder.limits)

local function sameRef(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if a.spawn or b.spawn then
		return a.spawn == b.spawn
	end
	local fa, fb = a.from or {}, b.from or {}
	return a.creature_id == b.creature_id and fa[1] == fb[1] and fa[2] == fb[2] and fa[3] == fb[3]
end

function FieldKit:BuilderNudge(strHow)
	local tUnit = self.tBuilderSelected
	if not tUnit then
		self:BuilderStatus("Select a unit first.")
		return
	end
	local tQueue = self.tBuilderNudges or {}
	self.tBuilderNudges = tQueue
	local tLast = tQueue[#tQueue]
	if tLast and tLast.how == strHow and tLast.unit == tUnit then
		tLast.count = tLast.count + 1
	else
		tQueue[#tQueue + 1] = { how = strHow, count = 1, unit = tUnit }
	end
	if not self.bBuilderNudging then
		self:BuilderNudgeNext()
	else
		self:BuilderStatus(string.format("Moving... (%d waiting)", #tQueue))
	end
end

function FieldKit:BuilderNudgeNext()
	local tQueue = self.tBuilderNudges or {}
	local tNext = table.remove(tQueue, 1)
	if tNext and not (self.link and self.link:IsOnline()) then
		self.tBuilderNudges = {}
		self.bBuilderNudging = false
		self:BuilderStatus("The server is not connected.")
		return
	end
	if not tNext then
		self.bBuilderNudging = false
		return
	end
	if tNext.unit ~= self.tBuilderSelected then
		-- another unit was picked meanwhile: these presses were meant for the old one
		return self:BuilderNudgeNext()
	end
	self.bBuilderNudging = true
	local args = { how = tNext.how }
	if ktTurns[tNext.how] then
		args.angle = math.min(number(self:BuilderFind("Angle"), 15) * tNext.count, knMaxAngle)
	else
		args.step = math.min(number(self:BuilderFind("Step"), 0.5) * tNext.count, knMaxStep)
	end
	local tRef = tNext.unit.ref
	if not sameRef(tRef, self.tBuilderServerRef) then
		args.ref = tRef
	end
	self.link:Request("build.nudge", args, function(tReply)
		self.bBuilderNudging = false
		if not self.wndBuilder or not self.wndBuilder:IsValid() then
			return
		end
		if tReply.ok then
			local tData = tReply.data or {}
			self.tBuilderServerRef = tData.unit and tData.unit.ref
			if tNext.unit == self.tBuilderSelected then
				self:BuilderChanged(tData.unit, "Moved.")
				for _, t in ipairs(self.tBuilderNudges or {}) do
					if t.unit == tNext.unit then
						t.unit = self.tBuilderSelected
					end
				end
			end
			self:BuilderNudgeNext()
		else
			self.tBuilderServerRef = nil
			self.tBuilderNudges = {}
			self:BuilderError(tReply)
		end
	end)
end

-- One handler per arrow button, written out so the checks (and Errors.lua's guard) see each.
function FieldKit:OnBuilder_forward() self:BuilderNudge("forward") end
function FieldKit:OnBuilder_back() self:BuilderNudge("back") end
function FieldKit:OnBuilder_left() self:BuilderNudge("left") end
function FieldKit:OnBuilder_right() self:BuilderNudge("right") end
function FieldKit:OnBuilder_up() self:BuilderNudge("up") end
function FieldKit:OnBuilder_down() self:BuilderNudge("down") end
function FieldKit:OnBuilder_yaw_left() self:BuilderNudge("yaw_left") end
function FieldKit:OnBuilder_yaw_right() self:BuilderNudge("yaw_right") end
function FieldKit:OnBuilder_pitch_up() self:BuilderNudge("pitch_up") end
function FieldKit:OnBuilder_pitch_down() self:BuilderNudge("pitch_down") end
function FieldKit:OnBuilder_roll_left() self:BuilderNudge("roll_left") end
function FieldKit:OnBuilder_roll_right() self:BuilderNudge("roll_right") end

function FieldKit:OnBuilderFace()
	local tUnit = self.tBuilderSelected
	if not tUnit then
		self:BuilderStatus("Select a unit first.")
		return
	end
	self:BuilderRequest("build.face", { ref = tUnit.ref }, function(tData)
		self:BuilderChanged(tData.unit, "Turned to face you.")
	end)
end

function FieldKit:OnBuilderHere()
	local tUnit = self.tBuilderSelected
	if not tUnit then
		self:BuilderStatus("Select a unit first.")
		return
	end
	self:BuilderRequest("build.here", { ref = tUnit.ref }, function(tData)
		self:BuilderChanged(tData.unit, "Moved to where you stand, facing your way.")
	end)
end

function FieldKit:OnBuilderRemove()
	local tUnit = self.tBuilderSelected
	if not tUnit then
		self:BuilderStatus("Select a unit first.")
		return
	end
	self:BuilderRequest("build.remove", { ref = tUnit.ref }, function()
		self:BuilderSelect(nil)
		self:OnBuilderScan()
		self:BuilderStatus("Removed. Undo brings it back.")
	end)
end

function FieldKit:OnBuilderUndo()
	self:BuilderRequest("build.undo", {}, function()
		self:BuilderSelect(nil)
		self:OnBuilderScan(function()
			self:BuilderStatus("Took back the last change.")
		end)
	end)
end

-----------------------------------------------------------------------------------------------
-- Search and place
-----------------------------------------------------------------------------------------------

function FieldKit:BuilderSearch(strKind)
	local strQuery = self:BuilderFind("SearchText"):GetText() or ""
	self:BuilderRequest("build.search", { query = strQuery, kind = strKind }, function(tData)
		self.tBuilderFound = tData.results or {}
		self.tBuilderPick = nil
		self:BuilderFill("FoundList", self.tBuilderFound, function(t)
			return string.format("%d  %s  (type %d)", t.id or 0, t.name or "?", t.entity_type or 0)
		end, "found")
		self:BuilderStatus(#self.tBuilderFound == 0 and "Nothing found (at least three letters, or an id)."
			or string.format("%d found. Pick one, then Place.", #self.tBuilderFound))
	end)
end

function FieldKit:OnBuilderSearchNpc()
	self:BuilderSearch("npc")
end

function FieldKit:OnBuilderSearchObject()
	self:BuilderSearch("object")
end

function FieldKit:OnBuilderPlace()
	local tPick = self.tBuilderPick
	if not tPick then
		self:BuilderStatus("Find and pick a creature or object first.")
		return
	end
	self:BuilderRequest("build.place", { creature_id = tPick.id }, function(tData)
		local tPlaced = tData.unit
		self:OnBuilderScan(function()
			for i, t in ipairs(self.tBuilderUnits) do
				if tPlaced and t.ref and tPlaced.ref and t.ref.spawn == tPlaced.ref.spawn then
					self:BuilderFind("UnitList"):GetChildren()[i]:SetCheck(true)
					self:BuilderSelect(t)
				end
			end
			self:BuilderStatus("Placed. Move and turn it with the buttons.")
		end)
	end)
end
