--!strict
--[[
	HideCoreGui (ReplicatedFirst): no Roblox chat window and no player list
	(the Cash / Best Night scores) in any place, from the first frame.

	The scores are still kept in leaderstats, which the Hub's board reads; only
	the list on screen is off. Runs before Knit so neither flashes up on start.
]]

local StarterGui = game:GetService("StarterGui")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
