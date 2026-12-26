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
    CurseDelay = 0.035, WarpTime = 0.20, AimLock = true, AimTime = 1.5,
    Behind = 6.5, Range = 30, Warp = true, NPC = true,
    SpeedValue = 40, SpeedMode = "WalkSpeed", FlySpeed = 60,
    -- IDs de animação de voo vistos no SedseHub; não testados.
    FlyAnimMove = "107554693613496", FlyAnimIdle = "104566923474227",
}
local LIMITS = {
    CurseDelay = {0, 0.3, 0.005}, WarpTime = {0.05, 0.6, 0.01}, AimTime = {0.3, 4, 0.1},
    Behind = {2, 12, 0.5}, Range = {8, 100, 1}, SpeedValue = {16, 200, 1}, FlySpeed = {10, 250, 1},
}
local SAVED = {"CurseDelay", "WarpTime", "AimLock", "AimTime", "Behind", "Range", "Warp",
    "NPC", "SpeedValue", "SpeedMode", "FlySpeed", "FlyAnimMove", "FlyAnimIdle"}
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

local function targetValid(t, stretch)
    local _, _, root = parts()
    return root and t and t.root.Parent and t.hum.Parent and t.hum.Health > 0
        and (t.root.Position - root.Position).Magnitude <= CFG.Range * (stretch or 1)
end

-- Dash, trava de mira e fly dividem o AutoRotate: o valor original só volta quando todos soltam.
local rotationHolders, rotationHum, rotationSaved = {}, nil, true
local function holdRotation(tag, hum)
    if rotationHum ~= hum then rotationHolders, rotationHum = {}, hum end
    if next(rotationHolders) == nil then rotationSaved = hum.AutoRotate end
    rotationHolders[tag] = true
    hum.AutoRotate = false
end
local function releaseRotation(tag)
    if not rotationHolders[tag] then return end
    rotationHolders[tag] = nil
    if next(rotationHolders) == nil and rotationHum and rotationHum.Parent then
        rotationHum.AutoRotate = rotationSaved
    end
end

local function face(root, point)
    local aim = Vector3.new(point.X, root.Position.Y, point.Z)
    if (aim - root.Position).Magnitude > 0.5 then root.CFrame = CFrame.lookAt(root.Position, aim) end
end

local dashConn
local function stopDash()
    if dashConn then dashConn:Disconnect() dashConn = nil end
    releaseRotation("dash")
end

local function dashBehind(t, duration)
    stopDash()
    local _, hum, root = parts()
    if not root or not t.root.Parent then return end
    local look = flat(t.root.CFrame.LookVector, Vector3.new(0, 0, -1))
    local rel = flat(root.Position - t.root.Position, -look)
    local facing = rel:Dot(look)
    if facing < -0.5 then face(root, t.root.Position) return end
    local offset = facing <= 0.5 and CFG.Behind * 0.5 or CFG.Behind
    local side = (root.Position - t.root.Position):Dot(t.root.CFrame.RightVector) >= 0 and 1 or -1
    local start, t0 = root.Position, os.clock()
    holdRotation("dash", hum)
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
local chainId = 0
local lastActivate, armedAt = os.clock(), -math.huge
local hooked, target = false, nil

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
    if CFG.Warp and targetValid(target, 1.5) then dashBehind(target, CFG.WarpTime) end
end

local LOCK_STEP = "KovakJJSAimLock"
local locked, lockUntil = false, 0
local function stopLock()
    if not locked then return end
    locked = false
    RS:UnbindFromRenderStep(LOCK_STEP)
    releaseRotation("lock")
end
local function startLock()
    if not CFG.AimLock or not targetValid(target, 2) then return end
    local _, hum = parts()
    lockUntil = os.clock() + CFG.AimTime
    holdRotation("lock", hum)
    if locked then return end
    locked = true
    RS:BindToRenderStep(LOCK_STEP, Enum.RenderPriority.Camera.Value + 1, function()
        local _, currentHum, root = parts()
        local camera = Workspace.CurrentCamera
        if not camera or not currentHum or os.clock() > lockUntil or not targetValid(target, 2) then
            stopLock()
            return
        end
        local focus = camera.Focus.Position
        local to = target.root.Position - focus
        local level = Vector3.new(to.X, 0, to.Z)
        if level.Magnitude > 0.5 then
            -- Inclinação limitada para a câmera não virar para o chão quando o alvo está colado.
            local pitch = math.clamp(to.Y / level.Magnitude - 0.15, -0.4, 0.1)
            local dir = (level.Unit + Vector3.new(0, pitch, 0)).Unit
            local distance = math.max((camera.CFrame.Position - focus).Magnitude, 0.5)
            camera.CFrame = CFrame.lookAt(focus - dir * distance, focus)
        end
        if not CFG.Fly and not dashConn then face(root, target.root.Position) end
    end)
end

-- Só o 3 do jogador arma o Black Flash, e cada 3 vale um único segundo toque.
local function onPlayerPress()
    if not CFG.BF or not moveObject() then return end
    local now = os.clock()
    -- Apertos seguidos mantêm o mesmo alvo, mesmo que ele tenha sido jogado um pouco longe.
    local sameChain = now - lastActivate < 4 and targetValid(target, 1.5)
    armedAt, lastActivate = now, now
    if not sameChain then acquire() end
    warp()
    startLock()
end

local function onSignal()
    if os.clock() - armedAt > 1.5 then return end
    armedAt = -math.huge
    if hold(chainId, CFG.CurseDelay) and press() then startLock() end
end

-- Dentro do __namecall não pode haver chamada com ":", por isso tudo é adiado.
ENV.KovakJJSHandler = function(self)
    if self == activated then task.defer(onPlayerPress) end
end

local function onEffect(kind, who, ...)
    if CFG.Logger then
        print(string.format("[KovakJJS] +%.3fs effect %s %s", os.clock() - lastActivate, tostring(kind), tostring(who)))
    end
    if not CFG.BF or kind ~= BUILD.signal or who ~= LP.Character then return end
    task.spawn(function()
        local ok, err = pcall(onSignal)
        if not ok then warn("[KovakJJS] black flash: " .. tostring(err)) end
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
        if hum ~= speedHum then
            -- Ligar durante um stun leria 0 e deixaria o personagem parado ao desligar.
            local current = hum.WalkSpeed
            speedHum, speedBase = hum, current > 0 and current or game:GetService("StarterPlayer").CharacterWalkSpeed
        end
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
    releaseRotation("fly")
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
            if i.UserInputType ~= Enum.UserInputType.Touch then return end
            state[key] = true
            -- O fim do toque vem do próprio input, mesmo se o dedo sair do botão.
            local changed
            changed = i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End or i.UserInputState == Enum.UserInputState.Cancel then
                    state[key] = false
                    changed:Disconnect()
                end
            end)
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

    local f = {hum = hum, camera = camera, fov = camera.FieldOfView,
        objects = {velocity, align, att}}
    fly = f
    CFG.Fly = true
    holdRotation("fly", hum)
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
        -- Olhando reto para cima ou para baixo, o "frente" vem do vetor de cima da câmera.
        local upHint = camera.CFrame.UpVector * (look.Y < 0 and 1 or -1)
        local flatLook = flat(look, flat(upHint, Vector3.new(0, 0, -1)))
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
    Title = "Kovak HUB", Subtitle = "Jujutsu Shenanigans • Black Flash", Theme = "Kokusen",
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
    stopLock()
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
local main = bfTab:Section({Title = "Auto Black Flash", Opened = true})
local status = main:Paragraph({Title = "Status", Desc = "Procurando o remote..."})
local bfToggle = toggle(main, "Auto Black Flash", "Cada 3 que você apertar dá um Black Flash. (K)", "BF", function(v)
    CFG.BF = v
    armedAt = -math.huge
    if not v then
        chainId = chainId + 1
        stopLock()
    end
end)
toggle(main, "Teleporte curvado pras costas", "Só quando você aperta o 3.", "Warp")
toggle(main, "Travar mira no alvo", "Câmera e personagem ficam virados pra ele.", "AimLock")
slider(main, "Duração da trava", "Em segundos, renovada no Black Flash.", "AimTime")
toggle(main, "Mirar em NPC/dummy", nil, "NPC")

local timing = bfTab:Section({Title = "Timing e distância"})
slider(timing, "Delay após o sinal", "Espera depois do CurseBuild.", "CurseDelay")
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
    armedAt, target = -math.huge, nil
    stopDash()
    stopLock()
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
    hooked = installHook()
    status:SetDesc(hooked and "Remotes e hook prontos." or "Sem hookmetamethod: usando a tecla 3 do teclado.")
end)

connect(UIS.InputBegan, function(input, processed)
    if not hooked and not processed and input.KeyCode == Enum.KeyCode.Three then onPlayerPress() end
end)
