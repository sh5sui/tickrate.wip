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
    local CurrentGuardAxis = nil
    local PrevTargetVel = Vector3.zero
    local TargetAccel = Vector3.zero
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
        CurrentGuardAxis = nil
        LockedDefendGoal = nil
        RecoverySideSign = nil
        PrevTargetVel = Vector3.zero
        TargetAccel = Vector3.zero
        LastTargetPlayer = nil
    end

    local CachedGoals = {}
    local LastGoalScan = 0
    local LockedDefendGoal = nil
    local RecoverySideSign = nil

    local function FindDefendGoal(PlayerFlat, OwnFlat, TargetVelFlat, TargetLookFlat)
        local Now = os.clock()
        if Now - LastGoalScan > 5 or #CachedGoals == 0 then
            LastGoalScan = Now
            table.clear(CachedGoals)
            for _, Desc in ipairs(workspace:GetDescendants()) do
                if Desc:IsA("BasePart") then
                    local Lower = Desc.Name:lower()
                    if Lower == "rim" or Lower == "hoop" or Lower == "basket" or Lower == "goal" or Lower:find("rim") or Lower:find("hoop") then
                        if Desc.Position.Y > 3 and Desc.Position.Y < 40 then
                            table.insert(CachedGoals, Desc)
                        end
                    end
                end
            end
        end

        if #CachedGoals == 0 then
            return nil
        end

        -- Keep the locked goal for this possession so stepping behind the attacker never flips hoops
        if LockedDefendGoal and LockedDefendGoal.Parent then
            return Vector3.new(LockedDefendGoal.Position.X, OwnFlat.Y, LockedDefendGoal.Position.Z)
        end

        local AttackerDir = nil
        if TargetVelFlat and TargetVelFlat.Magnitude > 1.5 then
            AttackerDir = TargetVelFlat.Unit
        elseif TargetLookFlat and TargetLookFlat.Magnitude > 0.1 then
            AttackerDir = TargetLookFlat.Unit
        end

        local ToOwn = OwnFlat - PlayerFlat
        local ToOwnUnit = ToOwn.Magnitude > 0.1 and ToOwn.Unit or nil

        local BestGoalPart = nil
        local BestScore = -math.huge
        for _, GoalPart in ipairs(CachedGoals) do
            if not GoalPart or not GoalPart.Parent then continue end
            local GoalFlat = Vector3.new(GoalPart.Position.X, OwnFlat.Y, GoalPart.Position.Z)
            local ToGoal = GoalFlat - PlayerFlat
            local Dist = ToGoal.Magnitude
            if Dist > 1 and Dist < 250 then
                local GoalDir = ToGoal.Unit
                local AttackerScore = AttackerDir and GoalDir:Dot(AttackerDir) or 0
                local OwnScore = ToOwnUnit and GoalDir:Dot(ToOwnUnit) or 0
                local Score = AttackerScore * 2.5 + OwnScore * 1.2 - (Dist * 0.008)
                if Score > BestScore then
                    BestScore = Score
                    BestGoalPart = GoalPart
                end
            end
        end

        if BestGoalPart then
            LockedDefendGoal = BestGoalPart
            return Vector3.new(BestGoalPart.Position.X, OwnFlat.Y, BestGoalPart.Position.Z)
        end

        return nil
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
            LockedDefendGoal = nil
            RecoverySideSign = nil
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

        local IsShiftLocked = (UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter)

        local RawToTarget = Vector3.new(
            TargetRoot.Position.X - HumanoidRootPart.Position.X,
            0,
            TargetRoot.Position.Z - HumanoidRootPart.Position.Z
        )

        if IsShiftLocked then
            -- Inside shiftlock: let user move camera freely and do not override character facing
            RestoreAutoRotate()
        else
            -- Outside shiftlock: lock AutoRotate off while jockeying and smoothly face character + camera toward target
            if not ChangedAutoRotate then
                SavedAutoRotate = Humanoid.AutoRotate
                ChangedAutoRotate = true
            end
            Humanoid.AutoRotate = false

            if RawToTarget.Magnitude > 0.05 then
                local FaceDir = RawToTarget.Unit
                local CurrentLook = Vector3.new(HumanoidRootPart.CFrame.LookVector.X, 0, HumanoidRootPart.CFrame.LookVector.Z)
                if CurrentLook.Magnitude > 0.001 then
                    CurrentLook = CurrentLook.Unit
                    local FaceRate = 12 - (6 * Humanize)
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

            local Cam = workspace.CurrentCamera
            if Cam and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
                local CamPos = Cam.CFrame.Position
                local FocusPos = Cam.Focus.Position
                local CamDist = (CamPos - FocusPos).Magnitude
                if CamDist > 0.5 and CamDist < 60 then
                    local ToTargetCam = Vector3.new(TargetRoot.Position.X - FocusPos.X, 0, TargetRoot.Position.Z - FocusPos.Z)
                    if ToTargetCam.Magnitude > 0.5 then
                        local DesiredYawDir = ToTargetCam.Unit
                        local CurrentCamLook = Cam.CFrame.LookVector
                        local CurrentFlatLook = Vector3.new(CurrentCamLook.X, 0, CurrentCamLook.Z)
                        if CurrentFlatLook.Magnitude > 0.001 then
                            CurrentFlatLook = CurrentFlatLook.Unit
                            local CamRate = 9 - (4.5 * Humanize)
                            local CamAlpha = 1 - math.exp(-dt * CamRate)
                            local BlendedFlat = CurrentFlatLook:Lerp(DesiredYawDir, CamAlpha)
                            if BlendedFlat.Magnitude > 0.001 then
                                BlendedFlat = BlendedFlat.Unit
                                local Pitch = math.asin(math.clamp(CurrentCamLook.Y, -0.95, 0.95))
                                local CosP = math.cos(Pitch)
                                local NewLook = Vector3.new(
                                    BlendedFlat.X * CosP,
                                    math.sin(Pitch),
                                    BlendedFlat.Z * CosP
                                ).Unit
                                Cam.CFrame = CFrame.lookAt(FocusPos - NewLook * CamDist, FocusPos)
                            end
                        end
                    end
                end
            end
        end

        local TargetVelFlat = Vector3.new(TargetRoot.AssemblyLinearVelocity.X, 0, TargetRoot.AssemblyLinearVelocity.Z)
        if dt > 0.0001 then
            local InstAccel = (TargetVelFlat - PrevTargetVel) / dt
            if InstAccel.Magnitude > 120 then
                InstAccel = InstAccel.Unit * 120
            end
            TargetAccel = TargetAccel:Lerp(InstAccel, 1 - math.exp(-dt * 8))
        end
        PrevTargetVel = TargetVelFlat

        local PredEnabled = ui.Flags["autoguard-prediction"]
        if PredEnabled == nil then
            PredEnabled = getgenv().PREDICTION
        end
        local PredMode = ui.Flags["autoguard-prediction-mode"] or "intercept"
        if not PredEnabled then
            PredMode = "off"
        end

        -- Iterative ball-race intercept solver (accounts for ball drag + both players' closing speeds)
        local InterceptingBall = false
        local DesiredDir = Vector3.zero

        if PredMode == "intercept" and BestBall and BestBall.Parent then
            local BallVelFlat = Vector3.new(BestBall.AssemblyLinearVelocity.X, 0, BestBall.AssemblyLinearVelocity.Z)
            local FlatBallNow = Vector3.new(BestBall.Position.X, HumanoidRootPart.Position.Y, BestBall.Position.Z)
            local TargetBallNow = Vector3.new(BestBall.Position.X, TargetRoot.Position.Y, BestBall.Position.Z)

            local RawMyDist = (FlatBallNow - HumanoidRootPart.Position).Magnitude
            local RawTargetDist = (TargetBallNow - TargetRoot.Position).Magnitude

            -- Only consider intercepting when the ball is genuinely loose (not glued at the attacker's feet)
            local BallIsLoose = (RawTargetDist > 4.5) or (BallVelFlat.Magnitude > 8)
            if BallIsLoose then
                local MySpeed = math.max(Humanoid.WalkSpeed, 16)
                local TargetSpeed = math.max(TargetHumanoid.WalkSpeed, 16)
                local MyVelFlat = Vector3.new(HumanoidRootPart.AssemblyLinearVelocity.X, 0, HumanoidRootPart.AssemblyLinearVelocity.Z)
                local DragK = (BestBall.Position.Y > HumanoidRootPart.Position.Y + 1.5) and 0.35 or 1.35

                local BestInterceptPos = nil
                local BestT = math.huge
                for Step = 1, 10 do
                    local T = Step * 0.08
                    local DragFactor = (1 - math.exp(-DragK * T)) / DragK
                    local SampleBall = BestBall.Position + BallVelFlat * DragFactor
                    local FlatSample = Vector3.new(SampleBall.X, HumanoidRootPart.Position.Y, SampleBall.Z)
                    local TargetSample = Vector3.new(SampleBall.X, TargetRoot.Position.Y, SampleBall.Z)

                    local MyDistT = (FlatSample - HumanoidRootPart.Position).Magnitude
                    local TargetDistT = (TargetSample - TargetRoot.Position).Magnitude

                    local MyDirT = MyDistT > 0.01 and (FlatSample - HumanoidRootPart.Position).Unit or Vector3.zero
                    local TargetDirT = TargetDistT > 0.01 and (TargetSample - TargetRoot.Position).Unit or Vector3.zero

                    local MyEffSpeed = math.max(MySpeed + math.max(0, MyVelFlat:Dot(MyDirT)) * 0.2, 1)
                    local TargetEffSpeed = math.max(TargetSpeed + math.max(0, TargetVelFlat:Dot(TargetDirT)) * 0.2, 1)

                    local MyTimeT = MyDistT / MyEffSpeed
                    local TargetTimeT = TargetDistT / TargetEffSpeed

                    if MyTimeT <= T + 0.05 and MyTimeT < TargetTimeT * 0.85 and MyTimeT < TargetTimeT - 0.12 then
                        BestInterceptPos = FlatSample
                        BestT = MyTimeT
                        break
                    end
                end

                if BestInterceptPos and BestT < math.huge then
                    local ToIntercept = BestInterceptPos - HumanoidRootPart.Position
                    if ToIntercept.Magnitude > 0.5 then
                        InterceptingBall = true
                        DesiredDir = ToIntercept.Unit
                    end
                elseif RawMyDist < RawTargetDist - 1.5 and RawMyDist < 12 then
                    local ToBall = FlatBallNow - HumanoidRootPart.Position
                    if ToBall.Magnitude > 0.5 then
                        InterceptingBall = true
                        DesiredDir = ToBall.Unit
                    end
                end
            end
        end

        if not InterceptingBall then
            local TargetPos = TargetRoot.Position
            if PredMode ~= "off" then
                local LeadTime = math.clamp(TargetDistance / math.max(Humanoid.WalkSpeed, 16), 0.08, 0.34)
                if Humanize > 0 then
                    LeadTime *= (1 + math.noise(Now * 1.1, NoiseSeed) * 0.12 * Humanize)
                end
                TargetPos = TargetPos + TargetVelFlat * LeadTime + 0.5 * TargetAccel * (LeadTime * LeadTime)
            end

            local PlayerFlat = Vector3.new(TargetPos.X, HumanoidRootPart.Position.Y, TargetPos.Z)
            local OwnFlat = HumanoidRootPart.Position
            local BallFlat = Vector3.new(BestBall.Position.X, OwnFlat.Y, BestBall.Position.Z)
            local TargetLookFlat = Vector3.new(TargetRoot.CFrame.LookVector.X, 0, TargetRoot.CFrame.LookVector.Z)

            -- Anchor GuardAxis to the defended hoop/goal (locked for this possession)
            -- Falls back to the attacker's forward/ball direction if no hoop/goal is found
            local DefendGoal = FindDefendGoal(PlayerFlat, OwnFlat, TargetVelFlat, TargetLookFlat)
            if DefendGoal then
                local ToGoal = DefendGoal - PlayerFlat
                if ToGoal.Magnitude > 0.5 then
                    CurrentGuardAxis = ToGoal.Unit
                end
            else
                local PlayerToBall = BallFlat - PlayerFlat
                local FallbackAxis = nil
                if TargetVelFlat.Magnitude > 1.5 then
                    FallbackAxis = TargetVelFlat.Unit
                elseif PlayerToBall.Magnitude > 0.5 then
                    FallbackAxis = PlayerToBall.Unit
                elseif TargetLookFlat.Magnitude > 0.001 then
                    FallbackAxis = TargetLookFlat.Unit
                else
                    FallbackAxis = RawToTarget.Magnitude > 0.05 and -RawToTarget.Unit or HumanoidRootPart.CFrame.LookVector
                end

                if not CurrentGuardAxis or CurrentGuardAxis.Magnitude < 0.001 then
                    CurrentGuardAxis = FallbackAxis
                elseif FallbackAxis:Dot(CurrentGuardAxis) > -0.25 then
                    local AxisRate = 6 - (2.5 * Humanize)
                    local BlendedAxis = CurrentGuardAxis:Lerp(FallbackAxis, 1 - math.exp(-dt * AxisRate))
                    if BlendedAxis.Magnitude > 0.001 then
                        CurrentGuardAxis = BlendedAxis.Unit
                    end
                end
            end

            local ForwardAxis = CurrentGuardAxis
            local BreathingOffset = Humanize > 0 and (math.noise(Now * 0.7, NoiseSeed + 17) * 0.3 * Humanize) or 0
            local ClosingSpeed = math.max(0, TargetVelFlat:Dot(ForwardAxis))
            local RushBuffer = math.clamp(ClosingSpeed * 0.14, 0, 3.2)
            local DesiredDist = math.max(0, KeepDist + RushBuffer + BreathingOffset)
            local Deadband = 0.25 + (0.3 * Humanize)

            local RelPos = OwnFlat - PlayerFlat
            local ForwardProgress = RelPos:Dot(ForwardAxis)

            if ForwardProgress < 0.75 then
                -- Behind or level with the player: lock a side and swing cleanly around their body back ahead
                local RightAxis = Vector3.new(-ForwardAxis.Z, 0, ForwardAxis.X)
                local LateralSigned = RelPos:Dot(RightAxis)
                if not RecoverySideSign then
                    RecoverySideSign = LateralSigned >= 0 and 1 or -1
                end

                local RecoveryPoint
                if math.abs(LateralSigned) < 3.2 and ForwardProgress < 0 then
                    -- Step out laterally + forward first so we don't run into their back
                    RecoveryPoint = PlayerFlat + ForwardAxis * 1.5 + RightAxis * (RecoverySideSign * 5.2)
                else
                    -- Clear of their body: cut back in front onto the guard line
                    RecoveryPoint = PlayerFlat + ForwardAxis * math.max(DesiredDist, 4.0) + RightAxis * (RecoverySideSign * 2.5)
                end

                local ToRecovery = RecoveryPoint - OwnFlat
                if ToRecovery.Magnitude > 0.1 then
                    DesiredDir = ToRecovery.Unit
                end
            else
                RecoverySideSign = nil
                -- Tightly mirror the ball handler directly at GuardPoint (between them and the hoop)
                local GuardPoint = PlayerFlat + ForwardAxis * DesiredDist
                local ToGuard = GuardPoint - OwnFlat
                local GuardDist = ToGuard.Magnitude
                if GuardDist > Deadband then
                    local Throttle = math.clamp(GuardDist / 1.6, 0.35, 1)
                    DesiredDir = ToGuard.Unit * Throttle
                end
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

local function IsFiniteVector(Vec)
    local Mag = Vec.Magnitude
    return Mag == Mag and Mag < math.huge
end

-- Pure. Steps a ball forward (studs, seconds) and returns the time, position and distance of the step
-- closest to Origin within MaxTime, plus whether it bounced. Model fields:
--   AccelY       vertical acceleration (negative = falling)
--   Decel        horizontal slowing along the flight, studs/s^2 (>= 0)
--   Omega        horizontal turn rate in radians/s (the curve of a curled shot); positive turns the
--                velocity from +X towards +Z
--   DipStart     optional, time from which DipAccel (negative) is added: a ball that flies straight, then dips
--   FloorY       optional ground height for the ball centre; with Restitution the ball bounces off it
local function PredictClosestApproach(BallPos, BallVel, Model, Origin, MaxTime, Step)
    local Pos, Vel = BallPos, BallVel
    local BestT, BestPos, BestDist = 0, BallPos, (BallPos - Origin).Magnitude
    local Bounced = false
    local Cos, Sin = math.cos(Model.Omega * Step), math.sin(Model.Omega * Step)
    local T = 0
    while T < MaxTime do
        T += Step
        local AccelY = Model.AccelY
        if Model.DipStart and T > Model.DipStart then
            AccelY += Model.DipAccel
        end
        local PrevVel = Vel
        local Vx = Vel.X * Cos - Vel.Z * Sin
        local Vz = Vel.X * Sin + Vel.Z * Cos
        local Speed = math.sqrt(Vx * Vx + Vz * Vz)
        if Speed > 1e-6 then
            local Scale = math.max(Speed - Model.Decel * Step, 0) / Speed
            Vx *= Scale
            Vz *= Scale
        end
        Vel = Vector3.new(Vx, Vel.Y + AccelY * Step, Vz)
        Pos = Pos + (PrevVel + Vel) * (0.5 * Step)
        if Model.FloorY and Model.Restitution and Pos.Y < Model.FloorY and Vel.Y < 0 then
            Pos = Vector3.new(Pos.X, Model.FloorY + (Model.FloorY - Pos.Y) * Model.Restitution, Pos.Z)
            Vel = Vector3.new(Vel.X, -Vel.Y * Model.Restitution, Vel.Z)
            Bounced = true
        end
        local Dist = (Pos - Origin).Magnitude
        if Dist < BestDist then
            BestT, BestPos, BestDist = T, Pos, Dist
        end
    end
    return BestT, BestPos, BestDist, Bounced
end

-- Pure. The slowing part of a measured horizontal acceleration along the flight direction, as a number
-- >= 0, capped at 80% of the speed over Horizon seconds. Measured speed-ups and sideways pushes were
-- noise in the logs; the sideways part is handled as a turn rate instead.
local function DragDecel(Accel, Vel, Horizon)
    local Flat = Vector3.new(Vel.X, 0, Vel.Z)
    local Speed = Flat.Magnitude
    if Speed <= 0.01 then
        return 0
    end
    local Along = Vector3.new(Accel.X, 0, Accel.Z):Dot(Flat.Unit)
    return math.clamp(-Along, 0, 0.8 * Speed / Horizon)
end

-- Pure. Offset is (ball point - keeper root). RightAxis is a flat unit vector (screen right).
-- Returns "High" or "Low", and "Left", "Right" or nil for the middle of the net.
local function ChooseDive(Offset, RightAxis, HighOffset, MiddleBand, Invert)
    local Lateral = Offset:Dot(RightAxis)
    if Invert then
        Lateral = -Lateral
    end
    local Side = nil
    if Lateral > MiddleBand then
        Side = "Right"
    elseif Lateral < -MiddleBand then
        Side = "Left"
    end
    local Height = (Offset.Y >= HighOffset) and "High" or "Low"
    return Height, Side
end

local function CreateAutoDive()
    local env = (getgenv and getgenv()) or shared
    if type(env._AUTODIVE_CLEANUP) == "function" then
        pcall(env._AUTODIVE_CLEANUP)
    end

    local UserInputService = game:GetService("UserInputService")
    local VirtualInputManager = nil
    pcall(function()
        VirtualInputManager = game:GetService("VirtualInputManager")
    end)

    local CONFIG = {
        -- Given by Sahil JB
        ToolName = "Save",
        Keys = {High = "E", Low = "C", Left = "A", Right = "D", Catch = "R", Jump = "Space"},
        -- Taken from the existing chase() code in this script
        BallsFolderName = "Balls",
        -- Fixed behaviour. "auto" catches close balls and dives for the rest, "dive" or "catch" force one.
        Mode = "auto",
        -- Ball counts as high when its predicted point is this far above the keeper root part
        HighOffset = 1.0,
        -- Flip if left and right come out swapped
        InvertSides = false,
        -- Prints the numbers behind every dive decision to the console
        Debug = true,
        -- Balls dip: they fly straight (measured accelY about 0) and start falling about 0.46 s before they
        -- arrive, then fall at about -95 studs/s^2. Both start values are fitted from Sahil JB's console
        -- logs (refit 0.44 to 0.47 s, falling balls read -91 to -100) and are re-learned from live balls.
        DipModel = true,
        DipTimeToGo = 0.46,
        FallAccel = -95,
        -- Measured accelY above DipDetectAccel = not falling yet, below DipOnsetAccel = falling
        DipDetectAccel = -30,
        -- A straight ball with less time left than this is not a dipper (dips were first seen at T 0.32 to 0.48)
        DipMinT = 0.30,
        DipOnsetAccel = -60,
        -- Hardcoded from Sahil JB's last slider value, read back from his console logs
        Reach = 14.6,
        -- Seconds the ball should arrive after the dive becomes visible. In the clip a dive stays airborne
        -- about 0.55 s (first airborne frame to lying on the ground), and the keeper only reaches the
        -- ball in the first half of that, so the lead is the delay before the dive shows plus this.
        DiveArrival = 0.30,
        -- Curl of a shot, measured as a horizontal turn rate; clamp in radians/s
        MaxTurn = 6,
        -- Predicted arrival times in the logs ran about 8% early (actual/predicted T averaged 1.10)
        TimeScale = 1.08,
        -- Ground bounce: starting value only, re-learned from live bounces. Uncalibrated.
        Restitution = 0.7,
        -- A ball must be tracked this long (seconds) before it can trigger a dive, so its curve can be measured
        MinTrackAge = 0.12,
        -- Uncalibrated timing and range values, tune in game
        -- Latency added to the lead as ping * PingFactor. Lowered from 2 to 1 after dives started too
        -- early; 2 would assume Player:GetNetworkPing() is one way.
        PingFactor = 1,
        MaxDetect = 120,
        PredictHorizon = 1.0,
        PredictStep = 1 / 60,
        MiddleBand = 1.5,
        -- A jump-catch is only used when the ball passes inside CatchReach, within CatchLateral of the
        -- body sideways, and between these heights relative to the keeper root part. Anything else dives.
        CatchReach = 4.5,
        CatchLateral = 2.0,
        CatchMinOffsetY = -0.5,
        CatchMaxOffsetY = 4.0,
        CatchLead = 0.25,
        SideLeadIn = 0.06,
        TapHold = 0.08,
        SideHold = 0.12,
        CatchJumpToR = 0.08,
        CatchHold = 0.2,
        -- Global pause after any dive, and how long the same shot is ignored after we acted on it
        Cooldown = 0.35,
        BallCooldown = 1.2,
        -- A dive for a ball arriving sooner than this is pointless, the keeper cannot get there
        MinDiveT = 0.08,
        -- Assumption from Sahil JB's description: a proper high dive is a jump followed by the dive key.
        -- Set HighDiveJump = false to press the high dive key from the ground instead.
        HighDiveJump = true,
        JumpTap = 0.04,
        HighJumpDelay = 0.10,
        FolderRetry = 2,
    }

    -- Windows virtual-key codes, only used if VirtualInputManager is unavailable and keypress exists
    local VK = {A = 0x41, C = 0x43, D = 0x44, E = 0x45, R = 0x52, Space = 0x20}

    local Settings = {
        MinSpeed = 35,
    }

    local FloorParams = RaycastParams.new()
    FloorParams.FilterType = Enum.RaycastFilterType.Exclude

    local LastSkipPrint = -math.huge
    local Learned = {DipTimeToGo = CONFIG.DipTimeToGo, FallAccel = CONFIG.FallAccel, Restitution = CONFIG.Restitution}

    local Tracks = setmetatable({}, {__mode = "k"})

    local Self = {Enabled = false}
    local Alive = true
    local Busy = false
    local NextAllowed = 0
    local WindowFocused = true
    local Held = {}
    local ForcedMoveConn = nil
    local Conns = {}
    local BallsFolder = nil
    local LastFolderTry = -math.huge
    local WarnedNoFolder = false
    local WarnedNoInput = false

    local function Live()
        return Alive and Self.Enabled
    end

    local function SendKey(Name, Down)
        local Code = Enum.KeyCode[Name]
        if VirtualInputManager and Code then
            local Ok = pcall(function()
                VirtualInputManager:SendKeyEvent(Down, Code, false, game)
            end)
            if Ok then
                return true
            end
        end
        local Fn
        if Down then
            Fn = keypress
        else
            Fn = keyrelease
        end
        if type(Fn) == "function" and VK[Name] then
            return (pcall(Fn, VK[Name]))
        end
        return false
    end

    local function PressKey(Name)
        if SendKey(Name, true) then
            Held[Name] = true
            return true
        end
        if not WarnedNoInput then
            WarnedNoInput = true
            ui.notify("Normal", "autodive: could not send key input (VirtualInputManager and keypress both failed)", 6)
        end
        return false
    end

    local function ReleaseKey(Name)
        Held[Name] = nil
        SendKey(Name, false)
    end

    local function StopForcedMove()
        if ForcedMoveConn then
            pcall(function() ForcedMoveConn:Disconnect() end)
            ForcedMoveConn = nil
        end
    end

    local function ReleaseAll()
        StopForcedMove()
        for Name in pairs(Held) do
            ReleaseKey(Name)
        end
    end

    -- Backup for the A/D key: some games read the dive side from Humanoid.MoveDirection, which a
    -- simulated key may not reach. Pushes the move direction camera-relative for the dive window.
    local function StartForcedMove(Sign)
        StopForcedMove()
        ForcedMoveConn = RunService.RenderStepped:Connect(function()
            local Char = players.LocalPlayer.Character
            local Hum = Char and Char:FindFirstChildOfClass("Humanoid")
            if Hum then
                Hum:Move(Vector3.new(Sign, 0, 0), true)
            end
        end)
    end

    local function ExtractBallPart(Item)
        if not Item then return nil end
        if Item:IsA("BasePart") then return Item end
        if Item:IsA("Model") then
            return Item.PrimaryPart or Item:FindFirstChildWhichIsA("BasePart")
        end
        return nil
    end

    -- Per-ball motion record. Velocity comes from the ball's reported AssemblyLinearVelocity, or from
    -- its position changes when the game moves it without physics (reported speed under 1).
    -- Vertical acceleration is measured from velocity changes, never assumed.
    local function TrackBall(Ball, Reported, Pos, Now)
        local Rec = Tracks[Ball]
        if not Rec or Now - Rec.Seen > 0.25 or (Pos - Rec.Pos).Magnitude > 100 then
            Rec = {
                Born = Now, Seen = Now, Pos = Pos, PosTime = Now, Derived = Vector3.zero,
                Velocity = Reported, VelAnchor = Reported, VelTime = Now, AccelY = 0, Accel = Vector3.zero,
                Omega = 0,
            }
            Tracks[Ball] = Rec
            return Rec
        end
        Rec.Seen = Now

        if (Pos - Rec.Pos).Magnitude > 1e-3 then
            local Dp = Now - Rec.PosTime
            if Dp > 0.003 then
                Rec.Derived = Rec.Derived:Lerp((Pos - Rec.Pos) / Dp, 0.5)
            end
            Rec.Pos, Rec.PosTime = Pos, Now
        elseif Now - Rec.PosTime > 0.1 then
            Rec.Derived = Vector3.zero
        end

        local UsingReported = Reported.Magnitude >= 1
        local Vel = UsingReported and Reported or Rec.Derived
        if (Vel - Rec.VelAnchor).Magnitude > 1e-3 then
            local Dt = Now - Rec.VelTime
            if Dt > 0.004 and Dt < 0.25 then
                local Raw = (Vel - Rec.VelAnchor) / Dt
                local G = workspace.Gravity
                if Raw.Magnitude <= 2 * G then
                    local Blended = Rec.Accel:Lerp(Raw, 0.25)
                    Rec.Accel = Vector3.new(Blended.X, math.clamp(Blended.Y, -G, 0), Blended.Z)
                    Rec.AccelY = Rec.Accel.Y
                elseif UsingReported then
                    -- Kick or bounce: a new flight starts, measure it fresh
                    if Rec.VelAnchor.Y < -5 and Vel.Y > 3 then
                        local E = Vel.Y / -Rec.VelAnchor.Y
                        if E >= 0.15 and E <= 1.1 then
                            Learned.Restitution = Learned.Restitution + (E - Learned.Restitution) * 0.3
                        end
                    end
                    Rec.Born = Now
                    Rec.Accel = Vector3.zero
                    Rec.AccelY = 0
                    Rec.Omega = 0
                    Rec.RefTheta = nil
                    Rec.Straight = nil
                    Rec.DipSeen = nil
                end
            end
            Rec.VelAnchor = Vel
            Rec.VelTime = Now
        end
        Rec.Velocity = Vel

        -- Curve: average turn rate of the horizontal velocity since 0.05 s after the shot began
        local Flat = Vector3.new(Vel.X, 0, Vel.Z)
        if Flat.Magnitude >= 5 then
            local Theta = math.atan2(Flat.Z, Flat.X)
            if not Rec.RefTheta then
                if Now - Rec.Born >= 0.05 then
                    Rec.RefTheta, Rec.RefTime = Theta, Now
                end
            else
                local Span = Now - Rec.RefTime
                if Span >= 0.07 then
                    local Delta = (Theta - Rec.RefTheta + math.pi) % (2 * math.pi) - math.pi
                    Rec.Omega = math.clamp(Delta / Span, -CONFIG.MaxTurn, CONFIG.MaxTurn)
                end
            end
        end
        return Rec
    end

    -- Learns the dip from live balls and reports how each dive prediction turned out.
    local function ObserveBall(Rec, BallPos, Root, Now)
        if Rec.AccelY < CONFIG.DipOnsetAccel then
            Learned.FallAccel = math.clamp(
                Learned.FallAccel + (Rec.AccelY - Learned.FallAccel) * 0.05, -workspace.Gravity, CONFIG.DipOnsetAccel
            )
            if Rec.Straight and not Rec.DipSeen and Root then
                Rec.DipSeen = true
                local T0, _, D0 = PredictClosestApproach(
                    BallPos, Rec.Velocity, {AccelY = 0, Decel = 0, Omega = 0}, Root.Position, 1.5, CONFIG.PredictStep
                )
                if T0 >= 0.15 and T0 <= 1.2 and D0 <= CONFIG.Reach * 1.5
                    and Rec.Velocity.Magnitude >= Settings.MinSpeed then
                    if CONFIG.Debug then
                        print(string.format(
                            "[autodive] dip onset at T=%.2f | model dipTimeToGo=%.2f fallAccel=%.0f",
                            T0, Learned.DipTimeToGo, Learned.FallAccel
                        ))
                    end
                end
            end
        elseif Rec.AccelY > CONFIG.DipDetectAccel and Now - Rec.Born >= 0.15 then
            Rec.Straight = true
        end

        local P = Rec.Pending
        if P then
            -- Measured against the keeper's position at decision time, the same point the prediction used
            local D = (BallPos - P.RootPos).Magnitude
            if D < P.MinDist then
                P.MinDist = D
                P.MinAt = Now
                P.ActualY = BallPos.Y - P.RootPos.Y
                P.ActualLat = (BallPos - P.RootPos):Dot(P.Right)
            end
            local Passed = D > P.MinDist + 1.5
            if Passed or Now - P.At > 2 then
                Rec.Pending = nil
                local ActualT = P.MinAt - P.At
                if CONFIG.Debug then
                    print(string.format(
                        "[autodive] result (%s): offsetY pred=%.1f actual=%.1f | lateral pred=%.1f actual=%.1f | T pred=%.2f actual=%.2f | dist pred=%.1f actual=%.1f",
                        P.Kind, P.PredY, P.ActualY or 0, P.PredLat, P.ActualLat or 0, P.PredT, ActualT, P.PredDist, P.MinDist
                    ))
                end
                -- Only learn from shots nobody touched after the decision (no kick or bounce reset)
                local Clean = Passed and Rec.Born <= P.At and P.MinDist <= P.PredDist + 6
                if Clean and P.FullDip and P.ActualY then
                    local Drop = P.StraightY - P.ActualY
                    local DipLen = 0
                    if Drop > 0 then
                        DipLen = math.sqrt(2 * Drop / math.abs(Learned.FallAccel))
                    end
                    Learned.DipTimeToGo = math.clamp(Learned.DipTimeToGo + (DipLen - Learned.DipTimeToGo) * 0.25, 0.2, 0.9)
                end
                if CONFIG.Debug and Clean then
                    print(string.format(
                        "[autodive] model: dipTimeToGo=%.2f fallAccel=%.0f bounceE=%.2f",
                        Learned.DipTimeToGo, Learned.FallAccel, Learned.Restitution
                    ))
                end
            end
        end
    end

    local function ResolveBallsFolder(Now)
        if BallsFolder and BallsFolder.Parent then
            return BallsFolder
        end
        if Now - LastFolderTry < CONFIG.FolderRetry then
            return nil
        end
        LastFolderTry = Now
        BallsFolder = workspace:FindFirstChild(CONFIG.BallsFolderName, true)
        if BallsFolder then
            WarnedNoFolder = false
        elseif not WarnedNoFolder then
            WarnedNoFolder = true
            ui.notify("Normal", "autodive: no '" .. CONFIG.BallsFolderName .. "' folder found in workspace", 6)
        end
        return BallsFolder
    end

    local function RunDive(Height, Side)
        local HeightKey = CONFIG.Keys[Height]
        local SideKey = Side and CONFIG.Keys[Side] or nil
        if SideKey then
            StartForcedMove(Side == "Right" and 1 or -1)
            PressKey(SideKey)
            task.wait(CONFIG.SideLeadIn)
        end
        if Live() and Height == "High" and CONFIG.HighDiveJump then
            PressKey(CONFIG.Keys.Jump)
            task.wait(CONFIG.JumpTap)
            ReleaseKey(CONFIG.Keys.Jump)
            task.wait(math.max(0, CONFIG.HighJumpDelay - CONFIG.JumpTap))
        end
        if Live() then
            PressKey(HeightKey)
            task.wait(CONFIG.TapHold)
        end
        ReleaseKey(HeightKey)
        if SideKey then
            task.wait(CONFIG.SideHold)
            ReleaseKey(SideKey)
            StopForcedMove()
        end
    end

    local function RunCatch()
        PressKey(CONFIG.Keys.Jump)
        task.wait(CONFIG.CatchJumpToR)
        if Live() then
            PressKey(CONFIG.Keys.Catch)
            task.wait(CONFIG.CatchHold)
        end
        ReleaseKey(CONFIG.Keys.Catch)
        ReleaseKey(CONFIG.Keys.Jump)
    end

    local function Launch(Action, Height, Side)
        Busy = true
        NextAllowed = os.clock() + CONFIG.Cooldown
        task.spawn(function()
            pcall(function()
                if Action == "catch" then
                    RunCatch()
                else
                    RunDive(Height, Side)
                end
            end)
            ReleaseAll()
            Busy = false
        end)
    end

    local function Tick()
        if not Self.Enabled then return end
        local Now = os.clock()
        local Folder = ResolveBallsFolder(Now)
        if not Folder then return end

        local Character = players.LocalPlayer.Character
        local Root = Character and Character:FindFirstChild("HumanoidRootPart")

        -- Keep every ball's motion record current, even on cooldown or without the tool,
        -- so a shot is already measured by the time it matters.
        local Children = Folder:GetChildren()
        for _, Child in ipairs(Children) do
            local Ball = ExtractBallPart(Child)
            if Ball then
                local Vel = Ball.AssemblyLinearVelocity
                local BallPos = Ball.Position
                if IsFiniteVector(Vel) and IsFiniteVector(BallPos) then
                    local Rec = TrackBall(Ball, Vel, BallPos, Now)
                    ObserveBall(Rec, BallPos, Root, Now)
                end
            end
        end

        if Busy or not WindowFocused or Now < NextAllowed then return end
        if UserInputService:GetFocusedTextBox() then return end

        local Humanoid = Character and Character:FindFirstChildOfClass("Humanoid")
        if not Humanoid or Humanoid.Health <= 0 or not Root then return end
        if not Character:FindFirstChild(CONFIG.ToolName) then return end

        local Cam = workspace.CurrentCamera
        if not Cam then return end
        local Right = Vector3.new(Cam.CFrame.RightVector.X, 0, Cam.CFrame.RightVector.Z)
        if Right.Magnitude < 0.001 then return end
        Right = Right.Unit

        local Mode = CONFIG.Mode
        local GateReach = (Mode == "catch") and CONFIG.CatchReach or CONFIG.Reach

        -- Ground height under the keeper, so balls bounce in the prediction instead of passing through
        local GroundY = nil
        FloorParams.FilterDescendantsInstances = {Character, Folder}
        local Ground = workspace:Raycast(Root.Position, Vector3.new(0, -100, 0), FloorParams)
        if Ground then
            GroundY = Ground.Position.Y
        end

        local BestT, BestPos, BestDist, BestAccel, BestSpeed, BestRec = math.huge, nil, math.huge, 0, 0, nil
        local BestBounced = false
        local BestStraightY, BestDipped = 0, false
        local BestTRaw, BestFullDip = 0, false
        local BestDecel, BestOmega = 0, 0
        local NearMiss = math.huge
        for _, Child in ipairs(Children) do
            local Ball = ExtractBallPart(Child)
            local Rec = Ball and Tracks[Ball]
            if Rec and Now - Rec.Born >= CONFIG.MinTrackAge
                and not (Rec.Acted and Now - Rec.Acted < CONFIG.BallCooldown) then
                local Speed = Rec.Velocity.Magnitude
                if Speed >= Settings.MinSpeed
                    and (Ball.Position - Root.Position).Magnitude <= CONFIG.MaxDetect then
                    local Model = {
                        AccelY = Rec.Accel.Y,
                        Decel = DragDecel(Rec.Accel, Rec.Velocity, CONFIG.PredictHorizon),
                        Omega = Rec.Omega,
                        FloorY = GroundY and (GroundY + Ball.Size.Y * 0.5) or nil,
                        Restitution = Learned.Restitution,
                    }
                    local T, Pos, Dist, Bounced = PredictClosestApproach(
                        Ball.Position, Rec.Velocity, Model, Root.Position, CONFIG.PredictHorizon, CONFIG.PredictStep
                    )
                    local StraightY, Dipped, FullDip = Pos.Y - Root.Position.Y, false, false
                    if CONFIG.DipModel and Rec.AccelY > CONFIG.DipDetectAccel and T >= CONFIG.DipMinT then
                        -- Still flying straight with the dip ahead of it: predict the fall, not a straight line.
                        -- With less time left than a full dip, the fall starts now.
                        FullDip = T > Learned.DipTimeToGo
                        Model.DipStart = math.max(0, T - Learned.DipTimeToGo)
                        Model.DipAccel = Learned.FallAccel
                        T, Pos, Dist, Bounced = PredictClosestApproach(
                            Ball.Position, Rec.Velocity, Model, Root.Position, CONFIG.PredictHorizon, CONFIG.PredictStep
                        )
                        Dipped = true
                    end
                    local TRaw = T
                    T = T * CONFIG.TimeScale
                    if T >= CONFIG.PredictStep then
                        if Dist <= GateReach then
                            if T < BestT then
                                BestT, BestPos, BestDist, BestAccel, BestSpeed = T, Pos, Dist, Rec.AccelY, Speed
                                BestRec = Rec
                                BestStraightY, BestDipped = StraightY, Dipped
                                BestTRaw, BestFullDip, BestBounced = TRaw, FullDip, Bounced
                                BestDecel, BestOmega = Model.Decel, Rec.Omega
                            end
                        elseif Dist < NearMiss then
                            NearMiss = Dist
                        end
                    end
                end
            end
        end

        if not BestPos then
            if CONFIG.Debug and NearMiss <= GateReach * 1.5 and Now - LastSkipPrint > 0.5 then
                LastSkipPrint = Now
                print(string.format(
                    "[autodive] skipped: ball passes %.1f studs away, reach is %.1f", NearMiss, GateReach
                ))
            end
            return
        end

        local Offset = BestPos - Root.Position
        local DoCatch
        if Mode == "catch" then
            DoCatch = true
        elseif Mode == "dive" then
            DoCatch = false
        else
            DoCatch = BestDist <= CONFIG.CatchReach
                and math.abs(Offset:Dot(Right)) <= CONFIG.CatchLateral
                and Offset.Y >= CONFIG.CatchMinOffsetY
                and Offset.Y <= CONFIG.CatchMaxOffsetY
        end

        -- Time-to-arrival already follows ball speed (distance / speed). The lead is how long the
        -- keeper needs: base wind-up, network latency, and the travel to the intercept point.
        local Latency, PingMs = 0, 0
        local PingOk, Ping = pcall(players.LocalPlayer.GetNetworkPing, players.LocalPlayer)
        if PingOk and type(Ping) == "number" and Ping == Ping and Ping >= 0 and Ping < 1 then
            Latency = Ping * CONFIG.PingFactor
            PingMs = Ping * 1000
        end
        local Height, Side
        if not DoCatch then
            Height, Side = ChooseDive(Offset, Right, CONFIG.HighOffset, CONFIG.MiddleBand, CONFIG.InvertSides)
        end

        local Lead
        if DoCatch then
            Lead = CONFIG.CatchLead + Latency
        else
            -- Our own input time before the dive key goes down also counts against the lead
            local InputDelay = (Side and CONFIG.SideLeadIn or 0)
                + ((Height == "High" and CONFIG.HighDiveJump) and CONFIG.HighJumpDelay or 0)
            Lead = CONFIG.DiveArrival + Latency + InputDelay
        end
        if BestT > Lead then return end
        if not DoCatch and BestT < CONFIG.MinDiveT then return end

        BestRec.Acted = Now
        BestRec.Pending = {
            PredY = Offset.Y, RootPos = Root.Position, At = Now, MinDist = math.huge, MinAt = Now,
            Kind = DoCatch and "catch" or Height, Dipped = BestDipped, FullDip = BestFullDip,
            StraightY = BestStraightY, PredT = BestTRaw, PredDist = BestDist,
            Right = Right, PredLat = Offset:Dot(Right),
        }
        if DoCatch then
            if CONFIG.Debug then
                print(string.format(
                    "[autodive] catch | T=%.2f lead=%.2f dist=%.1f offsetY=%.1f speed=%.0f",
                    BestT, Lead, BestDist, Offset.Y, BestSpeed
                ))
            end
            Launch("catch")
        else
            if CONFIG.Debug then
                print(string.format(
                    "[autodive] dive %s %s | T=%.2f lead=%.2f speed=%.0f dist=%.1f offsetY=%.1f straightY=%.1f dip=%s lateral=%.1f turn=%.2f accelY=%.1f decel=%.0f bounce=%s ping=%.0fms",
                    Height, tostring(Side), BestT, Lead, BestSpeed, BestDist, Offset.Y, BestStraightY,
                    tostring(BestDipped), Offset:Dot(Right), BestOmega, BestAccel, BestDecel, tostring(BestBounced), PingMs
                ))
            end
            Launch("dive", Height, Side)
        end
    end

    table.insert(Conns, RunService.Heartbeat:Connect(Tick))
    table.insert(Conns, UserInputService.WindowFocused:Connect(function()
        WindowFocused = true
    end))
    table.insert(Conns, UserInputService.WindowFocusReleased:Connect(function()
        WindowFocused = false
        ReleaseAll()
    end))

    function Self:SetEnabled(State)
        self.Enabled = State and true or false
        if not self.Enabled then
            ReleaseAll()
        end
    end

    function Self:Set(Key, Value)
        if Settings[Key] == nil then return end
        local Num = tonumber(Value)
        if Num and Num == Num and math.abs(Num) < math.huge then
            Settings[Key] = Num
        end
    end

    function Self:Destroy()
        Alive = false
        self.Enabled = false
        for _, Conn in ipairs(Conns) do
            pcall(function() Conn:Disconnect() end)
        end
        table.clear(Conns)
        ReleaseAll()
    end

    env._AUTODIVE_CLEANUP = function()
        Self:Destroy()
    end

    return Self
end

local bigfoot = CreateHitboxExtender(2.1)
local autodive = CreateAutoDive()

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

ui.toggle({
    Title="autodive",
    Flag="autodive",
    Default=false,
    Callback=function(enabled)
        autodive:SetEnabled(enabled)
    end
})

ui.slider({
    Title="min shot speed",
    Flag="autodive-minspeed",
    Symbol=" studs/s",
    Default=35,
    Min=5,
    Max=200,
    Decimals=0,
    Callback=function(val)
        autodive:Set("MinSpeed", val)
    end
})

physics:Section("local", "Right", "general")

local autoguardToggle
autoguardToggle = ui.toggle({
    Title="autoguard",
    Flag="autoguard",
    Default=false,
    Callback=function(v)
        if v then
            chase()
        else
            local env = (getgenv and getgenv()) or shared
            if type(env._CHASE_CLEANUP) == "function" then
                pcall(env._CHASE_CLEANUP)
            end
        end
    end
})

do
    local env = (getgenv and getgenv()) or shared
    if type(env._AUTOGUARD_BIND_CONN) == "RBXScriptConnection" then
        pcall(function() env._AUTOGUARD_BIND_CONN:Disconnect() end)
    end

    local AutoguardKey = Enum.KeyCode.Q
    ui.Flags["autoguard-bind"] = AutoguardKey

    local okChain = false
    if autoguardToggle and type(autoguardToggle.Keybind) == "function" then
        okChain = pcall(function()
            autoguardToggle:Keybind({
                Title="autoguard keybind",
                Flag="autoguard-bind",
                Default=AutoguardKey,
                Callback=function(newKey)
                    if typeof(newKey) == "EnumItem" and newKey.EnumType == Enum.KeyCode then
                        AutoguardKey = newKey
                        ui.Flags["autoguard-bind"] = newKey
                    end
                end
            })
        end)
    end

    if not okChain then
        local bindLabel
        bindLabel = ui.label({
            Title="autoguard bind: " .. AutoguardKey.Name
        }):Keybind({
            Title="autoguard keybind",
            Flag="autoguard-bind",
            Default=AutoguardKey,
            Callback=function(newKey)
                if typeof(newKey) == "EnumItem" and newKey.EnumType == Enum.KeyCode then
                    AutoguardKey = newKey
                    ui.Flags["autoguard-bind"] = newKey
                    task.defer(function()
                        bindLabel:Set("autoguard bind: " .. AutoguardKey.Name)
                    end)
                end
            end
        })
    end

    local UIS = game:GetService("UserInputService")
    env._AUTOGUARD_BIND_CONN = UIS.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed or UIS:GetFocusedTextBox() then return end
        local bound = ui.Flags["autoguard-bind"]
        if typeof(bound) == "EnumItem" and bound.EnumType == Enum.KeyCode then
            AutoguardKey = bound
        end
        if input.KeyCode == AutoguardKey then
            local prevState = (ui.Flags["autoguard"] == true)
            task.defer(function()
                if (ui.Flags["autoguard"] == true) == prevState then
                    local newState = not prevState
                    ui.Flags["autoguard"] = newState
                    if autoguardToggle and type(autoguardToggle.Set) == "function" then
                        pcall(function() autoguardToggle:Set(newState) end)
                    elseif newState then
                        chase()
                    else
                        if type(env._CHASE_CLEANUP) == "function" then
                            pcall(env._CHASE_CLEANUP)
                        end
                    end
                end
            end)
        end
    end)
end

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

local function CreateKeybindsList()
    local env = (getgenv and getgenv()) or shared
    if env._KEYBINDS_CLEANUP and type(env._KEYBINDS_CLEANUP) == "function" then
        pcall(env._KEYBINDS_CLEANUP)
    end

    local UserInputService = game:GetService("UserInputService")
    local TweenService = game:GetService("TweenService")
    local CoreGui = game:GetService("CoreGui")

    local ParentGui = (gethui and gethui()) or CoreGui
    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "TickrateKeybinds"
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    local okParent = pcall(function() ScreenGui.Parent = ParentGui end)
    if not okParent then
        ScreenGui.Parent = players.LocalPlayer:WaitForChild("PlayerGui")
    end

    local AccentColor = (ui.Theme and ui.Theme.Accent and ui.Theme.Accent[1]) or Color3.fromRGB(130, 110, 255)

    local Container = Instance.new("Frame")
    Container.Name = "KeybindsContainer"
    Container.Position = UDim2.new(0, 18, 0, 56)
    Container.Size = UDim2.new(0, 160, 0, 26)
    Container.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
    Container.BorderSizePixel = 0
    Container.ClipsDescendants = true
    Container.Parent = ScreenGui

    local Stroke = Instance.new("UIStroke")
    Stroke.Color = Color3.fromRGB(40, 40, 48)
    Stroke.Thickness = 1
    Stroke.Parent = Container

    local TopAccent = Instance.new("Frame")
    TopAccent.Size = UDim2.new(1, 0, 0, 2)
    TopAccent.BackgroundColor3 = AccentColor
    TopAccent.BorderSizePixel = 0
    TopAccent.Parent = Container

    local Header = Instance.new("TextLabel")
    Header.Size = UDim2.new(1, -12, 0, 22)
    Header.Position = UDim2.new(0, 6, 0, 2)
    Header.BackgroundTransparency = 1
    Header.Font = Enum.Font.Code
    Header.TextSize = 13
    Header.TextColor3 = Color3.fromRGB(235, 235, 240)
    Header.TextXAlignment = Enum.TextXAlignment.Left
    Header.Text = "keybinds"
    Header.Parent = Container

    local ListHolder = Instance.new("Frame")
    ListHolder.Position = UDim2.new(0, 0, 0, 24)
    ListHolder.Size = UDim2.new(1, 0, 1, -24)
    ListHolder.BackgroundTransparency = 1
    ListHolder.Parent = Container

    local Layout = Instance.new("UIListLayout")
    Layout.SortOrder = Enum.SortOrder.LayoutOrder
    Layout.Padding = UDim.new(0, 2)
    Layout.Parent = ListHolder

    local Padding = Instance.new("UIPadding")
    Padding.PaddingLeft = UDim.new(0, 8)
    Padding.PaddingRight = UDim.new(0, 8)
    Padding.PaddingBottom = UDim.new(0, 6)
    Padding.Parent = ListHolder

    -- Smooth drag support
    local Dragging = false
    local DragStart, StartPos
    local Conns = {}

    table.insert(Conns, Container.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            Dragging = true
            DragStart = input.Position
            StartPos = Container.Position
        end
    end))

    table.insert(Conns, UserInputService.InputChanged:Connect(function(input)
        if Dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local Delta = input.Position - DragStart
            Container.Position = UDim2.new(
                StartPos.X.Scale,
                StartPos.X.Offset + Delta.X,
                StartPos.Y.Scale,
                StartPos.Y.Offset + Delta.Y
            )
        end
    end))

    table.insert(Conns, UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            Dragging = false
        end
    end))

    local RowPool = {}
    local LastSignature = ""
    local LastTargetW, LastTargetH = 160, 26

    local function GetActiveEntries()
        local entries = {}
        table.insert(entries, "menu [" .. (ui.ToggleKey and ui.ToggleKey.Name or "Insert") .. "]")
        if ui.Flags["autoguard"] then
            local mode = ui.Flags["autoguard-prediction"] and (ui.Flags["autoguard-prediction-mode"] or "intercept") or "off"
            local bind = ui.Flags["autoguard-bind"]
            local keyName = (typeof(bind) == "EnumItem" and bind.Name) or "Q"
            table.insert(entries, "autoguard [" .. keyName .. " | " .. mode .. "]")
        end
        if ui.Flags["bigfoot"] then
            local reach = ui.Flags["bigfoot-reach"] or 2.1
            table.insert(entries, string.format("bigfoot [%.1f]", reach))
        end
        if ui.Flags["autodive"] then
            table.insert(entries, "autodive [on]")
        end
        if ui.Flags["velocity-enabled"] then
            local vel = tonumber(ui.Flags["velocity"]) or 0
            if vel > 0 then
                table.insert(entries, "velocity [+" .. tostring(vel) .. "]")
            else
                table.insert(entries, "velocity [on]")
            end
        end
        if ui.Flags["ambient"] then
            table.insert(entries, "ambient [on]")
        end
        return entries
    end

    local SizeTween = nil
    local function UpdateList()
        local enabled = ui.Flags["keybinds-list"]
        if enabled == nil then enabled = true end
        Container.Visible = enabled
        if not enabled then return end

        local entries = GetActiveEntries()
        local sig = table.concat(entries, "|")
        if sig == LastSignature then return end
        LastSignature = sig

        local maxWidth = 140
        for i, text in ipairs(entries) do
            local label = RowPool[i]
            if not label then
                label = Instance.new("TextLabel")
                label.Size = UDim2.new(1, 0, 0, 16)
                label.BackgroundTransparency = 1
                label.Font = Enum.Font.Code
                label.TextSize = 12
                label.TextColor3 = Color3.fromRGB(190, 190, 200)
                label.TextXAlignment = Enum.TextXAlignment.Left
                label.Parent = ListHolder
                RowPool[i] = label
            end
            label.Visible = true
            label.LayoutOrder = i
            label.Text = text
            local w = label.TextBounds.X + 20
            if w > maxWidth then maxWidth = w end
        end

        for i = #entries + 1, #RowPool do
            RowPool[i].Visible = false
        end

        local targetH = 28 + (#entries * 18)
        local targetW = math.max(150, maxWidth)
        if targetW ~= LastTargetW or targetH ~= LastTargetH then
            LastTargetW, LastTargetH = targetW, targetH
            if SizeTween then SizeTween:Cancel() end
            SizeTween = TweenService:Create(
                Container,
                TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { Size = UDim2.new(0, targetW, 0, targetH) }
            )
            SizeTween:Play()
        end
    end

    table.insert(Conns, RunService.RenderStepped:Connect(UpdateList))

    env._KEYBINDS_CLEANUP = function()
        for _, c in ipairs(Conns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(Conns)
        pcall(function() ScreenGui:Destroy() end)
    end
end

CreateKeybindsList()

ui.toggle({
    Title="keybinds list",
    Flag="keybinds-list",
    Default=true,
    Callback=function(enabled)
        ui.Flags["keybinds-list"] = enabled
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