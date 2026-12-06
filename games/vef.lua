local Lighting = game:GetService("Lighting")
local ui = loadstring(game:HttpGet("https://raw.githubusercontent.com/sh5sui/tickrate.wip/refs/heads/main/uisrc.lua?t=" .. os.time()))()
local players = game:GetService("Players")
local RunService = game:GetService("RunService")

local window = ui.create("tickrate.wip", Vector2.new(530, 445))
ui.watermark("tickrate.wip | private")
ui.notify("Normal", "welcome to tickrate.wip", 5)
ui.ToggleKey = Enum.KeyCode.Insert

local config = ui.tab("config", {"general"})
local player = ui.tab("player", {"local"})
local world = ui.tab("world", {"sky", "lighting"})
local misc = ui.tab("misc", {"general"})
local physics = ui.tab("physics", {"general"})

local function chase()
    local getgenv = getgenv or function() return shared end
    local cloneref = cloneref or clonereference or function(Any) return Any end

    getgenv().PATH = workspace:FindFirstChild("Balls", true)
    getgenv().TOOLS = {"Dribble", "Pass", "Tackle"}
    getgenv().MAX_DISTANCE = ui.Flags["chase-max-distance"] or 50
    getgenv().KEEP_DISTANCE = ui.Flags["chase-keep-distance"] or 6
    getgenv().HUMANIZATION = ui.Flags["chase-humanize"] or 35
    getgenv().OWNERCHECK = false
    getgenv().AIRCHECK = false
    getgenv().PREDICTION = true

    if type(getgenv()._CHASE_CLEANUP) == "function" then
        pcall(getgenv()._CHASE_CLEANUP)
    end
    getgenv().LOADED = true

    local Players = cloneref(game:GetService("Players"))
    local RunService = cloneref(game:GetService("RunService"))
    local UserInputService = cloneref(game:GetService("UserInputService"))

    local LocalPlayer = Players.LocalPlayer
    local Character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    local Humanoid: Humanoid = Character:WaitForChild("Humanoid")
    local HumanoidRootPart: Part = Character:WaitForChild("HumanoidRootPart")
    local Head: Part = Character:WaitForChild("Head")

    local Connections = {}
    local GlobalConnections = {}
    local Tool = false
    local LastToucher = {}
    local HookedBalls = {}
    local PathConnections = {}
    local HookedPath = nil

    local WasChasing = false
    local ChangedAutoRotate = false
    local SavedAutoRotate = true
    local CurrentMoveDir = Vector3.zero
    local LastTargetPlayer = nil
    local ReactionUntil = 0
    local NoiseSeed = math.random() * 100

    local TOUCH_KEYS = {"LastTouch", "LastTouched", "LastHit", "Owner", "Holder"}
    local MOVE_KEYS = {
        Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D,
        Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right
    }

    local function IsUserMoving()
        if UserInputService:GetFocusedTextBox() then return false end
        for _, Key in ipairs(MOVE_KEYS) do
            if UserInputService:IsKeyDown(Key) then
                return true
            end
        end
        return false
    end

    local function RestoreAutoRotate()
        if ChangedAutoRotate and Humanoid and Humanoid.Parent then
            Humanoid.AutoRotate = SavedAutoRotate
        end
        ChangedAutoRotate = false
    end

    local function StopChasing()
        if WasChasing and Humanoid and Humanoid.Parent then
            Humanoid:Move(Vector3.zero, false)
        end
        RestoreAutoRotate()
        WasChasing = false
        CurrentMoveDir = Vector3.zero
        LastTargetPlayer = nil
    end

    local function IsTeammate(OtherPlayer)
        if not OtherPlayer or OtherPlayer == LocalPlayer then
            return true
        end
        if LocalPlayer.Neutral or OtherPlayer.Neutral then
            return false
        end
        if LocalPlayer.Team and OtherPlayer.Team then
            return LocalPlayer.Team == OtherPlayer.Team
        end
        return false
    end

    local function GetPlayerFromPart(Part)
        if not Part then return nil end
        local Model = Part:FindFirstAncestorOfClass("Model")
        if not Model then return nil end
        return Players:GetPlayerFromCharacter(Model)
    end

    local function ExtractBallPart(Instance)
        if not Instance then return nil end
        if Instance:IsA("BasePart") then return Instance end
        if Instance:IsA("Model") then
            return Instance.PrimaryPart or Instance:FindFirstChildWhichIsA("BasePart")
        end
        return nil
    end

    local function HookBall(Child)
        local Ball = ExtractBallPart(Child)
        if not Ball or HookedBalls[Ball] then return end
        HookedBalls[Ball] = Ball.Touched:Connect(function(OtherPart)
            local Toucher = GetPlayerFromPart(OtherPart)
            if Toucher then
                LastToucher[Ball] = Toucher
            end
        end)
    end

    local function UnhookBall(Child)
        local Ball = ExtractBallPart(Child)
        if not Ball then return end
        if HookedBalls[Ball] then
            HookedBalls[Ball]:Disconnect()
            HookedBalls[Ball] = nil
        end
        LastToucher[Ball] = nil
    end

    local function SetupPath(Path)
        if HookedPath == Path then return end

        for _, Connection in PathConnections do
            Connection:Disconnect()
        end
        table.clear(PathConnections)

        for Ball in pairs(HookedBalls) do
            UnhookBall(Ball)
        end

        HookedPath = Path
        if not Path then return end

        for _, Child in Path:GetChildren() do
            HookBall(Child)
        end

        table.insert(PathConnections, Path.ChildAdded:Connect(HookBall))
        table.insert(PathConnections, Path.ChildRemoved:Connect(UnhookBall))
    end

    local function ResolveLastToucher(Ball)
        -- 1. Check connected parts (welds/motor6d when dribbling or holding)
        local okConn, connected = pcall(function() return Ball:GetConnectedParts() end)
        if okConn and connected then
            for _, Part in ipairs(connected) do
                if Part ~= Ball then
                    local Player = GetPlayerFromPart(Part)
                    if Player then
                        LastToucher[Ball] = Player
                        return Player
                    end
                end
            end
        end

        -- 2. Check touching parts
        local okTouch, touching = pcall(function() return Ball:GetTouchingParts() end)
        if okTouch and touching then
            for _, Part in ipairs(touching) do
                local Player = GetPlayerFromPart(Part)
                if Player then
                    LastToucher[Ball] = Player
                    return Player
                end
            end
        end

        -- 3. Check known attributes and ValueObjects on the ball
        for _, Key in ipairs(TOUCH_KEYS) do
            local Attr = Ball:GetAttribute(Key)
            if typeof(Attr) == "string" and Attr ~= "" then
                local Found = Players:FindFirstChild(Attr)
                if Found then
                    LastToucher[Ball] = Found
                    return Found
                end
            elseif typeof(Attr) == "number" and Attr > 0 then
                local Found = Players:GetPlayerByUserId(Attr)
                if Found then
                    LastToucher[Ball] = Found
                    return Found
                end
            end

            local Obj = Ball:FindFirstChild(Key)
            if Obj then
                if Obj:IsA("ObjectValue") and Obj.Value then
                    if Obj.Value:IsA("Player") then
                        LastToucher[Ball] = Obj.Value
                        return Obj.Value
                    elseif Obj.Value:IsA("Model") then
                        local Found = Players:GetPlayerFromCharacter(Obj.Value)
                        if Found then
                            LastToucher[Ball] = Found
                            return Found
                        end
                    end
                elseif Obj:IsA("StringValue") and Obj.Value ~= "" then
                    local Found = Players:FindFirstChild(Obj.Value)
                    if Found then
                        LastToucher[Ball] = Found
                        return Found
                    end
                elseif (Obj:IsA("IntValue") or Obj:IsA("NumberValue")) and Obj.Value > 0 then
                    local Found = Players:GetPlayerByUserId(Obj.Value)
                    if Found then
                        LastToucher[Ball] = Found
                        return Found
                    end
                end
            end
        end

        -- 4. Scan any ObjectValue/StringValue child pointing to a player/character
        for _, Child in ipairs(Ball:GetChildren()) do
            if Child:IsA("ObjectValue") and Child.Value then
                if Child.Value:IsA("Player") then
                    LastToucher[Ball] = Child.Value
                    return Child.Value
                elseif Child.Value:IsA("Model") then
                    local Found = Players:GetPlayerFromCharacter(Child.Value)
                    if Found then
                        LastToucher[Ball] = Found
                        return Found
                    end
                end
            elseif Child:IsA("StringValue") and Child.Value ~= "" then
                local Found = Players:FindFirstChild(Child.Value)
                if Found then
                    LastToucher[Ball] = Found
                    return Found
                end
            end
        end

        -- 5. Proximity check: if any player (including self/teammate) is within 6.5 studs of the ball, record them
        local ClosestNearPlayer = nil
        local ClosestNearDist = 6.5
        for _, Player in ipairs(Players:GetPlayers()) do
            local Char = Player.Character
            local Hum = Char and Char:FindFirstChildOfClass("Humanoid")
            local Root = Char and Char:FindFirstChild("HumanoidRootPart")
            if Hum and Hum.Health > 0 and Root then
                local Dist = (Root.Position - Ball.Position).Magnitude
                if Dist < ClosestNearDist then
                    ClosestNearDist = Dist
                    ClosestNearPlayer = Player
                end
            end
        end
        if ClosestNearPlayer then
            LastToucher[Ball] = ClosestNearPlayer
            return ClosestNearPlayer
        end

        -- 6. Return last recorded toucher from .Touched or prior frames
        local Toucher = LastToucher[Ball]
        if Toucher and Toucher.Parent == Players then
            return Toucher
        end

        return nil
    end

    local function CheckTools()
        Tool = false
        for _, toolName in ipairs(getgenv().TOOLS) do
            if Character:FindFirstChild(toolName) then
                Tool = true
                break
            end
        end
    end

    local function HandleCharacter()
        CheckTools()

        table.insert(Connections, Character.ChildAdded:Connect(function(Any)
            if Any:IsA("Tool") then
                for _, toolName in ipairs(getgenv().TOOLS) do
                    if Any.Name == toolName then
                        Tool = true
                        break
                    end
                end
            end
        end))

        table.insert(Connections, Character.ChildRemoved:Connect(function(Any)
            if Any:IsA("Tool") then
                for _, toolName in ipairs(getgenv().TOOLS) do
                    if Any.Name == toolName then
                        CheckTools()
                        break
                    end
                end
            end
        end))
    end

    table.insert(GlobalConnections, Players.PlayerRemoving:Connect(function(LeavingPlayer)
        for Ball, Toucher in pairs(LastToucher) do
            if Toucher == LeavingPlayer then
                LastToucher[Ball] = nil
            end
        end
        if LastTargetPlayer == LeavingPlayer then
            StopChasing()
        end
    end))

    table.insert(GlobalConnections, LocalPlayer.CharacterAdded:Connect(function(NewCharacter)
        for _, Connection in Connections do
            Connection:Disconnect()
        end
        table.clear(Connections)

        Character = NewCharacter
        Humanoid = Character:WaitForChild("Humanoid")
        HumanoidRootPart = Character:WaitForChild("HumanoidRootPart")
        Head = Character:WaitForChild("Head")

        Tool = false
        ChangedAutoRotate = false
        SavedAutoRotate = true
        StopChasing()

        HandleCharacter()
    end))

    HandleCharacter()
    SetupPath(getgenv().PATH)

    table.insert(GlobalConnections, RunService.RenderStepped:Connect(function(dt)
        if not ui.Flags["autoguard"] then
            StopChasing()
            return
        end
        if not Tool or not Character or not Humanoid or not HumanoidRootPart or not Head or Humanoid.Health <= 0 then
            StopChasing()
            return
        end
        if IsUserMoving() then
            RestoreAutoRotate()
            WasChasing = false
            CurrentMoveDir = Humanoid.MoveDirection
            return
        end

        local Path = getgenv().PATH
        if not Path or not Path.Parent then
            Path = workspace:FindFirstChild("Balls", true)
            getgenv().PATH = Path
        end

        if not Path then
            StopChasing()
            return
        end
        SetupPath(Path)

        local BestBall = nil
        local BestToucher = nil
        local BestMagnitude = math.huge

        for _, Child in Path:GetChildren() do
            local Ball = Child:IsA("BasePart") and Child or (Child:IsA("Model") and (Child.PrimaryPart or Child:FindFirstChildWhichIsA("BasePart")))
            if not Ball then continue end

            if not HookedBalls[Ball] then
                HookBall(Ball)
            end

            local Toucher = ResolveLastToucher(Ball)
            if not Toucher or Toucher == LocalPlayer or IsTeammate(Toucher) then continue end

            local Magnitude = (Ball.Position - HumanoidRootPart.Position).Magnitude
            if Magnitude < BestMagnitude then
                BestMagnitude = Magnitude
                BestBall = Ball
                BestToucher = Toucher
            end
        end

        if not BestBall or not BestToucher then
            StopChasing()
            return
        end
        if getgenv().OWNERCHECK and isnetworkowner(BestBall) then
            StopChasing()
            return
        end

        local TargetCharacter = BestToucher.Character
        if not TargetCharacter then
            StopChasing()
            return
        end

        local TargetHumanoid = TargetCharacter:FindFirstChildOfClass("Humanoid")
        local TargetRoot = TargetCharacter:FindFirstChild("HumanoidRootPart")
        if not TargetHumanoid or TargetHumanoid.Health <= 0 or not TargetRoot then
            StopChasing()
            return
        end

        local MaxDist = ui.Flags["chase-max-distance"] or getgenv().MAX_DISTANCE or 50
        local KeepDist = ui.Flags["chase-keep-distance"] or getgenv().KEEP_DISTANCE or 6
        local HumanizePct = ui.Flags["chase-humanize"]
        if HumanizePct == nil then
            HumanizePct = getgenv().HUMANIZATION or 0
        end
        local Humanize = math.clamp(HumanizePct / 100, 0, 1)

        local TargetDistance = (TargetRoot.Position - HumanoidRootPart.Position).Magnitude
        if TargetDistance > MaxDist then
            StopChasing()
            return
        end
        if getgenv().AIRCHECK and TargetRoot.Position.Y > Head.Position.Y then
            StopChasing()
            return
        end

        local Now = os.clock()
        if BestToucher ~= LastTargetPlayer then
            LastTargetPlayer = BestToucher
            if Humanize > 0 then
                local Delay = (0.05 + math.random() * 0.13) * Humanize
                ReactionUntil = Now + Delay
            else
                ReactionUntil = 0
            end
        end

        if Now < ReactionUntil then
            return
        end

        -- Lock AutoRotate off while jockeying so backing up (S-holding) never spins the character 180 deg
        if not ChangedAutoRotate then
            SavedAutoRotate = Humanoid.AutoRotate
            ChangedAutoRotate = true
        end
        Humanoid.AutoRotate = false

        -- Smoothly face toward the player (yaw only, capped turn rate for legit look)
        local RawToTarget = Vector3.new(
            TargetRoot.Position.X - HumanoidRootPart.Position.X,
            0,
            TargetRoot.Position.Z - HumanoidRootPart.Position.Z
        )
        if RawToTarget.Magnitude > 0.05 then
            local FaceDir = RawToTarget.Unit
            local CurrentLook = Vector3.new(HumanoidRootPart.CFrame.LookVector.X, 0, HumanoidRootPart.CFrame.LookVector.Z)
            if CurrentLook.Magnitude > 0.001 then
                CurrentLook = CurrentLook.Unit
                local FaceRate = 12 - (6 * Humanize) -- smooth yaw tracking without snapping
                local FaceAlpha = 1 - math.exp(-dt * FaceRate)
                local SmoothedLook = CurrentLook:Lerp(FaceDir, FaceAlpha)
                if SmoothedLook.Magnitude > 0.001 then
                    SmoothedLook = SmoothedLook.Unit
                    HumanoidRootPart.CFrame = CFrame.lookAt(
                        HumanoidRootPart.Position,
                        HumanoidRootPart.Position + SmoothedLook
                    )
                end
            end
        end

        local TargetVelFlat = Vector3.new(TargetRoot.AssemblyLinearVelocity.X, 0, TargetRoot.AssemblyLinearVelocity.Z)
        local PredEnabled = ui.Flags["autoguard-prediction"]
        if PredEnabled == nil then
            PredEnabled = getgenv().PREDICTION
        end
        local PredMode = ui.Flags["autoguard-prediction-mode"] or "intercept"
        if not PredEnabled then
            PredMode = "off"
        end

        -- Ball-race intercept check: if we're closer or likely to reach the ball before the target, run at the ball
        local InterceptingBall = false
        local DesiredDir = Vector3.zero

        if PredMode == "intercept" and BestBall and BestBall.Parent then
            local BallVelFlat = Vector3.new(BestBall.AssemblyLinearVelocity.X, 0, BestBall.AssemblyLinearVelocity.Z)
            local PredBallPos = BestBall.Position + BallVelFlat * 0.25
            local FlatBallNow = Vector3.new(BestBall.Position.X, HumanoidRootPart.Position.Y, BestBall.Position.Z)
            local FlatPredBall = Vector3.new(PredBallPos.X, HumanoidRootPart.Position.Y, PredBallPos.Z)

            local RawMyDist = (FlatBallNow - HumanoidRootPart.Position).Magnitude
            local RawTargetDist = (Vector3.new(BestBall.Position.X, TargetRoot.Position.Y, BestBall.Position.Z) - TargetRoot.Position).Magnitude

            local MyDistPred = (FlatPredBall - HumanoidRootPart.Position).Magnitude
            local TargetDistPred = (Vector3.new(PredBallPos.X, TargetRoot.Position.Y, PredBallPos.Z) - TargetRoot.Position).Magnitude

            local MySpeed = math.max(Humanoid.WalkSpeed, 16)
            local TargetSpeed = math.max(TargetHumanoid.WalkSpeed, 16)

            local MyToBallDir = MyDistPred > 0.01 and (FlatPredBall - HumanoidRootPart.Position).Unit or Vector3.zero
            local TargetToBallDir = TargetDistPred > 0.01 and (Vector3.new(PredBallPos.X, TargetRoot.Position.Y, PredBallPos.Z) - TargetRoot.Position).Unit or Vector3.zero

            local MyVelFlat = Vector3.new(HumanoidRootPart.AssemblyLinearVelocity.X, 0, HumanoidRootPart.AssemblyLinearVelocity.Z)
            local MyClosing = math.max(0, MyVelFlat:Dot(MyToBallDir))
            local TargetClosing = math.max(0, TargetVelFlat:Dot(TargetToBallDir))

            local MyTime = MyDistPred / math.max(MySpeed + MyClosing * 0.25, 1)
            local TargetTime = TargetDistPred / math.max(TargetSpeed + TargetClosing * 0.25, 1)

            if (RawMyDist < RawTargetDist - 0.5) or (MyTime < TargetTime - 0.04) then
                InterceptingBall = true
                if MyDistPred > 0.5 then
                    DesiredDir = MyToBallDir
                end
            end
        end

        if not InterceptingBall then
            local TargetPos = TargetRoot.Position
            if PredMode ~= "off" then
                local LeadTime = math.clamp(TargetDistance / math.max(Humanoid.WalkSpeed, 16), 0.06, 0.22)
                if Humanize > 0 then
                    LeadTime *= (1 + math.noise(Now * 1.1, NoiseSeed) * 0.15 * Humanize)
                end
                TargetPos = TargetPos + TargetVelFlat * LeadTime
            end

            local PlayerFlat = Vector3.new(TargetPos.X, HumanoidRootPart.Position.Y, TargetPos.Z)
            local OwnFlat = HumanoidRootPart.Position
            local BallFlat = Vector3.new(BestBall.Position.X, OwnFlat.Y, BestBall.Position.Z)

            -- Determine the attacker's forward axis so we always stay ahead of them (even if they step behind the ball)
            local PlayerToBall = BallFlat - PlayerFlat
            local ForwardAxis = nil
            if TargetVelFlat.Magnitude > 1.5 and PlayerToBall.Magnitude > 0.5 and PlayerToBall.Magnitude < 14 then
                local Blended = TargetVelFlat.Unit * 0.65 + PlayerToBall.Unit * 0.35
                if Blended.Magnitude > 0.001 then
                    ForwardAxis = Blended.Unit
                end
            elseif TargetVelFlat.Magnitude > 1.5 then
                ForwardAxis = TargetVelFlat.Unit
            elseif PlayerToBall.Magnitude > 0.5 then
                ForwardAxis = PlayerToBall.Unit
            end

            if not ForwardAxis or ForwardAxis.Magnitude < 0.001 then
                local LookFlat = Vector3.new(TargetRoot.CFrame.LookVector.X, 0, TargetRoot.CFrame.LookVector.Z)
                ForwardAxis = LookFlat.Magnitude > 0.001 and LookFlat.Unit or (RawToTarget.Magnitude > 0.001 and -RawToTarget.Unit or HumanoidRootPart.CFrame.LookVector)
            end

            local BreathingOffset = Humanize > 0 and (math.noise(Now * 0.7, NoiseSeed + 17) * 0.35 * Humanize) or 0
            local ClosingSpeed = math.max(0, TargetVelFlat:Dot(ForwardAxis))
            local RushBuffer = math.clamp(ClosingSpeed * 0.12, 0, 3.0)
            local DesiredDist = math.max(0, KeepDist + RushBuffer + BreathingOffset)
            local Deadband = 0.35 + (0.4 * Humanize)

            local RelPos = OwnFlat - PlayerFlat
            local ForwardProgress = RelPos:Dot(ForwardAxis)

            if ForwardProgress < 0 then
                -- Currently behind the player: swing laterally around them to get back ahead of their ForwardAxis
                local RightAxis = Vector3.new(-ForwardAxis.Z, 0, ForwardAxis.X)
                local SideSign = RelPos:Dot(RightAxis) >= 0 and 1 or -1
                local RecoveryPoint = PlayerFlat + ForwardAxis * math.max(DesiredDist, 2.5) + RightAxis * (SideSign * 3.0)
                local ToRecovery = RecoveryPoint - OwnFlat
                if ToRecovery.Magnitude > 0.1 then
                    DesiredDir = ToRecovery.Unit
                end
            else
                -- Ahead of the player: maintain DesiredDist along ForwardAxis (S-hold if closer) + lateral shadow
                local GuardPoint = PlayerFlat + ForwardAxis * DesiredDist
                local ToGuard = GuardPoint - OwnFlat
                local RadialError = ForwardProgress - DesiredDist

                local RadialMove = Vector3.zero
                if RadialError > Deadband then
                    local Throttle = math.clamp(RadialError / 2.5, 0.45, 1)
                    RadialMove = -ForwardAxis * Throttle
                elseif DesiredDist > 0.5 and RadialError < -Deadband then
                    -- S-hold away while staying ahead
                    RadialMove = ForwardAxis
                end

                local LateralOffset = ToGuard - ForwardAxis * ToGuard:Dot(ForwardAxis)
                local LateralMove = Vector3.zero
                if LateralOffset.Magnitude > 0.45 then
                    LateralMove = LateralOffset.Unit * math.clamp(LateralOffset.Magnitude / 2.5, 0.25, 0.85)
                end

                DesiredDir = RadialMove + LateralMove
            end
        end
        if DesiredDir.Magnitude < 0.05 then
            if WasChasing then
                Humanoid:Move(Vector3.zero, false)
                WasChasing = false
                CurrentMoveDir = Vector3.zero
            end
            return
        end

        if DesiredDir.Magnitude > 1 then
            DesiredDir = DesiredDir.Unit
        end

        if Humanize > 0 then
            local MoveRate = 16 - (9 * Humanize)
            local Alpha = 1 - math.exp(-dt * MoveRate)
            if CurrentMoveDir.Magnitude < 0.001 then
                CurrentMoveDir = DesiredDir
            else
                CurrentMoveDir = CurrentMoveDir:Lerp(DesiredDir, Alpha)
            end
        else
            CurrentMoveDir = DesiredDir
        end

        Humanoid:Move(CurrentMoveDir, false)
        WasChasing = true
    end))

    getgenv()._CHASE_CLEANUP = function()
        StopChasing()
        for _, Connection in ipairs(Connections) do
            pcall(function() Connection:Disconnect() end)
        end
        table.clear(Connections)
        for _, Connection in ipairs(GlobalConnections) do
            pcall(function() Connection:Disconnect() end)
        end
        table.clear(GlobalConnections)
        for _, Connection in ipairs(PathConnections) do
            pcall(function() Connection:Disconnect() end)
        end
        table.clear(PathConnections)
        for Ball, Connection in pairs(HookedBalls) do
            pcall(function() Connection:Disconnect() end)
            HookedBalls[Ball] = nil
        end
        table.clear(LastToucher)
        getgenv().LOADED = false
    end
end

local function CreateHitboxExtender(initialSize)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Player = Players.LocalPlayer

	local Extender = {
		Enabled = false,
		Size = initialSize or 2.10,
		Connections = {},
		Running = true
	}

	local function safeConn(c)
		table.insert(Extender.Connections, c)
		return c
	end

	local BallCache = {}
	local _cachedBall = nil
	local _lastSeenBall = nil
	local _lastSeenAt = 0
	local BALL_PERSIST = 3.0
	local BALL_SIZES = { 2.5, 1.75, 2 }

	local function isWelded(part)
		local welded = part:FindFirstChild("Welded")
		return welded and welded.Value == true
	end

	local function inWorkspaceNoHumanoid(part)
		local p = part.Parent
		while p do
			if p:IsA("Model") and p:FindFirstChildOfClass("Humanoid") then return false end
			if p == workspace then return true end
			p = p.Parent
		end
		return false
	end

	local function ballScore(part)
		if not part or not part:IsA("BasePart") or part.Name == "RefreshReach" then return 0 end
		if not inWorkspaceNoHumanoid(part) then return 0 end

		if part.Parent and part.Parent.Name == "Balls" then
			return 5
		end

		local s = part.Size
		local maxd = math.max(s.X, s.Y, s.Z)
		local mind = math.min(s.X, s.Y, s.Z)
		local roundEnough = maxd > 0 and (maxd - mind) <= maxd * 0.3
		local saneSize = maxd >= 0.6 and maxd <= 8
		local exact = false
		for _, b in ipairs(BALL_SIZES) do
			if s.X == b and s.Y == b and s.Z == b then exact = true break end
		end
		local shaped = part:IsA("Part") and part.Shape == Enum.PartType.Ball
		local named = part.Name:lower():find("ball") ~= nil

		local score = 0
		if part.Name == "VEF" or (exact and shaped) then score = 4
		elseif (shaped and saneSize) or (named and saneSize and roundEnough) then score = 3
		elseif named and saneSize then score = 2
		end
		if score == 0 then return 0 end

		if part.Anchored then score = score - 0.5 end
		if isWelded(part) then score = score - 0.5 end
		return score
	end

	for _, part in pairs(workspace:GetDescendants()) do
		if ballScore(part) > 0 then BallCache[part] = true end
	end

	safeConn(workspace.DescendantAdded:Connect(function(part)
		if ballScore(part) > 0 then BallCache[part] = true end
	end))

	safeConn(workspace.DescendantRemoving:Connect(function(part)
		BallCache[part] = nil
	end))

	local function getNearestBall()
		local char = Player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then _cachedBall = nil return nil end
		local best, bestScore, bestDist = nil, -1, math.huge
		for part in pairs(BallCache) do
			if part and part.Parent then
				local score = ballScore(part)
				if score > 0 then
					local d = (part.Position - hrp.Position).Magnitude
					if score > bestScore or (score == bestScore and d < bestDist) then
						best, bestScore, bestDist = part, score, d
					end
				end
			end
		end
		if best then
			_cachedBall = best
			_lastSeenBall = best
			_lastSeenAt = os.clock()
			return best
		end
		if _lastSeenBall and _lastSeenBall.Parent and (os.clock() - _lastSeenAt) < BALL_PERSIST then
			_cachedBall = _lastSeenBall
			return _lastSeenBall
		end
		_cachedBall = nil
		return nil
	end

	local staleReach = workspace:FindFirstChild("RefreshReach")
	if staleReach then pcall(function() staleReach:Destroy() end) end

	local reachPart = Instance.new("Part")
	reachPart.Name = "RefreshReach"
	reachPart.Anchored = true
	reachPart.CanCollide = false
	reachPart.CanTouch = true
	reachPart.CanQuery = false
	reachPart.Transparency = 1
	reachPart.Shape = Enum.PartType.Ball
	reachPart.Material = Enum.Material.SmoothPlastic
	reachPart.Size = Vector3.new(Extender.Size, Extender.Size, Extender.Size)
	reachPart.Position = Vector3.new(0, -1000, 0)
	reachPart.Parent = workspace

	local reachLimbs = {}
	local function rebuildReachLimbs()
		reachLimbs = {}
		local char = Player.Character
		if not char then return end
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then reachLimbs[p] = true end
		end
	end
	rebuildReachLimbs()

	safeConn(Player.CharacterAdded:Connect(function(char)
		task.wait(0.2)
		rebuildReachLimbs()
		safeConn(char.DescendantAdded:Connect(function(p)
			if p:IsA("BasePart") then reachLimbs[p] = true end
		end))
		safeConn(char.DescendantRemoving:Connect(function(p)
			reachLimbs[p] = nil
		end))
	end))

	local reachFTICooldowns = {}
	local REACH_FTI_COOLDOWN = 0.05

	local function reachFireFTI(limb, ball)
		if not limb or not limb.Parent or not limb:IsA("BasePart") then return end
		if not ball or not ball.Parent then return end
		local key = tostring(limb) .. tostring(ball)
		local now = tick()
		if reachFTICooldowns[key] and now - reachFTICooldowns[key] < REACH_FTI_COOLDOWN then return end
		reachFTICooldowns[key] = now
		if typeof(firetouchinterest) == "function" then
			pcall(firetouchinterest, limb, ball, 0)
			pcall(firetouchinterest, limb, ball, 1)
		end
	end

	safeConn(reachPart.Touched:Connect(function(other)
		if not Extender.Enabled then return end
		if reachLimbs[other] and _cachedBall then
			reachFireFTI(other, _cachedBall)
		end
	end))

	local reachLastBall = nil
	safeConn(RunService.Heartbeat:Connect(function()
		if not Extender.Enabled then
			if reachPart.CanTouch then reachPart.CanTouch = false end
			reachPart.Position = Vector3.new(0, -1000, 0)
			reachLastBall = nil
			return
		end
		local ball = getNearestBall()
		if not ball or not ball.Parent then
			if reachPart.CanTouch then reachPart.CanTouch = false end
			reachPart.Position = Vector3.new(0, -1000, 0)
			reachLastBall = nil
			return
		end
		local size = math.max(1, Extender.Size)
		reachPart.Size = Vector3.new(size, size, size)
		reachPart.Position = ball.Position
		if ball ~= reachLastBall then
			reachLastBall = ball
			reachPart.CanTouch = false
			reachPart.CanTouch = true
		elseif not reachPart.CanTouch then
			reachPart.CanTouch = true
		end

		local char = Player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and (ball.Position - hrp.Position).Magnitude <= (size + 6) then
			for limb in pairs(reachLimbs) do
				if limb and limb.Parent and (limb.Position - ball.Position).Magnitude <= size then
					reachFireFTI(limb, ball)
				end
			end
		end
	end))

	task.spawn(function()
		while Extender.Running do
			task.wait(4)
			local now = tick()
			for k, t in pairs(reachFTICooldowns) do
				if now - t > 3 then reachFTICooldowns[k] = nil end
			end
		end
	end)

	function Extender:SetEnabled(state)
		self.Enabled = state
	end

	function Extender:SetSize(newSize)
		self.Size = math.max(1, tonumber(newSize) or 2.10)
		if reachPart then
			reachPart.Size = Vector3.new(self.Size, self.Size, self.Size)
		end
	end

	function Extender:Destroy()
		self.Running = false
		self.Enabled = false
		for _, c in ipairs(self.Connections) do
			pcall(function() c:Disconnect() end)
		end
		if reachPart then pcall(function() reachPart:Destroy() end) end
	end

	return Extender
end

local bigfoot = CreateHitboxExtender(2.1)

physics:Section("ball", "Left", "general")

ui.toggle({
    Title="bigfoot",
    Flag="bigfoot",
    Default=false,
    Callback=function(enabled)
        bigfoot:SetEnabled(enabled)
    end
})

ui.slider({
    Title="bigfoot reach",
    Flag="bigfoot-reach",
    Symbol=" studs",
    Default=2.1,
    Min=1,
    Max=10,
    Decimals=2,
    Callback=function(val)
        bigfoot:SetSize(val)
    end
})

physics:Section("local", "Right", "general")

ui.toggle({
    Title="autoguard",
    Flag="autoguard",
    Default=false,
    Callback=function(v)
        if v then
            chase()
        end
    end
})

ui.toggle({
    Title="autoguard prediction",
    Flag="autoguard-prediction",
    Default=true,
    Callback=function(v)
        local env = (getgenv and getgenv()) or shared
        env.PREDICTION = v
    end
})

local predModeAdded = false
if type(ui.dropdown) == "function" then
    predModeAdded = pcall(function()
        ui.dropdown({
            Title="prediction mode",
            Flag="autoguard-prediction-mode",
            Options={"intercept", "lead", "off"},
            Default="intercept",
            Callback=function(selected)
                ui.Flags["autoguard-prediction-mode"] = selected
            end
        })
    end)
end
if not predModeAdded and type(ui.button) == "function" then
    for _, mode in ipairs({"intercept", "lead", "off"}) do
        pcall(function()
            ui.button({
                Title="pred: " .. mode,
                Callback=function()
                    ui.Flags["autoguard-prediction-mode"] = mode
                end
            })
        end)
    end
end

ui.slider({
    Title="keep distance",
    Flag="chase-keep-distance",
    Symbol=" studs",
    Default=6,
    Min=0,
    Max=25,
    Decimals=1,
    Callback=function(val)
        local env = (getgenv and getgenv()) or shared
        env.KEEP_DISTANCE = val
    end
})

ui.slider({
    Title="max chase distance",
    Flag="chase-max-distance",
    Symbol=" studs",
    Default=50,
    Min=5,
    Max=150,
    Decimals=0,
    Callback=function(val)
        local env = (getgenv and getgenv()) or shared
        env.MAX_DISTANCE = val
    end
})

local humanizeSlider
humanizeSlider = ui.slider({
    Title="humanization",
    Flag="chase-humanize",
    Symbol="%",
    Default=35,
    Min=0,
    Max=100,
    Decimals=0,
    Callback=function(val)
        local env = (getgenv and getgenv()) or shared
        env.HUMANIZATION = val
    end
})

local HUMANIZE_PRESETS = {
    low = 20,
    med = 50,
    high = 80
}

local function applyHumanizePreset(preset)
    local val = HUMANIZE_PRESETS[preset]
    if not val then return end
    local env = (getgenv and getgenv()) or shared
    env.HUMANIZATION = val
    ui.Flags["chase-humanize"] = val
    if humanizeSlider and type(humanizeSlider.Set) == "function" then
        pcall(function()
            humanizeSlider:Set(val)
        end)
    end
end

local presetAdded = false
if type(ui.dropdown) == "function" then
    presetAdded = pcall(function()
        ui.dropdown({
            Title="humanize preset",
            Flag="chase-humanize-preset",
            Options={"low", "med", "high"},
            Default="med",
            Callback=function(selected)
                applyHumanizePreset(selected)
            end
        })
    end)
end
if not presetAdded and type(ui.button) == "function" then
    for _, preset in ipairs({"low", "med", "high"}) do
        pcall(function()
            ui.button({
                Title="humanize: " .. preset,
                Callback=function()
                    applyHumanizePreset(preset)
                end
            })
        end)
    end
end

misc:Section("menu", "Left", "general")

local menubind
menubind = ui.label({
    Title="menu toggle: " .. ui.ToggleKey.Name
}):Keybind({
    Title="menu toggle",
    Flag="menu-toggle-bind",
    Default=ui.ToggleKey,
    Callback=function(menukey)
        if menukey.EnumType == Enum.KeyCode then
            task.defer(function()
                ui.ToggleKey = menukey
                menubind:Set("menu toggle: " .. ui.ToggleKey.Name)
            end)
        end
    end
})

ui.toggle({
    Title="watermark",
    Flag="watermark-toggle",
    Default=true,
    Callback=function(enabled)
        if enabled then
            ui.watermark("tickrate.wip | private")
        else
            ui.watermark(false)
        end
    end
})

world:Section("general", "Left", "sky")

ui.toggle({
    Title="ambient",
    Flag="ambient",
    Default=false,
    Callback=function(enabled)
        if enabled then
            Lighting.Ambient = ui.Flags["ambient-picker"] or ui.Theme.Accent[1]
        else
            Lighting.Ambient = Color3.fromRGB(255, 255, 255)
        end
    end
}):Colorpicker({
    Color=ui.Theme.Accent[1],
    Flag="ambient-picker",
    Callback=function(newColor)
        if ui.Flags["ambient"] then
            Lighting.Ambient = newColor
        end
    end
})

world:Section("general", "Left", "lighting")

ui.textbox({
    Title="time of day",
    Flag="time-of-day",
    Default="14",
    Placeholder="0-24",
    Callback=function(text, enterPressed)
        local num = tonumber(text)
        if num then
            game:GetService("Lighting").ClockTime = math.clamp(num, 0, 24)
        end
    end
})

ui.textbox({
    Title="brightness",
    Flag="brightness",
    Default="2",
    Placeholder="2",
    Callback=function(text, enterPressed)
        local num = tonumber(text)
        if num then
            game:GetService("Lighting").Brightness = math.clamp(num, 0, 100)
        end
    end
})

player:Section("velocity", "Left", "local")

local DEFAULT_VELOCITY = 0
local EXTRA_VELOCITY = DEFAULT_VELOCITY
local VelocityEnabled = false
local VelocityConnection

if getgenv and type(getgenv()._VELOCITY_CONN) == "RBXScriptConnection" then
    pcall(function() getgenv()._VELOCITY_CONN:Disconnect() end)
end

local BLOCKED_STATES = {
    [Enum.HumanoidStateType.Dead] = true,
    [Enum.HumanoidStateType.Seated] = true,
    [Enum.HumanoidStateType.Physics] = true,
}

ui.toggle({
    Title = "velocity",
    Flag = "velocity-enabled",
    Default = false,
    Callback = function(enabled)
        VelocityEnabled = enabled
    end
})

ui.textbox({
    Title = "velocity amount",
    Flag = "velocity",
    Default = tostring(DEFAULT_VELOCITY),
    Placeholder = tostring(DEFAULT_VELOCITY),

    Callback = function(text)
        local value = tonumber(text)

        if value then
            EXTRA_VELOCITY = math.clamp(value, 0, 100)
        else
            EXTRA_VELOCITY = DEFAULT_VELOCITY
        end
    end
})

VelocityConnection = RunService.PostSimulation:Connect(function(dt)
    if not (VelocityEnabled or ui.Flags["velocity-enabled"]) then
        return
    end

    if EXTRA_VELOCITY <= DEFAULT_VELOCITY then
        return
    end

    local Character = players.LocalPlayer.Character
    local Humanoid = Character and Character:FindFirstChildOfClass("Humanoid")
    local HRP = Character and Character:FindFirstChild("HumanoidRootPart")

    if not Humanoid or not HRP then
        return
    end

    if BLOCKED_STATES[Humanoid:GetState()] then
        return
    end

    local MoveDirection = Humanoid.MoveDirection
    local HorizontalDirection = Vector3.new(
        MoveDirection.X,
        0,
        MoveDirection.Z
    )

    if HorizontalDirection.Magnitude < 0.01 then
        return
    end

    local Offset = HorizontalDirection.Unit * EXTRA_VELOCITY * dt
    HRP.CFrame = HRP.CFrame + Offset
end)

if getgenv then
    getgenv()._VELOCITY_CONN = VelocityConnection
end