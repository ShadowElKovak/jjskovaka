local ENV = (getgenv and getgenv()) or _G
if ENV.KovakJJS then pcall(ENV.KovakJJS.unload) end

local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local Workspace = workspace
local LP = Players.LocalPlayer

local BUILD = {
    -- Activated: seu script de Black Flash. Effects/"CurseBuild" e o argumento (Moveset["Divergent Fist"]):
    -- observados no script SedseHub que você mandou. Versão do jogo: desconhecida.
    divergentFist = {"Knit", "Knit", "Services", "DivergentFistService", "RE"},
    move = "Divergent Fist",
    signal = "CurseBuild",
}

local CFG = {
    BF = false, Speed = false, Fly = false, Logger = false,
    Links = 4, CurseDelay = 0.035, Burst = 4, WarpTime = 0.20, LinkGap = 0.50, AutoNext = true,
    Behind = 6.5, Range = 30, Warp = true, NPC = true, StopOnMiss = true,
    SpeedValue = 40, SpeedMode = "WalkSpeed", FlySpeed = 60,
    -- IDs de animação de voo vistos no SedseHub; não testados.
    FlyAnimMove = "107554693613496", FlyAnimIdle = "104566923474227",
}
local LIMITS = {
    Links = {1, 4, 1}, CurseDelay = {0, 0.3, 0.005}, Burst = {1, 4, 1}, WarpTime = {0.05, 0.6, 0.01},
    LinkGap = {0.1, 2, 0.01},
    Behind = {2, 12, 0.5}, Range = {8, 100, 1}, SpeedValue = {16, 200, 1}, FlySpeed = {10, 250, 1},
}
local SAVED = {"Links", "CurseDelay", "Burst", "WarpTime", "LinkGap", "AutoNext", "Behind", "Range", "Warp",
    "NPC", "StopOnMiss", "SpeedValue", "SpeedMode", "FlySpeed", "FlyAnimMove", "FlyAnimIdle"}
local FILE = "KovakJJS_config.json"

pcall(function()
    if not (isfile and isfile(FILE)) then return end
    local data = HttpService:JSONDecode(readfile(FILE))
    for _, key in ipairs(SAVED) do
        local v = data[key]
        if type(v) == type(CFG[key]) then
            local lim = LIMITS[key]
            CFG[key] = lim and math.clamp(v, lim[1], lim[2]) or v
        end
    end
end)

local function save()
    pcall(function()
        local data = {}
        for _, key in ipairs(SAVED) do data[key] = CFG[key] end
        writefile(FILE, HttpService:JSONEncode(data))
    end)
end

local function loadUI()
    local base = shared.KovakBaseUrl or "https://raw.githubusercontent.com/ShadowElKovak/kovak-hub/main/"
    local previous = shared.Kovak
    local host = {mods = {}, CFG = {}}
    shared.Kovak = host
    local ok, err = pcall(function()
        for _, name in ipairs({"icons", "kui"}) do
            assert(loadstring(game:HttpGet(base .. name .. ".lua"), "@" .. name))()
        end
    end)
    shared.Kovak = previous
    assert(ok and host.mods.kui, "Kovak JJS: kui não carregou: " .. tostring(err))
    return host.mods.kui
end

local UI = loadUI()
local conns = {}
local function connect(signal, fn)
    local c = signal:Connect(fn)
    conns[#conns + 1] = c
    return c
end
local function notify(title, text)
    UI:Notify({Title = title, Content = text, Duration = 4})
end

local function parts()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Health > 0 then return char, hum, root end
end

local function flat(v, fallback)
    local f = Vector3.new(v.X, 0, v.Z)
    if f.Magnitude < 0.05 then return fallback end
    return f.Unit
end

local humanoids = {}
local function remember(o) if o:IsA("Humanoid") then humanoids[o] = true end end
for _, o in ipairs(Workspace:GetDescendants()) do remember(o) end
connect(Workspace.DescendantAdded, remember)
connect(Workspace.DescendantRemoving, function(o) humanoids[o] = nil end)

local function findTarget(origin, myChar)
    local best, bestDist = nil, CFG.Range
    for hum in pairs(humanoids) do
        local model = hum.Parent
        if model and model ~= myChar and hum.Health > 0 and (CFG.NPC or Players:GetPlayerFromCharacter(model)) then
            local root = model:FindFirstChild("HumanoidRootPart")
            if root then
                local dist = (root.Position - origin).Magnitude
                if dist < bestDist then best, bestDist = {hum = hum, root = root}, dist end
            end
        end
    end
    return best
end

local function targetValid(t)
    local _, _, root = parts()
    return root and t and t.root.Parent and t.hum.Parent and t.hum.Health > 0
        and (t.root.Position - root.Position).Magnitude <= CFG.Range
end

local dashConn, dashRestore
local function stopDash()
    if dashConn then dashConn:Disconnect() dashConn = nil end
    if dashRestore then dashRestore() dashRestore = nil end
end

local function dashBehind(t, duration)
    stopDash()
    local _, hum, root = parts()
    if not root or not t.root.Parent then return end
    local look = flat(t.root.CFrame.LookVector, Vector3.new(0, 0, -1))
    local rel = flat(root.Position - t.root.Position, -look)
    local facing = rel:Dot(look)
    if facing < -0.5 then return end
    local offset = facing <= 0.5 and CFG.Behind * 0.5 or CFG.Behind
    local side = (root.Position - t.root.Position):Dot(t.root.CFrame.RightVector) >= 0 and 1 or -1
    local start, t0, auto = root.Position, os.clock(), hum.AutoRotate
    hum.AutoRotate = false
    dashRestore = function() if hum.Parent then hum.AutoRotate = auto end end
    dashConn = RS.Heartbeat:Connect(function()
        if not t.root.Parent or not root.Parent or hum.Health <= 0 then stopDash() return end
        local a = math.clamp((os.clock() - t0) / duration, 0, 1)
        local e = 1 - (1 - a) ^ 3
        local cf = t.root.CFrame
        local goal = cf.Position - flat(cf.LookVector, look) * offset
        local right = flat(cf.RightVector, Vector3.new(1, 0, 0))
        local pos = start:Lerp(goal, e) + right * (math.sin(e * math.pi) * offset * side)
        local aim = Vector3.new(cf.Position.X, pos.Y, cf.Position.Z)
        if (aim - pos).Magnitude > 0.05 then root.CFrame = CFrame.lookAt(pos, aim) end
        root.AssemblyLinearVelocity = Vector3.zero
        if a >= 1 then stopDash() end
    end)
end

local activated
local chainId, links, signalSeq = 0, 0, 0
local lastActivate, lastSignal = os.clock(), 0
local target

local function hold(id, seconds)
    local untilT = os.clock() + seconds
    while os.clock() < untilT do
        if id ~= chainId then return false end
        RS.Heartbeat:Wait()
    end
    return id == chainId
end

local function moveObject()
    local char = parts()
    local moveset = char and char:FindFirstChild("Moveset")
    return moveset and moveset:FindFirstChild(BUILD.move)
end

-- Chamada com ponto (não ":"), então não passa pelo hook de __namecall.
local function press()
    local move = moveObject()
    if not activated or not activated.Parent or not move then return false end
    return (pcall(activated.FireServer, activated, move))
end

local function acquire()
    local _, _, root = parts()
    target = root and findTarget(root.Position, LP.Character) or nil
end

local function warp()
    if CFG.Warp and targetValid(target) then dashBehind(target, CFG.WarpTime) end
end

local function onSignal()
    signalSeq = signalSeq + 1
    local seq, id = signalSeq, chainId
    if os.clock() - lastSignal > 2 then links = 0 end
    lastSignal = os.clock()
    if not targetValid(target) then acquire() end
    if not hold(id, CFG.CurseDelay) then return end
    local healthBefore = targetValid(target) and target.hum.Health
    for i = 1, CFG.Burst do
        if not press() then return end
        if i < CFG.Burst and not hold(id, 0.015) then return end
    end
    links = links + 1
    if not CFG.AutoNext or links >= CFG.Links or not healthBefore then return end
    if not hold(id, CFG.LinkGap) or seq ~= signalSeq or not targetValid(target) then return end
    if CFG.StopOnMiss and target.hum.Health >= healthBefore then return end
    warp()
    press()
end

-- Toque manual do 3 (visto pelo hook): começa uma chain nova.
ENV.KovakJJSHandler = function(self)
    if self ~= activated then return end
    lastActivate = os.clock()
    if not CFG.BF or os.clock() - lastSignal < 0.6 then return end
    task.defer(function()
        links = 0
        acquire()
        warp()
    end)
end

local function onEffect(kind, who, ...)
    if CFG.Logger then
        print(string.format("[KovakJJS] +%.3fs effect %s %s", os.clock() - lastActivate, tostring(kind), tostring(who)))
    end
    if not CFG.BF or kind ~= BUILD.signal or who ~= LP.Character then return end
    task.spawn(function()
        local ok, err = pcall(onSignal)
        if not ok then warn("[KovakJJS] chain: " .. tostring(err)) end
    end)
end

local function installHook()
    if ENV.KovakJJSHooked then return true end
    if not (hookmetamethod and getnamecallmethod) then return false end
    local old
    old = hookmetamethod(game, "__namecall", function(self, ...)
        local handler = ENV.KovakJJSHandler
        if handler and getnamecallmethod() == "FireServer" then pcall(handler, self, ...) end
        return old(self, ...)
    end)
    ENV.KovakJJSHooked = true
    return true
end

local speedConn, speedHum, speedBase
local function setSpeed(on)
    if speedConn then speedConn:Disconnect() speedConn = nil end
    if speedHum and speedHum.Parent and speedBase then speedHum.WalkSpeed = speedBase end
    speedHum, speedBase = nil, nil
    CFG.Speed = on
    if not on then return end
    speedConn = RS.Heartbeat:Connect(function(dt)
        local _, hum, root = parts()
        if not hum or CFG.Fly then return end
        if hum ~= speedHum then speedHum, speedBase = hum, hum.WalkSpeed end
        if CFG.SpeedMode == "WalkSpeed" then
            hum.WalkSpeed = CFG.SpeedValue
        elseif hum.MoveDirection.Magnitude > 0 then
            root.CFrame = root.CFrame + hum.MoveDirection * math.max(CFG.SpeedValue - hum.WalkSpeed, 0) * dt
        end
    end)
end

local fly = {}
local flyToggle

local function clearFly()
    local f = fly
    fly = {}
    CFG.Fly = false
    if f.conn then f.conn:Disconnect() end
    for _, o in ipairs(f.objects or {}) do o:Destroy() end
    if f.moveTrack then f.moveTrack:Stop(0.2) end
    if f.idleTrack then f.idleTrack:Stop(0.2) end
    if f.hum and f.hum.Parent then f.hum.AutoRotate = f.autoRotate end
    if f.camera and f.fov then f.camera.FieldOfView = f.fov end
end
local function stopFly()
    clearFly()
    if flyToggle then flyToggle:Set(false, true) end
end

local function touchPad(state)
    local gui = Instance.new("ScreenGui")
    gui.Name = "KovakFlyPad"
    gui.ResetOnSpawn = false
    local ok = pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
    if not ok then gui.Parent = LP:WaitForChild("PlayerGui") end
    local function button(text, y, key)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(54, 54)
        b.Position = UDim2.new(1, -70, 0.5, y)
        b.Text, b.TextSize, b.Font = text, 22, Enum.Font.GothamBlack
        b.BackgroundColor3 = Color3.fromRGB(225, 29, 72)
        b.TextColor3 = Color3.new(1, 1, 1)
        b.Parent = gui
        Instance.new("UICorner", b).CornerRadius = UDim.new(1, 0)
        b.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch then state[key] = true end
        end)
        b.InputEnded:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch then state[key] = false end
        end)
    end
    button("▲", -64, "up")
    button("▼", 4, "down")
    return gui
end

local function startFly()
    clearFly()
    local _, hum, root = parts()
    if not root then return false end
    local camera = Workspace.CurrentCamera

    local att = Instance.new("Attachment")
    att.Parent = root
    local velocity = Instance.new("LinearVelocity")
    velocity.Attachment0 = att
    velocity.MaxForce = math.huge
    velocity.RelativeTo = Enum.ActuatorRelativeTo.World
    velocity.VectorVelocity = Vector3.zero
    velocity.Parent = root
    local align = Instance.new("AlignOrientation")
    align.Mode = Enum.OrientationAlignmentMode.OneAttachment
    align.Attachment0 = att
    align.MaxTorque = math.huge
    align.Responsiveness = 25
    align.CFrame = root.CFrame.Rotation
    align.Parent = root

    local f = {hum = hum, autoRotate = hum.AutoRotate, camera = camera, fov = camera.FieldOfView,
        objects = {velocity, align, att}}
    fly = f
    CFG.Fly = true
    hum.AutoRotate = false
    if UIS.TouchEnabled then f.objects[#f.objects + 1] = touchPad(f) end

    local animator = hum:FindFirstChildOfClass("Animator")
    local function loadTrack(value)
        local assetId = tostring(value):match("%d+")
        if not assetId or not animator then return end
        local animation = Instance.new("Animation")
        animation.AnimationId = "rbxassetid://" .. assetId
        local ok, track = pcall(animator.LoadAnimation, animator, animation)
        if not ok then return end
        track.Priority = Enum.AnimationPriority.Action4
        track.Looped = true
        return track
    end
    f.moveTrack, f.idleTrack = loadTrack(CFG.FlyAnimMove), loadTrack(CFG.FlyAnimIdle)

    f.conn = RS.RenderStepped:Connect(function(dt)
        if not root.Parent or hum.Health <= 0 then stopFly() return end
        local look, right = camera.CFrame.LookVector, camera.CFrame.RightVector
        local flatLook = flat(look, Vector3.new(0, 0, -1))
        local forward = hum.MoveDirection:Dot(flatLook)
        local strafe = hum.MoveDirection:Dot(flat(right, Vector3.new(1, 0, 0)))
        local up, down = f.up and 1 or 0, f.down and 1 or 0
        if not UIS:GetFocusedTextBox() then
            if UIS:IsKeyDown(Enum.KeyCode.Space) then up = 1 end
            if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then down = 1 end
        end
        local dir = look * forward + right * strafe + Vector3.new(0, up - down, 0)
        if dir.Magnitude > 1 then dir = dir.Unit end
        local hover = dir.Magnitude < 0.05 and Vector3.new(0, math.sin(os.clock() * 2.5) * 1.2, 0) or Vector3.zero
        velocity.VectorVelocity = dir * CFG.FlySpeed + hover
        local moving = dir.Magnitude >= 0.05
        if moving ~= f.moving then
            f.moving = moving
            if moving then
                if f.idleTrack then f.idleTrack:Stop(0.15) end
                if f.moveTrack then
                    f.moveTrack:Play(0.15)
                    f.moveTrack:AdjustSpeed(0)
                    f.moveTrack.TimePosition = 0.5
                end
            else
                if f.moveTrack then f.moveTrack:Stop(0.15) end
                if f.idleTrack then f.idleTrack:Play(0.15) end
            end
        end
        align.CFrame = CFrame.lookAt(Vector3.zero, flatLook)
            * CFrame.Angles(-math.rad(55) * forward, 0, -math.rad(30) * strafe)
        camera.FieldOfView = camera.FieldOfView
            + (f.fov + 12 * dir.Magnitude - camera.FieldOfView) * math.min(dt * 6, 1)
    end)
    return true
end

UI:AddTheme({
    Name = "Kokusen",
    Background = Color3.fromHex("#0a0608"), Dialog = Color3.fromHex("#14090d"),
    ElementBackground = Color3.fromHex("#1b0d13"), Outline = Color3.fromHex("#ff5c6c"),
    Text = Color3.fromHex("#fff5f6"), Placeholder = Color3.fromHex("#a98a90"),
    Primary = Color3.fromHex("#e11d48"), Toggle = Color3.fromHex("#ff2d55"),
    Icon = Color3.fromHex("#ff8a94"), Accent = Color3.fromHex("#3d0f14"),
})

local Window = UI:CreateWindow({
    Title = "Kovak HUB", Subtitle = "Jujutsu Shenanigans • Kokusen", Theme = "Kokusen",
    CloseTitle = "Fechar o Kovak HUB?", CloseText = "Todas as funções serão desligadas.",
    CloseYes = "Fechar e desligar tudo", CloseNo = "Cancelar",
})

local function unload()
    CFG.BF = false
    chainId = chainId + 1
    ENV.KovakJJSHandler = nil
    setSpeed(false)
    stopFly()
    stopDash()
    for _, c in ipairs(conns) do c:Disconnect() end
    Window:Destroy()
    ENV.KovakJJS = nil
end
ENV.KovakJJS = {unload = unload}
Window:OnClose(unload)
Window:SetToggleKey(Enum.KeyCode.RightShift)

local function toggle(section, title, desc, key, fn)
    return section:Toggle({Title = title, Desc = desc, Value = CFG[key], Callback = fn or function(v)
        CFG[key] = v
        save()
    end})
end
local function slider(section, title, desc, key)
    local lim = LIMITS[key]
    section:Slider({Title = title, Desc = desc, Step = lim[3], Value = {Min = lim[1], Max = lim[2], Default = CFG[key]},
        Callback = function(v)
            CFG[key] = v
            save()
        end})
end

local bfTab = Window:Tab({Title = "Black Flash", Icon = "zap"})
local main = bfTab:Section({Title = "Auto Kokusen Chain", Opened = true})
local status = main:Paragraph({Title = "Status", Desc = "Procurando o remote..."})
local bfToggle = toggle(main, "Auto Black Flash Chain", "Aperte 3 com o Vessel; o resto é automático. (K)", "BF", function(v)
    CFG.BF = v
    if not v then chainId = chainId + 1 end
end)
toggle(main, "Puxar o próximo golpe", "Aperta o 3 sozinho até o limite da chain.", "AutoNext")
slider(main, "Golpes na chain", "O jogo para em 4.", "Links")
toggle(main, "Teleporte curvado pras costas", nil, "Warp")
toggle(main, "Parar se errar", "Não puxa o próximo se a vida do alvo não cair.", "StopOnMiss")
toggle(main, "Mirar em NPC/dummy", nil, "NPC")

local timing = bfTab:Section({Title = "Timing e distância"})
slider(timing, "Delay após o sinal", "Espera depois do CurseBuild.", "CurseDelay")
slider(timing, "Toques por sinal", "Intervalo fixo de 15 ms.", "Burst")
slider(timing, "Intervalo até o próximo golpe", "NÃO calibrado: ajuste no jogo.", "LinkGap")
slider(timing, "Duração do teleporte", nil, "WarpTime")
slider(timing, "Distância nas costas", nil, "Behind")
slider(timing, "Alcance do alvo", nil, "Range")
toggle(timing, "Logger de efeitos", "Imprime no F9 os sinais do Divergent Fist.", "Logger")

local moveTab = Window:Tab({Title = "Movimento", Icon = "wind"})
local speed = moveTab:Section({Title = "Loop Speed", Opened = true})
local speedToggle = toggle(speed, "Loop Speed", "Tecla L", "Speed", setSpeed)
slider(speed, "Velocidade", nil, "SpeedValue")
speed:Dropdown({Title = "Método", Values = {"WalkSpeed", "CFrame"}, Value = CFG.SpeedMode, Callback = function(v)
    CFG.SpeedMode = v
    save()
    setSpeed(CFG.Speed)
end})

local flying = moveTab:Section({Title = "Fly", Opened = true})
flyToggle = toggle(flying, "Fly", "WASD, Espaço sobe, Ctrl desce. (P)", "Fly", function(v)
    if not v then stopFly() return end
    if not startFly() then flyToggle:Set(false, true) end
end)
slider(flying, "Velocidade do fly", nil, "FlySpeed")
for _, item in ipairs({{"FlyAnimMove", "Animação voando"}, {"FlyAnimIdle", "Animação parado"}}) do
    local key = item[1]
    flying:Input({Title = item[2], Desc = "ID do asset; vazio desliga.", Value = CFG[key], Placeholder = "número do asset",
        Callback = function(v)
            CFG[key] = v
            save()
            if CFG.Fly then startFly() end
        end})
end

local keys = {[Enum.KeyCode.K] = bfToggle, [Enum.KeyCode.L] = speedToggle, [Enum.KeyCode.P] = flyToggle}
connect(UIS.InputBegan, function(input, processed)
    local element = not processed and keys[input.KeyCode]
    if element then element:Set(not element.value) end
end)
connect(LP.CharacterAdded, function()
    chainId = chainId + 1
    target = nil
    stopDash()
    stopFly()
end)

Window:SelectTab(1)

task.spawn(function()
    local node = ReplicatedStorage
    for _, name in ipairs(BUILD.divergentFist) do
        node = node:WaitForChild(name, 5)
        if not node then
            status:SetDesc("Não achei '" .. name .. "'. Black Flash desativado; o resto funciona.")
            return
        end
    end
    local act, effects = node:WaitForChild("Activated", 5), node:WaitForChild("Effects", 5)
    if not (act and act:IsA("RemoteEvent") and effects and effects:IsA("RemoteEvent")) then
        status:SetDesc("Activated/Effects não encontrados como RemoteEvent. Black Flash desativado.")
        return
    end
    activated = act
    connect(effects.OnClientEvent, onEffect)
    if installHook() then
        status:SetDesc("Remotes e hook prontos.")
    else
        status:SetDesc("Sem hookmetamethod: funciona, mas sem teleporte no primeiro toque.")
    end
end)
