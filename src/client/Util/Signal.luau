--!strict
-- Minimal signal used by DataController.Changed. Handlers run in their own threads
-- so one failing handler cannot break the others.
export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal = {
	Connect: (self: Signal, fn: (...any) -> ()) -> Connection,
	Once: (self: Signal, fn: (...any) -> ()) -> Connection,
	Fire: (self: Signal, ...any) -> (),
	DisconnectAll: (self: Signal) -> (),
}

type Handler = {
	fn: (...any) -> (),
	connection: Connection,
}

local SignalImpl = {}
SignalImpl.__index = SignalImpl

function SignalImpl.new(): Signal
	local self = setmetatable({ _handlers = {} :: { Handler } }, SignalImpl)
	return (self :: any) :: Signal
end

function SignalImpl.Connect(self: any, fn: (...any) -> ()): Connection
	local handlers: { Handler } = self._handlers
	local handler: Handler = nil :: any
	local connection: Connection = {
		Connected = true,
		Disconnect = function(c: Connection)
			if not c.Connected then
				return
			end
			c.Connected = false
			local index = table.find(handlers, handler)
			if index then
				table.remove(handlers, index)
			end
		end,
	}
	handler = { fn = fn, connection = connection }
	table.insert(handlers, handler)
	return connection
end

function SignalImpl.Once(self: any, fn: (...any) -> ()): Connection
	local connection: Connection = nil :: any
	connection = SignalImpl.Connect(self, function(...: any)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

function SignalImpl.Fire(self: any, ...: any)
	local handlers: { Handler } = self._handlers
	for _, handler in table.clone(handlers) do
		if handler.connection.Connected then
			task.spawn(handler.fn, ...)
		end
	end
end

function SignalImpl.DisconnectAll(self: any)
	local handlers: { Handler } = self._handlers
	for _, handler in table.clone(handlers) do
		handler.connection:Disconnect()
	end
end

return SignalImpl
