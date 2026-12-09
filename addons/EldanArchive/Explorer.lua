-----------------------------------------------------------------------------------------------
-- Eldan Archive – Explorer-Panels
-- Ability Database, Galactic Archive, Nexus Lore, Creature Viewer, Nexus Cartographer
-----------------------------------------------------------------------------------------------
require "Window"

local EldanArchive = Apollo.GetAddon("Eldan Archive")
local L = EldanArchiveLocale.L

-----------------------------------------------------------------------------------------------
-- Einstellungen
-----------------------------------------------------------------------------------------------
local knMaxEntries       = 400      -- max. Listeneinträge pro Anzeige (Suche grenzt ein)
local knSpellScanMax     = 100000   -- höchste Spell-ID, die gescannt wird
local knSpellScanPerTick = 1500     -- Spells pro Timer-Tick
local knHistoryMax       = 100

local kcrComplete   = ApolloColor.new("ffffffff")
local kcrIncomplete = ApolloColor.new("ff8a8a8a")
local kcrLocked     = ApolloColor.new("ff6a6a6a")

-----------------------------------------------------------------------------------------------
-- Hilfsfunktionen
-----------------------------------------------------------------------------------------------
local function GLPrint(str)
	if type(Print) == "function" then
		Print("[Eldan Archive] "..tostring(str))
	end
end

-- Methode sicher aufrufen: nil statt Fehler, wenn Methode fehlt oder wirft
local function Call(obj, strMethod, ...)
	if obj == nil then return nil end
	local bOk, fMethod = pcall(function() return obj[strMethod] end)
	if not bOk or type(fMethod) ~= "function" then return nil end
	local tRes = { pcall(fMethod, obj, ...) }
	if tRes[1] then
		return unpack(tRes, 2)
	end
	return nil
end

-- Bibliotheksfunktion sicher aufrufen
local function LibCall(tLib, strFunc, ...)
	if type(tLib) ~= "table" or type(tLib[strFunc]) ~= "function" then return nil end
	local tRes = { pcall(tLib[strFunc], ...) }
	if tRes[1] then
		return unpack(tRes, 2)
	end
	return nil
end

local function EscapeAML(str)
	str = tostring(str or "")
	str = string.gsub(str, "&", "&amp;")
	str = string.gsub(str, "<", "&lt;")
	str = string.gsub(str, ">", "&gt;")
	str = string.gsub(str, "\"", "&quot;")
	return str
end

-- Absatz(e) für MLWindow; Zeilenumbrüche werden zu eigenen Absätzen
local function AML(str, strFont, strColor)
	strFont = strFont or "CRB_InterfaceMedium"
	strColor = strColor or "UI_TextHoloBody"
	local tOut = {}
	str = string.gsub(tostring(str or ""), "\r", "")
	for strLine in string.gmatch(str.."\n", "(.-)\n") do
		if strLine == "" then strLine = " " end
		table.insert(tOut, string.format('<P Font="%s" TextColor="%s">%s</P>', strFont, strColor, EscapeAML(strLine)))
	end
	return table.concat(tOut)
end

local function AMLHeader(str)
	return AML(str, "CRB_InterfaceMedium_B", "UI_TextHoloTitle")
end

local function AMLField(strLabel, value)
	if value == nil or value == "" then return "" end
	return AML(strLabel..": "..tostring(value))
end

local function SortByLabel(a, b)
	return string.lower(tostring(a.label)) < string.lower(tostring(b.label))
end

local function NormListTable(t)
	-- akzeptiert Array oder Map, liefert immer Array
	local tOut = {}
	if type(t) ~= "table" then return tOut end
	for _, v in pairs(t) do
		table.insert(tOut, v)
	end
	return tOut
end

-----------------------------------------------------------------------------------------------
-- Generisches Panel-Gerüst
-----------------------------------------------------------------------------------------------
function EldanArchive:GLX_Try(tPanel, fFunc, ...)
	if type(fFunc) ~= "function" then return nil end
	local tRes = { pcall(fFunc, ...) }
	if tRes[1] then
		return unpack(tRes, 2)
	end
	local strErr = tostring(tRes[2])
	if tPanel and tPanel.wStatus then
		tPanel.wStatus:SetText(L("Common_Error", strErr))
	end
	GLPrint(strErr)
	return nil
end

function EldanArchive:GLX_Setup(strPanelId, tProvider)
	local tPanel = self:GetPanel(strPanelId, true)
	if not tPanel then
		GLPrint("Panel fehlt: "..tostring(strPanelId))
		return
	end
	local wnd = tPanel.wnd

	tPanel.strId          = strPanelId
	tPanel.provider       = tProvider
	tPanel.wCatHeader     = wnd:FindChild("CatHeader")
	tPanel.wSearch        = wnd:FindChild("SearchFrame:Search")
	tPanel.wStatus        = wnd:FindChild("Status")
	tPanel.wCategoryList  = wnd:FindChild("CategoryList")
	tPanel.wEntryList     = wnd:FindChild("EntryList")
	tPanel.wDetailIcon    = wnd:FindChild("Detail:DetailIcon")
	tPanel.wDetailTitle   = wnd:FindChild("Detail:DetailTitle")
	tPanel.wDetailScroll  = wnd:FindChild("Detail:DetailScroll")
	tPanel.wDetailText    = wnd:FindChild("Detail:DetailScroll:DetailText")
	tPanel.wPreview       = wnd:FindChild("Detail:Preview")
	tPanel.wMap           = wnd:FindChild("Detail:Map")
	tPanel.wTools         = wnd:FindChild("Detail:Tools")
	tPanel.wIdInput       = wnd:FindChild("Detail:Tools:IdFrame:IdInput")

	tPanel.tEntries      = {}
	tPanel.tCurrentList  = {}
	tPanel.strSearch     = ""
	tPanel.bBuilt        = false

	tPanel.wSearch:SetData(strPanelId)
	for _, strName in ipairs({"BtnPrev", "BtnNext", "BtnShow", "BtnExtra", "BtnRotLeft", "BtnRotRight"}) do
		local wChild = tPanel.wTools:FindChild(strName)
		if wChild then wChild:SetData(strPanelId) end
	end
	if tPanel.wIdInput then tPanel.wIdInput:SetData(strPanelId) end

	tPanel.wCatHeader:SetText(L(tProvider.strCategoryHeader or "Common_Categories"))
	tPanel.wSearch:SetTooltip(L("Common_Search"))
	if tPanel.wIdInput then tPanel.wIdInput:SetTooltip(L("Creature_IdTooltip")) end
	EldanArchiveLocale.LocalizeWindow(wnd)
	self:GLX_SetTools(tPanel, tProvider.tTools or {})
	self:GLX_SetViewMode(tPanel, tProvider.strViewMode or "text")
	self:GLX_ClearDetail(tPanel)

	if tProvider.OnLoad then
		self:GLX_Try(tPanel, tProvider.OnLoad, self, tPanel)
	end
end

function EldanArchive:GLX_SetTools(tPanel, tTools)
	local wTools = tPanel.wTools
	local tMap = {
		IdFrame     = "id",
		BtnPrev     = "id",
		BtnNext     = "id",
		BtnShow     = "show",
		BtnExtra    = "extra",
		BtnRotLeft  = "rotate",
		BtnRotRight = "rotate",
	}
	local bAny = false
	for strName, strKey in pairs(tMap) do
		local wChild = wTools:FindChild(strName)
		if wChild then
			local bShow = tTools[strKey] and true or false
			wChild:Show(bShow)
			bAny = bAny or bShow
		end
	end
	if type(tTools.show) == "string" then wTools:FindChild("BtnShow"):SetText(L(tTools.show)) end
	if type(tTools.extra) == "string" then wTools:FindChild("BtnExtra"):SetText(L(tTools.extra)) end
	wTools:Show(bAny)
end

function EldanArchive:GLX_SetViewMode(tPanel, strMode)
	tPanel.strViewMode = strMode
	tPanel.wDetailScroll:Show(strMode == "text")
	tPanel.wPreview:Show(strMode == "preview")
	tPanel.wMap:Show(strMode == "map")
end

function EldanArchive:GLX_SetStatus(tPanel, str)
	tPanel.wStatus:SetText(str or "")
end

function EldanArchive:GLX_ClearDetail(tPanel)
	tPanel.wDetailIcon:SetSprite("")
	tPanel.wDetailTitle:SetText("")
	tPanel.wDetailText:SetAML("")
end

function EldanArchive:GLX_SetDetail(tPanel, strTitle, strIcon, strAML)
	tPanel.wDetailTitle:SetText(strTitle or "")
	if type(strIcon) ~= "string" or strIcon == "" then
		strIcon = tPanel.provider.strDefaultIcon or ""
	end
	tPanel.wDetailIcon:SetSprite(strIcon)
	tPanel.wDetailText:SetAML(strAML or "")
	tPanel.wDetailText:SetHeightToContentHeight()
	tPanel.wDetailScroll:RecalculateContentExtents()
	tPanel.wDetailScroll:SetVScrollPos(0)
end

-- Kategorien aufbauen und erste Kategorie wählen
function EldanArchive:GLX_BuildCategories(tPanel)
	local tCats = self:GLX_Try(tPanel, tPanel.provider.GetCategories, self, tPanel) or {}
	tPanel.tCategories = tCats
	tPanel.wCategoryList:DestroyChildren()
	tPanel.wEntryList:DestroyChildren()
	local wFirst
	for _, tCat in ipairs(tCats) do
		local wBtn = Apollo.LoadForm(self.xmlDoc, "GLXCategory", tPanel.wCategoryList, self)
		wBtn:SetText(tostring(tCat.label))
		wBtn:SetData({ strPanelId = tPanel.strId, key = tCat.key })
		wFirst = wFirst or wBtn
	end
	tPanel.wCategoryList:ArrangeChildrenVert(0)
	tPanel.wCategoryList:SetVScrollPos(0)
	tPanel.bBuilt = true

	if wFirst then
		Call(wFirst, "SetCheck", true)
		self:GLX_ShowCategory(tPanel, tCats[1].key)
	elseif #tCats == 0 then
		self:GLX_SetStatus(tPanel, L("Common_NoData"))
	end
end

function EldanArchive:GLX_ShowCategory(tPanel, key)
	tPanel.categoryKey = key
	tPanel.tCurrentList = self:GLX_Try(tPanel, tPanel.provider.GetEntries, self, tPanel, key) or {}
	self:GLX_RenderEntries(tPanel)
end

function EldanArchive:GLX_RenderEntries(tPanel)
	local wList = tPanel.wEntryList
	wList:DestroyChildren()
	tPanel.tEntries = {}

	local strSearch = string.lower(tPanel.strSearch or "")
	local nShown, nMatch = 0, 0

	for _, tEntry in ipairs(tPanel.tCurrentList or {}) do
		local bMatch = (strSearch == "")
			or (string.find(string.lower(tostring(tEntry.label or "")), strSearch, 1, true) ~= nil)
			or (tostring(tEntry.id or "") == strSearch)
		if bMatch then
			nMatch = nMatch + 1
			if nShown < knMaxEntries then
				nShown = nShown + 1
				local wBtn = Apollo.LoadForm(self.xmlDoc, "GLXEntry", wList, self)
				local wLabel = wBtn:FindChild("Label")
				wLabel:SetText(tostring(tEntry.label or "?"))
				if tEntry.color then wLabel:SetTextColor(tEntry.color) end
				local strIcon = tEntry.icon
				if type(strIcon) ~= "string" or strIcon == "" then
					strIcon = tPanel.provider.strDefaultIcon or ""
				end
				wBtn:FindChild("Icon"):SetSprite(strIcon)
				local strKey = tostring(tEntry.key)
				tPanel.tEntries[strKey] = tEntry
				wBtn:SetData({ strPanelId = tPanel.strId, key = strKey })
			end
		end
	end

	wList:ArrangeChildrenVert(0)
	wList:SetVScrollPos(0)

	if nMatch > nShown then
		self:GLX_SetStatus(tPanel, L("Common_Shown", nShown, nMatch))
	else
		self:GLX_SetStatus(tPanel, L("Common_Entries", nMatch))
	end
end

-- Panel öffnen (von den *OnOpen-Funktionen aufgerufen)
function EldanArchive:GLX_Open(strPanelId)
	local tPanel = self:GetPanel(strPanelId, true)
	if not tPanel or not tPanel.provider then return end
	if tPanel.provider.OnOpen then
		self:GLX_Try(tPanel, tPanel.provider.OnOpen, self, tPanel)
	end
	if not tPanel.bBuilt or tPanel.provider.bRebuildOnOpen then
		if not tPanel.bBusy then
			self:GLX_BuildCategories(tPanel)
		end
	end
end

function EldanArchive:GLX_Close(strPanelId)
	local tPanel = self:GetPanel(strPanelId, true)
	if tPanel and tPanel.provider and tPanel.provider.OnClose then
		self:GLX_Try(tPanel, tPanel.provider.OnClose, self, tPanel)
	end
end

local function PanelFromControl(self, wndControl)
	if not wndControl then return nil end
	local data = wndControl:GetData()
	local strId = type(data) == "table" and data.strPanelId or data
	if type(strId) ~= "string" then return nil end
	return self:GetPanel(strId, true), data
end

-----------------------------------------------------------------------------------------------
-- Fenster-Events (aus GLXForms in Panels.xml)
-----------------------------------------------------------------------------------------------
function EldanArchive:GLX_OnCategoryCheck(wndHandler, wndControl)
	local tPanel, tData = PanelFromControl(self, wndHandler)
	if tPanel and type(tData) == "table" then
		self:GLX_ShowCategory(tPanel, tData.key)
	end
end

function EldanArchive:GLX_OnEntrySelect(wndHandler, wndControl)
	local tPanel, tData = PanelFromControl(self, wndHandler)
	if not tPanel or type(tData) ~= "table" then return end
	local tEntry = tPanel.tEntries[tData.key]
	if tEntry and tPanel.provider.OnSelect then
		self:GLX_Try(tPanel, tPanel.provider.OnSelect, self, tPanel, tEntry)
	end
end

function EldanArchive:GLX_OnEntryEnter(wndHandler, wndControl)
	if wndHandler ~= wndControl then return end
	local tPanel, tData = PanelFromControl(self, wndHandler)
	if not tPanel or type(tData) ~= "table" then return end
	local tEntry = tPanel.tEntries[tData.key]
	if tEntry and tPanel.provider.OnHover then
		self:GLX_Try(tPanel, tPanel.provider.OnHover, self, tPanel, tEntry, wndHandler)
	end
end

function EldanArchive:GLX_OnSearchChanged(wndHandler, wndControl)
	local tPanel = PanelFromControl(self, wndControl)
	if not tPanel then return end
	tPanel.strSearch = wndControl:GetText() or ""
	if self.glxSearchTimer then
		self.glxSearchTimer:Stop()
	end
	self.glxSearchPanelId = tPanel.strId
	self.glxSearchTimer = ApolloTimer.Create(0.3, false, "GLX_OnSearchTimer", self)
end

function EldanArchive:GLX_OnSearchTimer()
	local tPanel = self:GetPanel(self.glxSearchPanelId, true)
	if tPanel then
		self:GLX_RenderEntries(tPanel)
	end
end

local function ToolDispatch(self, wndControl, strAction)
	local tPanel = PanelFromControl(self, wndControl)
	if tPanel and tPanel.provider.OnTool then
		self:GLX_Try(tPanel, tPanel.provider.OnTool, self, tPanel, strAction)
	end
end

function EldanArchive:GLX_OnToolPrev(wndHandler, wndControl)  ToolDispatch(self, wndHandler, "prev")  end
function EldanArchive:GLX_OnToolNext(wndHandler, wndControl)  ToolDispatch(self, wndHandler, "next")  end
function EldanArchive:GLX_OnToolShow(wndHandler, wndControl)  ToolDispatch(self, wndHandler, "show")  end
function EldanArchive:GLX_OnToolExtra(wndHandler, wndControl) ToolDispatch(self, wndHandler, "extra") end

function EldanArchive:GLX_OnRotLeft(wndHandler, wndControl)
	local tPanel = PanelFromControl(self, wndHandler)
	if tPanel then tPanel.wPreview:ToggleLeftSpin(true) end
end

function EldanArchive:GLX_OnRotRight(wndHandler, wndControl)
	local tPanel = PanelFromControl(self, wndHandler)
	if tPanel then tPanel.wPreview:ToggleRightSpin(true) end
end

function EldanArchive:GLX_OnRotStop(wndHandler, wndControl)
	local tPanel = PanelFromControl(self, wndHandler)
	if tPanel then
		tPanel.wPreview:ToggleLeftSpin(false)
		tPanel.wPreview:ToggleRightSpin(false)
	end
end

-----------------------------------------------------------------------------------------------
-- 1) Ability Database
-----------------------------------------------------------------------------------------------
local tAbilityProvider = {
	strCategoryHeader = "Ability_Header",
	strDefaultIcon = "Icon_Windows32_UI_CRB_InterfaceMenu_Abilities",
	strViewMode = "text",
	tTools = {},
}

local function GetClassNames()
	local tNames = {}
	if GameLib and type(GameLib.CodeEnumClass) == "table" then
		for strName, nId in pairs(GameLib.CodeEnumClass) do
			tNames[nId] = strName
		end
	end
	return tNames
end

function tAbilityProvider.OnLoad(self, tPanel)
	tPanel.tSpells = {}
	tPanel.tSpellSeen = {}
	tPanel.nScanId = 0
	tPanel.bScanned = false
	tPanel.tClassNames = GetClassNames()
end

function tAbilityProvider.OnOpen(self, tPanel)
	if not tPanel.bScanned and not tPanel.bBusy then
		tPanel.bBusy = true
		self.glxAbilityPanelId = tPanel.strId
		self:GLX_SetStatus(tPanel, L("Ability_Scanning"))
		self.glxAbilityTimer = ApolloTimer.Create(0.05, true, "GLX_AbilityScanTick", self)
	end
end

function EldanArchive:GLX_AbilityScanTick()
	local tPanel = self:GetPanel(self.glxAbilityPanelId, true)
	if not tPanel then
		if self.glxAbilityTimer then self.glxAbilityTimer:Stop() end
		return
	end

	local nEnd = math.min(tPanel.nScanId + knSpellScanPerTick, knSpellScanMax)
	for nId = tPanel.nScanId + 1, nEnd do
		local spl = LibCall(GameLib, "GetSpell", nId)
		if spl then
			local strName = Call(spl, "GetName")
			if type(strName) == "string" and strName ~= "" then
				local strIcon = Call(spl, "GetIcon")
				local strSeen = strName.."|"..tostring(strIcon)
				if not tPanel.tSpellSeen[strSeen] then
					tPanel.tSpellSeen[strSeen] = true
					table.insert(tPanel.tSpells, {
						key   = nId,
						id    = nId,
						name  = strName,
						label = nId..": "..strName,
						icon  = strIcon,
						class = Call(spl, "GetClass"),
					})
				end
			end
		end
	end
	tPanel.nScanId = nEnd
	self:GLX_SetStatus(tPanel, L("Ability_ScanPct", math.floor(nEnd / knSpellScanMax * 100), #tPanel.tSpells))

	if nEnd >= knSpellScanMax then
		self.glxAbilityTimer:Stop()
		self.glxAbilityTimer = nil
		tPanel.tSpellSeen = nil
		tPanel.bScanned = true
		tPanel.bBusy = false
		table.sort(tPanel.tSpells, SortByLabel)
		self:GLX_BuildCategories(tPanel)
	end
end

function tAbilityProvider.GetCategories(self, tPanel)
	if not tPanel.bScanned then return {} end
	local tCount = {}
	for _, tSpell in ipairs(tPanel.tSpells) do
		local key = tSpell.class or "none"
		tCount[key] = (tCount[key] or 0) + 1
	end
	local tCats = { { key = "all", label = L("Ability_All", #tPanel.tSpells) } }
	local tClassCats = {}
	for key, nCount in pairs(tCount) do
		if key ~= "none" then
			local strName = tPanel.tClassNames[key] or L("Ability_Class", tostring(key))
			table.insert(tClassCats, { key = key, label = string.format("%s (%d)", strName, nCount) })
		end
	end
	table.sort(tClassCats, SortByLabel)
	for _, tCat in ipairs(tClassCats) do table.insert(tCats, tCat) end
	if tCount["none"] then
		table.insert(tCats, { key = "none", label = L("Ability_NoClass", tCount["none"]) })
	end
	return tCats
end

function tAbilityProvider.GetEntries(self, tPanel, key)
	if key == "all" then return tPanel.tSpells end
	local tOut = {}
	for _, tSpell in ipairs(tPanel.tSpells) do
		if (tSpell.class or "none") == key then
			table.insert(tOut, tSpell)
		end
	end
	return tOut
end

-- Text aus Spell:GetTooltips() holen: String direkt, Tabelle -> bekannte Felder, sonst alle Strings
local function SpellTooltipText(tTips)
	if type(tTips) == "string" then return tTips end
	if type(tTips) ~= "table" then return "" end
	local tOut, tSeen = {}, {}
	local function Add(str)
		if type(str) == "string" and str ~= "" and not tSeen[str] then
			tSeen[str] = true
			table.insert(tOut, str)
		end
	end
	for _, strKey in ipairs({ "strLASTooltip", "strTooltip", "strActionBarTooltip", "strDescription", "strFlavor" }) do
		Add(tTips[strKey])
	end
	if #tOut == 0 then
		for _, v in pairs(tTips) do Add(v) end
	end
	return table.concat(tOut, "\n\n")
end

function tAbilityProvider.OnSelect(self, tPanel, tEntry)
	local spl = LibCall(GameLib, "GetSpell", tEntry.id)
	if not spl then
		self:GLX_SetDetail(tPanel, tEntry.name, tEntry.icon, AML(L("Ability_Gone")))
		return
	end
	local nMin, nMax = Call(spl, "GetMinimumRange"), Call(spl, "GetMaximumRange")
	local strRange
	if nMin or nMax then
		strRange = string.format("%s – %s m", tostring(nMin or 0), tostring(nMax or "?"))
	end
	local tAML = {
		AMLField(L("Ability_SpellId"), tEntry.id),
		AMLField(L("Ability_BaseId"), Call(spl, "GetBaseSpellId")),
		AMLField(L("Ability_ClassLabel"), tPanel.tClassNames[tEntry.class or -1] or tEntry.class),
		AMLField(L("Ability_Tier"), Call(spl, "GetTier")),
		AMLField(L("Ability_ReqLevel"), Call(spl, "GetRequiredLevel")),
		AMLField(L("Ability_CastTime"), Call(spl, "GetCastTime")),
		AMLField(L("Ability_Cooldown"), Call(spl, "GetCooldownTime")),
		AMLField(L("Ability_Range"), strRange),
		AMLField(L("Ability_Cast"), Call(spl, "GetCastInfoString")),
		AMLField(L("Ability_Cost"), Call(spl, "GetCostInfoString")),
	}
	-- GetFlavor ist veraltet (Client meldet Fehler) -> GetTooltips; Format undokumentiert
	local strFlavor = SpellTooltipText(Call(spl, "GetTooltips"))
	if strFlavor ~= "" then
		table.insert(tAML, AML(" "))
		table.insert(tAML, AMLHeader(L("Ability_Desc")))
		table.insert(tAML, AML(strFlavor))
	end
	self:GLX_SetDetail(tPanel, Call(spl, "GetName") or tEntry.name, Call(spl, "GetIcon") or tEntry.icon, table.concat(tAML))
end

function tAbilityProvider.OnHover(self, tPanel, tEntry, wndControl)
	if Tooltip and type(Tooltip.GetSpellTooltipForm) == "function" then
		local spl = LibCall(GameLib, "GetSpell", tEntry.id)
		if spl then
			pcall(Tooltip.GetSpellTooltipForm, self, wndControl, spl, {})
		end
	end
end

-----------------------------------------------------------------------------------------------
-- 3) Nexus Lore (Datacubes, Journale, Tales)
-----------------------------------------------------------------------------------------------
local tLoreProvider = {
	strCategoryHeader = "Lore_Header",
	strDefaultIcon = "Icon_Windows32_UI_CRB_InterfaceMenu_Lore",
	strViewMode = "text",
	tTools = { extra = "Lore_PlaySound" },
	bRebuildOnOpen = true,
}

function tLoreProvider.OnLoad(self, tPanel)
	tPanel.wTools:FindChild("BtnExtra"):Enable(false)
end

function tLoreProvider.GetCategories(self, tPanel)
	local tZones = {}
	local tCats = {}
	local function AddZones(tList)
		for _, tZone in pairs(tList or {}) do
			if type(tZone) == "table" and tZone.nZoneId and not tZones[tZone.nZoneId] then
				tZones[tZone.nZoneId] = true
				table.insert(tCats, { key = tZone.nZoneId, label = tZone.strName or L("Lore_ZoneN", tZone.nZoneId) })
			end
		end
	end
	AddZones(LibCall(DatacubeLib, "GetZonesWithDatacubes"))
	AddZones(LibCall(DatacubeLib, "GetZonesWithJournals"))
	AddZones(LibCall(DatacubeLib, "GetZonesWithTales"))
	table.sort(tCats, SortByLabel)
	return tCats
end

local function LoreLabel(strKind, t)
	local strLabel = string.format("[%s] %s", strKind, t.strTitle or ("#"..tostring(t.nDatacubeId)))
	if t.nNumTotal and t.nNumTotal > 0 then
		strLabel = string.format("%s (%d/%d)", strLabel, t.nNumCompleted or 0, t.nNumTotal)
	end
	return strLabel
end

function tLoreProvider.GetEntries(self, tPanel, nZoneId)
	local tOut = {}
	local ktKindIcon = { d = "Icon_Windows32_UI_CRB_InterfaceMenu_Lore", j = "Icon_ItemMisc_UI_Item_Parchment", t = "Icon_ItemMisc_UI_Item_Parchment" }
	local function Add(strKind, strPrefix, tList)
		for _, t in pairs(tList or {}) do
			if type(t) == "table" and t.nDatacubeId then
				table.insert(tOut, {
					key   = strPrefix..t.nDatacubeId,
					id    = t.nDatacubeId,
					kind  = strPrefix,
					icon  = ktKindIcon[strPrefix],
					label = LoreLabel(strKind, t),
					color = t.bIsComplete and kcrComplete or kcrIncomplete,
					data  = t,
				})
			end
		end
	end
	Add(L("Lore_Datacube"), "d", LibCall(DatacubeLib, "GetDatacubesForZone", nZoneId))
	Add(L("Lore_Journal"),  "j", LibCall(DatacubeLib, "GetJournalsForZone", nZoneId))
	Add(L("Lore_Tale"),     "t", LibCall(DatacubeLib, "GetTalesForZone", nZoneId))
	return tOut
end

local function LoreTextBlock(t)
	local tAML = {}
	if type(t.strText) == "string" and t.strText ~= "" then
		table.insert(tAML, AML(t.strText))
	else
		table.insert(tAML, AML(L("Lore_NotFound"), "CRB_InterfaceMedium", "UI_TextHoloBody"))
	end
	return table.concat(tAML)
end

function tLoreProvider.OnSelect(self, tPanel, tEntry)
	self:GLX_StopLoreSound(tPanel)
	local t = tEntry.data or {}
	local tAML = {}
	table.insert(tAML, AMLField(L("Lore_Zone"), t.strZoneName))
	if t.nNumTotal and t.nNumTotal > 0 then
		table.insert(tAML, AMLField(L("Lore_Progress"), string.format("%d/%d", t.nNumCompleted or 0, t.nNumTotal)))
	end
	table.insert(tAML, AMLField(L("Lore_Status"), t.bIsComplete and L("Lore_Complete") or L("Lore_Incomplete")))
	table.insert(tAML, AML(" "))

	if tEntry.kind == "d" then
		table.insert(tAML, LoreTextBlock(t))
	else
		-- Journale und Tales: Untereinträge über die Volume-ID holen
		local tSub = LibCall(DatacubeLib, "GetDatacubesForVolume", t.nVolumeId or t.nDatacubeId)
		local bAny = false
		for _, tPart in pairs(tSub or {}) do
			if type(tPart) == "table" then
				bAny = true
				table.insert(tAML, AMLHeader(tPart.strTitle or ("#"..tostring(tPart.nDatacubeId))))
				table.insert(tAML, LoreTextBlock(tPart))
				table.insert(tAML, AML(" "))
			end
		end
		if not bAny then
			table.insert(tAML, LoreTextBlock(t))
		end
	end

	tPanel.nSoundId = (t.bHasSound and t.nDatacubeId) or nil
	local wExtra = tPanel.wTools:FindChild("BtnExtra")
	wExtra:Enable(tPanel.nSoundId ~= nil)
	wExtra:SetText(L("Lore_PlaySound"))

	self:GLX_SetDetail(tPanel, t.strTitle or tEntry.label, tEntry.icon, table.concat(tAML))
end

function EldanArchive:GLX_StopLoreSound(tPanel)
	if tPanel.nPlayingId then
		LibCall(DatacubeLib, "StopDatacubeSound", tPanel.nPlayingId)
		tPanel.nPlayingId = nil
		tPanel.wTools:FindChild("BtnExtra"):SetText(L("Lore_PlaySound"))
	end
end

function tLoreProvider.OnTool(self, tPanel, strAction)
	if strAction ~= "extra" then return end
	if tPanel.nPlayingId then
		self:GLX_StopLoreSound(tPanel)
	elseif tPanel.nSoundId then
		LibCall(DatacubeLib, "PlayDatacubeSound", tPanel.nSoundId)
		tPanel.nPlayingId = tPanel.nSoundId
		tPanel.wTools:FindChild("BtnExtra"):SetText(L("Lore_StopSound"))
	end
end

function tLoreProvider.OnClose(self, tPanel)
	self:GLX_StopLoreSound(tPanel)
end

-----------------------------------------------------------------------------------------------
-- 4) Creature Viewer
-----------------------------------------------------------------------------------------------
local tCreatureProvider = {
	strCategoryHeader = "Creature_Header",
	strDefaultIcon = "Icon_Windows32_UI_CRB_InterfaceMenu_GroupFinder",
	strViewMode = "preview",
	tTools = { id = true, show = "Common_Show", extra = "Creature_Target", rotate = true },
}

local ktCreaturePresets = {
	{ id = 11098, name = "Creature_Datacube" },
	{ id = 11202, name = "Creature_RoboHead" },
}

local knNearbyMax = 500

function tCreatureProvider.OnLoad(self, tPanel)
	tPanel.tHistory = {}
	tPanel.nCreatureId = nil
	tPanel.tNearby = self.tNearbyUnits
end

-- Einheiten in Sichtweite addonweit sammeln (NPCs, Mobs, Objekte mit Modell).
-- Wird vom Kern beim Start aufgerufen, damit auch vor dem ersten Öffnen gesammelt wird.
function EldanArchive:GLX_InitGlobal()
	self.tNearbyUnits = self.tNearbyUnits or {}
	self.nNearbyUnits = self.nNearbyUnits or 0
	Apollo.RegisterEventHandler("UnitCreated", "GLX_OnUnitCreated", self)
	Apollo.RegisterEventHandler("UnitDestroyed", "GLX_OnUnitDestroyed", self)
end

function EldanArchive:GLX_OnUnitCreated(unit)
	if not unit or not self.tNearbyUnits then return end
	local nId = Call(unit, "GetId")
	local strName = Call(unit, "GetName")
	if not nId or type(strName) ~= "string" or strName == "" then return end
	local strType = Call(unit, "GetType")
	if strType == "Player" then return end
	if not self.tNearbyUnits[nId] then
		if self.nNearbyUnits >= knNearbyMax then return end
		self.nNearbyUnits = self.nNearbyUnits + 1
	end
	self.tNearbyUnits[nId] = { unit = unit, name = strName, type = strType }
end

function EldanArchive:GLX_OnUnitDestroyed(unit)
	if not unit or not self.tNearbyUnits then return end
	local nId = Call(unit, "GetId")
	if nId and self.tNearbyUnits[nId] then
		self.tNearbyUnits[nId] = nil
		self.nNearbyUnits = self.nNearbyUnits - 1
	end
end

-- Kreatur-IDs aus Galactic-Archive-Artikeln und deren Kapiteln
local function ArchiveCreatures()
	local tOut, tSeen = {}, {}
	local function Add(id, strTitle)
		id = tonumber(id)
		if id and id > 0 and not tSeen[id] then
			tSeen[id] = true
			table.insert(tOut, { key = id, id = id, label = tostring(strTitle or "?").." ("..id..")" })
		end
	end
	for _, art in pairs(LibCall(GalacticArchiveArticle, "GetArticles") or {}) do
		local strTitle = Call(art, "GetTitle")
		Add(Call(art, "GetHeaderCreature"), strTitle)
		for _, entry in pairs(Call(art, "GetEntries") or {}) do
			Add(Call(entry, "GetHeaderCreature"), Call(entry, "GetTitle") or strTitle)
		end
	end
	table.sort(tOut, SortByLabel)
	return tOut
end

function tCreatureProvider.GetCategories(self, tPanel)
	return {
		{ key = "nearby",  label = L("Creature_Nearby") },
		{ key = "archive", label = L("Creature_Archive") },
		{ key = "history", label = L("Creature_History") },
		{ key = "presets", label = L("Creature_Presets") },
	}
end

function tCreatureProvider.GetEntries(self, tPanel, key)
	local tOut = {}
	if key == "nearby" then
		for nId, t in pairs(tPanel.tNearby) do
			if Call(t.unit, "IsValid") == false then
				self.tNearbyUnits[nId] = nil
				self.nNearbyUnits = self.nNearbyUnits - 1
			else
				table.insert(tOut, { key = "u"..nId, unit = t.unit, name = t.name,
					label = t.name..(t.type and (" ["..tostring(t.type).."]") or "") })
			end
		end
		table.sort(tOut, SortByLabel)
	elseif key == "archive" then
		tOut = ArchiveCreatures()
	elseif key == "presets" then
		for _, t in ipairs(ktCreaturePresets) do
			table.insert(tOut, { key = t.id, id = t.id, label = t.id..": "..L(t.name), icon = "Icon_Windows32_UI_CRB_InterfaceMenu_GroupFinder" })
		end
	else
		for i = #tPanel.tHistory, 1, -1 do
			local t = tPanel.tHistory[i]
			table.insert(tOut, { key = t.key, id = t.id, label = t.label, unit = t.unit, icon = "Icon_Windows32_UI_CRB_InterfaceMenu_GroupFinder" })
		end
	end
	return tOut
end

function EldanArchive:GLX_ShowCreature(tPanel, nId)
	nId = tonumber(nId)
	if not nId or nId < 1 then
		self:GLX_SetStatus(tPanel, L("Creature_Invalid"))
		return
	end
	tPanel.nCreatureId = nId
	tPanel.wPreview:SetCostumeToCreatureId(nId)
	tPanel.wIdInput:SetText(tostring(nId))
	self:GLX_SetDetail(tPanel, L("Creature_Title", nId), "", "")
	self:GLX_SetStatus(tPanel, L("Creature_EmptyHint"))

	for i, t in ipairs(tPanel.tHistory) do
		if t.key == nId then table.remove(tPanel.tHistory, i) break end
	end
	table.insert(tPanel.tHistory, { key = nId, id = nId, label = tostring(nId) })
	if #tPanel.tHistory > knHistoryMax then table.remove(tPanel.tHistory, 1) end
	if tPanel.categoryKey == "history" then
		tPanel.tCurrentList = tCreatureProvider.GetEntries(self, tPanel, "history")
		local strStatus = tPanel.wStatus:GetText()
		self:GLX_RenderEntries(tPanel)
		self:GLX_SetStatus(tPanel, strStatus)
	end
end

function tCreatureProvider.OnSelect(self, tPanel, tEntry)
	if tEntry.unit then
		if Call(tEntry.unit, "IsValid") == false then
			self:GLX_SetStatus(tPanel, L("Creature_OutOfRange"))
			return
		end
		tPanel.wPreview:SetCostume(tEntry.unit)
		self:GLX_SetDetail(tPanel, tEntry.name or tEntry.label, "", "")
		self:GLX_SetStatus(tPanel, L("Creature_NearbyStat"))
		return
	end
	self:GLX_ShowCreature(tPanel, tEntry.id)
end

-- Listen "In der Nähe"/"Archiv" beim Öffnen frisch laden
function tCreatureProvider.OnOpen(self, tPanel)
	if tPanel.bBuilt and (tPanel.categoryKey == "nearby" or tPanel.categoryKey == "archive") then
		self:GLX_ShowCategory(tPanel, tPanel.categoryKey)
	end
end

function tCreatureProvider.OnTool(self, tPanel, strAction)
	if strAction == "show" then
		self:GLX_ShowCreature(tPanel, tPanel.wIdInput:GetText())
	elseif strAction == "prev" then
		self:GLX_ShowCreature(tPanel, math.max(1, (tPanel.nCreatureId or tonumber(tPanel.wIdInput:GetText()) or 2) - 1))
	elseif strAction == "next" then
		self:GLX_ShowCreature(tPanel, (tPanel.nCreatureId or tonumber(tPanel.wIdInput:GetText()) or 0) + 1)
	elseif strAction == "extra" then
		local unit = LibCall(GameLib, "GetTargetUnit")
		if unit then
			tPanel.wPreview:SetCostume(unit)
			self:GLX_SetDetail(tPanel, Call(unit, "GetName") or L("Creature_TargetName"), "", "")
			self:GLX_SetStatus(tPanel, L("Creature_TargetSel"))
		else
			self:GLX_SetStatus(tPanel, L("Creature_NoTarget"))
		end
	end
end

-----------------------------------------------------------------------------------------------
-- 5) Nexus Cartographer
-----------------------------------------------------------------------------------------------
local tMapProvider = {
	strCategoryHeader = "Map_Header",
	strDefaultIcon = "IconSprites:Icon_MapNode_Map_NavPoint",
	strViewMode = "map",
	tTools = { extra = "Map_Current" },
}

local function ZoneId(z, k)
	if type(z) == "table" then
		return z.id or z.nId or z.nZoneId or z.idZone or z.Index or (type(k) == "number" and k or nil)
	elseif type(z) == "number" then
		return z
	end
	return nil
end

local function ZoneName(z, id)
	if type(z) == "table" then
		return z.strName or z.Name or z.strZoneName or z.strFullName
	end
	return nil
end

function tMapProvider.GetCategories(self, tPanel)
	return { { key = "all", label = L("Map_AllZones") } }
end

-- Alle Zonen; falls GetAllZoneInfo nichts liefert, über die Kontinente sammeln
function tMapProvider.GetEntries(self, tPanel, key)
	local tOut, tSeen = {}, {}
	local function AddZones(tZones)
		for k, z in pairs(tZones or {}) do
			local id = ZoneId(z, k)
			if id and not tSeen[id] then
				tSeen[id] = true
				table.insert(tOut, { key = id, id = id, label = (ZoneName(z) or L("Map_Zone")).." ("..tostring(id)..")" })
			end
		end
	end
	AddZones(Call(tPanel.wMap, "GetAllZoneInfo"))
	if #tOut == 0 then
		for _, c in pairs(Call(tPanel.wMap, "GetContinents") or {}) do
			local strName = (type(c) == "table") and (c.strName or c.Name) or c
			local tInfo = Call(tPanel.wMap, "GetContinentInfo", strName)
			AddZones(type(tInfo) == "table" and (tInfo.arZones or tInfo.tZones or tInfo.zones) or nil)
		end
	end
	table.sort(tOut, SortByLabel)
	return tOut
end

-- Modus 2 = "Scaled": ganze Zone zentriert eingepasst.
-- Erst setzen, wenn die Zone geladen ist, sonst springt die Karte auf Modus 1 (Maximalzoom, oben links).
-- Laut Doku-Enum: SuperPanning, Panning, Scaled, Continent, ... -> Wert aus dem Client holen
local function MapModeScaled()
	if ZoneMapWindow and type(ZoneMapWindow.CodeEnumDisplayMode) == "table" and ZoneMapWindow.CodeEnumDisplayMode.Scaled then
		return ZoneMapWindow.CodeEnumDisplayMode.Scaled
	end
	return 2
end
local knMapReadyTicks = 40   -- max. 40 x 0,1 s warten

function EldanArchive:GLX_ShowZone(tPanel, nId, strName)
	Call(tPanel.wMap, "SetZone", nId)
	Call(tPanel.wMap, "ShowLabels", true)
	tPanel.wDetailTitle:SetText(strName or L("Map_ZoneN", tostring(nId)))
	tPanel.wDetailIcon:SetSprite("IconSprites:Icon_MapNode_Map_NavPoint")
	self:GLX_SetStatus(tPanel, L("Map_ZoneId", tostring(nId)))

	self.glxMapPanelId = tPanel.strId
	self.glxMapTicks = 0
	self.glxMapReadySeen = false
	if self.glxMapTimer then self.glxMapTimer:Stop() end
	self.glxMapTimer = ApolloTimer.Create(0.1, true, "GLX_OnMapReadyTick", self)
end

function EldanArchive:GLX_OnMapReadyTick()
	local tPanel = self:GetPanel(self.glxMapPanelId, true)
	self.glxMapTicks = (self.glxMapTicks or 0) + 1
	if not tPanel then
		self.glxMapTimer:Stop()
		return
	end
	local bReady = Call(tPanel.wMap, "IsZoneReady")
	if bReady ~= false then
		Call(tPanel.wMap, "SetDisplayMode", MapModeScaled())
		-- einen Tick nach "bereit" nochmals setzen, falls die Karte beim Laden zurücksetzt
		if self.glxMapReadySeen then
			self.glxMapTimer:Stop()
			return
		end
		self.glxMapReadySeen = true
	end
	if self.glxMapTicks >= knMapReadyTicks then
		Call(tPanel.wMap, "SetDisplayMode", MapModeScaled())
		self.glxMapTimer:Stop()
	end
end

function tMapProvider.OnSelect(self, tPanel, tEntry)
	self:GLX_ShowZone(tPanel, tEntry.id, tEntry.label)
end

function tMapProvider.OnTool(self, tPanel, strAction)
	if strAction ~= "extra" then return end
	local tCur = LibCall(GameLib, "GetCurrentZoneMap")
	local nId = ZoneId(tCur)
	if nId then
		self:GLX_ShowZone(tPanel, nId, ZoneName(tCur) or L("Map_Current"))
	else
		self:GLX_SetStatus(tPanel, L("Map_NoCurrent"))
	end
end

-----------------------------------------------------------------------------------------------
-- Anbindung an das Panel-System (<Id>OnLoad / OnOpen / OnClose)
-----------------------------------------------------------------------------------------------
local ktProviders = {
	AbilityDB = tAbilityProvider,
	ZoneLore  = tLoreProvider,
	NPCViewer = tCreatureProvider,
	MapViewer = tMapProvider,
}

for strId, tProvider in pairs(ktProviders) do
	local strPanelId = strId
	local tProv = tProvider
	EldanArchive[strPanelId.."OnLoad"]  = function(self) self:GLX_Setup(strPanelId, tProv) end
	EldanArchive[strPanelId.."OnOpen"]  = function(self) self:GLX_Open(strPanelId) end
	EldanArchive[strPanelId.."OnClose"] = function(self) self:GLX_Close(strPanelId) end
end
