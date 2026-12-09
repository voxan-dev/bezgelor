-----------------------------------------------------------------------------------------------
-- Client Lua Script for ChallengeLog
-- Copyright (c) NCsoft. All rights reserved
-----------------------------------------------------------------------------------------------

-----------------------------------------------------------------------------------------------
-- Copyright 2014 (c) Jos_eu. All rights reserved
-- This file is part of UnitedDialogs.
--
-- UnitedDialogs is free software: you can redistribute it and/or modify it under the terms of 
-- the GNU General Public License as published by the Free Software Foundation, either version 3
-- of the License, or (at your option) any later version.
--
-- UnitedDialogs is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; 
-- without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. 
-- See the GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License along with Foobar. 
-- If not, see http://www.gnu.org/licenses/
-----------------------------------------------------------------------------------------------

require "Window"
require "DialogSys"
require "Quest"
require "DialogResponse"
require "CommDialog"
require "Item"

local type, tostring, string = type, tostring, string
local ipairs, pairs, select = ipairs, pairs, select
local Dev, t2s, o2s, mt2s, explode, PrintObj, SPrint, CPrint

local function getKey(name)
	name = string.upper(name)
	local nameToKeyConv = { LBUTTON = 1, RBUTTON = 2, CANCEL = 3, MBUTTON = 4, BACK = 8, TAB = 9, CLEAR = 12, RETURN = 13, SHIFT = 16, CONTROL = 17, MENU = 18, PAUSE = 19, CAPITAL = 20, ESCAPE = 27, SPACE = 32, PRIOR = 33, NEXT = 34, END = 35, HOME = 36, LEFT = 37, UP = 38, RIGHT = 39, DOWN = 40, SELECT = 41, PRINT = 42, EXECUTE = 43, SNAPSHOT = 44, INSERT = 45, DELETE = 46, HELP = 47, ["0"] = 48, ["1"] = 49, ["2"] = 50, ["3"] = 51, ["4"] = 52, ["5"] = 53, ["6"] = 54, ["7"] = 55, ["8"] = 56, ["9"] = 57, A = 65, B = 66, C = 67, D = 68, E = 69, F = 70, G = 71, H = 72, I = 73, J = 74, K = 75, L = 76, M = 77, N = 78, O = 79, P = 80, Q = 81, R = 82, S = 83, T = 84, U = 85, V = 86, W = 87, X = 88, Y = 89, Z = 90, LWIN = 91, RWIN = 92, APPS = 93, NUMPAD0 = 96, NUMPAD1 = 97, NUMPAD2 = 98, NUMPAD3 = 99, NUMPAD4 = 100, NUMPAD5 = 101, NUMPAD6 = 102, NUMPAD7 = 103, NUMPAD8 = 104, NUMPAD9 = 105, MULTIPLY = 106, ADD = 107, SEPARATOR = 108, SUBTRACT = 109, DECIMAL = 110, DIVIDE = 111, F1 = 112, F2 = 113, F3 = 114, F4 = 115, F5 = 116, F6 = 117, F7 = 118, F8 = 119, F9 = 120, F10 = 121, F11 = 122, F12 = 123, F13 = 124, F14 = 125, F15 = 126, F16 = 127, F17 = 128, F18 = 129, F19 = 130, F20 = 131, F21 = 132, F22 = 133, F23 = 134, F24 = 135, NUMLOCK = 144, SCROLL = 145, LSHIFT = 160, LCONTROL = 162, LMENU = 164, RSHIFT = 161, RCONTROL = 163, RMENU = 165}
	local key = nameToKeyConv[name]
	if key == nil then key = 0 end
	return key
end

local UnitedDialogs = {}
UnitedDialogsInst = nil

-- TODO Hardcoded Colors for Items
local karEvalColors = 
{
	[Item.CodeEnumItemQuality.Inferior] 		= ApolloColor.new("ItemQuality_Inferior"),
	[Item.CodeEnumItemQuality.Average] 			= ApolloColor.new("ItemQuality_Average"),
	[Item.CodeEnumItemQuality.Good] 			= ApolloColor.new("ItemQuality_Good"),
	[Item.CodeEnumItemQuality.Excellent] 		= ApolloColor.new("ItemQuality_Excellent"),
	[Item.CodeEnumItemQuality.Superb] 			= ApolloColor.new("ItemQuality_Superb"),
	[Item.CodeEnumItemQuality.Legendary] 		= ApolloColor.new("ItemQuality_Legendary"),
	[Item.CodeEnumItemQuality.Artifact]		 	= ApolloColor.new("ItemQuality_Artifact"),
}

local kcrDefaultOptionColor = ApolloColor.new("white")
local kcrHighlightOptionColor = ApolloColor.new(110/255, 255/255, 72/255, 1.0)
local kcrSelectedOptionColor = ApolloColor.new("xkcdBabyBlue")

local ktConToUI =
{
	{ "CRB_Basekit:kitFixedProgBar_1", "ff9aaea3", Apollo.GetString("QuestLog_Trivial") },
	{ "CRB_Basekit:kitFixedProgBar_2", "ff37ff00", Apollo.GetString("QuestLog_Easy") },
	{ "CRB_Basekit:kitFixedProgBar_3", "ff46ffff", Apollo.GetString("QuestLog_Simple") },
	{ "CRB_Basekit:kitFixedProgBar_4", "ff3052fc", Apollo.GetString("QuestLog_Standard") },
	{ "CRB_Basekit:kitFixedProgBar_5", "ffffffff", Apollo.GetString("QuestLog_Average") },
	{ "CRB_Basekit:kitFixedProgBar_6", "ffffd400", Apollo.GetString("QuestLog_Moderate") },
	{ "CRB_Basekit:kitFixedProgBar_7", "ffff6a00", Apollo.GetString("QuestLog_Tough") },
	{ "CRB_Basekit:kitFixedProgBar_8", "ffff0000", Apollo.GetString("QuestLog_Hard") },
	{ "CRB_Basekit:kitFixedProgBar_9", "fffb00ff", Apollo.GetString("QuestLog_Impossible") }
}

local kcrTextFonts = 
{
	"CRB_Dialog",
  "CRB_Interface9",
  "CRB_Interface10",
	"CRB_Interface11",
 	"CRB_Interface12",
	"CRB_Interface14",
	"CRB_Interface16",
}

local karCommPlacementLocationA = { -425, 475, 75, 650 }
local karCommPlacementLocationB = { -250, 0, 250, 175 }
local karCommPlacementLocationC = { -250, 750, 250, 920 }

local fCommDisplayDrawText = nil
local fDatachronOnNpcBubbleFade = nil
local fHelperGenerateChatMessage = nil

local aCommDisplay = nil
local aDatachron = nil
local aChatLog = nil

function UnitedDialogs:new(o)
	o = o or {}
	setmetatable(o, self)
	self.__index = self

	return o
end

function UnitedDialogs:Init()
	local bHasConfigureFunction = true
	local strConfigureButtonText = "UnitedDialogs"
	local tDependencies = {
		-- "CommDisplay",
	}
	
	-- communication frame default locations have to be adjusted depending on screen resolution
	-- frame anchors are 0.5, 0, 0.5, 0, so we have to set top and bottom according to screen resolution
	local tMax = Apollo.GetDisplaySize()
	local nHeight, nWidth = tMax.nHeight, tMax.nWidth
	
	-- location A should be left to the player character
	local nHelp = nHeight/2 - 175
	karCommPlacementLocationA = { -425, nHelp, 75, nHelp + 175 }
	
	-- location B should be centered on top screen
  karCommPlacementLocationB = { -250, 0, 250, 175 }
	
	-- location C should be centered below the player character
	nHelp = ((nHeight/4) * 3)
  karCommPlacementLocationC = { -250, nHelp - 175, 250, nHelp}
	
	self:LoadDefaultSettings()
	
	Apollo.RegisterAddon(self, bHasConfigureFunction, strConfigureButtonText, tDependencies)
end

---------------------------------------------------------------------------------------------------
-- UnitedDialogs EventHandlers
---------------------------------------------------------------------------------------------------
function UnitedDialogs:OnLoad()
	self.xmlDoc = XmlDoc.CreateFromFile("UnitedDialogs.xml")
	--Apollo.RegisterEventHandler("InterfaceOptionsLoaded", "OnDocumentReady", self)
	self.xmlDoc:RegisterCallback("OnDocumentReady", self) 
		
	Dev = Apollo.GetPackage("Jos_eu:DevTools").tPackage
	t2s, o2s, mt2s, explode, PrintObj, SPrint, CPrint = Dev.t2s, Dev.o2s, Dev.mt2s, Dev.explode, Dev.PrintObj, Dev.SPrint, Dev.CPrint
end

function UnitedDialogs:OnDependencyError(strDependency, strError)
  return true
end

function UnitedDialogs:OnDocumentReady()
	if  self.xmlDoc == nil then --or not g_InterfaceOptionsLoaded then
		return
	end
	--Apollo.RemoveEventHandler("InterfaceOptionsLoaded", self)
	
	Apollo.RegisterSlashCommand("ud", "OnSlashCommand", self)
	--Apollo.RegisterSlashCommand("united", "OnSlashCommand", self)
	Apollo.RegisterSlashCommand("uniteddialogs", "OnSlashCommand", self)
	
	Apollo.LoadSprites("UI\\Dialog\\DialogSprites.xml") -- Old
	Apollo.RegisterEventHandler("Dialog_ShowState", "OnDialog_ShowState", self)
	Apollo.RegisterEventHandler("Dialog_Close", "OnDialog_Close", self)
	Apollo.RegisterEventHandler("SystemKeyDown", "OnSystemKeyDown", self)
	Apollo.RegisterEventHandler("ShowCommDisplay", "OnShowCommDisplay", self)
	Apollo.RegisterEventHandler("Communicator_ShowQueuedMsg",	"OnShowCommDisplay", self)
	Apollo.RegisterEventHandler("HideCommDisplay", "OnHideCommDisplay", self)
	Apollo.RegisterEventHandler("CloseCommDisplay", "OnCloseCommDisplay", self)
	Apollo.RegisterEventHandler("KeyBindingUpdated", "OnKeyBindingUpdated", self)
	--Apollo.RegisterEventHandler("KeyBindingKeyChanged", "OnKeyBindingKeyChanged", self)
	Apollo.RegisterEventHandler("InteractiveUnitChanged", "OnInteractiveUnitChanged", self)
	Apollo.RegisterEventHandler("CommDisplayQuestText", "OnCommDisplayQuestText", self)
	Apollo.RegisterEventHandler("CommDisplayRegularText", "OnCommDisplayRegularText", self)
	Apollo.RegisterEventHandler("UnitEnteredCombat", "OnEnteredCombat", self)
	Apollo.RegisterEventHandler("Tutorial_RequestUIAnchor", 				"OnTutorial_RequestUIAnchor", self)
	Apollo.RegisterTimerHandler("DialogUpdateTimer", "OnUpdateTimer", self)
	Apollo.RegisterTimerHandler("UnitedDialogs_RestoreGameInputTimer", "OnRestoreGameInputTimer", self)
	Apollo.RegisterTimerHandler("UnitedDialogs_PauseGameInputTimer", "OnPauseGameInputTimer", self)
	Apollo.RegisterTimerHandler("UnitedDialogs_ExtendCommFadeTimer", "OnExtendCommFadeTimer", self)
	
	
	self.wndPlayer = Apollo.LoadForm(self.xmlDoc, "PlayerWindow", nil, self)
	self.wndPlayer:ToFront()
	self.nWndPlayerLeft, self.nWndPlayerTop, self.nWndPlayerRight, self.nWndPlayerBottom = self.wndPlayer:GetAnchorOffsets()
	self.wndPlayer:Show(false, true)
	
	self.wndDetails = Apollo.LoadForm(self.xmlDoc, "DetailsWindow", nil, self)
	self.nWndDetailsLeft, self.nWndDetailsTop, self.nWndDetailsRight, self.nWndDetailsBottom = self.wndDetails:GetAnchorOffsets()
	self.wndDetails:Show(false, true)
	
	self.wndNpc = Apollo.LoadForm(self.xmlDoc, "NpcWindow", nil, self)
	self.nWndNpcLeft, self.nWndNpcTop, self.nWndNpcRight, self.nWndNpcBottom = self.wndNpc:GetAnchorOffsets()
	self.wndNpc:Show(false, true)

	self.wndItem = Apollo.LoadForm(self.xmlDoc, "ItemWindow", nil, self)
	self.nWndItemLeft, self.nWndItemTop, self.nWndItemRight, self.nWndItemBottom = self.wndItem:GetAnchorOffsets()
	self:PositionBubble(self.wndItem)
	self.wndItem:Show(false, true)
	
	self:HelperSetBGAlpha(true, true, true)

	Apollo.CreateTimer("DialogUpdateTimer", 0.050, true)
	Apollo.StopTimer("DialogUpdateTimer")
	Apollo.CreateTimer("UnitedDialogs_RestoreGameInputTimer", 0.250, false)
	Apollo.StopTimer("UnitedDialogs_RestoreGameInputTimer")
	Apollo.CreateTimer("UnitedDialogs_PauseGameInputTimer", self.tSettings.SafeKeybindsDelay or 0.250, false)
	Apollo.StopTimer("UnitedDialogs_PauseGameInputTimer")
	
	self.bRewardPicked = false
	
	self.InteractUnit = nil
	
	self.SubmitHandle = nil
	self.VendorHandle = nil
	self.GoodbyeHandle = nil
	self.ResponseHandles = nil
	
	self.CommCreatureId = 0
	self.CommMessageId = 0
	self.CommMessageTextLength = 0
	
	aDatachron = Apollo.GetAddon("Datachron")
	if not aDatachron then
		-- check for Super Minimum Datachron
		aDatachron = Apollo.GetAddon("SMDC")
	end
	if aDatachron and aDatachron.OnNpcBubbleFade then
		fDatachronOnNpcBubbleFade = aDatachron.OnNpcBubbleFade
		aDatachron.OnNpcBubbleFade = UnitedDialogs.DatachronOnNpcBubbleFadeHook
	else
		Print("UnitedDialogs]: Could not find the Carbine Datachron Addon! Can't alter communication call fade out delays.")
	end
	
	aCommDisplay = Apollo.GetAddon("CommDisplay")
	if aCommDisplay and aCommDisplay.DrawText then
		fCommDisplayDrawText = aCommDisplay.DrawText
		aCommDisplay.DrawText = UnitedDialogs.CommDisplayDrawTextHook
	else
		Print("UnitedDialogs]: Could not find the Carbine CommDisplay Addon! Can't alter communication call appearance.")
	end
	
	aChatLog = Apollo.GetAddon("ChatLog")
	if not aChatLog then
		aChatLog = Apollo.GetAddon("BetterChatLog")
	end
	if not aChatLog then
		aChatLog = Apollo.GetAddon("ChatFixed")
	end
	if not aChatLog then
		aChatLog = Apollo.GetAddon("ImprovedChatLog")
	end
	if not aChatLog then
		aChatLog = Apollo.GetAddon("FixedChatLog")
	end
	if aChatLog and aChatLog.HelperGenerateChatMessage then
		fHelperGenerateChatMessage = aChatLog.HelperGenerateChatMessage
		aChatLog.HelperGenerateChatMessage = UnitedDialogs.HelperGenerateChatMessageHook
	else
		Print("[UnitedDialogs]: Could not find a compatible ChatLog Addon! Can't alter chat bubble font.")
	end
	
	self:OnKeyBindingUpdated()
end

function UnitedDialogs:OnConfigure()
	self:ShowSettingsWindow()
end

function UnitedDialogs:OnRestoreGameInputTimer(strVarName, nCount)
	Apollo.StopTimer("UnitedDialogs_PauseGameInputTimer")
	Apollo.StopTimer("UnitedDialogs_RestoreGameInputTimer")
	GameLib.PauseGameActionInput(false)
	self.bPausedGameInput = false
	if self.DialogOpen == true and not self.bGameInputBugMessageShown then
			Print("[UnitedDialogs]: Oups, game input keys got re-enabled, but quest dialog was still open? Please report this to the addon author on curse.com.")
			self.bGameInputBugMessageShown  = true
	end
end

function UnitedDialogs:OnPauseGameInputTimer(strVarName, nCount)
	GameLib.PauseGameActionInput(true)	
	self.bPausedGameInput = true
	Apollo.StopTimer("UnitedDialogs_PauseGameInputTimer")
end

function UnitedDialogs:OnSlashCommand(cmd, arguments)
	if arguments == nil or arguments == "" then
		self:ShowSettingsWindow()
		return
	end
	
	local args = explode(arguments, ' ', 3)
	local s = string.lower(args[1])
	
	if s == "reset" then
		self:LoadDefaultSettings()
		self:OnKeyBindingUpdated()
		CPrint("[UnitedDialogs]: Default settings loaded!")
	elseif s == "pausedelay" then
		n = args[2]
		if n == nil then
			CPrint("[UnitedDialogs]: You need to give a delay between 50 and 2000 milliseconds. Example: /ud pausedelay 250")
			return
		end
		n = tonumber(args[2])
		if n < 50 or n > 2000 then
			CPrint("[UnitedDialogs]: Delay must be between 50 and 2000 milliseconds. Example: /ud pausedelay 250")
			return
		end
		self.tSettings.SafeKeybindsDelay = n / 1000
		CPrint("[UnitedDialogs]: Changed pause delay to: "..tostring(n))
		CPrint("[UnitedDialogs]: You must reload the UI for it to take effect. Type /reloadui")
	elseif s == "dev" then
		--PrintObj(self.wndDetails, 2)
		PrintObj(ChatSystemLib) --Apollo.GetDisplaySize())
	elseif s == "pk" then
		--self:PrintKeybinds()
		PrintObj(self:GetActionKeybinding(118).arInputs, 3)
	elseif s == "sk" then
		Print(GameLib.GetKeyBinding("Interact"))
		Print(self.InteractKeybind[1]..", "..self.InteractKeybind[2])
	else
		CPrint("[UnitedDialogs]: Unknown argument: "..arguments..". To open settings type /ud")
	end
end

function UnitedDialogs:PrintKeybinds()
	local arKeyBindings = GameLib.GetKeyBindings()
	for idx = 1,#arKeyBindings do
		local tBinding = arKeyBindings[idx]
		if not (tBinding.arInputs[1].eDevice == GameLib.CodeEnumInputDevice.Mouse and 
				   (tBinding.arInputs[1].nCode == 0 or tBinding.arInputs[1].nCode == 1)) then
			local device = tBinding.arInputs[1].eDevice
			local code = tBinding.arInputs[1].nCode
			local name = GameLib.GetInputKeyNameText(tBinding.arInputs[1])
			local modifier = tBinding.arInputs[1].eModifier
			local actionId, actionName = tBinding.idAction, tBinding.strActionLocalized
			local alternative = "<NoSecond>"
			if tBinding.arInputs[2] then
				alternative = GameLib.GetInputKeyNameText(tBinding.arInputs[2])
			end
			if name~="<Unbound>" then
				Print(device..", "..code.." "..modifier..", "..", "..name..", "..alternative..", "..actionId..", "..actionName)
			end
		end
	end
end

function UnitedDialogs:OnRestore(eLevel, tData)
	if tData ~= nil then
		if tData.Position ~= nil then
			self.tSettings.Position = tData.Position
		end
		if tData.Rewards ~= nil then
			self.tSettings.Rewards = tData.Rewards
		end
		if tData.Font ~= nil then --backwards compatibility to overtake setting
			self.tSettings.FontTextPlayer = tData.Font
			self.tSettings.FontTextNpc = tData.Font
		end
		if tData.FontTextPlayer ~= nil then
			self.tSettings.FontTextPlayer = tData.FontTextPlayer
		end
		if tData.FontTextNpc ~= nil then
			self.tSettings.FontTextNpc = tData.FontTextNpc
		end
		if tData.FontTextComm ~= nil then
			self.tSettings.FontTextComm = tData.FontTextComm
		end
		if tData.InteractComm ~= nil then
			self.tSettings.InteractComm = tData.InteractComm
		end
		if tData.InteractQuest ~= nil then
			self.tSettings.InteractQuest = tData.InteractQuest
		end
		if tData.SafeInteract ~= nil then
			self.tSettings.SafeInteract = tData.SafeInteract
		end
		if tData.InteractGlow ~= nil then
			self.tSettings.InteractGlow = tData.InteractGlow
		end
		if tData.UseKeybinds ~= nil then
			self.tSettings.UseKeybinds = tData.UseKeybinds
		end
		if tData.ResponseKeys ~= nil then
			self.tSettings.ResponseKeys = tData.ResponseKeys
		end
		if tData.GoodbyeKeys ~= nil then
			self.tSettings.GoodbyeKeys = tData.GoodbyeKeys
		end
		if tData.VendorKeys ~= nil then
			self.tSettings.VendorKeys = tData.VendorKeys
		end
		if tData.SafeKeybinds ~= nil then
			self.tSettings.SafeKeybinds = tData.SafeKeybinds
		end
		if tData.SafeRewardSelect ~= nil then
			self.tSettings.SafeRewardSelect = tData.SafeRewardSelect
		end
		if tData.CheckNumKeys ~= nil then
			self.tSettings.CheckNumKeys = tData.CheckNumKeys
		end
		if tData.PauseMoveTo ~= nil then
			self.tSettings.PauseMoveTo = tData.PauseMoveTo
		end
		if tData.SafeKeybindsDelay ~= nil then
			self.tSettings.SafeKeybindsDelay = tData.SafeKeybindsDelay
		end
		if tData.SubmitKeys ~= nil then
			self.tSettings.SubmitKeys = tData.SubmitKeys
		end
		if tData.InteractSubmit ~= nil then
			self.tSettings.InteractSubmit = tData.InteractSubmit
		end
		if tData.SafeClick ~= nil then
			self.tSettings.SafeClick = tData.SafeClick
		end
		if tData.UseCommPlacement ~= nil then
			self.tSettings.UseCommPlacement = tData.UseCommPlacement
		end
		if tData.CommPlacementQuestCombat ~= nil then
			self.tSettings.CommPlacementQuestCombat = tData.CommPlacementQuestCombat
		end
		if tData.CommPlacementQuest ~= nil then
			self.tSettings.CommPlacementQuest = tData.CommPlacementQuest
		end
		if tData.CommPlacementSimpleCombat ~= nil then
			self.tSettings.CommPlacementSimpleCombat = tData.CommPlacementSimpleCombat
		end
		if tData.CommPlacementSimple ~= nil then
			self.tSettings.CommPlacementSimple = tData.CommPlacementSimple
		end
		if tData.CommPlacementLocationC ~= nil then
			self.tSettings.CommPlacementLocationC = tData.CommPlacementLocationC
		end
		if tData.CommPlacementLocationB ~= nil then
			self.tSettings.CommPlacementLocationB = tData.CommPlacementLocationB
		end
		if tData.CommPlacementLocationA ~= nil then
			self.tSettings.CommPlacementLocationA = tData.CommPlacementLocationA
		end
		if tData.ShowDetailsBubble ~= nil then
			self.tSettings.ShowDetailsBubble = tData.ShowDetailsBubble
		end
		if tData.CommShowObjectives ~= nil then
			self.tSettings.CommShowObjectives = tData.CommShowObjectives
		end
		if tData.BubbleBGAlphaNpc ~= nil then
			self.tSettings.BubbleBGAlphaNpc = tData.BubbleBGAlphaNpc
		end
		if tData.BubbleBGAlphaPlayer ~= nil then
			self.tSettings.BubbleBGAlphaPlayer = tData.BubbleBGAlphaPlayer
		end
		if tData.BubbleBGAlphaDetails ~= nil then
			self.tSettings.BubbleBGAlphaDetails = tData.BubbleBGAlphaDetails
		end
		if tData.ExtendCommFadeTimerFixed ~= nil then
			self.tSettings.ExtendCommFadeTimerFixed = tData.ExtendCommFadeTimerFixed
		end
		if tData.ExtendCommFadeTimerFixedValue ~= nil then
			self.tSettings.ExtendCommFadeTimerFixedValue = tData.ExtendCommFadeTimerFixedValue
		end
		if tData.ExtendCommFadeTimerAuto ~= nil then
			self.tSettings.ExtendCommFadeTimerAuto = tData.ExtendCommFadeTimerAuto
		end
		if tData.CloseCommOnMouseClick ~= nil then
			self.tSettings.CloseCommOnMouseClick = tData.CloseCommOnMouseClick
		end
		if tData.CommExpandUpwards ~= nil then
			self.tSettings.CommExpandUpwards = tData.CommExpandUpwards
		end
		if tData.RewardsShowXP ~= nil then
			self.tSettings.RewardsShowXP = tData.RewardsShowXP
		end
	end
end

function UnitedDialogs:OnSave(eLevel)
    if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Character then
      return nil
    end
		return self.tSettings
end

function UnitedDialogs:OnKeyBindingUpdated()
	local arInputs = self:GetInteractKeybind()
	-- NOTICE: will only work for simple keybindings by now (like alphanum chars), won't work if a modifier key was set
	self.InteractKeybind = { getKey(GameLib.GetInputKeyNameText(arInputs[1])), GameLib.GetInputKeyNameText(arInputs[2])}
	if self.InteractKeybind == nil then
		Print("[UnitedDialogs]: Error - Could not get interact keybind!")
	end
	arInputs = self:GetInventoryKeybind()
	-- NOTICE: will only work for simple keybindings by now (like alphanum chars), won't work if a modifier key was set
	self.InventoryKeybind = { getKey(GameLib.GetInputKeyNameText(arInputs[1])), GameLib.GetInputKeyNameText(arInputs[2])}
	if self.InventoryKeybind == nil then
		Print("[UnitedDialogs]: Error - Could not get inventory keybind!")
	end
	arInputs = self:GetCharacterKeybind()
	-- NOTICE: will only work for simple keybindings by now (like alphanum chars), won't work if a modifier key was set
	self.CharacterKeybind = { getKey(GameLib.GetInputKeyNameText(arInputs[1])), GameLib.GetInputKeyNameText(arInputs[2])}
	if self.CharacterKeybind == nil then
		Print("[UnitedDialogs]: Error - Could not get character keybind!")
	end
	--[[arInputs = self:GetMouseLookKeybind()
	-- NOTICE: will only work for simple keybindings by now (like alphanum chars), won't work if a modifier key was set
	self.MouseLookKeybind = { getKey(GameLib.GetInputKeyNameText(arInputs[1])), GameLib.GetInputKeyNameText(arInputs[2])}
	if self.MouseLookKeybind == nil then
		Print("[UnitedDialogs]: Error - Could not get mouse look keybind!")
	end]]
end

function UnitedDialogs:OnKeyBindingKeyChanged(strKeybind)
	if strKeybind ~= Apollo.GetString("HUDAlert_Interact") then -- Interact Only
		return
	end

	local interactBind = GameLib.GetKeyBinding(Apollo.GetString("HUDAlert_Interact"))
	if interactBind == Apollo.GetString("HUDAlert_Unbound") then
		self.InteractKeybind = { Apollo.GetString("HUDAlert_Unbound"), Apollo.GetString("HUDAlert_Unbound")}
	else
		-- NOTICE: will only work for simple keybindings by now (like alphanum chars), won't work if a modifier key was set
		self.InteractKeybind = { getKey(interactBind), Apollo.GetString("HUDAlert_Unbound")}
	end
end

function UnitedDialogs:OnInteractiveUnitChanged(unitArg, strArg)
	self.InteractUnit = unitArg
end

function UnitedDialogs:OnCommDisplayRegularText(idMsg, idCreature, strMessageText, tLayout)
	self.CommCreatureId = idCreature or -1
	self.CommMessageId = idMsg
	
	if strMessageText then
		UnitedDialogsInst.CommMessageTextLength = string.len(strMessageText) or 0
	else
		UnitedDialogsInst.CommMessageTextLength = 0
	end
end

function UnitedDialogs:OnCommDisplayQuestText(idState, idQuest, bIsCommCall, tLayout)
	self.CommCreatureId = DialogSys.GetCommCreatureId() or -1
	self.CommMessageId = 0
	self.CommMessageTextLength = 0
end

function UnitedDialogs:OnEnteredCombat(unitChecked, bInCombat)
	if unitChecked == GameLib.GetPlayerUnit() then
		self.bPlayerInCombat = bInCombat
		
		if aCommDisplay and self.tSettings.UseCommPlacement then
			local wndCommDisplay = aCommDisplay.wndMain
			if wndCommDisplay:IsShown() then
				local bIsSimple = wndCommDisplay:FindChild("CloseBtn"):IsShown()
				local lLeft, lTop, _, _, _ = UnitedDialogs.HelperGetCommFrameLocation(bIsSimple, bInCombat)
				local nLeft, nTop, nRight, nBottom = wndCommDisplay:GetAnchorOffsets()
				local nHeight = nBottom - nTop
				local nWidth = nRight - nLeft
				wndCommDisplay:SetAnchorOffsets(lLeft, lTop, lLeft + nWidth, lTop + nHeight)
				--SPrint("%d %d %d %d", lLeft, lTop, lLeft + nWidth, lTop + nHeight)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Settings Methods
---------------------------------------------------------------------------------------------------
function UnitedDialogs:LoadDefaultSettings()
	if not self.tSettings then
		self.tSettings = {}
	end
	self.tSettings.Position  = "top"
	self.tSettings.Rewards = "small"
	self.tSettings.InteractQuest = true
	self.tSettings.InteractComm = true
	self.tSettings.SafeInteract = true
	self.tSettings.InteractGlow = true
	self.tSettings.UseKeybinds = false
	self.tSettings.ResponseKeys = { 49, 50, 51, 52, 53, 54, 55, 56, 57, 48} -- 1-9, 0
	self.tSettings.GoodbyeKeys = { 81, 71, 109 } -- Q, G, Num-Substract
	self.tSettings.VendorKeys = { 86, 106 } -- V, Num-Multiply
	self.tSettings.SubmitKeys = { 107 } -- Num-Add
	self.tSettings.SafeKeybinds = true
	self.tSettings.SafeRewardSelect = false
	self.tSettings.CheckNumKeys = true
	self.tSettings.FontTextNpc = "CRB_Dialog"
	self.tSettings.FontTextPlayer = "CRB_Dialog"
	self.tSettings.FontTextComm = "CRB_InterfaceMedium"
	self.tSettings.PauseMoveTo = false
	self.tSettings.SafeKeybindsDelay = 0.250
	self.tSettings.InteractSubmit = true
	self.tSettings.SafeClick = false
	self.tSettings.CommPlacementLocationA = { karCommPlacementLocationA[1], karCommPlacementLocationA[2], karCommPlacementLocationA[3], karCommPlacementLocationA[4] }
	self.tSettings.CommPlacementLocationB = { karCommPlacementLocationB[1], karCommPlacementLocationB[2], karCommPlacementLocationB[3], karCommPlacementLocationB[4] }
	self.tSettings.CommPlacementLocationC = { karCommPlacementLocationC[1], karCommPlacementLocationC[2], karCommPlacementLocationC[3], karCommPlacementLocationC[4] }
	self.tSettings.CommPlacementSimple = 2
	self.tSettings.CommPlacementSimpleCombat = 1
	self.tSettings.CommPlacementQuest = 0
	self.tSettings.CommPlacementQuestCombat = 0
	self.tSettings.UseCommPlacement = true
	self.tSettings.ShowDetailsBubble = true
	self.tSettings.CommShowObjectives = true
	self.tSettings.BubbleBGAlphaNpc = 95
	self.tSettings.BubbleBGAlphaPlayer = 95
	self.tSettings.BubbleBGAlphaDetails = 95
	self.tSettings.ExtendCommFadeTimerFixed = false
	self.tSettings.ExtendCommFadeTimerFixedValue = 0
	self.tSettings.ExtendCommFadeTimerAuto = true
	self.tSettings.CloseCommOnMouseClick = true
	self.tSettings.CommExpandUpwards = { false, true, false }
	self.tSettings.RewardsShowXP = true
end

function UnitedDialogs:GetActionKeybinding(idAction)
	local arKeyBindings = GameLib.GetKeyBindings()
	for idx = 1,#arKeyBindings do
		if arKeyBindings[idx].idAction == idAction then
			return arKeyBindings[idx]
		end
	end
	return nil
end

function UnitedDialogs:GetInteractKeybind()
	--local key = GameLib.GetKeyBinding("Interact") -- would give first key only, not second
	local tBinding = self:GetActionKeybinding(12) -- 12 = Interact, default: F-Key
	if tBinding then
		return tBinding.arInputs
	else
		return { eDevice=GameLib.CodeEnumInputDevice.Keyboard, nCode = 33, eModifier = 0 } -- fallback to F-Key
	end
end

function UnitedDialogs:GetInventoryKeybind()
	--local key = GameLib.GetKeyBinding("Inventory") -- would give first key only, not second
	local tBinding = self:GetActionKeybinding(4) -- 4 = Inventory, default: I-Key
	if tBinding then
		return tBinding.arInputs
	else
		return { eDevice=GameLib.CodeEnumInputDevice.Keyboard, nCode = 23, eModifier = 0 } -- fallback to I-Key
	end
end

function UnitedDialogs:GetCharacterKeybind()
	--local key = GameLib.GetKeyBinding("Character") -- would give first key only, not second
	local tBinding = self:GetActionKeybinding(3) -- 3 = Character, default: P-Key
	if tBinding then
		return tBinding.arInputs
	else
		return { eDevice=GameLib.CodeEnumInputDevice.Keyboard, nCode = 25, eModifier = 0 } -- fallback to P-Key
	end
end

--[[function UnitedDialogs:GetMouseLookKeybind()
	--local key = GameLib.GetKeyBinding("MouseLook") -- would give first key only, not second
	local tBinding = self:GetActionKeybinding(205) -- 205 = Mouse Look Hold, 118 = Mouse Look toggle, default: ^-Key / strg-^
	if tBinding then
		return tBinding.arInputs
	else
		return { eDevice=GameLib.CodeEnumInputDevice.Keyboard, nCode = 41, eModifier = 0 } -- fallback to ^-Key
	end
end]]

function UnitedDialogs.HelperGetCommFrameLocation(bIsSimple, bInCombat)
	local tSettings = UnitedDialogsInst.tSettings
	local nLeft, nTop, nRight, nBottom, nFrame
	if bInCombat then
		if bIsSimple then
			if tSettings.CommPlacementSimpleCombat == 0 then
				--return unpack(tSettings.CommPlacementLocationA), 0
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationA)
				nFrame = 0
			elseif tSettings.CommPlacementSimpleCombat == 2 then
				--return unpack(tSettings.CommPlacementLocationC), 2
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationC)
				nFrame = 2
			else
				--return unpack(tSettings.CommPlacementLocationB), 1
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationB)
				nFrame = 1
			end
		else
			if tSettings.CommPlacementQuestCombat == 0 then
				--return unpack(tSettings.CommPlacementLocationA), 0
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationA)
				nFrame = 0
			elseif tSettings.CommPlacementQuestCombat == 2 then
				--return unpack(tSettings.CommPlacementLocationC), 2
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationC)
				nFrame = 2
			else
				--return unpack(tSettings.CommPlacementLocationB), 1
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationB)
				nFrame = 1
			end
		end
	else
		if bIsSimple then
			if tSettings.CommPlacementSimple == 0 then
				--return unpack(tSettings.CommPlacementLocationA), 0
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationA)
				nFrame = 0
			elseif tSettings.CommPlacementSimple == 2 then
				--return unpack(tSettings.CommPlacementLocationC), 2
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationC)
				nFrame = 2
			else
				--return unpack(tSettings.CommPlacementLocationB), 1
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationB)
				nFrame = 1
			end
		else
			if tSettings.CommPlacementQuest == 0 then
				--return unpack(tSettings.CommPlacementLocationA), 0
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationA)
				nFrame = 0
			elseif tSettings.CommPlacementQuest == 2 then
				--return unpack(tSettings.CommPlacementLocationC), 2
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationC)
				nFrame = 2
			else
				--return unpack(tSettings.CommPlacementLocationB), 1
				nLeft, nTop, nRight, nBottom = unpack(tSettings.CommPlacementLocationB)
				nFrame = 1
			end
		end
	end
	return nLeft, nTop, nRight, nBottom, nFrame
end

---------------------------------------------------------------------------------------------------
-- ChatLog Methods
---------------------------------------------------------------------------------------------------
local kstrColorChatRegular 		= "ff7fffb9"
local kstrColorChatShout		= "ffd9eef7"
local kstrColorChatRoleplay 	= "ff58e3b0"
local kstrColorNonSelectedEntry = "UI_BtnTextHoloNormal"
local kstrBubbleFont 			= "CRB_Dialog"
local kstrDialogFont 			= "CRB_Dialog"
local kstrDialogFontRP 			= "CRB_Dialog_I"

function UnitedDialogs.HelperGenerateChatMessageHook(self, tQueuedMessage)
	if tQueuedMessage.xml then
		return
	end

	local xmlBubble = nil
	local tMessage = tQueuedMessage.tMessage
	local bBubble = tMessage.bShowChatBubble
	if bBubble == true then
		xmlBubble = XmlDoc.new() -- This is the speech bubble form
		xmlBubble:AddLine("", crChannel, self.strFontOption, "Center")

		for idx, tSegment in ipairs( tMessage.arMessageSegments ) do
			local strText = tSegment.strText
			local bAlien = tSegment.bAlien or tMessage.bCrossFaction
			local bShow = false

			if self.eRoleplayOption == 3 then
				bShow = not tSegment.bRolePlay
			elseif self.eRoleplayOption == 2 then
				bShow = tSegment.bRolePlay
			else
				bShow = true;
			end

			if bShow then
				local crBubbleText = kstrColorChatRegular
				local strChatFont = self.strFontOption
				local strBubbleFont = UnitedDialogsInst.tSettings.FontTextNpc --self.strFontOption
				local tLink = {}


				if tSegment.uItem ~= nil then -- item link
					-- replace me with correct colors
					strText = String_GetWeaselString(Apollo.GetString("CRB_Brackets"), tSegment.uItem:GetName())
					crBubbleText = ApolloColor.new("white")

				elseif tSegment.uQuest ~= nil then -- quest link
					-- replace me with correct colors
					strText = String_GetWeaselString(Apollo.GetString("CRB_Brackets"), tSegment.uQuest:GetTitle())
					crBubbleText = ApolloColor.new("green")

				elseif tSegment.uArchiveArticle ~= nil then -- archive article
					-- replace me with correct colors
					strText = String_GetWeaselString(Apollo.GetString("CRB_Brackets"), tSegment.uArchiveArticle:GetTitle())
					crBubbleText = ApolloColor.new("ffb7a767")
					
				elseif tSegment.tNavPoint ~= nil then
					-- replace me with correct colors
					strText = String_GetWeaselString(Apollo.GetString("CRB_Brackets"), "NavPoint")
					crBubbleText = ApolloColor.new("blue")
					
				else
					if tSegment.bRolePlay then
						crBubbleText = kstrColorChatRoleplay
						strBubbleFont = kstrDialogFontRP
					end

					if bAlien or tSegment.bProfanity then -- Weak filter. Note only profanity is scrambled.
						strBubbleFont = self.strAlienFontOption
					end
				end

				if xmlBubble then
					xmlBubble:AppendText(strText, crBubbleText, strBubbleFont) -- Format for bubble; regular
				end
			end
		end
		tMessage.bShowChatBubble = false
	end
	
	fHelperGenerateChatMessage(self, tQueuedMessage)
	tMessage.bShowChatBubble = bBubble
	if xmlBubble then
		tQueuedMessage.xmlBubble = xmlBubble
	end
end

---------------------------------------------------------------------------------------------------
-- CommDisplay Methods
---------------------------------------------------------------------------------------------------
 function UnitedDialogs.CommDisplayDrawTextHook(self, strMessageText, strSubTitleText, bIsCommCall, tLayout, idCreature, idState, idQuest)
	--Print("UD: CommDisplayDrawTextHook")
	--UnitedDialogsInst.CommCreatureId = idCreature
	
	local tSettings = UnitedDialogsInst.tSettings
	local bIsSimple = self.wndMain:FindChild("CloseBtn"):IsShown()
	local nCommFrame = 0
	
	if tSettings.UseCommPlacement then
		self.tDefaultOffsets[1], self.tDefaultOffsets[2], self.tDefaultOffsets[3], self.tDefaultOffsets[4], nCommFrame = UnitedDialogs.HelperGetCommFrameLocation(bIsSimple, UnitedDialogsInst.bPlayerInCombat)
	end
	
	fCommDisplayDrawText(self, strMessageText, strSubTitleText, bIsCommCall, tLayout, idCreature, idState, idQuest)
	
	local newFont = tSettings.FontTextComm
	
	local bResize = false
	local wndDialogText = false
	local wndRewardsContainer = false
	
	if newFont and newFont ~= "CRB_InterfaceMedium" then
		local strLeftOrRight = "Left"
		local strSubtitleAppend = ""
		local strTextColor = "ff8096a8"
		
		if tLayout and tLayout.ePortraitPlacement == CommunicatorLib.CommunicatorPortraitPlacement_Right then
			strLeftOrRight = "Right"
		end
		if bIsCommCall then
			strTextColor = "ff62b383"
		end
		if strSubTitleText and strSubTitleText ~= "" then
			strSubtitleAppend = string.format("<P Font=\"CRB_InterfaceLarge_B\" TextColor=\"%s\" Align=\"%s\">%s</P>", strTextColor, strLeftOrRight, strSubTitleText)
		end
		
		if not wndDialogText then
			wndDialogText = self.wndMain:FindChild("DialogText")
		end
		
		wndDialogText:SetAML(string.format("%s<P Font=\""..newFont.."\" TextColor=\"%s\" Align=\"%s\">%s</P>", strSubtitleAppend, strTextColor, strLeftOrRight, strMessageText))
		--wndDialogText:SetAML(string.format("%s<P Font=\"CRB_Interface12\" TextColor=\"%s\" Align=\"%s\">%s</P>", strSubtitleAppend, strTextColor, strLeftOrRight, strMessageText))

		wndDialogText:SetHeightToContentHeight()
		
		bResize = true
	end
	
	local nRewardHeight = 0
	local wndObjectives = self.wndMain:FindChild("QuestInfoObjectivesFrame")
	if not bIsSimple and tSettings.CommShowObjectives and idQuest and idQuest ~= 0 and idState ~= DialogSys.DialogState_TopicChoice and idState ~= DialogSys.DialogState_QuestComplete then
		local queCurr = DialogSys.GetViewableQuest(idQuest)
		if queCurr then
			if not wndRewardsContainer then
				wndRewardsContainer = self.wndMain:FindChild("RewardsContainer")
			end
			local wndRewardsArrangeVert = self.wndMain:FindChild("RewardsArrangeVert")
			if not wndObjectives then
				wndObjectives = Apollo.LoadForm(UnitedDialogsInst.xmlDoc, "QuestInfoObjectivesFrame", wndRewardsArrangeVert, self)
				--wndObjectives:SetAnchorOffsets(8, 4, -8, 49)
				--[[for idx,child in ipairs(wndRewardsArrangeVert:GetChildren()) do
					Print(idx..". "..child:GetName())
				end
				wndRewardsArrangeVert:BringChildToTop(wndObjectives)
				for idx,child in ipairs(wndRewardsArrangeVert:GetChildren()) do
					Print(idx..". "..child:GetName())
				end]]
			end
			
			local nObjectivesHeight = UnitedDialogsInst.DrawObjectives(UnitedDialogsInst, wndObjectives, wndObjectives:FindChild("QuestInfoObjectivesList"), queCurr:GetState(), queCurr)
			
			wndRewardsArrangeVert:ArrangeChildrenVert(0, function(a,b) return a:GetName() == "QuestInfoObjectivesFrame" end)
			
			nRewardHeight = wndRewardsContainer:GetHeight()
			if nRewardHeight == 0 then
				nRewardHeight = 30
			end
			nRewardHeight = nRewardHeight + nObjectivesHeight
			
			if not wndRewardsContainer:IsShown() then
				wndRewardsContainer:Show(true)
			end
			
			bResize = true
		elseif wndObjectives then
			wndObjectives:Show(false)
		end
	elseif wndObjectives then
		wndObjectives:Show(false)
	end
	
	if bResize then
		if not wndDialogText then
			wndDialogText = self.wndMain:FindChild("DialogText")
		end
		if not wndRewardsContainer then
			wndRewardsContainer = self.wndMain:FindChild("RewardsContainer")
		end
		
		-- local nOffsetY = 0
		-- local nContentX, nContentY = wndDialogText:GetContentSize()
		-- if nContentY > 68 then
			-- nOffsetY = nContentY - 68 + 5 -- The +5 is for lower g-height
			-- self.wndMain:FindChild("DialogFraming"):SetAnchorOffsets(self.nDialogLeft, self.nDialogTop, self.nDialogRight, self.nDialogBottom + nContentY - 58)
		-- else
			-- self.wndMain:FindChild("DialogFraming"):SetAnchorOffsets(self.nDialogLeft, self.nDialogTop, self.nDialogRight, self.nDialogBottom)
		-- end
		
		if nRewardHeight == 0 and wndRewardsContainer:IsShown() then
			nRewardHeight = wndRewardsContainer:GetHeight()
		end
		
		-- Resize for text over four lines (four lines is equal to 68 pixels at the moment) -- TODO Hardcoded formatting
		wndDialogText:SetHeightToContentHeight()
		local nLeft, nTop, nRight, nBottom = wndDialogText:GetAnchorOffsets()
		local nContentX, nContentY = self.wndMain:FindChild("DialogName"):GetContentSize()
		local nOffsetY = 0
		local wndDialogFraming = self.wndMain:FindChild("DialogFraming")

		if (nTop + nBottom) > 68 and nContentY < 30 then -- 30 = 2 lines of text. Let's make everything 20px taller when the Title wraps
			nOffsetY = (nTop + nBottom) - 73
			wndDialogFraming:SetAnchorOffsets(self.nDialogLeft, self.nDialogTop, self.nDialogRight, self.nDialogBottom + (nTop + nBottom) - 70)
		elseif (nTop + nBottom) > 68 and nContentY > 30 then
			nOffsetY = (nTop + nBottom) - 53
			wndDialogFraming:SetAnchorOffsets(self.nDialogLeft, self.nDialogTop, self.nDialogRight, self.nDialogBottom + (nTop + nBottom) - 50)
		else
			wndDialogFraming:SetAnchorOffsets(self.nDialogLeft, self.nDialogTop, self.nDialogRight, self.nDialogBottom)
		end
		
		-- Excess text expands down, & Rewards expand down
		if tSettings.CommExpandUpwards and tSettings.CommExpandUpwards[nCommFrame] then
			self.wndMain:SetAnchorOffsets(self.tDefaultOffsets[1], self.tDefaultOffsets[2] - nRewardHeight - nOffsetY, self.tDefaultOffsets[3], self.tDefaultOffsets[4])
		else
			self.wndMain:SetAnchorOffsets(self.tDefaultOffsets[1], self.tDefaultOffsets[2], self.tDefaultOffsets[3], self.tDefaultOffsets[4] + nRewardHeight + nOffsetY)
		end
		wndRewardsContainer:SetAnchorOffsets(self.nRewardLeft, self.nRewardTop + nOffsetY, self.nRewardRight, self.nRewardBottom)
	end
	
	if tSettings.CloseCommOnMouseClick and not self.UnitedDialogs_OnMouseButtonUp then
		self.UnitedDialogs_OnMouseButtonUp = function (self, wndHandler, wndControl, eMouseButton)
			if not UnitedDialogsInst.wndPlayer:IsShown() and not Apollo.IsControlKeyDown() then
				Event_FireGenericEvent("CommDisplay_Closed")
			end
		end
		local wndVerticalMiddleContainer = self.wndMain:FindChild("VerticalMiddleContainer")
		wndVerticalMiddleContainer:SetStyle("IgnoreMouse", false)
		wndVerticalMiddleContainer:AddEventHandler("MouseButtonUp", "UnitedDialogs_OnMouseButtonUp")
	end
	
	--[[local oLeft, oTop, oRight, oBottom = dialogs.wndPlayer:GetAnchorPoints()
	Print(string.format("Player: l=%d t=%d r=%d b=%d", oLeft, oTop, oRight, oBottom))
	oLeft, oTop, oRight, oBottom = self.wndMain:GetAnchorPoints()
	Print(string.format("Comm: l=%d t=%d r=%d b=%d", oLeft, oTop, oRight, oBottom))
	
	local pLeft, pTop, pRight, pBottom = dialogs.wndPlayer:GetAnchorOffsets()
	local nLeft, nTop, nRight, nBottom = self.wndMain:GetAnchorOffsets()
	local nWidth = self.wndMain:GetWidth()
	local nHeight = self.wndMain:GetHeight()
	
	Print(string.format("Player: l=%d t=%d r=%d b=%d", pLeft, pTop, pRight, pBottom))
	Print(string.format("Comm: l=%d t=%d r=%d b=%d / h=%d w=%d", nLeft, nTop, nRight, nBottom, nHeight, nWidth))
	
	nTop = 500
	nRight = -415
	nLeft =  nRight - nWidth
	nBottom = nTop + nHeight
	
	Print(string.format("New: l=%d t=%d r=%d b=%d", nLeft, nTop, nRight, nBottom))--]]
	
	--Print(string.format("New: l=%d t=%d r=%d b=%d", self.tDefaultOffsets[1], self.tDefaultOffsets[2], self.tDefaultOffsets[3], self.tDefaultOffsets[4]))
	
	--self.tDefaultOffsets[1] = 500
	--self.tDefaultOffsets[1] = -415
end

function UnitedDialogs.DatachronOnNpcBubbleFadeHook(self)
	local nTimeOut = 0
	
	if UnitedDialogsInst.tSettings.ExtendCommFadeTimerFixed then
		nTimeOut = UnitedDialogsInst.tSettings.ExtendCommFadeTimerFixedValue
	end
	
	if UnitedDialogsInst.CommCreatureId < 1 then
		-- it is not a real comm call, so we do nothing
		nTimeOut = 0
	elseif UnitedDialogsInst.tSettings.ExtendCommFadeTimerAuto and UnitedDialogsInst.CommMessageTextLength > 0 then
		local idMsg = UnitedDialogsInst.CommMessageId
		local nTimeOutBasis = 9.5
		if idMsg and idMsg > 0 then
			local tLayout = CommunicatorLib.GetMessageLayoutForSpam(idMsg)
			if tLayout and tLayout.fDuration then
				nTimeOutBasis = tLayout.fDuration
			end
		end
		--Print("Info: Default CommFadeOut is "..nTimeOutBasis.." seconds, text lenght is "..UnitedDialogsInst.CommMessageTextLength)
		nTimeOut = nTimeOut + (UnitedDialogsInst.CommMessageTextLength / 14) - nTimeOutBasis
	end
	
	if nTimeOut > 0 then	
		Apollo.StopTimer("NpcBubbleFade")
		Apollo.CreateTimer("UnitedDialogs_ExtendCommFadeTimer", nTimeOut, false)
		Apollo.StartTimer("UnitedDialogs_ExtendCommFadeTimer")
		--Print("Start: Extend CommFadeOut by "..nTimeOut.." seconds")
	else
		--Print("Ignore: Extend CommFadeOut was "..nTimeOut)
		fDatachronOnNpcBubbleFade(self)
	end
end

function UnitedDialogs:OnExtendCommFadeTimer()
	--Print("Done: Extend CommFadeOut")
	Apollo.StopTimer("UnitedDialogs_ExtendCommFadeTimer")
	fDatachronOnNpcBubbleFade(aDatachron)
end

function UnitedDialogs:OnShowCommDisplay()
	--Print("UD: ShowComm ")
	self.CommCreatureId = -1
	
	if self.tSettings.PauseMoveTo then
		if Apollo.GetConsoleVariable("player.moveToActivate") then
			Apollo.SetConsoleVariable("player.moveToActivate", false)
			self.PausedMoveTo = true
		end
	end
end

function UnitedDialogs:OnHideCommDisplay()
	--Print("UD: HideComm ")
	self.CommCreatureId = 0
	Apollo.StopTimer("UnitedDialogs_ExtendCommFadeTimer")
	
	if self.PausedMoveTo then
		Apollo.SetConsoleVariable("player.moveToActivate", true)
		self.PausedMoveTo = nil
	end
end

function UnitedDialogs:OnCloseCommDisplay()
	--Print("UD: CloseComm ")
	self.CommCreatureId = 0
	Apollo.StopTimer("UnitedDialogs_ExtendCommFadeTimer")
	
	if self.PausedMoveTo then
		Apollo.SetConsoleVariable("player.moveToActivate", true)
		self.PausedMoveTo = nil
	end
end

---------------------------------------------------------------------------------------------------
-- New Player Bubble Methods
---------------------------------------------------------------------------------------------------
function UnitedDialogs:OnDialog_Close()
	if self.bPausedGameInput then
		Apollo.StartTimer("UnitedDialogs_RestoreGameInputTimer")
	end
	self.wndPlayer:Close() --Show(false)
	self.wndItem:Close() --Show(false)
	self.wndNpc:Close() --Show(false)
	self.wndDetails:Close() --Show(false)
	self.DialogOpen = nil
	Apollo.StopTimer("DialogUpdateTimer")
	
	if self.PausedMoveTo then
		Apollo.SetConsoleVariable("player.moveToActivate", true)
		self.PausedMoveTo = nil
	end
end

function UnitedDialogs:OnDialog_ShowState(eState, queCurrent)
	local idQuest = 0
	if queCurrent and queCurrent:GetId() then
		idQuest = queCurrent:GetId()
	end

	self.bRewardPicked = false
	self.wndDetails:Close() --Show(false)

	if eState == DialogSys.DialogState_Inactive or
		eState == DialogSys.DialogState_Vending or
		eState == DialogSys.DialogState_Training or
		eState == DialogSys.DialogState_TradeskillTraining or
		eState == DialogSys.DialogState_CraftingStation then

		self:OnDialog_Close() -- Close if they click vending/training, as we open another window
		return
	end

	-- Player Window
	local tResponseList = DialogSys.GetResponses(idQuest)
	if not tResponseList or #tResponseList == 0 then
		self:OnDialog_Close()
		return
	end
	
	self.DialogOpen = true
	
	if self.tSettings.PauseMoveTo then
		if Apollo.GetConsoleVariable("player.moveToActivate") then
			Apollo.SetConsoleVariable("player.moveToActivate", false)
			self.PausedMoveTo = true
		end
	end
	
	self:DrawResponses(eState, idQuest, tResponseList)

	-- NPC Window or Item Window when it's not a comm call
	if DialogSys.GetNPC() and not DialogSys.IsItemQuestGiver() and DialogSys.GetCommCreatureId() == nil then
		self:DrawNpcBubble(self.wndNpc, eState, idQuest)
	elseif DialogSys.GetCommCreatureId() == nil then
		self:DrawItemBubble(self.wndItem, eState, idQuest)
	end
end

function UnitedDialogs:DrawResponses(eState, idQuest, tResponseList)
	self.wndPlayer:FindChild("ResponseItemContainer"):DestroyChildren()
	self.wndPlayer:FindChild("GoodbyeContainer"):Show(false)
	self.wndPlayer:FindChild("VendorContainer"):Show(false)
	self.wndPlayer:FindChild("TopSummaryText"):Show(false)
	self.wndPlayer:FindChild("QuestTaskText"):Show(false)
	local nOnGoingHeight = 0

	-- Top Summary Text (only shows up for quests and if there are rewards)
	local queCurr = DialogSys.GetViewableQuest(idQuest)
	local strTopResponseText = DialogSys.GetResponseText()
	if queCurr and queCurr:GetRewardData() and #queCurr:GetRewardData() > 0 and strTopResponseText and string.len(strTopResponseText) > 0 then
		self.wndPlayer:FindChild("TopSummaryText"):SetAML("<P Font=\""..self.tSettings.FontTextPlayer.."\" TextColor=\"ff7fffb9\">"..strTopResponseText.."</P>")
		self.wndPlayer:FindChild("TopSummaryText"):SetHeightToContentHeight()
		self.wndPlayer:FindChild("TopSummaryText"):Show(true)
		local nLeft, nTop, nRight, nBottom = self.wndPlayer:FindChild("TopSummaryText"):GetAnchorOffsets()
		self.wndPlayer:FindChild("TopSummaryText"):SetAnchorOffsets(nLeft, nTop, nRight, nBottom + 8) -- TODO: Hardcoded!  -- +8 is bottom padding
		nOnGoingHeight = nOnGoingHeight + (nBottom - nTop) + 8
	end

	-- Rest of Responses
	local nResponseHeight = 0
	local hasRewards = false
	self.SubmitHandle = nil
	self.VendorHandle = nil
	self.GoodbyeHandle = nil
	self.ResponseHandles = nil
	local wndCurr = nil
	for idx, drResponse in ipairs(tResponseList) do
		local eResponseType = drResponse:GetType()
		if eResponseType == DialogResponse.DialogResponseType_ViewVending then

			wndCurr = self.wndPlayer:FindChild("VendorContainer")
			wndCurr:FindChild("VendorText"):SetAML("<P Font=\"CRB_Dialog\" TextColor=\"ff7fffb9\">"..drResponse:GetText().."</P>")
			wndCurr:FindChild("VendorIcon"):SetSprite(self:HelperComputeIconPath(eResponseType))
			wndCurr:FindChild("VendorBtn"):SetData(drResponse)
			wndCurr:FindChild("InteractNotifier"):Show(false)
			wndCurr:Show(true)
			nOnGoingHeight = nOnGoingHeight + self.wndPlayer:FindChild("VendorContainer"):GetHeight()
			self.VendorHandle = wndCurr:FindChild("VendorBtn")
			
			--Print(idx.." "..eResponseType..":Vending \""..drResponse:GetText().."\"")

		elseif eResponseType == DialogResponse.DialogResponseType_Goodbye then

			wndCurr = self.wndPlayer:FindChild("GoodbyeContainer")
			wndCurr:FindChild("GoodbyeText"):SetAML("<P Font=\"CRB_Dialog\" TextColor=\"ff8096a8\">"..drResponse:GetText().."</P>")
			wndCurr:FindChild("GoodbyeIcon"):SetSprite(self:HelperComputeIconPath(eResponseType))
			wndCurr:FindChild("GoodbyeBtn"):SetData(drResponse)
			wndCurr:FindChild("InteractNotifier"):Show(false)
			wndCurr:Show(true)
			nOnGoingHeight = nOnGoingHeight + self.wndPlayer:FindChild("GoodbyeContainer"):GetHeight()
			self.GoodbyeHandle = wndCurr:FindChild("GoodbyeBtn")
			
			--Print(idx.." "..eResponseType..":GoodBye \""..drResponse:GetText().."\"")

		elseif eResponseType == DialogResponse.DialogResponseType_QuestComplete then

			wndCurr = Apollo.LoadForm(self.xmlDoc, "ResponseItem", self.wndPlayer:FindChild("ResponseItemContainer"), self)
			local tRewardData = queCurr:GetRewardData()
			local nRewardId = drResponse:GetRewardId()
			local item = self:HelperGetRewardItem(nRewardId, tRewardData.arRewardChoices)
			self:HelperComputeRewardIcon(wndCurr, nRewardId, tRewardData.arRewardChoices)
			if item then
				local crColor = karEvalColors[item:GetItemQuality()]
				wndCurr:FindChild("ResponseItemText"):SetData(item)
				wndCurr:FindChild("ResponseItemFraming"):SetBGColor(crColor or "white")
				wndCurr:FindChild("ResponseItemText"):SetTextColor(crColor or kcrDefaultOptionColor)
			else
				wndCurr:FindChild("ResponseItemText"):SetTextColor(kcrDefaultOptionColor)
			end
			wndCurr:FindChild("ResponseItemText"):SetText(drResponse:GetText())
			wndCurr:FindChild("ResponseItemText"):SetFont("CRB_Dialog")
			
			wndCurr:FindChild("ResponseItemBtn"):SetData(drResponse)
			nResponseHeight = nResponseHeight + wndCurr:GetHeight()
			if drResponse:GetRewardId() == 0 then
				if self.SubmitHandle == nil then
					self.SubmitHandle = wndCurr:FindChild("ResponseItemBtn")
					--Print(idx.."=F")
					if self.tSettings.InteractQuest and self.tSettings.InteractGlow then wndCurr:FindChild("InteractNotifier"):Show(true) end
				end
			else
				hasRewards = true
			end
			--Print(idx.." "..eResponseType..":Complete \""..drResponse:GetText().."\"")
		else
		
			local crTextColor = eResponseType == DialogResponse.DialogResponseType_QuestMoreInfo and CColor.new(128/255, 150/255, 168/255, 1) or CColor.new(1, 1, 1, 1)
			wndCurr = Apollo.LoadForm(self.xmlDoc, "ResponseItem", self.wndPlayer:FindChild("ResponseItemContainer"), self)
			wndCurr:FindChild("ResponseItemIcon"):SetSprite(self:HelperComputeIconPath(eResponseType))
			wndCurr:FindChild("ResponseItemText"):SetText(drResponse:GetText())
			wndCurr:FindChild("ResponseItemText"):SetFont("CRB_Dialog")
			wndCurr:FindChild("ResponseItemText"):SetTextColor(crTextColor)
			wndCurr:FindChild("ResponseItemBtn"):SetData(drResponse)
			nResponseHeight = nResponseHeight + wndCurr:GetHeight()
			if self.SubmitHandle == nil  and eResponseType ~= DialogResponse.DialogResponseType_ViewQuestIncomplete then
				self.SubmitHandle = wndCurr:FindChild("ResponseItemBtn")
				--Print(idx.."=F")
				if self.tSettings.InteractQuest and self.tSettings.InteractGlow then wndCurr:FindChild("InteractNotifier"):Show(true) end
			end
			--Print(idx.." "..eResponseType.." \""..drResponse:GetText().."\"")
		end
	end
	
	if self.SubmitHandle == nil and (not hasRewards) and wndCurr ~= nil then
		self.SubmitHandle = wndCurr:FindChild("GoodbyeBtn")
		if self.SubmitHandle == nil then
				self.SubmitHandle = wndCurr:FindChild("ResponseItemBtn")
		end
		if self.SubmitHandle == nil then
				self.SubmitHandle = wndCurr:FindChild("VendorBtn")
		end
		if self.tSettings.InteractQuest and self.tSettings.InteractGlow then wndCurr:FindChild("InteractNotifier"):Show(true) end
		--Print("last=F")
	end
	self.wndPlayer:FindChild("ResponseItemContainer"):ArrangeChildrenVert(0, function(a,b)
			ad = a:FindChild("ResponseItemText"):GetData()
			bd = b:FindChild("ResponseItemText"):GetData()
			if ad and bd then
				return b:FindChild("ResponseItemCantUse"):IsShown() or (bd:GetItemCategory() < ad:GetItemCategory())
			else
				return b:FindChild("ResponseItemCantUse"):IsShown()
			end
		end)

	if self.tSettings.UseKeybinds then
		self.ResponseHandles = {}
		for idx, wnd in ipairs(self.wndPlayer:FindChild("ResponseItemContainer"):GetChildren()) do
			--Print(idx.." "..wnd:FindChild("ResponseItemText"):GetText())
			table.insert(self.ResponseHandles, wnd:FindChild("ResponseItemBtn"))
		end
		if self.VendorHandle then
			table.insert(self.ResponseHandles, self.VendorHandle)
		end
		if self.GoodbyeHandle then
			table.insert(self.ResponseHandles, self.GoodbyeHandle)
		end
		
		if self.tSettings.SafeKeybinds then
			Apollo.StopTimer("UnitedDialogs_RestoreGameInputTimer")
			Apollo.StartTimer("UnitedDialogs_PauseGameInputTimer")
		end
	end
	
	local nLeft, nTop, nRight, nBottom = self.wndPlayer:FindChild("ResponseItemContainer"):GetAnchorOffsets()
	self.wndPlayer:FindChild("ResponseItemContainer"):SetAnchorOffsets(nLeft, nTop, nRight, nTop + nResponseHeight)

	self.wndPlayer:FindChild("PlayerWindowContainer"):ArrangeChildrenVert()

	--Event_FireGenericEvent("Test_MouseReturnSignal") -- TODO: possibly remove
	
	self.wndPlayer:SetAnchorOffsets(self.nWndPlayerLeft, self.nWndPlayerTop, self.nWndPlayerRight, self.nWndPlayerBottom + nOnGoingHeight + nResponseHeight)
	self.wndPlayer:Invoke() --Show(true)
	self.wndPlayer:ToFront()
	
	if self.tPendingTutorialData then		
		Event_FireGenericEvent("Tutorial_ShowCallout", self.tPendingTutorialData.eAnchor, self.tPendingTutorialData.idTutorial, self.tPendingTutorialData.strPopupText, self.wndPlayer:FindChild("ResponseItemBtn"))
		
		self.tPendingTutorialData = nil
	end
end

function UnitedDialogs:OnDetailsWindowClick(wndHandler, wndControl, eMouseButton)
	if eMouseButton == GameLib.CodeEnumInputMouse.Right then
		self.wndDetails:ToFront()
		return true -- stop propogation (don't want to accidentally click through it)
	end
end

local nOnMouseButtonUpDoubleCallFixHelper = 0
function UnitedDialogs:OnResponseBtnMouseButtonUp(wndHandler, wndControl, eMouseButton) -- ResponseItemBtn
	--Print("OnMouseButtonUp "..tostring(eMouseButton).." "..Apollo.GetTickCount())
	if not wndHandler then
		return
	end
	
	-- strangely we get called twice for a right click, so avoid to do all the things twice
	local nTickCount  = Apollo.GetTickCount()
	if nTickCount < nOnMouseButtonUpDoubleCallFixHelper+3 then
			return
	end
	nOnMouseButtonUpDoubleCallFixHelper = nTickCount
	
	local drResponse = wndHandler:GetData()
	if drResponse then
		if Apollo.IsControlKeyDown() then --and eMouseButton == GameLib.CodeEnumInputMouse.Right
			if wndHandler:FindChild("ResponseItemText") and wndHandler:FindChild("ResponseItemText"):GetData() then
				local item = wndHandler:FindChild("ResponseItemText"):GetData()
				if item:GetHousingDecorInfoId() ~= nil and item:GetHousingDecorInfoId() ~= 0 then
					Event_FireGenericEvent("DecorPreviewOpen", item:GetHousingDecorInfoId())
				else
					local addon = Apollo.GetAddon("ItemPreviewImproved")
					if addon then
						addon:OnShowItemInDressingRoom(item)
					else
						Event_FireGenericEvent("ShowItemInDressingRoom", item)
					end
				end
				return true -- stop propogation (don't want to accidentally click through it)
			end
		elseif eMouseButton == GameLib.CodeEnumInputMouse.Right and self.tSettings.SafeClick then
			local nRewardId = drResponse:GetRewardId()
			if nRewardId and nRewardId ~= 0 and nRewardId == self.bRewardPicked then
				wndHandler:FindChild("ResponseItemText"):SetTextColor(kcrSelectedOptionColor)
				drResponse:Select()
				return true -- stop propogation (don't want to accidentally click through it)
			end
		end
	end
end

function UnitedDialogs:OnResponseBtnClick(wndHandler, wndControl, nKey) -- ResponseItemBtn
	if (Apollo.IsControlKeyDown() and not nKey) or not wndHandler or not wndHandler:GetData() then
		return
	end

	local drResponse = wndHandler:GetData()
	local nRewardId = drResponse:GetRewardId()
	local wndResponseText = wndHandler:FindChild("ResponseItemText")
	if nRewardId and nRewardId ~= 0 then
		if nRewardId ~= self.bRewardPicked then
			-- Reset text first
			for idx, wndCurr in pairs(self.wndPlayer:FindChild("ResponseItemContainer"):GetChildren()) do
				local wndText = wndCurr:FindChild("ResponseItemText")
				if wndText then
					local item = wndText:GetData()
					if item then
						wndText:SetText(item:GetName())
						local crColor = karEvalColors[item:GetItemQuality()]
						wndText:SetTextColor(crColor or kcrDefaultOptionColor)
					else
						wndText:SetTextColor(kcrDefaultOptionColor)
					end
				end
			end
			self.bRewardPicked = nRewardId
			wndResponseText:SetText(String_GetWeaselString(Apollo.GetString("Dialog_TakeItem"), wndResponseText:GetText()))
			wndResponseText:SetTextColor(kcrHighlightOptionColor)
		elseif not self.tSettings.SafeClick then
			wndResponseText:SetTextColor(kcrSelectedOptionColor)
			wndHandler:GetData():Select()
		end
	else
		if wndResponseText then
			wndResponseText:SetTextColor(kcrSelectedOptionColor)
		end
		wndHandler:GetData():Select() -- All the work is done in DialogSys's Select Method
	end
end

function UnitedDialogs:OnLootItemMouseUp(wndHandler, wndControl, eMouseButton)
	if eMouseButton == GameLib.CodeEnumInputMouse.Right and wndHandler:GetData() then
		Event_FireGenericEvent("GenericEvent_ContextMenuItem", wndHandler:GetData())
	end
end

function UnitedDialogs:OnSystemKeyDown(nKey)
	--Print("UD: KeyDown "..nKey..", "..tostring(self.InteractUnit)..", "..tostring(self.CommCreatureId))
	if self.DialogOpen then
		if self.SubmitHandle ~= nil and self.tSettings.InteractQuest then 
			if self.tSettings.InteractSubmit and self.InteractKeybind and (nKey == self.InteractKeybind[1] or nKey == self.InteractKeybind[2]) then
				--Print("UD: Submit")
				self:OnResponseBtnClick(self.SubmitHandle, nil)
				return
			elseif self.tSettings.SubmitKeys then
				for _,key in pairs(self.tSettings.SubmitKeys) do
					if nKey == key then
						self:OnResponseBtnClick(self.SubmitHandle, nil)
						return true
					end
				end
			end
		end
		
		if self.tSettings.UseKeybinds then
			if self.tSettings.GoodbyeKeys and self.GoodbyeHandle ~= nil then
				--Print("UD: Goodbye")
				for _,key in pairs(self.tSettings.GoodbyeKeys) do
					if nKey == key then
						self:OnResponseBtnClick(self.GoodbyeHandle, nil)
						return true
					end
				end
			end
			if self.tSettings.VendorKeys and self.VendorHandle ~= nil then
				--Print("UD: Vendor")
				for _,key in pairs(self.tSettings.VendorKeys) do
					if nKey == key then
						self:OnResponseBtnClick(self.VendorHandle, nil)
						return true
					end
				end
			end
			if self.tSettings.ResponseKeys and self.ResponseHandles ~= nil then
				local idx = 0
				local bCheckNum = self.tSettings.CheckNumKeys
				for i,key in ipairs(self.tSettings.ResponseKeys) do
					if nKey == key then
						idx = i
						break
					elseif bCheckNum and nKey > 95 and nKey < 106 and nKey == (key + 48) then
						idx = i
						break
					end
				end
				if idx > 0 then
					local handle = self.ResponseHandles[idx]
					--Print(tostring(nKey).." "..tostring(idx).." "..tostring(handle).." "..tostring(self.tSettings.SafeRewardSelect).." "..tostring(Apollo.IsAltKeyDown()))
					--Print(tostring(nKey).." "..tostring(idx).." "..tostring(handle).." "..tostring(handle:GetRewardId()).." "..tostring(self.tSettings.SafeRewardSelect).." "..tostring(Apollo.IsAltKeyDown()))
					if handle then
						local response = handle:GetData()
						if response and (response:GetRewardId() == 0 or ((not self.tSettings.SafeRewardSelect) or Apollo.IsControlKeyDown())) then
							--Print("UD: Response "..idx)
							self:OnResponseBtnClick(handle, nil, nKey)
							return true
						end
					end
				end
			end
			if self.tSettings.SafeKeybinds and self.InventoryKeybind and (nKey == self.InventoryKeybind[1] or nKey == self.InventoryKeybind[2]) then
				Event_FireGenericEvent("ToggleInventory")
			end
			if self.tSettings.SafeKeybinds and self.CharacterKeybind and (nKey == self.CharacterKeybind[1] or nKey == self.CharacterKeybind[2]) then
				Event_FireGenericEvent("ToggleCharacterWindow")
			end
			--if self.tSettings.SafeKeybinds and self.MouseLookKeybind and (nKey == self.MouseLookKeybind[1] or nKey == self.MouseLookKeybind[2]) then
			--	self.wndPlayer:SetInterrupt()
			--end
		end
	elseif self.tSettings.InteractComm and self.CommCreatureId ~= 0 then
		--Print("UD: Close Comm (Key) "..nKey..", "..tostring(self.InteractUnit)..", "..tostring(self.CommCreatureId))
		if self.InteractKeybind and (nKey == self.InteractKeybind[1] or nKey == self.InteractKeybind[2]) then
			if self.InteractUnit == nil or (not self.tSettings.SafeInteract) then
				--Print("UD: Close Comm")
				Event_FireGenericEvent("CommDisplay_Closed")
				return true
			end
		end
	end
end
---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------

function UnitedDialogs:HelperComputeIconPath(eResponseType)
	local strSprite = "CRB_DialogSprites:sprDialog_Icon_Decline"
	if eResponseType == DialogResponse.DialogResponseType_ViewVending then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Vendor"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewTraining then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Trainer"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewCraftingStation then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Vendor"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewTradeskillTraining then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Tradeskill"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewQuestAccept then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Exclamation"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewQuestComplete then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Check"
	elseif eResponseType == DialogResponse.DialogResponseType_ViewQuestIncomplete then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_DisabledCheck"
	elseif eResponseType == DialogResponse.DialogResponseType_Goodbye then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Decline"
	elseif eResponseType == DialogResponse.DialogResponseType_QuestAccept then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Exclamation"
	elseif eResponseType == DialogResponse.DialogResponseType_QuestMoreInfo then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_More"
	elseif eResponseType == DialogResponse.DialogResponseType_QuestComplete then
		strSprite = "CRB_DialogSprites:sprDialog_Icon_Check"
	end
	return strSprite
end

function UnitedDialogs:HelperComputeRewardTextColor(idReward, tChoiceRewardData)
	if idReward == 0 then
		return kcrDefaultOptionColor
	end

	for idx, tCurrReward in ipairs(tChoiceRewardData) do
		if tCurrReward and tCurrReward.idReward == idReward then
			if tCurrReward.eType == Quest.Quest2RewardType_Item then
				return karEvalColors[tCurrReward.itemReward:GetItemQuality()]
			end
			break
		end
	end
	
	return kcrDefaultOptionColor
end

function UnitedDialogs:HelperGetRewardItem(idReward, tChoiceRewardData)
	if idReward == 0 then
		return nil
	end

	local tFoundRewardData = nil
	for idx, tCurrReward in ipairs(tChoiceRewardData) do
		if tCurrReward.idReward == idReward then
			tFoundRewardData = tCurrReward
			break
		end
	end
	
	if tFoundRewardData then
		if tFoundRewardData.eType == Quest.Quest2RewardType_Item then
			return tFoundRewardData.itemReward
		end
	end
	
	return nil
end

function UnitedDialogs:HelperComputeRewardIcon(wndCurr, idReward, tChoiceRewardData)
	if idReward == 0 then
		return
	end

	local tFoundRewardData = nil
	for idx, tCurrReward in ipairs(tChoiceRewardData) do
		if tCurrReward.idReward == idReward then
			tFoundRewardData = tCurrReward
			break
		end
	end

	if tFoundRewardData and wndCurr then
		local strIconSprite = ""
		if tFoundRewardData.eType == Quest.Quest2RewardType_Item then
			strIconSprite = tFoundRewardData.itemReward:GetIcon()
			wndCurr:SetData(tFoundRewardData.itemReward) -- For OnGenerateTooltip and Right Click
		elseif tFoundRewardData.eType == Quest.Quest2RewardType_Reputation then
			strIconSprite = "Icon_ItemMisc_UI_Item_Parchment"
			wndCurr:SetTooltip(String_GetWeaselString(Apollo.GetString("Dialog_FactionRepReward"), tFoundRewardData.nAmount, tFoundRewardData.strFactionName))
		elseif tFoundRewardData.eType == Quest.Quest2RewardType_TradeSkillXp then
			strIconSprite = "ClientSprites:Icon_ItemMisc_tool_0001"
			wndCurr:SetTooltip(String_GetWeaselString(Apollo.GetString("Dialog_TradeskillXPReward"), tFoundRewardData.nXP, tFoundRewardData.strTradeskill)) --hardcoded
		elseif tFoundRewardData.eType == Quest.Quest2RewardType_GrantTradeskill then
			strIconSprite = "ClientSprites:Icon_ItemMisc_tool_0001"
			wndCurr:SetTooltip("")
		elseif tFoundRewardData.eType == Quest.Quest2RewardType_Money then
			if tFoundRewardData.eCurrencyType == Money.CodeEnumCurrencyType.Credits then
				local monObj = Money.new()
				monObj:SetAmount(tFoundRewardData.nAmount)
				wndCurr:SetTooltip(monObj:GetMoneyString())
				strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
			else
				local monObj = Money.new()
				monObj:SetMoneyType(tFoundRewardData.eCurrencyType)
				monObj:SetAmount(tFoundRewardData.nAmount)
				local tDenomInfo = monObj:GetDenomInfo()
				if tDenomInfo ~= nil and tDenomInfo[1] ~= nil then
					strText = monObj:GetMoneyString()
					strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
					if tDenomInfo[1].strSprite and tDenomInfo[1].strSprite ~= "" then
						strIconSprite = tDenomInfo[1].strSprite
					end
					wndCurr:SetTooltip(strText)
				end
			end
		elseif tFoundRewardData.eType == Quest.Quest2RewardType_AccountCurrency then
			local monObj = Money.new()
			monObj:SetAccountCurrencyType(tFoundRewardData.eAccountCurrencyType)
			monObj:SetAmount(tFoundRewardData.nAmount)
			local tDenomInfo = monObj:GetDenomInfo()
			if tDenomInfo ~= nil and tDenomInfo[1] ~= nil then
				strText = monObj:GetMoneyString()
				strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
				if tDenomInfo[1].strSprite and tDenomInfo[1].strSprite ~= "" then
					strIconSprite = tDenomInfo[1].strSprite
				end				
				wndCurr:SetTooltip(strText)
			end
		end

		wndCurr:FindChild("ResponseItemIcon"):Show(false)
		wndCurr:FindChild("ResponseItemRewardBG"):Show(true)
		wndCurr:FindChild("ResponseItemRewardIcon"):SetSprite(strIconSprite)
		wndCurr:FindChild("ResponseItemCantUse"):Show(self:HelperPrereqFailed(tFoundRewardData.itemReward))
	end
end

function UnitedDialogs:HelperDrawLootItem(wndCurrReward, tCurrReward, bSimple, withText)
	local strIconSprite = ""
	if tCurrReward then
		if tCurrReward.eType == Quest.Quest2RewardType_Item and tCurrReward.itemReward then
			local item = tCurrReward.itemReward
			strIconSprite = item:GetIcon()
			local crQualityColor = karEvalColors[item:GetItemQuality()] or "white"
			if withText then
				wndCurrReward:FindChild("LootDescription"):SetText(item:GetName())
				wndCurrReward:FindChild("LootDescription"):SetTextColor(crQualityColor)
			end
			wndCurrReward:FindChild("LootItemFrame"):SetBGColor(crQualityColor)
			wndCurrReward:FindChild("LootItemCantUse"):Show(self:HelperPrereqFailed(item))
			wndCurrReward:FindChild("LootItemOptimalArmor"):Show(self:HelperIsOptimalArmor(item))
			wndCurrReward:SetData(item)
		elseif tCurrReward.eType == Quest.Quest2RewardType_Reputation then
			-- Reputation has overloaded fields: objectId is factionId. objectAmount is rep amount.
			strIconSprite = "Icon_ItemMisc_UI_Item_Parchment"
			if withText then
				wndCurrReward:FindChild("LootDescription"):SetText(String_GetWeaselString(Apollo.GetString("Dialog_FactionRepReward"), tCurrReward.nAmount, tCurrReward.strFactionName))
				wndCurrReward:FindChild("LootDescription"):SetHeightToContentHeight()
				local nLeft, nTop, nRight, nBottom = wndCurrReward:FindChild("LootDescription"):GetAnchorOffsets()
				local nLeft2, nTop2, nRight2, nBottom2 = wndCurrReward:GetAnchorOffsets()
				wndCurrReward:FindChild("LootDescription"):SetAnchorOffsets(nLeft, nTop, nRight, nBottom)
				wndCurrReward:SetAnchorOffsets(nLeft2, nTop2, nRight2, nBottom)
			end
			wndCurrReward:SetTooltip(String_GetWeaselString(Apollo.GetString("Dialog_FactionRepReward"), tCurrReward.nAmount, tCurrReward.strFactionName))
		elseif tCurrReward.eType == Quest.Quest2RewardType_TradeSkillXp then
			-- Tradeskill XP has overloaded fields: objectId is factionId. objectAmount is rep amount.
			strIconSprite = "ClientSprites:Icon_ItemMisc_tool_0001"
			if withText then
				wndCurrReward:FindChild("LootDescription"):SetText(String_GetWeaselString(Apollo.GetString("Dialog_TradeskillXPReward"), tCurrReward.nXP, tCurrReward.strTradeskill))
			end
			wndCurrReward:SetTooltip(String_GetWeaselString(Apollo.GetString("Dialog_TradeskillXPReward"), tCurrReward.nXP, tCurrReward.strTradeskill))
		elseif tCurrReward.eType == Quest.Quest2RewardType_GrantTradeskill then
			-- Tradeskill XP has overloaded fields: objectId is tradeskillId.
			strIconSprite = "ClientSprites:Icon_ItemMisc_tool_0001"
			if withText then
				wndCurrReward:FindChild("LootDescription"):SetText(tCurrReward.strTradeskill)
			end
			wndCurrReward:SetTooltip("")
		elseif tCurrReward.eType == Quest.Quest2RewardType_Money then
			if tCurrReward.eCurrencyType == Money.CodeEnumCurrencyType.Credits then
				strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
				if withText then
					wndCurrReward:FindChild("LootDescription"):Show(false)
					wndCurrReward:FindChild("LootCashWindow"):Show(true)
					wndCurrReward:FindChild("LootCashWindow"):SetAmount(tCurrReward.nAmount, 0)
				end
				local monObj = Money.new()
				monObj:SetAmount(tCurrReward.nAmount)
				wndCurrReward:SetTooltip(monObj:GetMoneyString())
			else
				local monObj = Money.new()
				monObj:SetMoneyType(tCurrReward.eCurrencyType)
				monObj:SetAmount(tCurrReward.nAmount)
				strText = monObj:GetMoneyString()
				strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
				
				local tDenomInfo = monObj:GetDenomInfo()
				if tDenomInfo ~= nil and tDenomInfo[1] ~= nil then
					if tDenomInfo[1].strSprite and tDenomInfo[1].strSprite ~= "" then
						strIconSprite = tDenomInfo[1].strSprite
					end
				end
				
				if withText then
					wndCurrReward:FindChild("LootDescription"):Show(false)
					wndCurrReward:FindChild("LootCashWindow"):Show(true)
					wndCurrReward:FindChild("LootCashWindow"):SetMoneySystem(tCurrReward.eCurrencyType or 0)
					wndCurrReward:FindChild("LootCashWindow"):SetAmount(tCurrReward.nAmount, 0)
				end
				wndCurrReward:SetTooltip(strText)
			end
		elseif tCurrReward.eType == Quest.Quest2RewardType_AccountCurrency then
			local monObj = Money.new()
			monObj:SetAccountCurrencyType(tCurrReward.eAccountCurrencyType)
			monObj:SetAmount(tCurrReward.nAmount)
			strText = monObj:GetMoneyString()
			strIconSprite = "ClientSprites:Icon_ItemMisc_bag_0001"
			
			local tDenomInfo = monObj:GetDenomInfo()
			if tDenomInfo ~= nil and tDenomInfo[1] ~= nil then
				if tDenomInfo[1].strSprite and tDenomInfo[1].strSprite ~= "" then
					strIconSprite = tDenomInfo[1].strSprite
				end
			end
			
			if withText then
				wndCurrReward:FindChild("LootDescription"):Show(false)
				wndCurrReward:FindChild("LootCashWindow"):Show(true)
				wndCurrReward:FindChild("LootCashWindow"):SetMoneySystem(Money.CodeEnumCurrencyType.GroupCurrency, 0, 0, tCurrReward.eAccountCurrencyType or 0)
				wndCurrReward:FindChild("LootCashWindow"):SetAmount(tCurrReward.nAmount, 0)
			end
			wndCurrReward:SetTooltip(strText)
		elseif tCurrReward.eType == -4 then -- we use -4 as custom type for xp
			strIconSprite = "IconSprites:Icon_Modifier_xp_001"
			if withText then
				wndCurrReward:FindChild("LootDescription"):SetText(String_GetWeaselString(Apollo.GetString("CRB_XPAmountInteger"), tCurrReward.nXP))
			end
			wndCurrReward:SetTooltip(String_GetWeaselString(Apollo.GetString("CRB_XPAmountInteger"), tCurrReward.nXP))
		end
	end

	if bSimple then
		wndCurrReward:FindChild("LootDescription"):SetTextColor(kcrDefaultOptionColor)
		wndCurrReward:SetTooltip("")
	else
		wndCurrReward:FindChild("LootItemIcon"):SetSprite(strIconSprite)
		if tCurrReward and tCurrReward.nAmount ~= nil then
			wndCurrReward:FindChild("LootItemIcon"):SetText(tCurrReward.nAmount > 1 and tCurrReward.nAmount or "")
		end
	end
end

function UnitedDialogs:OnResponseItemMouseUp(wndHandler, wndControl, eMouseButton)
	if eMouseButton == GameLib.CodeEnumInputMouse.Right and wndHandler:GetData() and not self.tSettings.SafeClick then
		Event_FireGenericEvent("GenericEvent_ContextMenuItem", wndHandler:GetData())
	end
end


function UnitedDialogs:HelperBuildObjectiveTitleString(queQuest, tObjective, bIsTooltip)
	local strFont = self.tSettings.FontTextNpc
	if strFont == "CRB_Dialog" then
		strFont = "CRB_Interface10" -- we need to convert, because there is no bold version for CRB_Dialog
	end
	local strResult = string.format("<T Font=\""..strFont.."\" TextColor=\"ffffffff\">%s</T>", tObjective.strDescription)

	-- Prefix Optional or Progress if it hasn't been finished yet
	if tObjective.nCompleted < tObjective.nNeeded then
		if tObjective and not tObjective.bIsRequired then
			strResult = string.format("<T Font=\""..strFont.."_B\" TextColor=\"ffffffff\">%s</T>%s", Apollo.GetString("QuestLog_Optional"), strResult)
		end

		if tObjective.nNeeded > 1 and queQuest:DisplayObjectiveProgressBar(tObjective.nIndex) then
			local nCompleted = queQuest:GetState() == Quest.QuestState_Completed and tObjective.nNeeded or tObjective.nCompleted
			local nPercentText = String_GetWeaselString(Apollo.GetString("CRB_Percent"), math.floor(nCompleted / tObjective.nNeeded * 100))
			strResult = string.format("<T Font=\""..strFont.."_B\" TextColor=\"ffffffff\">%s </T>%s", nPercentText, strResult)
		elseif tObjective.nNeeded > 1 then
			local nCompleted = queQuest:GetState() == Quest.QuestState_Completed and tObjective.nNeeded or tObjective.nCompleted
			local nPercentText = String_GetWeaselString(Apollo.GetString("QuestTracker_ValueComplete"), nCompleted, tObjective.nNeeded)
			strResult = string.format("<T Font=\""..strFont.."_B\" TextColor=\"ffffffff\">%s </T>%s", nPercentText, strResult)
		end
	end

	return strResult
end

function UnitedDialogs:HelperSetBGAlpha(bPlayer, bNpc, bDetails)
	if bPlayer then
		local nValue = self.tSettings.BubbleBGAlphaPlayer
		local strBGAlpha = self:HelperConvertNumberToBGAlpha(nValue)
		local tColor = ApolloColor.new(strBGAlpha)
		self.wndPlayer:FindChild("WindowFraming"):SetBGColor(tColor)
		self.wndPlayer:FindChild("WindowBackgroundFill"):Show(nValue == 100)
	end
	
	if bNpc then
		local nValue = self.tSettings.BubbleBGAlphaNpc
		local strBGAlpha = self:HelperConvertNumberToBGAlpha(nValue)
		local tColor = ApolloColor.new(strBGAlpha)
		self.wndNpc:FindChild("WindowFraming"):SetBGColor(tColor)
		self.wndItem:FindChild("WindowFraming"):SetBGColor(tColor)
		self.wndNpc:FindChild("WindowBackgroundFill"):Show(nValue == 100)
		self.wndItem:FindChild("WindowBackgroundFill"):Show(nValue == 100)
	end
	
	if bDetails then
		local nValue = self.tSettings.BubbleBGAlphaDetails
		local strBGAlpha = self:HelperConvertNumberToBGAlpha(nValue)
		local tColor = ApolloColor.new(strBGAlpha)
		self.wndDetails:FindChild("WindowFraming"):SetBGColor(tColor)
		self.wndDetails:FindChild("WindowBackgroundFill"):Show(nValue == 100)
	end
end

function UnitedDialogs:HelperConvertNumberToBGAlpha(nValue)
	if nValue == 100 then
		return "UI_AlphaPercent"..nValue
	else
		return "UI_AlphaPercent"..(nValue + 5)
	end
end

---------------------------------------------------------------------------------------------------
-- New Item and NPC Bubble Methods
---------------------------------------------------------------------------------------------------

function UnitedDialogs:DrawItemBubble(wndArg, eState, idQuest)
	self:DrawBubble(wndArg, eState, idQuest)
	if self.tSettings.Position == "float" then
		wndArg:SetAnchorPoints(0.5, 0.5, 0.5, 0.5)
		local nHeightWithText = self:HelperExpandForText(-70, wndArg)
		wndArg:SetAnchorOffsets(-355, nHeightWithText, -59, -21)
		self:AttachDetailsBubble(wndArg)
	else
		self:PositionBubble(wndArg)
		self:AttachDetailsBubble(self.wndPlayer)
	end
end

function UnitedDialogs:DrawNpcBubble(wndArg, eState, idQuest)
	if self.tSettings.Position == "float" then
		wndArg:FindChild("WindowFraming"):SetSprite("Dialog:sprHolo_Speech_NPC")
		wndArg:FindChild("BubbleWindowContainer"):SetAnchorOffsets(28, 19, -22, 0)
		wndArg:FindChild("WindowBackgroundFill"):SetAnchorOffsets(11, 10, -11, -23)
		Apollo.StartTimer("DialogUpdateTimer")
	else
		wndArg:FindChild("WindowFraming"):SetSprite("Dialog:sprHolo_Speech_Player")
		wndArg:FindChild("BubbleWindowContainer"):SetAnchorOffsets(36, 22, -26, 0)
		wndArg:FindChild("WindowBackgroundFill"):SetAnchorOffsets(25, 15, -19, -13)
	end
	self:DrawBubble(wndArg, eState, idQuest)
	self:PositionBubble(wndArg)
	self:AttachDetailsBubble(self.wndPlayer)
end

function UnitedDialogs:DrawBubble(wndArg, eState, idQuest)
	-- Hardcoded formatting

	-- Text
	local cdDialog = DialogSys.GetNPCText(idQuest)
	if cdDialog == nil then
		wndArg:Show(false)
		return
	end
	
	local strText = cdDialog:GetText()
	if not strText or string.len(strText) == 0 then
		wndArg:Show(false)
		return
	end
	
	if cdDialog:HasVO() then
		cdDialog:PlayVO()
	end
	
	wndArg:FindChild("BubbleText"):SetAML("<P Font=\""..self.tSettings.FontTextNpc.."\" TextColor=\"ff7fffb9\">"..strText.."</P>")
	wndArg:FindChild("BubbleText"):SetHeightToContentHeight()
	-- Rewards
	wndArg:FindChild("GivenRewardsText"):Show(false)
	wndArg:FindChild("ChoiceRewardsText"):Show(false)
	local nGivenContainerHeight = 0
	local nChoiceContainerHeight = 0
		
	if self.tSettings.Rewards ~= "hidden" or eState == DialogSys.DialogState_QuestComplete then
		local queCurr = DialogSys.GetViewableQuest(idQuest)
		
		if queCurr then
			local tRewardInfo = queCurr:GetRewardData()
			local withText = true
			local itemName = "LootItem"
			if self.tSettings.Rewards == "small" then
				withText = false
				itemName = "LootItemSmall"
			end
			
			if tRewardInfo.arFixedRewards and #tRewardInfo.arFixedRewards > 0 then
				local wndParent = wndArg:FindChild("GivenRewardsItems")
				wndParent:DestroyChildren()
				
				if not withText then
					local wndItems = Apollo.LoadForm(self.xmlDoc, "LootItemsSmall", wndParent, self)
					wndParent = wndItems:FindChild("LootItems")
					nGivenContainerHeight = wndItems:GetHeight()
				end
				
				--add the xp given
				if self.tSettings.RewardsShowXP then
					local nGivenXP = queCurr:CalcRewardXP()
					if nGivenXP > 0 then
						local tCurrReward = { nXP = nGivenXP, eType = -4}
						if withText then
							local wndCurrXPReward = Apollo.LoadForm(self.xmlDoc, "GivenLootItemSimple", wndParent, self)
							--wndCurrXPReward:SetText(String_GetWeaselString(Apollo.GetString("CombatFloaterMessage_Experience_Default"), tostring(nGivenXP)))
							self:HelperDrawLootItem(wndCurrXPReward, tCurrReward, true, withText)
							nGivenContainerHeight = nGivenContainerHeight + wndCurrXPReward:GetHeight()
						else
							local wndCurrXPReward = Apollo.LoadForm(self.xmlDoc, itemName, wndParent, self)
							self:HelperDrawLootItem(wndCurrXPReward, tCurrReward, false, withText)
						end
					end
				end
				
				local tDoThisLast = {}
				for idx, tCurrReward in ipairs(tRewardInfo.arFixedRewards) do
					if tCurrReward and tCurrReward.eType == Quest.Quest2RewardType_Money and tCurrReward.nAmount > 0 then
						tDoThisLast[tCurrReward.eCurrencyType] = tCurrReward
					elseif tCurrReward then
						local wndCurrReward = nil
						if withText then
							if tCurrReward.eType ~= Quest.Quest2RewardType_Reputation then
								wndCurrReward = Apollo.LoadForm(self.xmlDoc, "LootItem", wndParent, self)
								self:HelperDrawLootItem(wndCurrReward, tCurrReward, false, withText)
							else
								wndCurrReward = Apollo.LoadForm(self.xmlDoc, "GivenLootItemSimple", wndParent, self)
								self:HelperDrawLootItem(wndCurrReward, tCurrReward, true, true)
							end
							nGivenContainerHeight = nGivenContainerHeight + wndCurrReward:GetHeight()
						else
							wndCurrReward = Apollo.LoadForm(self.xmlDoc, itemName, wndParent, self)
							self:HelperDrawLootItem(wndCurrReward, tCurrReward, false, withText)
						end
					end
				end
			
				 -- Given Rewards Only: Draw money at the bottom
				for idx, tLast in pairs(tDoThisLast) do
					local wndCurrReward = nil
					if withText then 
						wndCurrReward = Apollo.LoadForm(self.xmlDoc, "GivenLootItemSimple", wndParent, self)
						nGivenContainerHeight = nGivenContainerHeight + wndCurrReward:GetHeight()
					else
						wndCurrReward = Apollo.LoadForm(self.xmlDoc, itemName, wndParent, self)
					end
					self:HelperDrawLootItem(wndCurrReward, tLast, withText, withText)
				end
				-- End draw money and xp

				if withText then 
					wndParent:ArrangeChildrenVert()
				else
					wndParent:ArrangeChildrenHorz()
				end
				wndArg:FindChild("GivenRewardsItems"):SetAnchorOffsets(0, 0, 0, nGivenContainerHeight)

				wndArg:FindChild("GivenRewardsText"):Show(true)
				nGivenContainerHeight = nGivenContainerHeight + 30 -- +30 for the text label after resizing
			end

			if tRewardInfo.arRewardChoices and #tRewardInfo.arRewardChoices > 0 and eState ~= DialogSys.DialogState_QuestComplete then -- GOTCHA: Choices are shown in Player, not NPC for QuestComplete
				local wndParent = wndArg:FindChild("ChoiceRewardsItems")
				wndParent:DestroyChildren()
				
				if not withText then
					if #tRewardInfo.arRewardChoices == 1 and wndArg:FindChild("GivenRewardsText"):IsShown() then
						local wndItems = wndArg:FindChild("GivenRewardsItems"):FindChild("LootItemsSmall")
						wndParent = wndItems:FindChild("LootItems")
					else
						local wndItems = Apollo.LoadForm(self.xmlDoc, "LootItemsSmall", wndParent, self)
						wndParent = wndItems:FindChild("LootItems")
						nChoiceContainerHeight = wndItems:GetHeight()
					end
				end
				
				for idx, tCurrReward in ipairs(tRewardInfo.arRewardChoices) do
					if tCurrReward then
						local wndCurrReward = Apollo.LoadForm(self.xmlDoc, itemName, wndParent, self)
						self:HelperDrawLootItem(wndCurrReward, tCurrReward, false, withText)
						if withText then
							nChoiceContainerHeight = nChoiceContainerHeight + wndCurrReward:GetHeight()
						end
					end
				end

				local fSort = function(a,b)
					ad = a:GetData()
					bd = b:GetData()
					if ad and bd then
						return b:FindChild("LootItemCantUse"):IsShown() or (bd:GetItemCategory() < ad:GetItemCategory())
					else
						return b:FindChild("LootItemCantUse"):IsShown()
					end
				end
				
				if withText then 
					wndParent:ArrangeChildrenVert(0, fSort)
				else
					wndParent:ArrangeChildrenHorz(0, fSort)
				end
				wndArg:FindChild("ChoiceRewardsItems"):SetAnchorOffsets(0, 0, 0, nChoiceContainerHeight)

				wndArg:FindChild("ChoiceRewardsText"):Show(#tRewardInfo.arRewardChoices > 1)
				if #tRewardInfo.arRewardChoices > 1 then 
					nChoiceContainerHeight = nChoiceContainerHeight + 30 
				end
			end
			
			if self.tSettings.ShowDetailsBubble then
				self:DrawDetailsBubble(queCurr, eState)
			end
		end
	end

	wndArg:FindChild("RewardsContainer"):ArrangeChildrenVert()
	wndArg:FindChild("RewardsContainer"):SetAnchorOffsets(0, 0, 0, nGivenContainerHeight + nChoiceContainerHeight)

	wndArg:FindChild("BubbleWindowContainer"):ArrangeChildrenVert()
	wndArg:Show(true)
	wndArg:ToFront()
end

function UnitedDialogs:DrawDetailsBubble(queSelected, eState)
	local eQuestState = queSelected:GetState()
	
	if eQuestState == Quest.QuestState_Completed or eQuestState == Quest.QuestState_Achieved then
		return
	end
	
	local wndDetails = self.wndDetails
	local wndQuestSummary = wndDetails:FindChild("QuestInfoTitleAndEtcFrame")
	local wndObjectivesList = wndDetails:FindChild("QuestInfoObjectivesList")
	local wndObjectivesFrame = wndDetails:FindChild("QuestInfoObjectivesFrame")
	
	-- Text Summary
	local strQuestSummary = ""
	if eQuestState == Quest.QuestState_Completed and string.len(queSelected:GetCompletedSummary()) > 0 then
		strQuestSummary = queSelected:GetCompletedSummary()
	elseif string.len(queSelected:GetSummary()) > 0 then
		strQuestSummary = queSelected:GetSummary()
	else
		return
	end

	local tConData = ktConToUI[queSelected:GetColoredDifficulty() or 1]
	local strDifficulty = String_GetWeaselString(Apollo.GetString("QuestLog_Difficulty"), "<T Font=\"CRB_InterfaceMedium\" TextColor=\""..tConData[2].."\"> "..tConData[3].."</T>")
	wndQuestSummary:FindChild("QuestInfoDifficultyPic"):SetSprite(tConData[1])
	wndQuestSummary:FindChild("QuestInfoDifficultyPic"):SetTooltip(String_GetWeaselString(Apollo.GetString("QuestLog_IntendedLevel"), queSelected:GetTitle(), queSelected:GetConLevel()))
	wndQuestSummary:FindChild("QuestInfoDifficultyText"):SetAML("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"ff7fffb9\">"..strDifficulty.."</P>")

	local epiParent = queSelected:GetEpisode()
	local bOptionalQuest = epiParent and queSelected:IsOptionalForEpisode(epiParent:GetId())
	wndQuestSummary:FindChild("QuestInfoTitle"):SetTextColor(ApolloColor.new("white"))
	wndQuestSummary:FindChild("QuestInfoTitle"):SetText(bOptionalQuest and String_GetWeaselString(Apollo.GetString("QuestLog_OptionalAppend"), queSelected:GetTitle()) or queSelected:GetTitle())

	if eQuestState == Quest.QuestState_Completed then
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetTooltip(Apollo.GetString("QuestLog_HasBeenCompleted"))
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetSprite("CRB_Basekit:kitIcon_Green_Checkmark")
		wndQuestSummary:FindChild("QuestInfoTitle"):SetText(String_GetWeaselString(Apollo.GetString("QuestLog_Completed"), queSelected:GetTitle()))
		wndQuestSummary:FindChild("QuestInfoTitle"):SetTextColor(ApolloColor.new("ff7fffb9"))
	elseif eQuestState == Quest.QuestState_Achieved then
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetTooltip(Apollo.GetString("QuestLog_QuestReadyToTurnIn"))
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetSprite("CRB_Basekit:kitIcon_Green_Checkmark")
	else
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetTooltip(Apollo.GetString("QuestLog_ObjectivesNotComplete"))
		wndQuestSummary:FindChild("QuestInfoTitleIcon"):SetSprite("CRB_Basekit:kitIcon_Gold_Checkbox")
	end

	wndDetails:FindChild("QuestInfoDescriptionText"):SetAML("<P Font=\""..self.tSettings.FontTextNpc.."\" TextColor=\"ff56b381\">"..strQuestSummary.."</P>")
	wndDetails:FindChild("QuestInfoDescriptionText"):SetHeightToContentHeight()

	-- Objectives
	self:DrawObjectives(wndObjectivesFrame, wndObjectivesList, eQuestState, queSelected)

	-- Resize
	local wndContainer = wndDetails:FindChild("BubbleWindowContainer")
	local nLeft, nTop, nRight, nBottom = wndContainer:GetAnchorOffsets()
	local nHeight = wndContainer:ArrangeChildrenVert(0)
	wndContainer:SetAnchorOffsets(nLeft, nTop, nRight, nTop + nHeight)

	nLeft, nTop, nRight, nBottom = wndDetails:GetAnchorOffsets()
	wndDetails:SetAnchorOffsets(nLeft, nTop, nRight , nTop + nHeight + 45)
	--Print(string.format("Show Details: l=%d t=%d r=%d b=%d h=%d", nLeft, nTop, nRight, nBottom, nHeight))
	wndDetails:Show(true)
	wndDetails:ToFront()
end

function UnitedDialogs:DrawObjectives(wndObjectivesFrame, wndObjectivesList, eQuestState, queSelected)
	wndObjectivesList:DestroyChildren()
	if eQuestState == Quest.QuestState_Achieved then
		local wndObj = Apollo.LoadForm(self.xmlDoc, "ObjectivesItem", wndObjectivesList, self)
		local strAchieved = string.format("<T Font=\""..self.tSettings.FontTextNpc.."\" TextColor=\"ffffffff\">%s</T>", queSelected:GetCompletionObjectiveText())
		wndObj:FindChild("ObjectivesItemText"):SetAML(strAchieved)
		wndObjectivesFrame:FindChild("QuestInfoObjectivesTitle"):SetText(Apollo.GetString("QuestLog_ReadyToTurnIn"))
	elseif eQuestState == Quest.QuestState_Completed then
		for key, tObjData in pairs(queSelected:GetVisibleObjectiveData()) do
			if tObjData.nCompleted < tObjData.nNeeded then
				local wndObj = Apollo.LoadForm(self.xmlDoc, "ObjectivesItem", wndObjectivesList, self)
				wndObj:FindChild("ObjectivesItemText"):SetAML(self:HelperBuildObjectiveTitleString(queSelected, tObjData))
				--self:HelperBuildObjectiveProgBar(queSelected, tObjData, wndObj, true)
				wndObj:FindChild("ObjectiveBullet"):SetSprite("CRB_Basekit:kitIcon_Holo_Checkmark")
				wndObj:FindChild("ObjectiveBullet"):SetBGColor("ffffff00")
			end
		end
		wndObjectivesFrame:FindChild("QuestInfoObjectivesTitle"):SetText(Apollo.GetString("QuestLog_CompletedObjectives"))
	else--if eQuestState ~= Quest.QuestState_Mentioned then
		for key, tObjData in pairs(queSelected:GetVisibleObjectiveData()) do
			if tObjData.nCompleted < tObjData.nNeeded then
				local wndObj = Apollo.LoadForm(self.xmlDoc, "ObjectivesItem", wndObjectivesList, self)
				wndObj:FindChild("ObjectivesItemText"):SetAML(self:HelperBuildObjectiveTitleString(queSelected, tObjData))
				--self:HelperBuildObjectiveProgBar(queSelected, tObjData, wndObj)
			end
		end
		wndObjectivesFrame:FindChild("QuestInfoObjectivesTitle"):SetText(Apollo.GetString("QuestLog_Objectives"))
	--else
		--Print("QuestState_Mentioned")
	end
	
	-- Resize
	for key, wndObj in pairs(wndObjectivesList:GetChildren()) do
		nWidth, nHeight = wndObj:FindChild("ObjectivesItemText"):SetHeightToContentHeight()
		nHeight = wndObj:FindChild("QuestProgressItem") and nHeight + wndObj:FindChild("QuestProgressItem"):GetHeight() or nHeight
		nLeft, nTop, nRight, nBottom = wndObj:GetAnchorOffsets()
		wndObj:SetAnchorOffsets(nLeft, nTop, nRight, nTop + math.max(15, nHeight + 8))
	end
	nHeight = wndObjectivesList:ArrangeChildrenVert(0)
	nLeft, nTop, nRight, nBottom = wndObjectivesFrame:GetAnchorOffsets()
	wndObjectivesFrame:SetAnchorOffsets(nLeft, nTop, nRight, nTop + nHeight + 30)
	
	--Print(#wndObjectivesList:GetChildren().." "..nHeight)
	
	if nHeight > 0 then
		wndObjectivesFrame:Show(true)
		return nHeight + 30
	else
		wndObjectivesFrame:Show(false)
		return 0
	end
end

function UnitedDialogs:AttachDetailsBubble(wndArg)
	local wndDetails = self.wndDetails
	local nLeft, nTop, nRight, nBottom = wndDetails:GetAnchorOffsets()
	local nHeight = (nBottom - nTop)
	--local nWidth = (nRight - nLeft)
		
	if self.tSettings.Position == "float" then
		nLeft, nTop, nRight, nBottom = wndArg:GetAnchorOffsets()
		--Print(string.format("wndArg: l=%d t=%d r=%d b=%d", nLeft, nTop, nRight, nBottom))
		local pLeft, pTop, pRight, pBottom = wndArg:GetAnchorPoints()
		
		nLeft = nLeft - 425
		nRight = nLeft + 425
		nBottom = nTop + nHeight
	
		-- Ensure on screen
		if pBottom > 0 and pBottom < 1 then
			local tMax = Apollo.GetDisplaySize()
			local sHeight = tMax.nHeight
			local nMargin = (150 * tMax.fScale)
			sHeight = (sHeight * pBottom) - nMargin
			if nBottom > sHeight then
				local nDiff = sHeight - nBottom
				nTop = nTop + nDiff
				nBottom = nBottom + nDiff
			end
		end
		-- End Ensure on screen
		
		wndDetails:SetAnchorPoints(pLeft, pTop, pRight , pBottom)
		wndDetails:SetAnchorOffsets(nLeft, nTop, nRight , nBottom)
		--Print(string.format("Details: l=%d t=%d r=%d b=%d h=%d", nLeft, nTop, nRight, nBottom, nHeight))
	else
		wndDetails:SetAnchorPoints(0.5, 0.5, 0.5 , 0.5)
		
		local nHeightHalf = math.ceil(nHeight / 2)
		
		nTop = nHeightHalf * -1 -75
		nLeft = - 525
		nRight = -75
		nBottom = nHeightHalf -75
		
		wndDetails:SetAnchorOffsets(nLeft, nTop, nRight , nBottom)
	end
	
	
end

function UnitedDialogs:PositionBubble(wndArg)
	if wndArg == nil then return end
	
	if self.tSettings.Position == "float" then
		
		local unitNpc = DialogSys.GetNPC()
		if not unitNpc then
			return
		end
		local tAnchor = unitNpc:GetOverheadAnchor()
		local nLeft, nTop, nRight, nBottom
		nLeft = tAnchor.x - (self.nWndNpcRight - self.nWndNpcLeft)
		nTop = tAnchor.y - (self.nWndNpcBottom - self.nWndNpcTop) + 40  --hardcoded
		nRight = tAnchor.x
		nBottom = tAnchor.y + 17  --hardcoded  -- The +40 is to get the dangling speech bubble *right* on the NPC

		-- Expand for text
		nTop = self:HelperExpandForText(nTop, wndArg)

		-- Ensure on screen
		local tMax = Apollo.GetDisplaySize()
		if nTop < 0 then -- Order matters
			nBottom = nBottom - nTop
			nTop = 0
		elseif nBottom > tMax.nHeight then
			nTop = nTop - (nBottom - tMax.nHeight)
			nBottom = tMax.nHeight
		end

		if nLeft < 0 then
			nRight = nRight - nLeft
			nLeft = 0
		elseif nRight > tMax.nWidth then
			nLeft = nLeft - (nRight - tMax.nWidth)
			nRight = tMax.nWidth
		end
		-- End Ensure on screen

		wndArg:SetAnchorPoints(0, 0, 0, 0)
		wndArg:SetAnchorOffsets(nLeft, nTop, nRight, nBottom)

	else --if self.tSettings.Position == "top" then
	
		local oLeft, oTop, oRight, oBottom = self.wndPlayer:GetAnchorPoints()
		wndArg:SetAnchorPoints(oLeft, oTop, oRight, oBottom)
		
		local pLeft, pTop, pRight, pBottom = self.wndPlayer:GetAnchorOffsets()
		local nLeft, nTop, nRight, nBottom
		--Print(string.format("Player: l=%d t=%d r=%d b=%d", pLeft, pTop, pRight, pBottom))
		
		if self.tSettings.Position == "left" then
			nRight = pLeft + 10
			nBottom = pTop + self:GetNeededHeigth(wndArg)
			nLeft = pLeft - self:GetNeededWidth(wndArg) + 10
			nTop = pTop
		else -- top
			nLeft =  pLeft	
			nRight = pRight
			nBottom = pTop + 5
			nTop = nBottom - self:GetNeededHeigth(wndArg)
		end
		
		-- Ensure on screen
		--[[if oTop > 0 and oTop < 1 then
			local tMax = Apollo.GetDisplaySize()
			local sHeight = tMax.nHeight
			local nMargin = (300 * tMax.fScale)
			sHeight = ((sHeight * oTop) - nMargin) * -1
			SPrint("%d %d %d", sHeight, nMargin, nTop)
			if nTop < sHeight then
				local nDiff = sHeight - nTop
				Print( nDiff)
				nTop = sHeight
				nRight = nRight + nDiff
				
				wndArg:SetAnchorOffsets(nLeft, nTop, nRight, nBottom)		
				wndArg:FindChild("BubbleText"):SetHeightToContentHeight()
				wndArg:FindChild("BubbleWindowContainer"):ArrangeChildrenVert()
			end
		end]]
		-- End Ensure on screen
		
		--Print(string.format("Bubble: l=%d t=%d r=%d b=%d", nLeft, nTop, nRight, nBottom))
		wndArg:SetAnchorOffsets(nLeft, nTop, nRight, nBottom)		
		
	end
end

function UnitedDialogs:GetNeededHeigth(wndArg)
	local nHeight
	local nLeft, nTop, nRight, nBottom = wndArg:FindChild("BubbleText"):GetAnchorOffsets()
	--Print(string.format("Text: l=%d t=%d r=%d b=%d", nLeft, nTop, nRight, nBottom))
	nHeight = (nBottom - nTop)
	if wndArg:FindChild("RewardsContainer"):IsShown() then
		local nTempLeft, nTempTop, nTempRight, nTempBottom = wndArg:FindChild("RewardsContainer"):GetAnchorOffsets()
		nHeight = nHeight + (nTempBottom - nTempTop)
	end
	return nHeight + 45
end

function UnitedDialogs:GetNeededWidth(wndArg)
	--local nWidth = wndArg:FindChild("BubbleWindowContainer"):GetWidth()
	local nWidth
	local nLeft, nTop, nRight, nBottom = wndArg:FindChild("BubbleText"):GetAnchorOffsets()
	Print(string.format("Text: l=%d t=%d r=%d b=%d", nLeft, nTop, nRight, nBottom))
	nWidth = nRight - nLeft
	return nWidth + 20
end

function UnitedDialogs:HelperExpandForText(nNewTop, wndArg)
	local nLeft, nTop, nRight, nBottom = wndArg:FindChild("BubbleText"):GetAnchorOffsets()
	nNewTop = nNewTop - (nBottom - nTop)
	if wndArg:FindChild("RewardsContainer"):IsShown() then
		local nTempLeft, nTempTop, nTempRight, nTempBottom = wndArg:FindChild("RewardsContainer"):GetAnchorOffsets()
		nNewTop = nNewTop - (nTempBottom - nTempTop)
	end
	return nNewTop
end

function UnitedDialogs:OnDestroyTooltip(wndHandler, wndControl)
	-- Note: If we use the code below (which is from default Dialog Adon), then tooltips only show once
	--if wndHandler == wndControl then
	--	wndHandler:SetTooltipDoc(nil)
	--end
end

function UnitedDialogs:OnGenerateTooltip(wndHandler, wndControl, eType, arg1, arg2)
	local xml = nil
	if wndHandler ~= wndControl then
		return
	end
	if eType == Tooltip.TooltipGenerateType_ItemData then
		local itemCurr = arg1
		local itemEquipped = itemCurr:GetEquippedItemForItemType()

		Tooltip.GetItemTooltipForm(self, wndControl, itemCurr, {bPrimary = true, bSelling = self.bVendorOpen, itemCompare = itemEquipped})

	elseif eType == Tooltip.TooltipGenerateType_Reputation or eType == Tooltip.TooltipGenerateType_TradeSkill then
		xml = XmlDoc.new()
		xml:StartTooltip(Tooltip.TooltipWidth)
		xml:AddLine(arg1)
		wndControl:SetTooltipDoc(xml)
	elseif eType == Tooltip.TooltipGenerateType_Money then
		xml = XmlDoc.new()
		xml:StartTooltip(Tooltip.TooltipWidth)
		xml:AddLine(arg1:GetMoneyString(), kcrDefaultColor, "CRB_InterfaceMedium")
		wndControl:SetTooltipDoc(xml)
	elseif wndHandler:GetData() then
		local itemCurr = wndHandler:GetData()
		local itemEquipped = itemCurr:GetEquippedItemForItemType()
		Tooltip.GetItemTooltipForm(self, wndControl, itemCurr, {bPrimary = true, bSelling = false, itemCompare = itemEquipped})
	else
		wndControl:SetTooltipDoc(nil)
	end
end

function UnitedDialogs:OnWindowClosed(wndHandler, wndControl) -- The 'esc' key from xml
	if wndHandler:GetId() ~= wndControl:GetId() then return end
	DialogSys.End()
end

function UnitedDialogs:OnUpdateTimer(strVarName, nCount)
	if self.wndNpc and self.wndNpc:IsShown() then
		self:PositionBubble(self.wndNpc)
	end
end

function UnitedDialogs:HelperBuildItemTooltip(wndArg, item)
	wndArg:SetTooltipDoc(nil)
	wndArg:SetTooltipDocSecondary(nil)
	local itemEquipped = item:GetEquippedItemForItemType()
	Tooltip.GetItemTooltipForm(self, wndArg, item, {bPrimary = true, bSelling = false, itemCompare = itemEquipped})
	--if itemEquipped then -- OLD
	--	Tooltip.GetItemTooltipForm(self, wndArg, itemEquipped, {bPrimary = false, bSelling = false, itemCompare = item})
	--end
end

function UnitedDialogs:HelperPrereqFailed(itemCurr)
	return itemCurr and itemCurr:IsEquippable() and not itemCurr:CanEquip()
end

function UnitedDialogs:HelperIsOptimalArmor(itemCurr)
	if not (itemCurr and itemCurr:IsEquippable() and itemCurr:CanEquip()) then return false end
	local nClassId = GameLib.GetPlayerUnit():GetClassId()
	local nOptimalArmor = 0
	if nClassId == GameLib.CodeEnumClass.Esper or nClassId == GameLib.CodeEnumClass.Spellslinger then
		nOptimalArmor = 1
	elseif nClassId == GameLib.CodeEnumClass.Stalker or nClassId == GameLib.CodeEnumClass.Medic then
		nOptimalArmor = 2
	elseif nClassId == GameLib.CodeEnumClass.Warrior or nClassId == GameLib.CodeEnumClass.Engineer then
		nOptimalArmor = 3
	end
	return itemCurr:GetItemCategory() == nOptimalArmor
end

---------------------------------------------------------------------------------------------------
-- UnitedDialogs Settings
---------------------------------------------------------------------------------------------------

function UnitedDialogs:LoadSettingsWindow()
	self.wndSettings = Apollo.LoadForm(self.xmlSettingsDoc, "UnitedDialogsSettingsForm", nil, self)
	self.wndSettingsPlayer = Apollo.LoadForm(self.xmlSettingsDoc, "PlayerModule", self.wndSettings:FindChild("ContentPlayer"), self)
	self.wndSettingsNpc = Apollo.LoadForm(self.xmlSettingsDoc, "NpcModule", self.wndSettings:FindChild("ContentNpc"), self)
	self.wndSettingsComm = Apollo.LoadForm(self.xmlSettingsDoc, "CommModule", self.wndSettings:FindChild("ContentComm"), self)
	self.wndSettings:Show(false, true)
	self.wndSettings:FindChild("ContentPlayer"):Show(true)
	self.wndSettings:FindChild("ContentNpc"):Show(false)
	self.wndSettings:FindChild("ContentComm"):Show(false)
	self.wndSettings:FindChild("ContentToggleContainer:PlayerDialogCheck"):SetCheck(true)
end

function UnitedDialogs:OnSettingsDocumentReady()
	self:LoadSettingsWindow()
	self.loadingSettings = nil
	self:ShowSettingsWindow()
end

function UnitedDialogs:ShowCommPlacementHelpers()
	local wndA = self.wndCommPlacementHelperA
	local wndB = self.wndCommPlacementHelperB
	local wndC = self.wndCommPlacementHelperC
	if wndA == nil then
		wndA = Apollo.LoadForm(self.xmlSettingsDoc, "CommPlacementHelper", nil, self)
		wndA:SetOpacity(0.8)
		wndA:FindChild("Title"):SetText("Communication Frame Location A")
		self.wndCommPlacementHelperA = wndA
	end
	if wndB == nil then
		wndB = Apollo.LoadForm(self.xmlSettingsDoc, "CommPlacementHelper", nil, self)
		wndB:SetOpacity(0.8)
		wndB:FindChild("Title"):SetText("Communication Frame Location B")
		self.wndCommPlacementHelperB = wndB
	end
	if wndC == nil then
		wndC = Apollo.LoadForm(self.xmlSettingsDoc, "CommPlacementHelper", nil, self)
		wndC:SetOpacity(0.8)
		wndC:FindChild("Title"):SetText("Communication Frame Location C")
		self.wndCommPlacementHelperC = wndC
	end
	if self.wndCommPlacementResponseBubble == nil then
		self.wndCommPlacementResponseBubble = Apollo.LoadForm(self.xmlSettingsDoc, "CommPlacementResponseBubble", nil, self)
	end
	wndA:SetAnchorOffsets(unpack(self.tSettings.CommPlacementLocationA))
	wndB:SetAnchorOffsets(unpack(self.tSettings.CommPlacementLocationB))
	wndC:SetAnchorOffsets(unpack(self.tSettings.CommPlacementLocationC))
	wndA:FindChild("CommExpandUp"):SetCheck(self.tSettings.CommExpandUpwards[0])
	wndA:FindChild("CommExpandDown"):SetCheck(not self.tSettings.CommExpandUpwards[0])
	wndB:FindChild("CommExpandUp"):SetCheck(self.tSettings.CommExpandUpwards[1])
	wndB:FindChild("CommExpandDown"):SetCheck(not self.tSettings.CommExpandUpwards[1])
	wndC:FindChild("CommExpandUp"):SetCheck(self.tSettings.CommExpandUpwards[2])
	wndC:FindChild("CommExpandDown"):SetCheck(not self.tSettings.CommExpandUpwards[2])
	wndA:Show(true)
	wndB:Show(true)
	wndC:Show(true)
	self.wndCommPlacementResponseBubble:Invoke() --Show(true)
end

function UnitedDialogs:OnCommPlacementResetToDefault(wndHandler, wndControl, eMouseButton)
	self.wndCommPlacementHelperA:SetAnchorOffsets(karCommPlacementLocationA[1], karCommPlacementLocationA[2], karCommPlacementLocationA[3], karCommPlacementLocationA[4])
	self.wndCommPlacementHelperB:SetAnchorOffsets(karCommPlacementLocationB[1], karCommPlacementLocationB[2], karCommPlacementLocationB[3], karCommPlacementLocationB[4])
	self.wndCommPlacementHelperC:SetAnchorOffsets(karCommPlacementLocationC[1], karCommPlacementLocationC[2], karCommPlacementLocationC[3], karCommPlacementLocationC[4])
end

function UnitedDialogs:OnCommPlacementCloseAndSave(wndHandler, wndControl, eMouseButton)
	local wndHelper = self.wndCommPlacementHelperA
	local nLeft, nTop, nRight, nBottom = wndHelper:GetAnchorOffsets()
	self.tSettings.CommPlacementLocationA = {	nLeft, nTop, nRight, nBottom }
	self.tSettings.CommExpandUpwards[0] = wndHelper:FindChild("CommExpandUp"):IsChecked()
	wndHelper:Show(false)
	
	wndHelper = self.wndCommPlacementHelperB
	nLeft, nTop, nRight, nBottom = wndHelper:GetAnchorOffsets()
	self.tSettings.CommPlacementLocationB = {	nLeft, nTop, nRight, nBottom }
	self.tSettings.CommExpandUpwards[1] = wndHelper:FindChild("CommExpandUp"):IsChecked()
	wndHelper:Show(false)
	
	wndHelper = self.wndCommPlacementHelperC
	nLeft, nTop, nRight, nBottom = wndHelper:GetAnchorOffsets()
	self.tSettings.CommPlacementLocationC = {	nLeft, nTop, nRight, nBottom }
	self.tSettings.CommExpandUpwards[2] = wndHelper:FindChild("CommExpandUp"):IsChecked()
	wndHelper:Show(false)
	
	self.wndCommPlacementResponseBubble:Close() --Show(false)
	self.wndSettings:Show(true)
end

function UnitedDialogs:OnSettingsCommPlacementAdjustButton()
	self:ShowCommPlacementHelpers()
	self.wndSettings:Show(false)
end

function UnitedDialogs:OnSettingsBGAlphaSliderChanging(wndHandler, wndControl, fValue)
	if not wndControl:IsMouseTarget() then return false end
	local nValue = math.ceil(fValue)
	return nValue % 5 == 0
end

function UnitedDialogs:OnSettingsBGAlphaSliderChanged(wndHandler, wndControl, fValue)
	local strName = wndControl:GetName()
	local nValue = math.ceil(fValue)
	
	if strName == "PlayerBGAlphaSlider" then
		self.tSettings.BubbleBGAlphaPlayer = nValue
		self:HelperSetBGAlpha(true, false, false)
	elseif strName == "NpcBGAlphaSlider" then
		self.tSettings.BubbleBGAlphaNpc = nValue
		self:HelperSetBGAlpha(false, true, false)
	elseif strName == "DetailsBGAlphaSlider" then
		self.tSettings.BubbleBGAlphaDetails = nValue
		self:HelperSetBGAlpha(false, false, true)
	end
	wndHandler:GetParent():FindChild(strName.."Value"):SetText(string.format("%.2f", nValue/100))
end

function UnitedDialogs:OnSettingsExtendFadeOutSliderChanging(wndHandler, wndControl, fValue)
	if not wndControl:IsMouseTarget() then return false end
	local nValue = tonumber(string.format("%.1f", fValue))
	return (nValue*10) % 5 == 0
end

function UnitedDialogs:OnSettingsExtendFadeOutSliderChanged(wndHandler, wndControl, fValue)
	local nValue = tonumber(string.format("%.1f", fValue))
	self.tSettings.ExtendCommFadeTimerFixedValue = nValue
	wndHandler:GetParent():FindChild("CommExtendFadeOutValue"):SetText(nValue)
end

function UnitedDialogs:ShowSettingsWindow()
	if self.loadingSettings then return end
	
	if not self.wndSettings then
		self.loadingSettings = true
		self.xmlSettingsDoc = XmlDoc.CreateFromFile("UnitedDialogsSettings.xml")
		self.xmlSettingsDoc:RegisterCallback("OnSettingsDocumentReady", self) 
		return
	end
	
	local wndControl = self.wndSettings:FindChild("PlayerInteractSubmit")
	wndControl:SetCheck(self.tSettings.InteractSubmit)
	wndControl:SetData("InteractSubmit")
	
	wndControl = self.wndSettings:FindChild("PlayerInteractSubmitNum")
	wndControl:SetCheck(self.tSettings.SubmitKeys)
	wndControl:SetData("SubmitKeys")
	
	wndControl = self.wndSettings:FindChild("PlayerInteractGlow")
	wndControl:SetCheck(self.tSettings.InteractGlow)
	wndControl:SetData("InteractGlow")
	
	wndControl = self.wndSettings:FindChild("PlayerFontSizeButton")
	wndControl:SetText(self.tSettings.FontTextPlayer)
	wndControl:SetData("FontTextPlayer")
	
	local nValue = self.tSettings.BubbleBGAlphaPlayer
	wndControl = self.wndSettings:FindChild("PlayerBGAlphaSliderValue")
	wndControl:SetText(string.format("%.2f", nValue/100))
	wndControl = self.wndSettings:FindChild("PlayerBGAlphaSlider")
	wndControl:SetValue(nValue)
	
	wndControl = self.wndSettings:FindChild("PlayerSafeRewardClick")
	wndControl:SetCheck(self.tSettings.SafeClick)
	wndControl:SetData("SafeClick")
	
	wndControl = self.wndSettings:FindChild("PlayerSafeRewardSelect")
	wndControl:SetCheck(self.tSettings.SafeRewardSelect)
	wndControl:SetData("SafeRewardSelect")
	
	wndControl = self.wndSettings:FindChild("PlayerUseKeybinds")
	wndControl:SetCheck(self.tSettings.UseKeybinds)
	wndControl:SetData("UseKeybinds")
	
	wndControl = self.wndSettings:FindChild("PlayerResponseKeys")
	wndControl:SetCheck(self.tSettings.ResponseKeys)
	wndControl:SetData("ResponseKeys")

	wndControl = self.wndSettings:FindChild("PlayerGoodbyeKeys")
	wndControl:SetCheck(self.tSettings.GoodbyeKeys)
	wndControl:SetData("GoodbyeKeys")
	
	wndControl = self.wndSettings:FindChild("PlayerVendorKeys")
	wndControl:SetCheck(self.tSettings.VendorKeys)
	wndControl:SetData("VendorKeys")
	
	wndControl = self.wndSettings:FindChild("PlayerPauseGameInput")
	wndControl:SetCheck(self.tSettings.SafeKeybinds)
	wndControl:SetData("SafeKeybinds")
	
	wndControl = self.wndSettings:FindChild("PlayerNumpadOnly")
	wndControl:SetCheck(not self.tSettings.SafeKeybinds)
	wndControl:SetData("NumpadOnly")
	
	wndControl = self.wndSettings:FindChild("PlayerUseKeybinds")
	wndControl:SetCheck(self.tSettings.UseKeybinds)
	wndControl:SetData("UseKeybinds")
	
	self:EnableResponseKeybindsControls(self.tSettings.UseKeybinds)
	
	
	wndControl = self.wndSettings:FindChild("NpcPositionFloat")
	wndControl:SetCheck(self.tSettings.Position == "float")
	wndControl:SetData("Position")
	
	wndControl = self.wndSettings:FindChild("NpcPositionTop")
	wndControl:SetCheck(self.tSettings.Position ~= "float")
	wndControl:SetData("Position")
	
	wndControl = self.wndSettings:FindChild("NpcRewardsHorizontal")
	wndControl:SetCheck(self.tSettings.Rewards ~= "normal")
	wndControl:SetData("Rewards")
	
	wndControl = self.wndSettings:FindChild("NpcRewardsVertical")
	wndControl:SetCheck(self.tSettings.Rewards == "normal")
	wndControl:SetData("Rewards")
	
	wndControl = self.wndSettings:FindChild("NpcRewardsShowXP")
	wndControl:SetCheck(self.tSettings.RewardsShowXP)
	wndControl:SetData("RewardsShowXP")
	
	wndControl = self.wndSettings:FindChild("NpcShowQuestDetailsBubble")
	wndControl:SetCheck(self.tSettings.ShowDetailsBubble)
	wndControl:SetData("ShowDetailsBubble")
		
	wndControl = self.wndSettings:FindChild("NpcFontSizeButton")
	wndControl:SetText(self.tSettings.FontTextNpc)
	wndControl:SetData("FontTextNpc")
	
	nValue = self.tSettings.BubbleBGAlphaNpc
	wndControl = self.wndSettings:FindChild("NpcBGAlphaSliderValue")
	wndControl:SetText(string.format("%.2f", nValue/100))
	wndControl = self.wndSettings:FindChild("NpcBGAlphaSlider")
	wndControl:SetValue(nValue)
	
	nValue = self.tSettings.BubbleBGAlphaDetails
	wndControl = self.wndSettings:FindChild("DetailsBGAlphaSliderValue")
	wndControl:SetText(string.format("%.2f", nValue/100))
	wndControl = self.wndSettings:FindChild("DetailsBGAlphaSlider")
	wndControl:SetValue(nValue)
	
	
	wndControl = self.wndSettings:FindChild("CommInteractClose")
	wndControl:SetCheck(self.tSettings.InteractComm)
	wndControl:SetData("InteractComm")
	
	wndControl = self.wndSettings:FindChild("CommMouseClickClose")
	wndControl:SetCheck(self.tSettings.CloseCommOnMouseClick)
	wndControl:SetData("CloseCommOnMouseClick")
	
	wndControl = self.wndSettings:FindChild("CommInteractSafe")
	wndControl:SetCheck(self.tSettings.SafeInteract)
	wndControl:SetData("SafeInteract")
	
	wndControl = self.wndSettings:FindChild("CommInteractPauseMoveTo")
	wndControl:SetCheck(self.tSettings.PauseMoveTo)
	wndControl:SetData("PauseMoveTo")
	
	wndControl = self.wndSettings:FindChild("CommFontSizeButton")
	wndControl:SetText(self.tSettings.FontTextComm)
	wndControl:SetData("FontTextComm")
	
	
	wndControl = self.wndSettings:FindChild("CommShowObjectives")
	wndControl:SetCheck(self.tSettings.CommShowObjectives)
	wndControl:SetData("CommShowObjectives")
	
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutAuto")
	wndControl:SetCheck(self.tSettings.ExtendCommFadeTimerAuto)
	wndControl:SetData("ExtendCommFadeTimerAuto")
	
	nValue = self.tSettings.ExtendCommFadeTimerFixedValue
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutFixed")
	wndControl:SetCheck(self.tSettings.ExtendCommFadeTimerFixed)
	wndControl:SetData("ExtendCommFadeTimerFixed")
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutValue")
	wndControl:SetText(nValue)
	--wndControl:Enable(self.tSettings.ExtendCommFadeTimerFixed)	
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutSlider")
	wndControl:SetValue(nValue)
	--wndControl:Enable(self.tSettings.ExtendCommFadeTimerFixed)	
	
	wndControl = self.wndSettings:FindChild("CommUseCommPlacement")
	wndControl:SetCheck(self.tSettings.UseCommPlacement)
	wndControl:SetData("UseCommPlacement")
	
	local wndOptions = self.wndSettings:FindChild("CommPlacementSimpleFraming")
	wndOptions:SetData("CommPlacementSimple")
	wndControl = wndOptions:FindChild("InCombatLocationA")
	wndControl:SetCheck(self.tSettings.CommPlacementSimpleCombat == 0)
	wndControl = wndOptions:FindChild("InCombatLocationB")
	wndControl:SetCheck(self.tSettings.CommPlacementSimpleCombat == 1)
	wndControl = wndOptions:FindChild("InCombatLocationC")
	wndControl:SetCheck(self.tSettings.CommPlacementSimpleCombat == 2)
	wndControl = wndOptions:FindChild("OutOfCombatLocationA")
	wndControl:SetCheck(self.tSettings.CommPlacementSimple == 0)
	wndControl = wndOptions:FindChild("OutOfCombatLocationB")
	wndControl:SetCheck(self.tSettings.CommPlacementSimple == 1)
	wndControl = wndOptions:FindChild("OutOfCombatLocationC")
	wndControl:SetCheck(self.tSettings.CommPlacementSimple == 2)
	
	wndOptions = self.wndSettings:FindChild("CommPlacementQuestFraming")
	wndOptions:SetData("CommPlacementQuest")
	wndControl = wndOptions:FindChild("InCombatLocationA")
	wndControl:SetCheck(self.tSettings.CommPlacementQuestCombat == 0)
	wndControl = wndOptions:FindChild("InCombatLocationB")
	wndControl:SetCheck(self.tSettings.CommPlacementQuestCombat == 1)
	wndControl = wndOptions:FindChild("InCombatLocationC")
	wndControl:SetCheck(self.tSettings.CommPlacementQuestCombat == 2)
	wndControl = wndOptions:FindChild("OutOfCombatLocationA")
	wndControl:SetCheck(self.tSettings.CommPlacementQuest == 0)
	wndControl = wndOptions:FindChild("OutOfCombatLocationB")
	wndControl:SetCheck(self.tSettings.CommPlacementQuest == 1)
	wndControl = wndOptions:FindChild("OutOfCombatLocationC")
	wndControl:SetCheck(self.tSettings.CommPlacementQuest == 2)
	
	self:EnableCommPlacementControls(self.tSettings.UseCommPlacement)
	
	self.wndSettings:Invoke()
end

function UnitedDialogs:OnSettingsPlayerDialogCheck(wndHandler, wndCtrl)
	self.wndSettings:FindChild("ContentPlayer"):Show(true)
	self.wndSettings:FindChild("ContentNpc"):Show(false)
	self.wndSettings:FindChild("ContentComm"):Show(false)
end

function UnitedDialogs:OnSettingsNpcDialogCheck(wndHandler, wndCtrl)
	self.wndSettings:FindChild("ContentPlayer"):Show(false)
	self.wndSettings:FindChild("ContentNpc"):Show(true)
	self.wndSettings:FindChild("ContentComm"):Show(false)
end

function UnitedDialogs:OnSettingsCommDialogCheck(wndHandler, wndCtrl)
	self.wndSettings:FindChild("ContentPlayer"):Show(false)
	self.wndSettings:FindChild("ContentNpc"):Show(false)
	self.wndSettings:FindChild("ContentComm"):Show(true)
end

-- when the OK button is clicked
function UnitedDialogs:OnSettingsOk()
	self.wndSettings:Close() --Show(false) -- hide the window
	self:UseSettings()
end

function UnitedDialogs:UseSettings()
	local wndControl = self.wndSettings:FindChild("PlayerInteractSubmit")
	self.tSettings.InteractSubmit = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("PlayerInteractSubmitNum")
	if wndControl:IsChecked() then
		self.tSettings.SubmitKeys = { 107 } -- Num-Add
	else
		self.tSettings.SubmitKeys = false	
	end
	
	self.tSettings.InteractQuest = self.tSettings.InteractSubmit or self.tSettings.SubmitKeys ~= nil	
	
	wndControl = self.wndSettings:FindChild("PlayerInteractGlow")
	self.tSettings.InteractGlow = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("PlayerFontSizeButton")
	self.tSettings.FontTextPlayer = wndControl:GetText()
	
	wndControl = self.wndSettings:FindChild("PlayerSafeRewardClick")
	self.tSettings.SafeClick = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("PlayerUseKeybinds")
	self.tSettings.UseKeybinds = wndControl:IsChecked()
	
	if self.tSettings.UseKeybinds then
		wndControl = self.wndSettings:FindChild("PlayerPauseGameInput")
		self.tSettings.SafeKeybinds = wndControl:IsChecked()
		
		--wndControl = self.wndSettings:FindChild("PlayerNumpadOnly")
		--self.tSettings.SafeKeybinds = not wndControl:IsChecked()
		
		wndControl = self.wndSettings:FindChild("PlayerResponseKeys")
		if wndControl:IsChecked() then
			if self.tSettings.SafeKeybinds then
				self.tSettings.ResponseKeys = { 49, 50, 51, 52, 53, 54, 55, 56, 57, 48 } -- 1-9, 0
				self.tSettings.CheckNumKeys = true
			else
				self.tSettings.ResponseKeys = { 49+48, 50+48, 51+48, 52+48, 53+48, 54+48, 55+48, 56+48, 57+48, 48+48 } -- 1-9, 0
			end
		else
			self.tSettings.ResponseKeys = false	
		end
		
		wndControl = self.wndSettings:FindChild("PlayerSafeRewardSelect")
		self.tSettings.SafeRewardSelect = wndControl:IsChecked()
		
		wndControl = self.wndSettings:FindChild("PlayerGoodbyeKeys")
		if wndControl:IsChecked() then
			if self.tSettings.SafeKeybinds then
				self.tSettings.GoodbyeKeys = { 81, 71, 109 } -- Q, G, Num-Minus
			else
				self.tSettings.GoodbyeKeys = { 109 } -- Num-Minus
			end
		else
			self.tSettings.GoodbyeKeys = false	
		end
		
		wndControl = self.wndSettings:FindChild("PlayerVendorKeys")
		if wndControl:IsChecked() then
			if self.tSettings.SafeKeybinds then
				self.tSettings.VendorKeys = { 86, 106 } -- V, Num-Multiply
			else
				self.tSettings.VendorKeys = { 106 } -- Num-Mutiply
			end
		else
			self.tSettings.VendorKeys = false	
		end
	end
	
	
	wndControl = self.wndSettings:FindChild("NpcPositionFloat")
	if wndControl:IsChecked() then
		self.tSettings.Position = "float"
	end
	
	wndControl = self.wndSettings:FindChild("NpcPositionTop")
	if wndControl:IsChecked() then
		self.tSettings.Position = "top"
	end
	
	wndControl = self.wndSettings:FindChild("NpcRewardsHorizontal")
	if wndControl:IsChecked() then
		self.tSettings.Rewards = "small"
	end
	
	wndControl = self.wndSettings:FindChild("NpcRewardsVertical")
	if wndControl:IsChecked() then
		self.tSettings.Rewards = "normal"
	end
	
	wndControl = self.wndSettings:FindChild("NpcRewardsShowXP")
	self.tSettings.RewardsShowXP = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("NpcShowQuestDetailsBubble")
	self.tSettings.ShowDetailsBubble = wndControl:IsChecked()
		
	wndControl = self.wndSettings:FindChild("NpcFontSizeButton")
	self.tSettings.FontTextNpc = wndControl:GetText()
	
	
	wndControl = self.wndSettings:FindChild("CommInteractClose")
	self.tSettings.InteractComm = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("CommMouseClickClose")
	self.tSettings.CloseCommOnMouseClick = wndControl:IsChecked()	
	
	wndControl = self.wndSettings:FindChild("CommInteractSafe")
	self.tSettings.SafeInteract = wndControl:IsChecked()	
	
	wndControl = self.wndSettings:FindChild("CommInteractPauseMoveTo")
	self.tSettings.PauseMoveTo = wndControl:IsChecked()	
	
	wndControl = self.wndSettings:FindChild("CommFontSizeButton")
	self.tSettings.FontTextComm = wndControl:GetText()
	
	wndControl = self.wndSettings:FindChild("CommShowObjectives")
	self.tSettings.CommShowObjectives = wndControl:IsChecked()	
	
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutAuto")
	self.tSettings.ExtendCommFadeTimerAuto = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("CommExtendFadeOutFixed")
	self.tSettings.ExtendCommFadeTimerFixed = wndControl:IsChecked()
	
	wndControl = self.wndSettings:FindChild("CommUseCommPlacement")
	self.tSettings.UseCommPlacement = wndControl:IsChecked()	
	
	if self.tSettings.UseCommPlacement then
		local wndOptions = self.wndSettings:FindChild("CommPlacementSimpleFraming")
		
		local wndA = wndOptions:FindChild("InCombatLocationA")
		local wndB = wndOptions:FindChild("InCombatLocationB")
		if wndA:IsChecked() then
			self.tSettings.CommPlacementSimpleCombat = 0
		elseif wndB:IsChecked() then
			self.tSettings.CommPlacementSimpleCombat = 1
		else
			self.tSettings.CommPlacementSimpleCombat = 2
		end
		wndA = wndOptions:FindChild("OutOfCombatLocationA")
		wndB = wndOptions:FindChild("OutOfCombatLocationB")
		if wndA:IsChecked() then
			self.tSettings.CommPlacementSimple = 0
		elseif wndB:IsChecked() then
			self.tSettings.CommPlacementSimple = 1
		else
			self.tSettings.CommPlacementSimple = 2
		end
		
		wndOptions = self.wndSettings:FindChild("CommPlacementQuestFraming")
		
		wndA = wndOptions:FindChild("InCombatLocationA")
		wndB = wndOptions:FindChild("InCombatLocationB")
		if wndA:IsChecked() then
			self.tSettings.CommPlacementQuestCombat = 0
		elseif wndB:IsChecked() then
			self.tSettings.CommPlacementQuestCombat = 1
		else
			self.tSettings.CommPlacementQuestCombat = 2
		end
		wndA = wndOptions:FindChild("OutOfCombatLocationA")
		wndB = wndOptions:FindChild("OutOfCombatLocationB")
		if wndA:IsChecked() then
			self.tSettings.CommPlacementQuest = 0
		elseif wndB:IsChecked() then
			self.tSettings.CommPlacementQuest = 1
		else
			self.tSettings.CommPlacementQuest = 2
		end
	end

end

-- when the Cancel button is clicked
function UnitedDialogs:OnSettingsCancel()
	self.wndSettings:Close() --Show(false) -- hide the window
end

function UnitedDialogs:OnSettingsDefault()
	self:LoadDefaultSettings()
	self:ShowSettingsWindow()
end

function UnitedDialogs:OnSettingsGenericSingleCheck(wndHandler, wndControl, eMouseButton)
	self:UseSettings()
end

function UnitedDialogs:EnableResponseKeybindsControls(bState)
	local wndControl = self.wndSettings:FindChild("PlayerPauseGameInput")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("PlayerNumpadOnly")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("PlayerResponseKeys")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("PlayerVendorKeys")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("PlayerGoodbyeKeys")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("PlayerSafeRewardSelect")
	wndControl:Enable(bState)	
end

function UnitedDialogs:EnableCommPlacementControls(bState)
	local wndOptions = self.wndSettings:FindChild("CommPlacementSimpleFraming")
	local wndControl = wndOptions:FindChild("InCombatLocationA")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("InCombatLocationB")
	wndControl:Enable(bState)
	wndControl = wndOptions:FindChild("OutOfCombatLocationA")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("OutOfCombatLocationB")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("OutOfCombatLocationC")
	wndControl:Enable(bState)	
	wndOptions = self.wndSettings:FindChild("CommPlacementQuestFraming")
	wndControl = wndOptions:FindChild("InCombatLocationA")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("InCombatLocationB")
	wndControl:Enable(bState)
	wndControl = wndOptions:FindChild("OutOfCombatLocationA")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("OutOfCombatLocationB")
	wndControl:Enable(bState)	
	wndControl = wndOptions:FindChild("OutOfCombatLocationC")
	wndControl:Enable(bState)	
	wndControl = self.wndSettings:FindChild("CommPlacementButton")
	wndControl:Enable(bState)	
end

function UnitedDialogs:OnSettingsUseResponseKeybindsSingleCheck(wndHandler, wndControl, eMouseButton)
	local bUseKeybinds = wndControl:IsChecked()
	self.tSettings.UseKeybinds = bUseKeybinds
	
	self:EnableResponseKeybindsControls(bUseKeybinds)
end

function UnitedDialogs:OnSettingsUseCommPlacementSingleCheck(wndHandler, wndControl, eMouseButton)
	local bUseCommPlacement = wndControl:IsChecked()
	self.tSettings.UseCommPlacement = bUseCommPlacement
	
	self:EnableCommPlacementControls(bUseCommPlacement)
end

function UnitedDialogs:OnSettingsCommExtendFadeOutFixedSingleCheck(wndHandler, wndControl, eMouseButton)
	local bCommExtendFadeOutFixed = wndControl:IsChecked()
	self.tSettings.ExtendCommFadeTimerFixed = bCommExtendFadeOutFixed
	
	--wndControl = self.wndSettings:FindChild("CommExtendFadeOutValue")
	--wndControl:Enable(bCommExtendFadeOutFixed)	
	--wndControl = self.wndSettings:FindChild("CommExtendFadeOutSlider")
	--wndControl:Enable(bCommExtendFadeOutFixed)	
end

function UnitedDialogs:OnSettingsNpcFontSizeFlyoutButton( wndHandler, wndControl, eMouseButton )
	local strFont = wndControl:GetText()
	self.wndFontSizeButton:SetText(strFont)
	self.wndFontSizeButton:SetFont(strFont)
	
	self.tSettings.FontTextNpc = strFont
	
	-- Hide the flyout window
	self.wndFontSizeFlyout:Show(false)
	self.wndFontSizeButton:SetCheck(false)
end

function UnitedDialogs:OnSettingsPlayerFontSizeFlyoutButton( wndHandler, wndControl, eMouseButton )
	local strFont = wndControl:GetText()
	self.wndFontSizeButton:SetText(strFont)
	self.wndFontSizeButton:SetFont(strFont)
	
	self.tSettings.FontTextPlayer = strFont
	
	-- Hide the flyout window
	self.wndFontSizeFlyout:Show(false)
	self.wndFontSizeButton:SetCheck(false)
end

function UnitedDialogs:OnSettingsCommFontSizeFlyoutButton( wndHandler, wndControl, eMouseButton )
	local strFont = wndControl:GetText()
	self.wndFontSizeButton:SetText(strFont)
	self.wndFontSizeButton:SetFont(strFont)
	
	self.tSettings.FontTextPlayer = strFont
	
	-- Hide the flyout window
	self.wndFontSizeFlyout:Show(false)
	self.wndFontSizeButton:SetCheck(false)
end

function UnitedDialogs:OnSettingsToggleFontSizeFlyout( wndHandler, wndControl, eMouseButton )
	-- Toggle the drop-down
	self.wndFontSizeFlyout = wndHandler:FindChild("FontSizeFlyout")
	self.wndFontSizeButton = wndHandler
	
	local isVisible = self.wndFontSizeFlyout:IsVisible()
	self.wndFontSizeFlyout:Show(not isVisible)

	wndControl:SetCheck(not isVisible)
end

---------------------------------------------------------------------------------------------------
-- Tutorial anchor request
---------------------------------------------------------------------------------------------------

function UnitedDialogs:OnTutorial_RequestUIAnchor(eAnchor, idTutorial, strPopupText)
	local tAnchors =
	{
		[GameLib.CodeEnumTutorialAnchor.QuestIntroduction] 	= true,
		[GameLib.CodeEnumTutorialAnchor.QuestAccept] 		= true,
	}
	
	if not tAnchors[eAnchor] or not self.wndPlayer then
		return
	end
	
	if not self.wndPlayer:FindChild("ResponseItemBtn") then
		self.tPendingTutorialData = {eAnchor = eAnchor, idTutorial = idTutorial, strPopupText = strPopupText}
	else	
		local tAnchorMapping = 
		{
			[GameLib.CodeEnumTutorialAnchor.QuestIntroduction] 	= self.wndPlayer:FindChild("ResponseItemBtn"),
			[GameLib.CodeEnumTutorialAnchor.QuestAccept] 		= self.wndPlayer:FindChild("ResponseItemBtn"),
		}
		
		if tAnchorMapping[eAnchor] then
			Event_FireGenericEvent("Tutorial_ShowCallout", eAnchor, idTutorial, strPopupText, tAnchorMapping[eAnchor])
		end
	end
end


---------------------------------------------------------------------------------------------------
-- UnitedDialogs instance
---------------------------------------------------------------------------------------------------
UnitedDialogsInst = UnitedDialogs:new()
UnitedDialogsInst:Init()
