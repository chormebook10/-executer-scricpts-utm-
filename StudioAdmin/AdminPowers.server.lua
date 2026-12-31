-- Place in ServerScriptService as a Script.
-- Replace 123456789 with your Roblox numeric UserId.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local ADMIN_USER_IDS = {
    [123456789] = true,
}

local remote = ReplicatedStorage:FindFirstChild("AdminPowersRemote")
if not remote then
    remote = Instance.new("RemoteEvent")
    remote.Name = "AdminPowersRemote"
    remote.Parent = ReplicatedStorage
end

local spawned = {}
local orbitConnections = {}
local invisibleCache = {}

local function isAdmin(player)
    return ADMIN_USER_IDS[player.UserId] == true
end

local function characterOf(player)
    local character = player.Character
    if character and character.Parent then
        return character
    end
end

local function rootOf(character)
    return character and character:FindFirstChild("HumanoidRootPart")
end

local function remember(player, instance)
    spawned[player] = spawned[player] or {}
    table.insert(spawned[player], instance)
end

local function cleanClone(clone)
    for _, item in ipairs(clone:GetDescendants()) do
        if item:IsA("Script") or item:IsA("LocalScript") then
            item:Destroy()
        elseif item:IsA("Tool") then
            item:Destroy()
        end
    end
    local humanoid = clone:FindFirstChildOfClass("Humanoid")
    if humanoid then
        humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
        humanoid.WalkSpeed = 0
        humanoid.JumpPower = 0
        humanoid.AutoRotate = false
    end
    for _, part in ipairs(clone:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = true
            part.CanCollide = false
        end
    end
end

local function makeClone(player, scale)
    local character = characterOf(player)
    local root = rootOf(character)
    if not character or not root then return nil end

    character.Archivable = true
    local clone = character:Clone()
    clone.Name = player.Name .. "_AdminClone"
    cleanClone(clone)
    clone.Parent = workspace
    pcall(function()
        clone:ScaleTo(scale or 1)
    end)
    clone:PivotTo(root.CFrame * CFrame.new(5, 0, 0))
    remember(player, clone)
    return clone
end

local function stopClones(player)
    local connection = orbitConnections[player]
    if connection then
        connection:Disconnect()
        orbitConnections[player] = nil
    end
    for _, instance in ipairs(spawned[player] or {}) do
        if instance and instance.Parent then
            instance:Destroy()
        end
    end
    spawned[player] = {}
end

local function setInvisible(player, invisible)
    local character = characterOf(player)
    if not character then return end
    invisibleCache[player] = invisibleCache[player] or {}
    for _, item in ipairs(character:GetDescendants()) do
        if item:IsA("BasePart") then
            if invisible then
                if invisibleCache[player][item] == nil then
                    invisibleCache[player][item] = item.Transparency
                end
                item.Transparency = 1
            else
                local old = invisibleCache[player][item]
                if old ~= nil then item.Transparency = old end
            end
        elseif item:IsA("Decal") or item:IsA("Texture") then
            if invisible then
                if invisibleCache[player][item] == nil then
                    invisibleCache[player][item] = item.Transparency
                end
                item.Transparency = 1
            else
                local old = invisibleCache[player][item]
                if old ~= nil then item.Transparency = old end
            end
        end
    end
    if not invisible then invisibleCache[player] = {} end
end

local function earthRing(player)
    local character = characterOf(player)
    local root = rootOf(character)
    if not root then return end
    for i = 1, 12 do
        local angle = (math.pi * 2) * (i / 12)
        local rock = Instance.new("Part")
        rock.Name = "AdminEarthRock"
        rock.Shape = Enum.PartType.Block
        rock.Material = Enum.Material.Slate
        rock.Color = Color3.fromRGB(95, 91, 82)
        rock.Size = Vector3.new(2.5, 2.5, 2.5)
        rock.Anchored = true
        rock.CanCollide = false
        rock.CFrame = root.CFrame * CFrame.new(math.cos(angle) * 9, -3, math.sin(angle) * 9)
        rock.Parent = workspace
        remember(player, rock)
        local target = rock.CFrame * CFrame.new(0, 3 + (i % 3), 0)
        TweenService:Create(rock, TweenInfo.new(0.45, Enum.EasingStyle.Back), {CFrame = target}):Play()
    end
end

local function runCommand(player, message)
    if not isAdmin(player) then return end
    local command, argument = message:match("^!(%S+)%s*(.*)$")
    if not command then return end
    command = string.lower(command)
    local character = characterOf(player)
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    if command == "speed" and humanoid then
        local value = math.clamp(tonumber(argument) or 32, 16, 100)
        humanoid.WalkSpeed = value
    elseif command == "health" and humanoid then
        local value = math.clamp(tonumber(argument) or 500, 100, 10000)
        humanoid.MaxHealth = value
        humanoid.Health = value
    elseif command == "heal" and humanoid then
        humanoid.Health = humanoid.MaxHealth
    elseif command == "invis" then
        setInvisible(player, true)
    elseif command == "visible" then
        setInvisible(player, false)
    elseif command == "fly" then
        remote:FireClient(player, "toggleFly")
    elseif command == "clone" then
        makeClone(player, 1)
    elseif command == "giant" then
        makeClone(player, 5)
    elseif command == "orbit" then
        stopClones(player)
        local clones = {}
        for i = 1, 6 do
            local clone = makeClone(player, 1)
            if clone then table.insert(clones, clone) end
        end
        local start = os.clock()
        orbitConnections[player] = RunService.Heartbeat:Connect(function()
            local currentRoot = rootOf(characterOf(player))
            if not currentRoot then return end
            for index, clone in ipairs(clones) do
                if clone and clone.Parent then
                    local angle = (os.clock() - start) * 1.4 + (index / #clones) * math.pi * 2
                    local position = currentRoot.Position + Vector3.new(math.cos(angle) * 8, 2 + math.sin(angle * 2), math.sin(angle) * 8)
                    clone:PivotTo(CFrame.lookAt(position, currentRoot.Position))
                end
            end
        end)
    elseif command == "earth" then
        earthRing(player)
    elseif command == "stopclones" then
        stopClones(player)
    end
end

local function setupPlayer(player)
    player.Chatted:Connect(function(message)
        runCommand(player, message)
    end)
end

Players.PlayerAdded:Connect(setupPlayer)
for _, player in ipairs(Players:GetPlayers()) do setupPlayer(player) end

Players.PlayerRemoving:Connect(function(player)
    stopClones(player)
    invisibleCache[player] = nil
end)
