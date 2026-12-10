-----------------------------------------------------------------------------------------------
-- Eldan Archive – Kern
-- Hauptfenster, Startseite, Panel-Verwaltung, Slash-Befehle, Eintrag im Interface-Menü
-----------------------------------------------------------------------------------------------
require "Window"
require "GameLib"

local EldanArchive = {}
local L = EldanArchiveLocale.L

local kstrAddonName  = "Eldan Archive"
local kstrToggleEvent = "EldanArchive_Toggle"
local kstrMenuIcon   = "Icon_Windows32_UI_CRB_InterfaceMenu_Lore"
local kstrHome       = "Home"
local knCubeCreature = 11098   -- Datenwürfel-Modell

-- Reihenfolge = Reihenfolge der Kacheln auf der Startseite
local ktPanelList = {
	{ id = "ItemDB",    label = "Panel_ItemDB",    desc = "Tile_ItemDB",    icon = "Icon_Windows32_UI_CRB_InterfaceMenu_Inventory" },
	{ id = "NPCViewer", label = "Panel_NPCViewer", desc = "Tile_NPCViewer", icon = "Icon_Windows32_UI_CRB_InterfaceMenu_GroupFinder" },
	{ id = "MapViewer", label = "Panel_MapViewer", desc = "Tile_MapViewer", icon = "Icon_Windows32_UI_CRB_InterfaceMenu_Map" },
	{ id = "AbilityDB", label = "Panel_AbilityDB", desc = "Tile_AbilityDB", icon = "Icon_Windows32_UI_CRB_InterfaceMenu_Abilities" },
	{ id = "ZoneLore",  label = "Panel_ZoneLore",  desc = "Tile_ZoneLore",  icon = "Icon_Windows32_UI_CRB_InterfaceMenu_Lore" },
}

-----------------------------------------------------------------------------------------------
-- Initialisierung
-----------------------------------------------------------------------------------------------
function EldanArchive:new(o)
	o = o or {}
	setmetatable(o, self)
	self.__index = self
	o.tPanels = {}          -- [strId] = { wnd = Fenster, ... }
	o.strActivePanel = nil
	return o
end

function EldanArchive:Init()
	Apollo.RegisterAddon(self, false, "", {})
end

function EldanArchive:OnLoad()
	-- Panels (Explorer.lua) können sich hier früh einklinken, z. B. Einheiten sammeln
	if type(self.GLX_InitGlobal) == "function" then
		self:GLX_InitGlobal()
	end
	self.xmlDoc = XmlDoc.CreateFromFile("Forms.xml")
	self.xmlDoc:RegisterCallback("OnDocumentReady", self)
end

function EldanArchive:OnDocumentReady()
	if not self.xmlDoc or not self.xmlDoc:IsLoaded() then
		return
	end

	Apollo.RegisterSlashCommand("eldan", "OnSlashCommand", self)
	Apollo.RegisterSlashCommand("ea", "OnSlashCommand", self)
	Apollo.RegisterEventHandler(kstrToggleEvent, "OnToggle", self)
	Apollo.RegisterEventHandler("InterfaceMenuListHasLoaded", "OnInterfaceMenuListHasLoaded", self)

	self:CreateMainWindow()
	self:OnInterfaceMenuListHasLoaded()
end

function EldanArchive:OnInterfaceMenuListHasLoaded()
	Event_FireGenericEvent("InterfaceMenuList_NewAddOn", L("Addon_Name"), { kstrToggleEvent, "", kstrMenuIcon })
end

-- Hilfsfunktion für die Panels (Explorer.lua, Items.lua)
function EldanArchive:GetPanel(strId, bTable)
	local tPanel = self.tPanels[strId]
	if not tPanel then return nil end
	if bTable then return tPanel end
	return tPanel.wnd
end

-----------------------------------------------------------------------------------------------
-- Hauptfenster
-----------------------------------------------------------------------------------------------
function EldanArchive:CreateMainWindow()
	self.wndMain = Apollo.LoadForm(self.xmlDoc, "EA_Main", nil, self)
	EldanArchiveLocale.LocalizeWindow(self.wndMain)
	self.wndContainer = self.wndMain:FindChild("Container")
	self.wndBack = self.wndMain:FindChild("BackButton")
	self.wndMain:Show(false, true)
	self:CreateHome()
	self:ShowPanel(kstrHome)
end

function EldanArchive:OnSlashCommand()
	self:OnToggle()
end

function EldanArchive:OnToggle()
	if not self.wndMain then return end
	local bShow = not self.wndMain:IsShown()
	self.wndMain:Show(bShow)
	if bShow then
		self.wndMain:ToFront()
	end
end

function EldanArchive:OnCloseSignal()
	self.wndMain:Show(false)
end

function EldanArchive:OnBackSignal()
	self:ShowPanel(kstrHome)
end

-----------------------------------------------------------------------------------------------
-- Startseite mit Kacheln
-----------------------------------------------------------------------------------------------
function EldanArchive:CreateHome()
	local wndHome = Apollo.LoadForm(self.xmlDoc, "EA_Home", self.wndContainer, self)
	EldanArchiveLocale.LocalizeWindow(wndHome)
	self.tPanels[kstrHome] = { wnd = wndHome }

	self.wndCube = wndHome:FindChild("Cube")
	if self.wndCube then
		self.wndCube:SetCostumeToCreatureId(knCubeCreature)
	end

	local wndGrid = wndHome:FindChild("TileGrid")
	for nIndex, tInfo in ipairs(ktPanelList) do
		local wndSlot = wndGrid:FindChild("Slot"..nIndex)
		if wndSlot then
			local wndTile = Apollo.LoadForm(self.xmlDoc, "EA_Tile", wndSlot, self)
			wndTile:SetData(tInfo.id)
			wndTile:FindChild("Title"):SetText(L(tInfo.label))
			wndTile:FindChild("Desc"):SetText(L(tInfo.desc))
			wndTile:FindChild("Icon"):SetSprite(tInfo.icon)
		end
	end
	wndHome:Show(false)
end

function EldanArchive:OnTileSignal(wndHandler, wndControl)
	local strId = wndHandler:GetData()
	if type(strId) == "string" then
		self:ShowPanel(strId)
	end
end

-----------------------------------------------------------------------------------------------
-- Panel-Verwaltung: Panels werden beim ersten Öffnen erzeugt
-----------------------------------------------------------------------------------------------
function EldanArchive:EnsurePanel(strId)
	if self.tPanels[strId] then
		return self.tPanels[strId]
	end
	local wnd = Apollo.LoadForm(self.xmlDoc, "GLXPanel", self.wndContainer, self)
	EldanArchiveLocale.LocalizeWindow(wnd)
	wnd:Show(false)
	self.tPanels[strId] = { wnd = wnd }
	local fOnLoad = self[strId.."OnLoad"]
	if type(fOnLoad) == "function" then
		fOnLoad(self)
	end
	return self.tPanels[strId]
end

function EldanArchive:ShowPanel(strId)
	if self.strActivePanel and self.strActivePanel ~= strId then
		local tOld = self.tPanels[self.strActivePanel]
		local fOnClose = self[self.strActivePanel.."OnClose"]
		if type(fOnClose) == "function" then fOnClose(self) end
		if tOld then tOld.wnd:Show(false) end
	end

	local tPanel = self:EnsurePanel(strId)
	self.strActivePanel = strId
	tPanel.wnd:Show(true)
	self.wndBack:Show(strId ~= kstrHome)

	local fOnOpen = self[strId.."OnOpen"]
	if type(fOnOpen) == "function" then fOnOpen(self) end
end

-----------------------------------------------------------------------------------------------
-- Datenwürfel: nur mit gedrückter linker Maustaste drehen
-----------------------------------------------------------------------------------------------
function EldanArchive:StopCubeSpin()
	if self.wndCube then
		self.wndCube:ToggleLeftSpin(false)
		self.wndCube:ToggleRightSpin(false)
	end
end

function EldanArchive:OnCubeMouseDown(wndHandler, wndControl, eMouseButton, nX, nY)
	if wndHandler ~= wndControl then return end
	local nLeftButton = (GameLib.CodeEnumInputMouse and GameLib.CodeEnumInputMouse.Left) or 0
	if eMouseButton == nLeftButton then
		self.bCubeDragging = true
		self.nCubeX = nX
	end
end

function EldanArchive:OnCubeMouseUp(wndHandler, wndControl)
	if wndHandler ~= wndControl then return end
	self.bCubeDragging = false
	self:StopCubeSpin()
end

function EldanArchive:OnCubeMouseMove(wndHandler, wndControl, nX, nY)
	if not self.bCubeDragging or not self.wndCube then return end
	local nMoved = nX - (self.nCubeX or nX)
	self.nCubeX = nX
	if nMoved > 1 then
		self.wndCube:ToggleLeftSpin(false)
		self.wndCube:ToggleRightSpin(true)
	elseif nMoved < -1 then
		self.wndCube:ToggleRightSpin(false)
		self.wndCube:ToggleLeftSpin(true)
	end
	if self.timerCube then self.timerCube:Stop() end
	self.timerCube = ApolloTimer.Create(0.12, false, "StopCubeSpin", self)
end

-----------------------------------------------------------------------------------------------
local EldanArchiveInstance = EldanArchive:new()
EldanArchiveInstance:Init()
