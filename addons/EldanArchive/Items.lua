-----------------------------------------------------------------------------------------------
-- Eldan Archive – Gegenstands-Datenbank
-- Läuft über das generische Explorer-Panel (Explorer.lua): Liste links, Suche, Detail mit
-- 3D-Vorschau am eigenen Charakter, Tooltip beim Überfahren.
-----------------------------------------------------------------------------------------------
require "Item"

local EldanArchive = Apollo.GetAddon("Eldan Archive")
local L = EldanArchiveLocale.L

local knScanMax     = 100000   -- höchste Item-ID, die geprüft wird
local knScanPerTick = 2000     -- IDs pro Timer-Tick

-- Textfarben je Qualität (Farbnamen des Clients)
local ktQualityColor = {}
local ktQualityName = {}
if Item and type(Item.CodeEnumItemQuality) == "table" then
	for strName, nValue in pairs(Item.CodeEnumItemQuality) do
		ktQualityColor[nValue] = "ItemQuality_"..strName
		ktQualityName[nValue] = strName
	end
end

local function Safe(obj, strMethod, ...)
	if obj == nil then return nil end
	local bOk, fMethod = pcall(function() return obj[strMethod] end)
	if not bOk or type(fMethod) ~= "function" then return nil end
	local tRes = { pcall(fMethod, obj, ...) }
	if tRes[1] then return unpack(tRes, 2) end
	return nil
end

local function ItemById(nId)
	if not Item or type(Item.GetDataFromId) ~= "function" then return nil end
	local bOk, item = pcall(Item.GetDataFromId, nId)
	if bOk then return item end
	return nil
end

local function CategoryOf(item)
	for _, strMethod in ipairs({ "GetItemCategoryName", "GetItemFamilyName", "GetItemTypeName" }) do
		local str = Safe(item, strMethod)
		if type(str) == "string" and str ~= "" then return str end
	end
	return L("Items_NoCategory")
end

local function ByLabel(a, b)
	return string.lower(tostring(a.label)) < string.lower(tostring(b.label))
end

-----------------------------------------------------------------------------------------------
-- Provider
-----------------------------------------------------------------------------------------------
local tItemProvider = {
	strCategoryHeader = "Common_Categories",
	strDefaultIcon = "Icon_Windows32_UI_CRB_InterfaceMenu_Inventory",
	strViewMode = "preview",
	tTools = { show = "Items_Sheathe", extra = "Items_ResetPreview", rotate = true },
}

function tItemProvider.OnLoad(self, tPanel)
	tPanel.tItems = {}
	tPanel.tCount = {}
	tPanel.nNextId = 1
	tPanel.bScanDone = false
	tPanel.bSheathed = true
	self.strItemPanelId = tPanel.strId
end

function tItemProvider.OnOpen(self, tPanel)
	if not tPanel.bPreviewReady then
		self:Items_ResetPreview(tPanel)
		tPanel.bPreviewReady = true
	end
	if not tPanel.bScanDone and not tPanel.bBusy then
		tPanel.bBusy = true
		self:GLX_SetStatus(tPanel, L("Items_Scanning"))
		self.timerItemScan = ApolloTimer.Create(0.05, true, "Items_OnScanTick", self)
	end
end

function EldanArchive:Items_OnScanTick()
	local tPanel = self:GetPanel(self.strItemPanelId, true)
	if not tPanel then
		if self.timerItemScan then self.timerItemScan:Stop() end
		return
	end

	local nLast = math.min(tPanel.nNextId + knScanPerTick - 1, knScanMax)
	for nId = tPanel.nNextId, nLast do
		local item = ItemById(nId)
		if item then
			local strName = Safe(item, "GetName")
			if type(strName) == "string" and strName ~= "" then
				local strCategory = CategoryOf(item)
				local eQuality = Safe(item, "GetItemQuality")
				table.insert(tPanel.tItems, {
					key      = nId,
					id       = nId,
					label    = strName,
					icon     = Safe(item, "GetIcon"),
					color    = ktQualityColor[eQuality],
					quality  = eQuality,
					category = strCategory,
				})
				tPanel.tCount[strCategory] = (tPanel.tCount[strCategory] or 0) + 1
			end
		end
	end
	tPanel.nNextId = nLast + 1
	self:GLX_SetStatus(tPanel, L("Items_ScanPct", math.floor(nLast / knScanMax * 100), #tPanel.tItems))

	if nLast >= knScanMax then
		self.timerItemScan:Stop()
		self.timerItemScan = nil
		tPanel.bScanDone = true
		tPanel.bBusy = false
		table.sort(tPanel.tItems, ByLabel)
		self:GLX_BuildCategories(tPanel)
	end
end

function tItemProvider.GetCategories(self, tPanel)
	if not tPanel.bScanDone then return {} end
	local tCats = {}
	for strCategory, nCount in pairs(tPanel.tCount) do
		table.insert(tCats, { key = strCategory, label = string.format("%s (%d)", strCategory, nCount) })
	end
	table.sort(tCats, ByLabel)
	table.insert(tCats, 1, { key = "*", label = L("Items_All", #tPanel.tItems) })
	return tCats
end

function tItemProvider.GetEntries(self, tPanel, key)
	if key == "*" then return tPanel.tItems end
	local tOut = {}
	for _, tEntry in ipairs(tPanel.tItems) do
		if tEntry.category == key then
			table.insert(tOut, tEntry)
		end
	end
	return tOut
end

function EldanArchive:Items_ResetPreview(tPanel)
	local unitPlayer = GameLib.GetPlayerUnit()
	if unitPlayer then
		tPanel.wPreview:SetCostume(unitPlayer)
	end
	tPanel.wPreview:SetSheathed(tPanel.bSheathed)
end

function tItemProvider.OnSelect(self, tPanel, tEntry)
	local item = ItemById(tEntry.id)
	if not item then return end

	-- Umschalt-Klick: Link in den Chat
	if Apollo.IsShiftKeyDown() then
		Event_FireGenericEvent("ItemLink", item)
		return
	end

	tPanel.wPreview:SetItem(item)
	tPanel.wDetailTitle:SetText(tEntry.label)
	if tEntry.color then tPanel.wDetailTitle:SetTextColor(tEntry.color) end
	tPanel.wDetailIcon:SetSprite(tEntry.icon or tItemProvider.strDefaultIcon)

	local nLevel = Safe(item, "GetRequiredLevel")
	local strInfo = string.format("ID %d · %s", tEntry.id, tostring(tEntry.category))
	if nLevel and nLevel > 0 then
		strInfo = strInfo.." · "..L("Items_Level", nLevel)
	end
	self:GLX_SetStatus(tPanel, strInfo)
end

function tItemProvider.OnHover(self, tPanel, tEntry, wndControl)
	local item = ItemById(tEntry.id)
	if item and Tooltip and type(Tooltip.GetItemTooltipForm) == "function" then
		pcall(Tooltip.GetItemTooltipForm, self, wndControl, item, { bPrimary = true, bSelling = false })
	end
end

function tItemProvider.OnTool(self, tPanel, strAction)
	if strAction == "show" then
		tPanel.bSheathed = not tPanel.bSheathed
		tPanel.wPreview:SetSheathed(tPanel.bSheathed)
	elseif strAction == "extra" then
		self:Items_ResetPreview(tPanel)
		tPanel.wDetailTitle:SetText("")
		tPanel.wDetailIcon:SetSprite("")
	end
end

-----------------------------------------------------------------------------------------------
-- Anbindung an das Panel-System
-----------------------------------------------------------------------------------------------
function EldanArchive:ItemDBOnLoad()  self:GLX_Setup("ItemDB", tItemProvider) end
function EldanArchive:ItemDBOnOpen()  self:GLX_Open("ItemDB") end
function EldanArchive:ItemDBOnClose() self:GLX_Close("ItemDB") end
