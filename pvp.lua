-- pvp.lua | Potassium | UTM + others | PvP Suite v1
-- Shared target system — all features track the same target simultaneously
-- Silent Aim · Aimlock · Triggerbot · Hitbox · Kill Aura · Anti-Aim · Auto Dodge
-- Target HUD · Off-screen Arrow · FOV rings · Wall check · Prediction
-- Right Alt = hide/show | Right-drag title to move

-- ══════════════════════════════════════════
--  EXECUTOR SAFETY
-- ══════════════════════════════════════════
local E = {}
E.grawmeta    = type(getrawmetatable)   =="function" and getrawmetatable    or nil
E.setreadonly = type(setreadonly)        =="function" and setreadonly         or nil
E.newcclosure = type(newcclosure)        =="function" and newcclosure         or nil
E.getnamecall = type(getnamecallmethod) =="function" and getnamecallmethod   or nil
E.Drawing     = type(Drawing)            =="table"    and Drawing             or nil
E.mouse1click = type(mouse1click)        =="function" and mouse1click         or nil
E.can_hook    = E.grawmeta and E.setreadonly and E.newcclosure and E.getnamecall

local function newD(kind, props)
    if not E.Drawing then return nil end
    local ok,d = pcall(Drawing.new, kind)
    if not ok then return nil end
    if props then for k,v in pairs(props) do pcall(function() d[k]=v end) end end
    return d
end
local function killD(d) if d then pcall(function() d:Remove() end) end end

-- ══════════════════════════════════════════
--  SERVICES
-- ══════════════════════════════════════════
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local Debris           = game:GetService("Debris")
local Camera           = workspace.CurrentCamera
local CoreGui          = game:GetService("CoreGui")
local LocalPlayer      = Players.LocalPlayer

-- ══════════════════════════════════════════
--  PALETTE
-- ══════════════════════════════════════════
local C = {
    bg      = Color3.fromRGB(12, 11, 18),
    bgMid   = Color3.fromRGB(20, 18, 28),
    bgLight = Color3.fromRGB(30, 27, 42),
    red     = Color3.fromRGB(220, 70, 70),
    redDim  = Color3.fromRGB(90, 30, 30),
    green   = Color3.fromRGB(100, 210, 140),
    greenBG = Color3.fromRGB(12, 26, 20),
    muted   = Color3.fromRGB(130, 124, 150),
    text    = Color3.fromRGB(215, 210, 230),
    white   = Color3.fromRGB(255, 255, 255),
    gold    = Color3.fromRGB(255, 210, 60),
    offBG   = Color3.fromRGB(20, 18, 28),
}

-- ══════════════════════════════════════════
--  CONFIG
-- ══════════════════════════════════════════
local CFG = {
    -- Target selection
    targetMode    = "fov",   -- "fov" | "distance" | "lowhp"
    fovRadius     = 150,
    teamCheck     = false,
    wallCheck     = false,
    aimPart       = "Head",
    -- Prediction
    predStrength  = 0.14,
    -- Silent Aim
    silentAim     = false,
    -- Aimlock
    aimlock       = false,
    lockSmooth    = 0.22,
    -- Triggerbot
    triggerbot    = false,
    trigFOV       = 30,
    trigDelay     = 0.08,
    -- Hitbox
    hitbox        = false,
    hitboxSize    = 10,
    -- Kill Aura
    killaura      = false,
    auraRange     = 15,
    -- Anti-Aim
    antiaim       = false,
    antiaimMode   = "spin",  -- "spin" | "side" | "jitter"
    antiaimSpeed  = 22,
    -- Auto Dodge
    autoDodge     = false,
    dodgeForce    = 55,
    -- Visuals
    showFOV       = true,
    showCrosshair = false,
    showArrow     = true,
    showHUD       = true,
}

-- ══════════════════════════════════════════
--  UTIL
-- ══════════════════════════════════════════
local function getChar()  return LocalPlayer.Character end
local function getRoot()  local c=getChar() return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum()   local c=getChar() return c and c:FindFirstChildOfClass("Humanoid") end

local Conns = {}
local function conn(k,sig,fn)
    if Conns[k] then Conns[k]:Disconnect() end
    Conns[k]=sig:Connect(fn)
end
local function dconn(k)
    if Conns[k] then Conns[k]:Disconnect() Conns[k]=nil end
end

-- ══════════════════════════════════════════
--  SHARED TARGET SYSTEM
--  One target. Every feature reads lockedTarget.
-- ══════════════════════════════════════════
local lockedTarget  = nil   -- current auto-selected target
local manualTarget  = nil   -- player-pinned via UI
local targetTick    = 0

-- Line-of-sight raycast
local function hasLOS(worldPos)
    if not CFG.wallCheck then return true end
    local root=getRoot() if not root then return false end
    local params=RaycastParams.new()
    params.FilterDescendantsInstances={getChar()}
    params.FilterType=Enum.RaycastFilterType.Exclude
    local res=workspace:Raycast(root.Position, worldPos-root.Position, params)
    if not res then return true end
    return res.Instance.Parent and Players:GetPlayerFromCharacter(res.Instance.Parent)~=nil
end

-- Score a player for selection (lower = better)
local function scorePlayer(p, center)
    if p==LocalPlayer then return nil end
    if CFG.teamCheck and p.Team==LocalPlayer.Team then return nil end
    local ch=p.Character if not ch then return nil end
    local part=ch:FindFirstChild(CFG.aimPart) or ch:FindFirstChild("HumanoidRootPart")
    if not part then return nil end
    local hum=ch:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health<=0 then return nil end
    if not hasLOS(part.Position) then return nil end
    local sp,vis=Camera:WorldToViewportPoint(part.Position)
    if not vis then return nil end
    local screenDist=(Vector2.new(sp.X,sp.Y)-center).Magnitude
    if screenDist>CFG.fovRadius then return nil end
    local worldDist=(Camera.CFrame.Position-part.Position).Magnitude
    if CFG.targetMode=="fov"      then return screenDist
    elseif CFG.targetMode=="distance" then return worldDist
    elseif CFG.targetMode=="lowhp" then return hum and hum.Health or math.huge
    end
    return screenDist
end

-- Pick best target
local function pickTarget()
    -- Manual pin takes priority if still alive
    if manualTarget and manualTarget.Character then
        local h=manualTarget.Character:FindFirstChildOfClass("Humanoid")
        if h and h.Health>0 then lockedTarget=manualTarget return end
    end
    local best,bestScore=nil,math.huge
    local center=Vector2.new(Camera.ViewportSize.X/2, Camera.ViewportSize.Y/2)
    for _,p in ipairs(Players:GetPlayers()) do
        local s=scorePlayer(p,center)
        if s and s<bestScore then bestScore=s best=p end
    end
    lockedTarget=best
end

-- Velocity-lead prediction
local function getPred(player)
    if not player then return nil end
    local ch=player.Character if not ch then return nil end
    local part=ch:FindFirstChild(CFG.aimPart) or ch:FindFirstChild("HumanoidRootPart")
    local root=ch:FindFirstChild("HumanoidRootPart")
    if not part or not root then return nil end
    if CFG.predStrength<=0 then return part.Position end
    local dist=(Camera.CFrame.Position-part.Position).Magnitude
    local tof=dist/180  -- rough stud/s estimate
    return part.Position + root.AssemblyLinearVelocity * tof * CFG.predStrength * 10
end

-- Target picker loop — 80ms interval
conn("target_tick", RunService.Heartbeat, function()
    local now=tick()
    if now-targetTick>0.08 then targetTick=now pcall(pickTarget) end
end)

-- ══════════════════════════════════════════
--  SILENT AIM
-- ══════════════════════════════════════════
local hookInstalled=false
local silentEnabled=false

local function installHook()
    if hookInstalled or not E.can_hook then return false end
    local ok=pcall(function()
        local mt=E.grawmeta(game)
        local old=mt.__namecall
        E.setreadonly(mt,false)
        mt.__namecall=E.newcclosure(function(self,...)
            local args={...}
            local method=E.getnamecall()
            if silentEnabled and method=="FireServer" then
                local t=lockedTarget
                if t then
                    local pos=getPred(t)
                    if pos then
                        for i,v in ipairs(args) do
                            if typeof(v)=="Vector3" then args[i]=pos break end
                            if typeof(v)=="Instance" and v:IsA("BasePart") then
                                local tc=t.Character
                                args[i]=(tc and (tc:FindFirstChild(CFG.aimPart) or tc:FindFirstChild("HumanoidRootPart"))) or v
                                break
                            end
                        end
                    end
                end
            end
            return old(self,table.unpack(args))
        end)
        E.setreadonly(mt,true)
    end)
    hookInstalled=ok
    return ok
end

-- ══════════════════════════════════════════
--  AIMLOCK
-- ══════════════════════════════════════════
local function aimlockOn()
    CFG.aimlock=true
    local ok=pcall(function()
        RunService:BindToRenderStep("pvp_lock", Enum.RenderPriority.Camera.Value+1, function()
            if not CFG.aimlock then return end
            if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then return end
            local t=lockedTarget if not t then return end
            local pos=getPred(t) if not pos then return end
            Camera.CFrame=Camera.CFrame:Lerp(CFrame.new(Camera.CFrame.Position,pos), CFG.lockSmooth)
        end)
    end)
    if not ok then warn("[PvP] aimlock bind failed") end
end
local function aimlockOff()
    CFG.aimlock=false
    pcall(function() RunService:UnbindFromRenderStep("pvp_lock") end)
end

-- ══════════════════════════════════════════
--  TRIGGERBOT
--  Fires when lockedTarget is inside trigFOV
-- ══════════════════════════════════════════
local trigLast=0

-- Find most likely fire remote in equipped tool
local function findFireRemote()
    local ch=getChar() if not ch then return nil end
    local tool=ch:FindFirstChildOfClass("Tool") if not tool then return nil end
    local kws={"fire","shoot","attack","hit","damage"}
    for _,v in ipairs(tool:GetDescendants()) do
        if v:IsA("RemoteEvent") then
            local n=v.Name:lower()
            for _,kw in ipairs(kws) do if n:find(kw) then return v end end
        end
    end
    -- fallback: first RemoteEvent in tool
    for _,v in ipairs(tool:GetDescendants()) do
        if v:IsA("RemoteEvent") then return v end
    end
    return nil
end

local function targetInTrigFOV()
    local t=lockedTarget if not t or not t.Character then return false end
    local part=t.Character:FindFirstChild(CFG.aimPart) or t.Character:FindFirstChild("HumanoidRootPart")
    if not part then return false end
    local hum=t.Character:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health<=0 then return false end
    local sp,vis=Camera:WorldToViewportPoint(part.Position)
    if not vis then return false end
    local center=Vector2.new(Camera.ViewportSize.X/2, Camera.ViewportSize.Y/2)
    return (Vector2.new(sp.X,sp.Y)-center).Magnitude < CFG.trigFOV
end

conn("triggerbot", RunService.Heartbeat, function()
    if not CFG.triggerbot then return end
    local now=tick()
    if now-trigLast<CFG.trigDelay then return end
    if not targetInTrigFOV() then return end
    trigLast=now
    local t=lockedTarget
    local pos=getPred(t)
    -- Method 1: tool remote
    local remote=findFireRemote()
    if remote and pos then
        local aimPart=t and t.Character and t.Character:FindFirstChild(CFG.aimPart)
        pcall(remote.FireServer, remote, pos, aimPart)
    end
    -- Method 2: executor mouse click
    if E.mouse1click then pcall(E.mouse1click) end
end)

-- ══════════════════════════════════════════
--  HITBOX EXPANDER
-- ══════════════════════════════════════════
local origSizes={}
local hbConn=nil

local function hitboxOn()
    CFG.hitbox=true
    for _,p in ipairs(Players:GetPlayers()) do
        if p==LocalPlayer then continue end
        local ch=p.Character
        if ch then local r=ch:FindFirstChild("HumanoidRootPart") if r and not origSizes[p] then origSizes[p]=r.Size end end
    end
    hbConn=RunService.Heartbeat:Connect(function()
        if not CFG.hitbox then return end
        for _,p in ipairs(Players:GetPlayers()) do
            if p==LocalPlayer then continue end
            local ch=p.Character if not ch then continue end
            local r=ch:FindFirstChild("HumanoidRootPart") if not r then continue end
            if not origSizes[p] then origSizes[p]=r.Size end
            r.Size=Vector3.new(CFG.hitboxSize, CFG.hitboxSize, CFG.hitboxSize)
        end
    end)
end
local function hitboxOff()
    CFG.hitbox=false
    if hbConn then hbConn:Disconnect() hbConn=nil end
    for p,sz in pairs(origSizes) do
        local ch=p.Character
        if ch then local r=ch:FindFirstChild("HumanoidRootPart") if r then r.Size=sz end end
    end
    origSizes={}
end

-- restore on new players joining mid-hitbox session
Players.PlayerAdded:Connect(function(p)
    p.CharacterAdded:Connect(function(ch)
        task.wait(1)
        if CFG.hitbox then
            local r=ch:FindFirstChild("HumanoidRootPart")
            if r then origSizes[p]=r.Size end
        end
    end)
end)

-- ══════════════════════════════════════════
--  KILL AURA
-- ══════════════════════════════════════════
local kaLast=0
local kaRemotes={}
local kaRefreshT=0

local function refreshKARemotes()
    kaRemotes={}
    local kws={"damage","hit","hurt","attack","shoot","fire","strike","kill","dmg"}
    for _,v in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
        if v:IsA("RemoteEvent") then
            local n=v.Name:lower()
            for _,kw in ipairs(kws) do if n:find(kw) then table.insert(kaRemotes,v) break end end
        end
    end
end

conn("killaura", RunService.Heartbeat, function()
    if not CFG.killaura then return end
    local now=tick()
    if now-kaRefreshT>12 then kaRefreshT=now refreshKARemotes() end
    if now-kaLast<0.08 then return end kaLast=now
    local root=getRoot() if not root then return end
    for _,p in ipairs(Players:GetPlayers()) do
        if p==LocalPlayer then continue end
        if CFG.teamCheck and p.Team==LocalPlayer.Team then continue end
        local pch=p.Character if not pch then continue end
        local pr=pch:FindFirstChild("HumanoidRootPart") if not pr then continue end
        local ph=pch:FindFirstChildOfClass("Humanoid")
        if ph and ph.Health<=0 then continue end
        if (root.Position-pr.Position).Magnitude>CFG.auraRange then continue end
        local aimHead=pch:FindFirstChild("Head") or pr
        for _,v in ipairs(kaRemotes) do
            pcall(v.FireServer, v, pch, pr.Position, aimHead)
        end
    end
end)

-- ══════════════════════════════════════════
--  ANTI-AIM
-- ══════════════════════════════════════════
local aaConn=nil
local aaPhase=0

local function antiAimOn()
    CFG.antiaim=true
    aaConn=RunService.Heartbeat:Connect(function()
        if not CFG.antiaim then return end
        local root=getRoot() if not root then return end
        aaPhase=aaPhase+1
        if CFG.antiaimMode=="spin" then
            -- constant rotation — classic anti-aim
            root.CFrame=root.CFrame*CFrame.Angles(0, math.rad(CFG.antiaimSpeed), 0)
        elseif CFG.antiaimMode=="side" then
            -- alternate left/right 90 degrees — harder to predict
            local offset=(aaPhase%6<3) and 90 or -90
            local pos=root.Position
            local lookXZ=Vector3.new(Camera.CFrame.LookVector.X, 0, Camera.CFrame.LookVector.Z)
            root.CFrame=CFrame.new(pos, pos+lookXZ)*CFrame.Angles(0, math.rad(offset), 0)
        elseif CFG.antiaimMode=="jitter" then
            -- rapid random small offsets — chaotic hitbox
            root.CFrame=root.CFrame*CFrame.Angles(
                math.rad(math.random(-8,8)),
                math.rad(math.random(-28,28)),
                0
            )
        end
    end)
end
local function antiAimOff()
    CFG.antiaim=false
    if aaConn then aaConn:Disconnect() aaConn=nil end
end

-- ══════════════════════════════════════════
--  AUTO DODGE
--  Detects incoming damage (HP drop) and
--  launches a BodyVelocity dodge in a random dir
-- ══════════════════════════════════════════
local lastHP=100
local dodgeLast=0

LocalPlayer.CharacterAdded:Connect(function(char)
    local hum=char:WaitForChild("Humanoid")
    lastHP=hum.MaxHealth
    hum.HealthChanged:Connect(function(hp)
        if not CFG.autoDodge then return end
        local now=tick()
        if hp<lastHP and lastHP-hp>1 and now-dodgeLast>0.25 then
            dodgeLast=now
            local root=getRoot() if not root then return end
            local angle=math.random()*math.pi*2
            local dir=Vector3.new(math.cos(angle), 0.25, math.sin(angle)).Unit
            local bv=Instance.new("BodyVelocity")
            bv.Velocity=dir*CFG.dodgeForce
            bv.MaxForce=Vector3.new(1e5,1e5,1e5)
            bv.P=1e4
            bv.Parent=root
            Debris:AddItem(bv, 0.16)
        end
        lastHP=hp
    end)
end)

-- init for current character
task.spawn(function()
    local char=getChar()
    if char then
        local hum=char:FindFirstChildOfClass("Humanoid")
        if hum then lastHP=hum.Health end
    end
end)

-- ══════════════════════════════════════════
--  DRAWINGS
-- ══════════════════════════════════════════
-- FOV rings
local FOVRing  = newD("Circle", {Visible=false, Radius=150, Color=C.red,  Thickness=1.2, Filled=false, NumSides=80})
local TrigRing = newD("Circle", {Visible=false, Radius=30,  Color=C.gold, Thickness=1.0, Filled=false, NumSides=40})
-- Crosshair
local CHA = newD("Line",   {Visible=false, Color=C.white, Thickness=1.3})
local CHB = newD("Line",   {Visible=false, Color=C.white, Thickness=1.3})
local CHC = newD("Circle", {Visible=false, Color=C.white, Thickness=1, Filled=false, Radius=3, NumSides=24})
-- Target dot + tracer
local TDot   = newD("Circle", {Visible=false, Color=C.red, Filled=true, Radius=5, NumSides=20})
local TTrace = newD("Line",   {Visible=false, Color=C.red, Thickness=1, Transparency=0.55})
-- Off-screen arrow (3 segments: shaft + 2 wings)
local ArrS = newD("Line", {Visible=false, Color=C.gold, Thickness=2.2})
local ArrL = newD("Line", {Visible=false, Color=C.gold, Thickness=2.2})
local ArrR = newD("Line", {Visible=false, Color=C.gold, Thickness=2.2})
-- Target HUD — text labels
local HUDtop  = newD("Text", {Visible=false, Size=15, Color=C.white,  Outline=true, OutlineColor=Color3.fromRGB(0,0,0)})
local HUDsub  = newD("Text", {Visible=false, Size=12, Color=C.muted,  Outline=true, OutlineColor=Color3.fromRGB(0,0,0)})
-- HP bar (two squares: bg + fill)
local HPbg    = newD("Square", {Visible=false, Color=Color3.fromRGB(40,20,20), Filled=true, Transparency=0})
local HPfill  = newD("Square", {Visible=false, Color=C.green, Filled=true, Transparency=0})

-- Apply fonts if executor supports them
if E.Drawing and E.Drawing.Fonts then
    if HUDtop then pcall(function() HUDtop.Font = E.Drawing.Fonts.GothamBold end) end
    if HUDsub then pcall(function() HUDsub.Font  = E.Drawing.Fonts.Gotham     end) end
end

local function hideArrow()
    if ArrS then ArrS.Visible=false end
    if ArrL then ArrL.Visible=false end
    if ArrR then ArrR.Visible=false end
end

local function drawArrow(origin, dir, len)
    local tip=origin+dir*len
    if ArrS then ArrS.From=origin ArrS.To=tip ArrS.Visible=true end
    local perp=Vector2.new(-dir.Y, dir.X)
    local wl=len*0.38
    if ArrL then ArrL.From=tip ArrL.To=tip-dir*wl+perp*wl ArrL.Visible=true end
    if ArrR then ArrR.From=tip ArrR.To=tip-dir*wl-perp*wl ArrR.Visible=true end
end

local function hideHUD()
    if HUDtop  then HUDtop.Visible=false end
    if HUDsub  then HUDsub.Visible=false end
    if HPbg    then HPbg.Visible=false   end
    if HPfill  then HPfill.Visible=false end
end

conn("drawings", RunService.RenderStepped, function()
    local vp     = Camera.ViewportSize
    local center = Vector2.new(vp.X/2, vp.Y/2)

    -- FOV + trig rings
    if FOVRing  then FOVRing.Position=center  FOVRing.Radius=CFG.fovRadius  FOVRing.Visible=CFG.showFOV and (CFG.silentAim or CFG.aimlock or CFG.triggerbot) end
    if TrigRing then TrigRing.Position=center TrigRing.Radius=CFG.trigFOV  TrigRing.Visible=CFG.triggerbot end

    -- Crosshair
    local cs=CFG.showCrosshair
    if CHA then CHA.Visible=cs if cs then CHA.From=center-Vector2.new(9,0)  CHA.To=center+Vector2.new(9,0)  end end
    if CHB then CHB.Visible=cs if cs then CHB.From=center-Vector2.new(0,9)  CHB.To=center+Vector2.new(0,9)  end end
    if CHC then CHC.Visible=cs if cs then CHC.Position=center end end

    local t=lockedTarget
    if not t or not t.Character then
        if TDot   then TDot.Visible=false   end
        if TTrace then TTrace.Visible=false end
        hideArrow() hideHUD() return
    end

    local ch   = t.Character
    local root = ch:FindFirstChild("HumanoidRootPart")
    local head = ch:FindFirstChild("Head")
    local hum  = ch:FindFirstChildOfClass("Humanoid")
    if not root then if TDot then TDot.Visible=false end hideArrow() hideHUD() return end

    local hp      = hum and math.clamp(hum.Health/hum.MaxHealth,0,1) or 1
    local hpCol   = C.green:Lerp(Color3.fromRGB(220,70,70), 1-hp)
    local dist    = math.floor((Camera.CFrame.Position-root.Position).Magnitude)
    local aimPos  = head and head.Position or root.Position
    local sp, vis = Camera:WorldToViewportPoint(aimPos)
    local spos    = Vector2.new(sp.X, sp.Y)

    if vis then
        -- on-screen: dot + tracer
        if TDot then TDot.Position=spos TDot.Color=hpCol TDot.Visible=true end
        if TTrace then TTrace.From=center TTrace.To=spos TTrace.Color=hpCol TTrace.Visible=true end
        hideArrow()
    else
        -- off-screen: arrow pointing at target from screen edge
        if TDot   then TDot.Visible=false   end
        if TTrace then TTrace.Visible=false end
        if CFG.showArrow then
            local dir=(spos-center)
            if dir.Magnitude>0 then
                local u=dir.Unit
                local mx=vp.X/2-50 local my=vp.Y/2-50
                local scale=math.min(math.abs(mx/(u.X==0 and 0.001 or u.X)), math.abs(my/(u.Y==0 and 0.001 or u.Y)))
                drawArrow(center+u*scale, u, 22)
            end
        else hideArrow() end
    end

    -- Target HUD — fixed top-center
    if CFG.showHUD then
        local hx=vp.X/2 local hy=52
        local hpStr=hum and string.format("%.0f / %.0f",hum.Health,hum.MaxHealth) or "?"
        if HUDtop then
            HUDtop.Text="⬛  "..t.Name.."  —  "..dist.."m"
            HUDtop.Position=Vector2.new(hx-80, hy)
            HUDtop.Color=C.white HUDtop.Visible=true
        end
        if HUDsub then
            HUDsub.Text="HP  "..hpStr
            HUDsub.Position=Vector2.new(hx-80, hy+18)
            HUDsub.Color=hpCol HUDsub.Visible=true
        end
        -- HP bar
        local bw=160 local bh=5
        local bx=hx-bw/2 local by=hy+32
        if HPbg   then HPbg.Position=Vector2.new(bx,by)         HPbg.Size=Vector2.new(bw,bh)      HPbg.Visible=true end
        if HPfill then HPfill.Position=Vector2.new(bx,by)       HPfill.Size=Vector2.new(bw*hp,bh) HPfill.Color=hpCol HPfill.Visible=true end
    else hideHUD() end
end)

-- ══════════════════════════════════════════
--  GUI
-- ══════════════════════════════════════════
if CoreGui:FindFirstChild("PvPSuite") then
    local old=CoreGui:FindFirstChild("PvPSuite")
    old:Destroy()
end

local SG=Instance.new("ScreenGui")
SG.Name="PvPSuite" SG.ResetOnSpawn=false
SG.IgnoreGuiInset=true SG.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
SG.Parent=CoreGui

-- ═══ MAIN WINDOW ═══
local Win=Instance.new("Frame")
Win.Name="Win" Win.Size=UDim2.new(0,230,0,440)
Win.Position=UDim2.new(0,24,0,100) Win.BackgroundColor3=C.bg
Win.BorderSizePixel=0 Win.ClipsDescendants=true Win.Parent=SG
Instance.new("UICorner",Win).CornerRadius=UDim.new(0,13)
local WinStroke=Instance.new("UIStroke",Win) WinStroke.Color=C.redDim WinStroke.Thickness=1.2

-- Title bar
local TBar=Instance.new("Frame")
TBar.Size=UDim2.new(1,0,0,36) TBar.BackgroundColor3=C.bgMid
TBar.BorderSizePixel=0 TBar.Parent=Win
Instance.new("UICorner",TBar).CornerRadius=UDim.new(0,13)
local TFix=Instance.new("Frame") TFix.Size=UDim2.new(1,0,0.5,0) TFix.Position=UDim2.new(0,0,0.5,0) TFix.BackgroundColor3=C.bgMid TFix.BorderSizePixel=0 TFix.Parent=TBar
Instance.new("Frame",TBar).Size=UDim2.new(1,0,0,1) do local l=TBar:FindFirstChildOfClass("Frame") if l then l.Position=UDim2.new(0,0,1,-1) l.BackgroundColor3=C.redDim l.BorderSizePixel=0 end end

-- Traffic dots
for i,col in ipairs({Color3.fromRGB(240,80,80),Color3.fromRGB(240,200,70),Color3.fromRGB(80,210,120)}) do
    local d=Instance.new("Frame") d.Size=UDim2.new(0,7,0,7) d.Position=UDim2.new(0,8+(i-1)*13,0.5,-3.5) d.BackgroundColor3=col d.BorderSizePixel=0 d.Parent=TBar
    Instance.new("UICorner",d).CornerRadius=UDim.new(1,0)
end

local TTitle=Instance.new("TextLabel")
TTitle.Text="pvp suite  v1" TTitle.Size=UDim2.new(1,-70,1,0) TTitle.Position=UDim2.new(0,50,0,0)
TTitle.BackgroundTransparency=1 TTitle.TextColor3=C.text TTitle.Font=Enum.Font.GothamBold
TTitle.TextScaled=true TTitle.TextXAlignment=Enum.TextXAlignment.Left TTitle.Parent=TBar

local MinBtn=Instance.new("TextButton")
MinBtn.Text="—" MinBtn.Size=UDim2.new(0,24,0,20) MinBtn.Position=UDim2.new(1,-28,0.5,-10)
MinBtn.BackgroundColor3=C.bgLight MinBtn.TextColor3=C.muted MinBtn.Font=Enum.Font.GothamBold
MinBtn.TextScaled=true MinBtn.BorderSizePixel=0 MinBtn.Parent=TBar
Instance.new("UICorner",MinBtn).CornerRadius=UDim.new(0,5)

-- Drag
local drag,dstart,dpos=false
TBar.InputBegan:Connect(function(i)
    if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
        drag=true dstart=i.Position dpos=Win.Position
    end
end)
UserInputService.InputChanged:Connect(function(i)
    if drag then local d=i.Position-dstart Win.Position=UDim2.new(dpos.X.Scale,dpos.X.Offset+d.X,dpos.Y.Scale,dpos.Y.Offset+d.Y) end
end)
UserInputService.InputEnded:Connect(function(i)
    if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then drag=false end
end)

-- Minimise
local minimised=false
local ContentHolder
MinBtn.MouseButton1Click:Connect(function()
    minimised=not minimised
    if ContentHolder then ContentHolder.Visible=not minimised end
    Win.Size=minimised and UDim2.new(0,230,0,36) or UDim2.new(0,230,0,440)
    MinBtn.Text=minimised and "+" or "—"
end)

-- Tab nav
local tabNames={"AIM","BODY","VIS","TARGET"}
local Pages={} local TabBtns={}

local NavBar=Instance.new("Frame")
NavBar.Size=UDim2.new(1,0,0,28) NavBar.Position=UDim2.new(0,0,0,36)
NavBar.BackgroundColor3=C.bgMid NavBar.BorderSizePixel=0 NavBar.Parent=Win
local NL=Instance.new("UIListLayout",NavBar) NL.FillDirection=Enum.FillDirection.Horizontal NL.HorizontalAlignment=Enum.HorizontalAlignment.Center NL.VerticalAlignment=Enum.VerticalAlignment.Center NL.Padding=UDim.new(0,3)

-- Status strip (target name)
local StatusStrip=Instance.new("Frame")
StatusStrip.Size=UDim2.new(1,0,0,22) StatusStrip.Position=UDim2.new(0,0,1,-22)
StatusStrip.BackgroundColor3=C.bgMid StatusStrip.BorderSizePixel=0 StatusStrip.Parent=Win
local StatusLbl=Instance.new("TextLabel")
StatusLbl.Text="no target" StatusLbl.Size=UDim2.new(1,0,1,0)
StatusLbl.BackgroundTransparency=1 StatusLbl.TextColor3=C.muted
StatusLbl.Font=Enum.Font.Gotham StatusLbl.TextScaled=true StatusLbl.Parent=StatusStrip

-- Live status update
conn("status_lbl", RunService.Heartbeat, function()
    local t=lockedTarget
    if t then
        local ch=t.Character
        local hum=ch and ch:FindFirstChildOfClass("Humanoid")
        local hp=hum and string.format("%.0f HP",hum.Health) or "?"
        StatusLbl.Text="🎯  "..t.Name.."  —  "..hp
        StatusLbl.TextColor3=C.red
    else
        StatusLbl.Text="no target"
        StatusLbl.TextColor3=C.muted
    end
end)

-- Content
ContentHolder=Instance.new("Frame")
ContentHolder.Size=UDim2.new(1,0,1,-86) ContentHolder.Position=UDim2.new(0,0,0,64)
ContentHolder.BackgroundTransparency=1 ContentHolder.ClipsDescendants=true ContentHolder.Parent=Win

local function makePage(name)
    local sf=Instance.new("ScrollingFrame")
    sf.Name=name sf.Size=UDim2.new(1,0,1,0) sf.BackgroundTransparency=1
    sf.ScrollBarThickness=2 sf.ScrollBarImageColor3=C.redDim
    sf.CanvasSize=UDim2.new(0,0,0,0) sf.AutomaticCanvasSize=Enum.AutomaticSize.Y
    sf.Visible=false sf.Parent=ContentHolder
    local l=Instance.new("UIListLayout",sf) l.Padding=UDim.new(0,5) l.SortOrder=Enum.SortOrder.LayoutOrder l.HorizontalAlignment=Enum.HorizontalAlignment.Center
    local p=Instance.new("UIPadding",sf) p.PaddingTop=UDim.new(0,7) p.PaddingBottom=UDim.new(0,7)
    return sf
end
for _,n in ipairs(tabNames) do Pages[n]=makePage(n) end

local function switchTab(name)
    for n,p in pairs(Pages) do p.Visible=(n==name) end
    for n,b in pairs(TabBtns) do
        b.BackgroundColor3=n==name and C.bgLight or Color3.fromRGB(0,0,0)
        b.BackgroundTransparency=n==name and 0 or 1
        b.TextColor3=n==name and C.red or C.muted
    end
end
for _,n in ipairs(tabNames) do
    local b=Instance.new("TextButton")
    b.Text=n b.Size=UDim2.new(0,52,0,22)
    b.BackgroundTransparency=1 b.TextColor3=C.muted
    b.Font=Enum.Font.GothamBold b.TextScaled=true b.BorderSizePixel=0 b.Parent=NavBar
    Instance.new("UICorner",b).CornerRadius=UDim.new(0,5)
    TabBtns[n]=b b.MouseButton1Click:Connect(function() switchTab(n) end)
end
switchTab("AIM")

-- ══════════════════════════════════════════
--  WIDGET FACTORIES
-- ══════════════════════════════════════════
local activeCount=0
local function makeToggle(page, label, order, onFn, offFn)
    local active=false
    local btn=Instance.new("TextButton")
    btn.Text=label btn.Size=UDim2.new(0,206,0,32)
    btn.BackgroundColor3=C.offBG btn.TextColor3=C.muted
    btn.Font=Enum.Font.GothamBold btn.TextScaled=true
    btn.BorderSizePixel=0 btn.LayoutOrder=order btn.Parent=Pages[page]
    Instance.new("UICorner",btn).CornerRadius=UDim.new(0,8)
    local s=Instance.new("UIStroke",btn) s.Color=Color3.fromRGB(44,40,58) s.Thickness=1

    local pill=Instance.new("Frame")
    pill.Size=UDim2.new(0,26,0,13) pill.Position=UDim2.new(1,-35,0.5,-6.5)
    pill.BackgroundColor3=C.bgLight pill.BorderSizePixel=0 pill.Parent=btn
    Instance.new("UICorner",pill).CornerRadius=UDim.new(1,0)
    local nub=Instance.new("Frame")
    nub.Size=UDim2.new(0,9,0,9) nub.Position=UDim2.new(0,2,0.5,-4.5)
    nub.BackgroundColor3=C.muted nub.BorderSizePixel=0 nub.Parent=pill
    Instance.new("UICorner",nub).CornerRadius=UDim.new(1,0)

    btn.MouseButton1Click:Connect(function()
        active=not active
        if active then
            onFn() activeCount=activeCount+1
            btn.TextColor3=C.text btn.BackgroundColor3=C.greenBG
            s.Color=C.green pill.BackgroundColor3=C.green
            nub.BackgroundColor3=C.white nub.Position=UDim2.new(1,-11,0.5,-4.5)
        else
            offFn() activeCount=math.max(0,activeCount-1)
            btn.TextColor3=C.muted btn.BackgroundColor3=C.offBG
            s.Color=Color3.fromRGB(44,40,58) pill.BackgroundColor3=C.bgLight
            nub.BackgroundColor3=C.muted nub.Position=UDim2.new(0,2,0.5,-4.5)
        end
        WinStroke.Color=activeCount>0 and C.red or C.redDim
    end)
    return btn, function(state) if state~=active then btn.MouseButton1Click:Fire() end end
end

local function makeSep(page, text, order)
    local lbl=Instance.new("TextLabel")
    lbl.Text=text lbl.Size=UDim2.new(0,206,0,16) lbl.BackgroundTransparency=1
    lbl.TextColor3=C.redDim lbl.Font=Enum.Font.GothamBold lbl.TextScaled=true
    lbl.TextXAlignment=Enum.TextXAlignment.Left lbl.LayoutOrder=order lbl.Parent=Pages[page]
    local line=Instance.new("Frame")
    line.Size=UDim2.new(0,206,0,1) line.BackgroundColor3=C.bgLight
    line.BorderSizePixel=0 line.LayoutOrder=order+1 line.Parent=Pages[page]
end

local function makeSlider(page, label, order, min, max, default, onChange)
    local h=Instance.new("Frame")
    h.Size=UDim2.new(0,206,0,48) h.BackgroundColor3=C.bgMid
    h.BorderSizePixel=0 h.LayoutOrder=order h.Parent=Pages[page]
    Instance.new("UICorner",h).CornerRadius=UDim.new(0,8)
    local lbl=Instance.new("TextLabel")
    lbl.Text=label..":  "..default lbl.Size=UDim2.new(1,-8,0,20) lbl.Position=UDim2.new(0,8,0,0)
    lbl.BackgroundTransparency=1 lbl.TextColor3=C.text lbl.Font=Enum.Font.Gotham lbl.TextScaled=true
    lbl.TextXAlignment=Enum.TextXAlignment.Left lbl.Parent=h
    local track=Instance.new("Frame")
    track.Size=UDim2.new(1,-16,0,5) track.Position=UDim2.new(0,8,0,30)
    track.BackgroundColor3=C.bgLight track.BorderSizePixel=0 track.Parent=h
    Instance.new("UICorner",track).CornerRadius=UDim.new(1,0)
    local fill=Instance.new("Frame")
    fill.Size=UDim2.new((default-min)/(max-min),0,1,0) fill.BackgroundColor3=C.red fill.BorderSizePixel=0 fill.Parent=track
    Instance.new("UICorner",fill).CornerRadius=UDim.new(1,0)
    local thumb=Instance.new("TextButton")
    thumb.Size=UDim2.new(0,13,0,13) thumb.AnchorPoint=Vector2.new(0.5,0.5)
    thumb.Position=UDim2.new((default-min)/(max-min),0,0.5,0)
    thumb.BackgroundColor3=C.white thumb.Text="" thumb.BorderSizePixel=0 thumb.Parent=track
    Instance.new("UICorner",thumb).CornerRadius=UDim.new(1,0)
    local sliding=false
    thumb.InputBegan:Connect(function(i) if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then sliding=true end end)
    UserInputService.InputEnded:Connect(function(i) if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then sliding=false end end)
    UserInputService.InputChanged:Connect(function(i)
        if not sliding then return end
        local rel=math.clamp((i.Position.X-track.AbsolutePosition.X)/track.AbsoluteSize.X,0,1)
        local val=math.floor(min+(max-min)*rel)
        fill.Size=UDim2.new(rel,0,1,0) thumb.Position=UDim2.new(rel,0,0.5,0)
        lbl.Text=label..":  "..val onChange(val)
    end)
end

local function makeDropdown(page, label, order, options, default, onChange)
    local open=false local chosen=default
    local h=Instance.new("Frame")
    h.Name="DD" h.Size=UDim2.new(0,206,0,32) h.BackgroundColor3=C.bgMid
    h.BorderSizePixel=0 h.LayoutOrder=order h.ClipsDescendants=false h.Parent=Pages[page]
    Instance.new("UICorner",h).CornerRadius=UDim.new(0,8)
    local btn=Instance.new("TextButton")
    btn.Text=label..":  "..chosen.."  v" btn.Size=UDim2.new(1,0,1,0) btn.BackgroundTransparency=1
    btn.TextColor3=C.text btn.Font=Enum.Font.GothamBold btn.TextScaled=true btn.Parent=h
    local df=Instance.new("Frame")
    df.Size=UDim2.new(1,0,0,#options*28+4) df.Position=UDim2.new(0,0,1,2)
    df.BackgroundColor3=C.bgMid df.BorderSizePixel=0 df.Visible=false df.ZIndex=20 df.Parent=h
    Instance.new("UICorner",df).CornerRadius=UDim.new(0,8)
    local ds=Instance.new("UIStroke",df) ds.Color=C.redDim ds.Thickness=1
    local dl=Instance.new("UIListLayout",df) dl.Padding=UDim.new(0,2)
    Instance.new("UIPadding",df).PaddingTop=UDim.new(0,2)
    for _,opt in ipairs(options) do
        local ob=Instance.new("TextButton")
        ob.Text=opt ob.Size=UDim2.new(1,-4,0,24) ob.BackgroundColor3=C.bgLight
        ob.TextColor3=C.text ob.Font=Enum.Font.Gotham ob.TextScaled=true
        ob.BorderSizePixel=0 ob.ZIndex=21 ob.Parent=df
        Instance.new("UICorner",ob).CornerRadius=UDim.new(0,5)
        ob.MouseButton1Click:Connect(function()
            chosen=opt btn.Text=label..":  "..opt.."  v"
            df.Visible=false open=false onChange(opt)
        end)
    end
    btn.MouseButton1Click:Connect(function() open=not open df.Visible=open end)
end

-- Player list for manual pin (TARGET tab)
local function buildTargetList()
    for _,old in ipairs(Pages["TARGET"]:GetChildren()) do
        if old.Name=="TBtn" then old:Destroy() end
    end
    local lbl=Pages["TARGET"]:FindFirstChildOfClass("TextLabel")
    if not lbl then
        lbl=Instance.new("TextLabel") lbl.Name="hdr"
        lbl.Text="click to pin target" lbl.Size=UDim2.new(0,206,0,16)
        lbl.BackgroundTransparency=1 lbl.TextColor3=C.muted
        lbl.Font=Enum.Font.Gotham lbl.TextScaled=true lbl.LayoutOrder=0 lbl.Parent=Pages["TARGET"]
    end
    for _,p in ipairs(Players:GetPlayers()) do
        if p~=LocalPlayer then
            local b=Instance.new("TextButton")
            b.Name="TBtn" b.LayoutOrder=1
            b.Size=UDim2.new(0,206,0,30) b.BackgroundColor3=C.bgMid
            b.TextColor3=C.text b.Font=Enum.Font.Gotham b.TextScaled=true
            b.BorderSizePixel=0 b.Parent=Pages["TARGET"]
            Instance.new("UICorner",b).CornerRadius=UDim.new(0,8)
            local function refresh()
                local ch=p.Character
                local hum=ch and ch:FindFirstChildOfClass("Humanoid")
                local hp=hum and string.format("%.0f",hum.Health) or "?"
                local pinned=manualTarget==p
                b.Text=(pinned and "📌 " or "   ")..p.Name.."  "..hp.."HP"
                b.TextColor3=pinned and C.gold or C.text
                b.BackgroundColor3=pinned and Color3.fromRGB(28,24,10) or C.bgMid
            end
            refresh()
            b.MouseButton1Click:Connect(function()
                if manualTarget==p then manualTarget=nil else manualTarget=p end
                refresh()
                for _,other in ipairs(Pages["TARGET"]:GetChildren()) do
                    if other.Name=="TBtn" and other~=b then
                        other.TextColor3=C.text
                        other.BackgroundColor3=C.bgMid
                        other.Text="   "..other.Text:gsub("^📌 ",""):gsub("^   ","")
                    end
                end
            end)
            RunService.Heartbeat:Connect(refresh)
        end
    end
end
buildTargetList()
Players.PlayerAdded:Connect(buildTargetList)
Players.PlayerRemoving:Connect(function() task.wait(0.1) buildTargetList() end)

-- ══════════════════════════════════════════
--  WIRE PAGES
-- ══════════════════════════════════════════

-- AIM tab
makeSep("AIM","aim",1)
makeToggle("AIM","Silent Aim",3,
    function() silentEnabled=true installHook() CFG.silentAim=true end,
    function() silentEnabled=false CFG.silentAim=false end)
makeToggle("AIM","Aimlock  [hold RMB]",4,aimlockOn,aimlockOff)
makeToggle("AIM","Triggerbot",5,
    function() CFG.triggerbot=true end,
    function() CFG.triggerbot=false end)
makeSep("AIM","settings",7)
makeSlider("AIM","FOV",8,20,400,150,function(v) CFG.fovRadius=v end)
makeSlider("AIM","Prediction",9,0,50,14,function(v) CFG.predStrength=v/100 end)
makeSlider("AIM","Lock Smooth",10,2,100,22,function(v) CFG.lockSmooth=v/100 end)
makeSlider("AIM","Trigger FOV",11,5,120,30,function(v) CFG.trigFOV=v end)
makeSlider("AIM","Trigger Delay",12,1,30,8,function(v) CFG.trigDelay=v/100 end)
makeSep("AIM","filters",14)
makeDropdown("AIM","Target Mode",15,{"fov","distance","lowhp"},"fov",function(v) CFG.targetMode=v end)
makeDropdown("AIM","Aim Part",16,{"Head","Torso","HumanoidRootPart"},"Head",function(v) CFG.aimPart=v end)
makeToggle("AIM","Wall Check",17,function() CFG.wallCheck=true end,function() CFG.wallCheck=false end)
makeToggle("AIM","Team Check",18,function() CFG.teamCheck=true end,function() CFG.teamCheck=false end)

-- BODY tab
makeSep("BODY","combat",1)
makeToggle("BODY","Hitbox Expander",3,hitboxOn,hitboxOff)
makeSlider("BODY","Hitbox Size",4,2,40,10,function(v) CFG.hitboxSize=v end)
makeToggle("BODY","Kill Aura",5,
    function() CFG.killaura=true refreshKARemotes() kaRefreshT=tick() end,
    function() CFG.killaura=false end)
makeSlider("BODY","Aura Range",6,5,80,15,function(v) CFG.auraRange=v end)
makeSep("BODY","defensive",8)
makeToggle("BODY","Anti-Aim",9,antiAimOn,antiAimOff)
makeDropdown("BODY","Anti-Aim Mode",10,{"spin","side","jitter"},"spin",function(v) CFG.antiaimMode=v end)
makeSlider("BODY","Anti-Aim Speed",11,5,60,22,function(v) CFG.antiaimSpeed=v end)
makeToggle("BODY","Auto Dodge",12,
    function() CFG.autoDodge=true end,
    function() CFG.autoDodge=false end)
makeSlider("BODY","Dodge Force",13,20,120,55,function(v) CFG.dodgeForce=v end)

-- VIS tab
makeSep("VIS","visuals",1)
makeToggle("VIS","FOV Circle",3,function() CFG.showFOV=true end,function() CFG.showFOV=false if FOVRing then FOVRing.Visible=false end end)
makeToggle("VIS","Crosshair",4,function() CFG.showCrosshair=true end,
    function()
        CFG.showCrosshair=false
        if CHA then CHA.Visible=false end if CHB then CHB.Visible=false end if CHC then CHC.Visible=false end
    end)
makeToggle("VIS","Off-screen Arrow",5,function() CFG.showArrow=true end,function() CFG.showArrow=false hideArrow() end)
makeToggle("VIS","Target HUD",6,function() CFG.showHUD=true end,function() CFG.showHUD=false hideHUD() end)

-- ══════════════════════════════════════════
--  HOTKEYS + INIT
-- ══════════════════════════════════════════
-- Right Alt: toggle GUI
UserInputService.InputBegan:Connect(function(input,gpe)
    if gpe then return end
    if input.KeyCode==Enum.KeyCode.RightAlt then
        Win.Visible=not Win.Visible
    end
    -- Delete key: clear manual pin
    if input.KeyCode==Enum.KeyCode.Delete then
        manualTarget=nil buildTargetList()
    end
end)

-- Init silent aim hook early
if E.can_hook then
    task.spawn(installHook)
end

-- Init kill aura remotes
task.spawn(function()
    task.wait(2)
    refreshKARemotes()
    kaRefreshT=tick()
end)

print(string.format(
    "[PvP Suite v1] live | hook:%s | draw:%s | mouse1:%s | RAlt=toggle | Del=clear pin",
    tostring(hookInstalled), tostring(E.Drawing~=nil), tostring(E.mouse1click~=nil)
))
