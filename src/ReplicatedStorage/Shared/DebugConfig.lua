--!strict
-- Who can open the shared Iris debug window, and how.
-- In Studio it is always available; in live games only for these UserIds.
return table.freeze({
	AllowedUserIds = table.freeze({} :: { number }),
	ToggleKey = Enum.KeyCode.F4,
	StartOpen = true, -- open the window as soon as it's available
})
