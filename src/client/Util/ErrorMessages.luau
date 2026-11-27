--!strict
-- The single table mapping every contract error code (plus two client-side codes) to a friendly message.
local ErrorMessages = {}

ErrorMessages.Messages = {
	RATE_LIMITED = "Slow down, matey! Try again in a moment.",
	INVALID_ARGUMENT = "That didn't work. Please try again.",
	NOT_FOUND = "That treasure couldn't be found.",
	TOO_FAR = "You're too far away. Move closer!",
	COOLDOWN = "Not ready yet. Come back soon!",
	INSUFFICIENT_COINS = "Not enough coins for that.",
	ALREADY_OWNED = "You already own that.",
	MAX_LEVEL = "That upgrade is already maxed out.",
	LOCKED = "That is still locked.",
	NOT_LOADED = "Your data is still loading. Try again in a moment.",
	INTERNAL = "Something went wrong aboard the ship. Try again later.",
	-- client-side only
	TIMEOUT = "The server took too long to answer. Try again.",
	CLIENT_ERROR = "Couldn't reach the server. Check your connection.",
} :: { [string]: string }

local FALLBACK = "Something went wrong. Please try again."

function ErrorMessages.Get(code: any): string
	if type(code) == "string" then
		local message = ErrorMessages.Messages[code]
		if message then
			return message
		end
	end
	return FALLBACK
end

return ErrorMessages
