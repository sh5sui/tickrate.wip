local ui = loadstring(game:HttpGet("https://raw.githubusercontent.com/sh5sui/tickrate.wip-pub-/refs/heads/main/uisrc.lua"))()

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer

local State = {
	TargetPlaceId = game.PlaceId,
	MaxPages = 10,
	ExcludeCurrent = true,
	MinPlayers = 1,
	MaxPlayers = 4,
	MaxPing = 180,
	AntiAFK = true,
	AutoRehop = false,
	RehopThreshold = 6,
	QueueOnTeleport = true,
	QueueScriptUrl = "",
	TargetJobId = "",
	Busy = false,
	RehopCooldown = false,
	LastServers = {},
}

local function httpGet(url)
	local requestFn = (syn and syn.request)
		or (http and http.request)
		or http_request
		or request
		or (fluxus and fluxus.request)

	if requestFn then
		local ok, res = pcall(requestFn, {
			Url = url,
			Method = "GET",
			Headers = {
				["Accept"] = "application/json",
			},
		})
		if not ok or type(res) ~= "table" then
			return false, 0, tostring(res)
		end
		return true, res.StatusCode or 200, res.Body or ""
	end

	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" then
		return true, 200, body
	end
	return false, 0, tostring(body)
end

local function copyText(text)
	local clipFn = setclipboard or toclipboard or (syn and syn.write_clipboard)
	if clipFn then
		clipFn(text)
		return true
	end
	return false
end

local function queuePersistence()
	if not State.QueueOnTeleport then
		return
	end
	local queueFn = queue_on_teleport
		or (syn and syn.queue_on_teleport)
		or (fluxus and fluxus.queue_on_teleport)
	if not queueFn then
		return
	end
	if State.QueueScriptUrl ~= "" then
		queueFn(string.format('loadstring(game:HttpGet(%q))()', State.QueueScriptUrl))
	elseif getgenv and getgenv().ParkFinderSource and type(getgenv().ParkFinderSource) == "string" then
		queueFn(getgenv().ParkFinderSource)
	end
end

local window = ui.create("tickrate.wip", Vector2.new(530, 445))
ui.watermark("tickrate.wip | private")
ui.notify("Normal", "welcome to tickrate.wip", 5)
ui.ToggleKey = Enum.KeyCode.Insert

local serverTab = ui.tab("server", { "finder", "alt sync" })
local menuTab = ui.tab("menu", { "general" })

local ScanSec = serverTab:Section("scanner", "Left", "finder")
local FilterSec = serverTab:Section("filters", "Right", "finder")
local SyncSec = serverTab:Section("alt sync", "Left", "alt sync")
local PersistSec = serverTab:Section("persistence", "Right", "alt sync")
local MenuSec = menuTab:Section("menu", "Left", "general")

local StatusLabel = ScanSec:Label({ Title = "status: ready" })
local BestLabel = ScanSec:Label({ Title = "best: none" })
local PlayerCountLabel = ScanSec:Label({ Title = string.format("players: %d", #Players:GetPlayers()) })

local function setStatus(msg, notifType)
	StatusLabel:Set("status: " .. msg)
	if notifType then
		ui.notify(notifType, msg, 3.5)
	end
end

local function fetchFilteredServers(placeId)
	local servers = {}
	local cursor = ""
	local page = 0

	while page < State.MaxPages do
		page += 1
		setStatus(string.format("scanning page %d/%d...", page, State.MaxPages))

		local url = string.format(
			"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&excludeFullGames=true%s",
			placeId,
			cursor ~= "" and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
		)

		local decoded = nil
		local attempt = 0
		while attempt < 3 do
			attempt += 1
			local ok, status, body = httpGet(url)
			if ok and status == 200 then
				local parseOk, data = pcall(HttpService.JSONDecode, HttpService, body)
				if parseOk and type(data) == "table" and type(data.data) == "table" then
					decoded = data
					break
				end
			elseif status == 429 then
				setStatus("rate limited (429), waiting 4s...")
				task.wait(4)
			else
				task.wait(1)
			end
		end

		if not decoded then
			setStatus(string.format("stopped at page %d", page), "Warning")
			break
		end

		local earlyStop = false
		for _, srv in ipairs(decoded.data) do
			local id = srv.id
			local playing = tonumber(srv.playing) or 0
			local maxPlayers = tonumber(srv.maxPlayers) or 0
			local ping = tonumber(srv.ping) or 9999

			local isCurrent = State.ExcludeCurrent and (id == game.JobId) and (placeId == game.PlaceId)
			if id and not isCurrent and maxPlayers > 0 and playing < maxPlayers then
				if playing >= State.MinPlayers and playing <= State.MaxPlayers and ping <= State.MaxPing then
					table.insert(servers, {
						id = id,
						playing = playing,
						maxPlayers = maxPlayers,
						ping = ping,
					})
					if playing <= 1 then
						earlyStop = true
					end
				end
			end
		end

		if earlyStop then
			break
		end

		if decoded.nextPageCursor and decoded.nextPageCursor ~= "" then
			cursor = decoded.nextPageCursor
			task.wait(0.25)
		else
			break
		end
	end

	table.sort(servers, function(a, b)
		if a.playing ~= b.playing then
			return a.playing < b.playing
		end
		return a.ping < b.ping
	end)

	return servers
end

local function tryTeleport(placeId, jobId)
	if not LocalPlayer then
		return false, "localplayer missing"
	end

	queuePersistence()

	local failed = false
	local failMsg = ""
	local conn
	conn = TeleportService.TeleportInitFailed:Connect(function(player, result, err)
		if player == LocalPlayer then
			failed = true
			failMsg = string.format("%s (%s)", tostring(result), tostring(err))
		end
	end)

	setStatus("joining " .. string.sub(jobId, 1, 8) .. "...")

	local ok, err = pcall(function()
		TeleportService:TeleportToPlaceInstance(placeId, jobId, LocalPlayer)
	end)

	if not ok then
		conn:Disconnect()
		return false, tostring(err)
	end

	local elapsed = 0
	while elapsed < 4 and not failed do
		task.wait(0.25)
		elapsed += 0.25
	end

	conn:Disconnect()
	if failed then
		return false, failMsg
	end
	return true, "ok"
end

local function runFinder(autoJoin)
	if State.Busy then
		return
	end
	local placeId = tonumber(State.TargetPlaceId)
	if not placeId then
		setStatus("invalid placeid", "Error")
		return
	end

	State.Busy = true
	task.spawn(function()
		local servers = fetchFilteredServers(placeId)
		State.LastServers = servers

		if #servers == 0 then
			BestLabel:Set("best: none")
			setStatus("no matching servers found", "Warning")
			State.Busy = false
			return
		end

		local best = servers[1]
		BestLabel:Set(string.format("best: %d/%d (%dms)", best.playing, best.maxPlayers, best.ping))
		setStatus(string.format("found %d servers", #servers), "Normal")

		if autoJoin then
			for i, srv in ipairs(servers) do
				setStatus(string.format("attempt %d/%d (%d/%d, %dms)", i, #servers, srv.playing, srv.maxPlayers, srv.ping))
				local ok, msg = tryTeleport(placeId, srv.id)
				if ok then
					State.Busy = false
					return
				end
				setStatus("failed: " .. msg)
				task.wait(1.5)
			end
			setStatus("all matching servers failed", "Error")
		end

		State.Busy = false
	end)
end

ScanSec:Textbox({
	Title = "target placeid",
	Flag = "target-placeid",
	Default = tostring(game.PlaceId),
	Placeholder = "enter park placeid...",
	Callback = function(val)
		local num = tonumber(val)
		if num then
			State.TargetPlaceId = num
		end
	end,
})

ScanSec:Button({
	Title = "find & auto-join lowest",
	Callback = function()
		runFinder(true)
	end,
})

ScanSec:Button({
	Title = "scan only",
	Callback = function()
		runFinder(false)
	end,
})

ScanSec:Button({
	Title = "join best scanned",
	Callback = function()
		if #State.LastServers == 0 then
			setStatus("scan first", "Warning")
			return
		end
		task.spawn(function()
			local ok, msg = tryTeleport(State.TargetPlaceId, State.LastServers[1].id)
			if not ok then
				setStatus("join failed: " .. msg, "Error")
			end
		end)
	end,
})

FilterSec:Slider({
	Title = "min players",
	Flag = "min-players",
	Min = 0,
	Max = 20,
	Default = State.MinPlayers,
	Decimals = 0,
	Callback = function(v)
		State.MinPlayers = v
	end,
})

FilterSec:Slider({
	Title = "max players",
	Flag = "max-players",
	Min = 1,
	Max = 30,
	Default = State.MaxPlayers,
	Decimals = 0,
	Callback = function(v)
		State.MaxPlayers = v
	end,
})

FilterSec:Slider({
	Title = "max ping",
	Flag = "max-ping",
	Min = 50,
	Max = 500,
	Default = State.MaxPing,
	Decimals = 0,
	Symbol = "ms",
	Callback = function(v)
		State.MaxPing = v
	end,
})

FilterSec:Slider({
	Title = "max pages",
	Flag = "max-pages",
	Min = 1,
	Max = 20,
	Default = State.MaxPages,
	Decimals = 0,
	Callback = function(v)
		State.MaxPages = v
	end,
})

FilterSec:Toggle({
	Title = "exclude current server",
	Flag = "exclude-current",
	Default = State.ExcludeCurrent,
	Callback = function(v)
		State.ExcludeCurrent = v
	end,
})

FilterSec:Toggle({
	Title = "anti-afk",
	Flag = "anti-afk",
	Default = State.AntiAFK,
	Callback = function(v)
		State.AntiAFK = v
	end,
})

FilterSec:Toggle({
	Title = "auto re-hop on pop spike",
	Flag = "auto-rehop",
	Default = State.AutoRehop,
	Callback = function(v)
		State.AutoRehop = v
	end,
})

FilterSec:Slider({
	Title = "re-hop player threshold",
	Flag = "rehop-threshold",
	Min = 2,
	Max = 30,
	Default = State.RehopThreshold,
	Decimals = 0,
	Callback = function(v)
		State.RehopThreshold = v
	end,
})

SyncSec:Label({ Title = "jobid: " .. string.sub(game.JobId, 1, 18) .. "..." })

SyncSec:Button({
	Title = "copy current jobid",
	Callback = function()
		if copyText(game.JobId) then
			ui.notify("Normal", "copied current jobid", 2.5)
		else
			ui.notify("Warning", "clipboard unavailable", 2.5)
		end
	end,
})

SyncSec:Button({
	Title = "copy join link",
	Callback = function()
		local link = string.format("roblox://experiences/start?placeId=%d&gameInstanceId=%s", game.PlaceId, game.JobId)
		if copyText(link) then
			ui.notify("Normal", "copied join link", 2.5)
		else
			ui.notify("Warning", "clipboard unavailable", 2.5)
		end
	end,
})

SyncSec:Textbox({
	Title = "target jobid",
	Flag = "target-jobid",
	Default = "",
	Placeholder = "paste alt jobid...",
	Callback = function(val)
		State.TargetJobId = string.gsub(val, "%s+", "")
	end,
})

SyncSec:Button({
	Title = "join target jobid",
	Callback = function()
		if State.TargetJobId == "" then
			ui.notify("Warning", "enter a jobid first", 2.5)
			return
		end
		task.spawn(function()
			local ok, msg = tryTeleport(State.TargetPlaceId, State.TargetJobId)
			if not ok then
				setStatus("jobid join failed: " .. msg, "Error")
			end
		end)
	end,
})

PersistSec:Toggle({
	Title = "queue on teleport",
	Flag = "queue-on-teleport",
	Default = State.QueueOnTeleport,
	Callback = function(v)
		State.QueueOnTeleport = v
	end,
})

PersistSec:Textbox({
	Title = "script url (for queue)",
	Flag = "queue-script-url",
	Default = "",
	Placeholder = "https://.../park_finder_ui.lua",
	Callback = function(val)
		State.QueueScriptUrl = val
	end,
})

local menubind
menubind = MenuSec:Label({
	Title = "menu toggle: " .. ui.ToggleKey.Name,
}):Keybind({
	Title = "menu toggle",
	Flag = "menu-toggle-bind",
	Default = ui.ToggleKey,
	Callback = function(menukey)
		if menukey.EnumType == Enum.KeyCode then
			task.defer(function()
				ui.ToggleKey = menukey
				menubind:Set("menu toggle: " .. ui.ToggleKey.Name)
			end)
		end
	end,
})

MenuSec:Toggle({
	Title = "watermark",
	Flag = "watermark-toggle",
	Default = true,
	Callback = function(enabled)
		if enabled then
			ui.watermark("tickrate.wip | private")
		else
			ui.watermark(false)
		end
	end,
})

LocalPlayer.Idled:Connect(function()
	if State.AntiAFK then
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end
end)

local function checkPopulationSpike()
	local count = #Players:GetPlayers()
	PlayerCountLabel:Set(string.format("players: %d", count))
	if State.AutoRehop and not State.Busy and not State.RehopCooldown then
		if count >= State.RehopThreshold then
			State.RehopCooldown = true
			setStatus(string.format("pop spike (%d >= %d), re-hopping...", count, State.RehopThreshold), "Warning")
			runFinder(true)
			task.delay(10, function()
				State.RehopCooldown = false
			end)
		end
	end
end

Players.PlayerAdded:Connect(function()
	checkPopulationSpike()
end)

Players.PlayerRemoving:Connect(function()
	task.defer(function()
		PlayerCountLabel:Set(string.format("players: %d", #Players:GetPlayers()))
	end)
end)
