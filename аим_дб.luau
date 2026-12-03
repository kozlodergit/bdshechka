    --[[
        ХуйняWare.zov | Obsidian UI | Potassium
        Статус: написано без Luau-рантайма и без игры. Автор файла его НЕ запускал.
        Generic Roblox API (Players, Humanoid, Drawing, Lighting, hookmetamethod).

        ВАЖНО по Silent Aim: из скриншотов dex (Explorer) видно только ИМЕНА
        объектов — папку Weapons/AK-74 и список ремоутов (ArmoWeaponRemote и
        т.д.). Аргументов вызова FireServer на скриншотах нет, поэтому сигнатура
        вызова ниже НЕ придумана, а помечена как неизвестная и собирается через
        встроенный снифер. Имя ремоута "ArmoWeaponRemote" — предположение по
        названию, не подтверждено в игре.
    ]]

    local env = (getgenv and getgenv()) or _G
    if env.HuinyaWareUnload then pcall(env.HuinyaWareUnload) end
    if env.VisualsSuiteUnload then pcall(env.VisualsSuiteUnload) end -- выгружаем старую версию, если она ещё висит
    assert(Drawing and Drawing.new, "[ХуйняWare] Нужен Drawing API, без него никак")

    local cloneref = cloneref or function(o) return o end
    local function svc(n) return cloneref(game:GetService(n)) end
    local Players, RunService, UIS = svc("Players"), svc("RunService"), svc("UserInputService")
    local Lighting, TweenService, Workspace = svc("Lighting"), svc("TweenService"), svc("Workspace")
    local Stats, CoreGui, CAS = svc("Stats"), svc("CoreGui"), svc("ContextActionService")
    local lp = Players.LocalPlayer
    local guiParent = (gethui and gethui()) or CoreGui
    local V2 = Vector2.new
    local cos, sin, TAU = math.cos, math.sin, math.pi * 2

    -- Единая палитра. Используется и для темы Obsidian, и для вотермарки,
    -- и для списка фич справа — чтобы всё было "в стиле библиотеки" по построению,
    -- а не потому что я на глаз подбирал похожие цвета.
    local THEME = {
        Background = Color3.fromRGB(12, 12, 18),
        Main = Color3.fromRGB(20, 20, 30),
        Accent = Color3.fromRGB(150, 60, 255),
        Accent2 = Color3.fromRGB(0, 210, 255),
        Outline = Color3.fromRGB(44, 44, 62),
        Font = Color3.fromRGB(236, 236, 246),
    }
    local BRAND = "ХуйняWare.zov"

    ----------------------------------------------------------------------
    -- Obsidian
    ----------------------------------------------------------------------
    local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/"
    local function fetch(path)
        local ok, res = pcall(function() return loadstring(game:HttpGet(repo .. path))() end)
        assert(ok and res, "[ХуйняWare] не загрузился " .. path .. ": " .. tostring(res))
        return res
    end
    local Library = fetch("Library.lua")
    local ThemeManager = fetch("addons/ThemeManager.lua")
    local SaveManager = fetch("addons/SaveManager.lua")
    local Options, Toggles = Library.Options, Library.Toggles

    ----------------------------------------------------------------------
    -- Ядро
    ----------------------------------------------------------------------
    local State = { unloaded = false, fps = 60, lowFpsT = 0, stealth = false, lastClick = -10,
        menuWas = false, bannerId = 0, wmTick = 0, errs = {},
        fov = nil, baseFov = 70, fovCtl = false, lastCamType = nil, hijackHidden = false, silentWarned = false }
    local Conns, Instances, Draws = {}, {}, {}

    local function rnd(n)
        local t = {}
        for i = 1, n do t[i] = string.char(math.random(97, 122)) end
        return table.concat(t)
    end
    local function connect(sig, fn) local c = sig:Connect(fn); Conns[#Conns + 1] = c; return c end
    local function keepInst(i) Instances[#Instances + 1] = i; return i end
    local function mk(class, props, parent)
        local o = Instance.new(class)
        for k, v in pairs(props) do o[k] = v end
        if parent then o.Parent = parent end
        return o
    end
    local function D(class, props)
        local d = Drawing.new(class)
        for k, v in pairs(props or {}) do d[k] = v end
        d.Visible = false
        Draws[d] = true
        return d
    end
    local function killD(d)
        if d then Draws[d] = nil; pcall(function() d:Remove() end) end
    end
    local function safe(label, fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok and not State.errs[label] then
            State.errs[label] = true
            warn("[ХуйняWare] " .. label .. " всё, сдох: " .. tostring(err))
        end
    end
    local function notify(title, text)
        local ok = pcall(function() Library:Notify({ Title = title, Description = text, Time = 4 }) end)
        if not ok then pcall(function() Library:Notify(title .. ": " .. text, 4) end) end
    end
    local function setLine(l, a, b, col, th, tr)
        l.From = a; l.To = b; l.Color = col; l.Thickness = th or 1; l.Transparency = tr or 1; l.Visible = true
    end

    -- цвета
    local function hsv(h) return Color3.fromHSV(h % 1, 1, 1) end
    local function rgbSpeed() return Options.RGBSpeed.Value end
    local function rainbowTime(off) return hsv(os.clock() * 0.2 * rgbSpeed() + (off or 0)) end
    local function modeColor(base, index)
        local m = Options.ColorMode.Value
        if m == "Радуга (по времени)" then return rainbowTime(0) end
        if m == "Радуга (по игрокам)" then return rainbowTime((index or 0) * 0.08) end
        return base
    end
    local function getGradientColor(style, t, baseCol)
        if style == "Радуга" then return hsv(t) end
        if style == "Огонь" then return Color3.fromHSV((t * 0.1) % 1, 1, 1):Lerp(Color3.fromRGB(255, 60, 0), 0.5) end
        if style == "Лёд" then return Color3.fromRGB(0, 200, 255):Lerp(Color3.fromRGB(200, 255, 255), (sin(t * TAU) + 1) / 2) end
        if style == "Токсик" then return Color3.fromRGB(0, 255, 0):Lerp(Color3.fromRGB(200, 255, 0), (sin(t * TAU) + 1) / 2) end
        if style == "Закат" then return Color3.fromRGB(255, 0, 100):Lerp(Color3.fromRGB(100, 0, 255), (sin(t * TAU) + 1) / 2) end
        if style == "Пульс" then return baseCol:Lerp(Color3.new(1, 1, 1), (sin(t * TAU * 2) + 1) / 2) end
        return baseCol
    end

    local lpRoot = nil

    -- рейкаст "видно ли эту часть" — общий для ESP vis-check и для аимбота
    local function isVisible(part)
        if not part or not part.Parent then return false end
        local cam = Workspace.CurrentCamera
        if not cam then return false end
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.FilterDescendantsInstances = { lp.Character }
        local dir = part.Position - cam.CFrame.Position
        local res = Workspace:Raycast(cam.CFrame.Position, dir, rp)
        return res == nil or res.Instance:IsDescendantOf(part.Parent)
    end

    ----------------------------------------------------------------------
    -- Кольца (FOV-круги): линия сегментами + адекватное свечение
    -- (свечение — пара толстых полупрозрачных Circle под линией, а не стопятьсот Line)
    ----------------------------------------------------------------------
    local function makeRing(maxSeg)
        local r = { lines = {}, glow = {} }
        for i = 1, 3 do r.glow[i] = D("Circle", { NumSides = 64, Filled = false, ZIndex = 1 }) end
        for i = 1, maxSeg do r.lines[i] = D("Line", { Thickness = 1, ZIndex = 2 }) end
        return r
    end
    local function hideRing(r)
        for _, l in ipairs(r.lines) do l.Visible = false end
        for _, g in ipairs(r.glow) do g.Visible = false end
    end
    local function drawRing(r, c, rad, th, seg, baseCol, grad, gStyle, glowOn, layers, spread, glowCol)
        seg = math.clamp(math.floor(seg), 16, #r.lines)
        local t0 = os.clock() * 0.2 * rgbSpeed()
        for i = 1, #r.lines do
            local l = r.lines[i]
            if i <= seg then
                local a0, a1 = (i - 1) / seg * TAU, i / seg * TAU
                local col = grad and getGradientColor(gStyle, t0 + (i - 1) / seg, baseCol) or baseCol
                setLine(l, c + V2(cos(a0), sin(a0)) * rad, c + V2(cos(a1), sin(a1)) * rad, col, th)
            else
                l.Visible = false
            end
        end
        for i = 1, 3 do
            local g = r.glow[i]
            if glowOn and i <= layers then
                g.Position = c; g.Radius = rad; g.Thickness = th + i * spread * 2
                g.Color = glowCol; g.Transparency = 0.28 / i; g.Visible = true
            else
                g.Visible = false
            end
        end
    end

    ----------------------------------------------------------------------
    -- ESP игроков (Drawing)
    ----------------------------------------------------------------------
    local SCAN_MAX = 16
    local R15 = {
        { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
        { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
        { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
        { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
        { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
    }
    local R6 = {
        { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
        { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
    }

    local ESP, Chams = {}, {}

    local function makeESP()
        local e = { all = {}, scan = {}, glow = {}, corners = {}, bones = {}, vis = 0 }
        local function E(class, props) local d = D(class, props); e.all[#e.all + 1] = d; return d end
        for i = 1, 3 do e.glow[i] = E("Square", { Filled = false, Thickness = 2, ZIndex = 1 }) end
        e.fill = E("Square", { Filled = true, Thickness = 1, ZIndex = 2 })
        for i = 1, SCAN_MAX do e.scan[i] = E("Line", { Thickness = 1, ZIndex = 2 }) end
        e.boxOut = E("Square", { Thickness = 3, Filled = false, Color = Color3.new(0, 0, 0), ZIndex = 3 })
        e.box = E("Square", { Thickness = 1, Filled = false, ZIndex = 4 })
        for i = 1, 8 do e.corners[i] = E("Line", { Thickness = 1, ZIndex = 4 }) end
        e.hpOut = E("Square", { Filled = true, Color = Color3.new(0, 0, 0), ZIndex = 3 })
        e.hp = E("Square", { Filled = true, ZIndex = 4 })
        e.hpTxt = E("Text", { Center = true, Outline = true, Size = 10, ZIndex = 5 })
        e.name = E("Text", { Center = true, Outline = true, Size = 13, ZIndex = 5 })
        e.dist = E("Text", { Center = true, Outline = true, Size = 12, ZIndex = 5 })
        e.tool = E("Text", { Center = true, Outline = true, Size = 11, ZIndex = 5 })
        e.tracer = E("Line", { Thickness = 1, ZIndex = 2 })
        e.head = E("Circle", { Filled = false, Thickness = 1, NumSides = 16, ZIndex = 4 })
        for i = 1, 14 do e.bones[i] = E("Line", { Thickness = 1, ZIndex = 4 }) end
        return e
    end
    local function hideESP(e) for _, d in ipairs(e.all) do d.Visible = false end end
    local function destroyESP(e) for _, d in ipairs(e.all) do killD(d) end end

    local function tracerOrigin(vp)
        local o = Options.TracerOrigin.Value
        if o == "Центр" then return vp * 0.5 end
        if o == "Сверху" then return V2(vp.X * 0.5, 0) end
        if o == "Мышь" then return UIS:GetMouseLocation() end
        return V2(vp.X * 0.5, vp.Y)
    end

    local function drawESP(e, plr, ch, hum, cam, vp, idx, dist, root, dt)
        local cf, size = ch:GetBoundingBox()
        local topV = cam:WorldToViewportPoint(cf.Position + Vector3.new(0, size.Y / 2, 0))
        local botV = cam:WorldToViewportPoint(cf.Position - Vector3.new(0, size.Y / 2, 0))
        if topV.Z <= 0 or botV.Z <= 0 then hideESP(e) return end
        local h = math.abs(botV.Y - topV.Y)
        if h < 2 then hideESP(e) return end
        local w = h * 0.55
        local cx = (topV.X + botV.X) * 0.5
        local x, y = cx - w * 0.5, math.min(topV.Y, botV.Y)

        -- цвет бокса: либо фикс/радуга, либо плавный переход видно<->не видно
        local col
        if Toggles.VisCheck.Value then
            local target = isVisible(root) and 1 or 0
            e.vis = e.vis + (target - e.vis) * math.clamp(dt * Options.VisCheckSpeed.Value, 0, 1)
            col = Options.HiddenColor.Value:Lerp(Options.VisibleColor.Value, e.vis)
        else
            e.vis = 0
            col = modeColor(Options.ESPColor.Value, idx)
        end

        -- бокс
        local showBox = Toggles.BoxESP.Value
        local corner = showBox and Options.BoxStyle.Value == "Уголки"
        local full = showBox and not corner
        e.boxOut.Visible = full
        e.box.Visible = full
        if full then
            e.boxOut.Position = V2(x, y); e.boxOut.Size = V2(w, h)
            e.box.Position = V2(x, y); e.box.Size = V2(w, h); e.box.Color = col
        end
        local cl = math.min(w, h) * 0.28
        for i = 1, 8 do e.corners[i].Visible = corner end
        if corner then
            local x2, y2, c = x + w, y + h, e.corners
            setLine(c[1], V2(x, y), V2(x + cl, y), col, 2)
            setLine(c[2], V2(x, y), V2(x, y + cl), col, 2)
            setLine(c[3], V2(x2, y), V2(x2 - cl, y), col, 2)
            setLine(c[4], V2(x2, y), V2(x2, y + cl), col, 2)
            setLine(c[5], V2(x, y2), V2(x + cl, y2), col, 2)
            setLine(c[6], V2(x, y2), V2(x, y2 - cl), col, 2)
            setLine(c[7], V2(x2, y2), V2(x2 - cl, y2), col, 2)
            setLine(c[8], V2(x2, y2), V2(x2, y2 - cl), col, 2)
        end

        -- заливка (сплошная или полоски)
        local fillOn = Toggles.BoxFill.Value
        local scanMode = Options.FillStyle.Value == "Полоски"
        local op = Options.FillOpacity.Value
        e.fill.Visible = fillOn and not scanMode
        if e.fill.Visible then
            e.fill.Position = V2(x, y); e.fill.Size = V2(w, h); e.fill.Color = col; e.fill.Transparency = op
        end
        local n = (fillOn and scanMode) and math.floor(Options.ScanCount.Value) or 0
        for i = 1, SCAN_MAX do
            local l = e.scan[i]
            if i <= n then
                local yy = y + (i - 0.5) / n * h
                setLine(l, V2(x, yy), V2(x + w, yy), col, 1, op)
            else
                l.Visible = false
            end
        end

        -- свечение: толстые полупрозрачные квадраты под боксом
        local glowOn = Toggles.GlowESP.Value
        local layers = math.clamp(math.floor(Options.GlowESPLayers.Value), 1, 3)
        local spread = Options.GlowESPSpread.Value
        local gcol = modeColor(Options.GlowESPColor.Value, idx)
        for i = 1, 3 do
            local g = e.glow[i]
            if glowOn and i <= layers then
                g.Position = V2(x, y); g.Size = V2(w, h)
                g.Thickness = 2 + i * spread * 2; g.Color = gcol; g.Transparency = 0.25 / i; g.Visible = true
            else
                g.Visible = false
            end
        end

        -- полоска хп
        local hpOn = Toggles.HealthESP.Value
        e.hpOut.Visible = hpOn
        e.hp.Visible = hpOn
        e.hpTxt.Visible = false
        if hpOn then
            local frac = hum.MaxHealth > 0 and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or 0
            local hpCol = Color3.fromRGB(255, 40, 40):Lerp(Color3.fromRGB(60, 255, 90), frac)
            e.hpOut.Position = V2(x - 6, y - 1); e.hpOut.Size = V2(4, h + 2)
            e.hp.Position = V2(x - 5, y + h * (1 - frac)); e.hp.Size = V2(2, h * frac)
            e.hp.Color = hpCol
            if Toggles.HealthText.Value and frac < 1 then
                e.hpTxt.Text = tostring(math.floor(hum.Health + 0.5))
                e.hpTxt.Position = V2(x - 14, math.clamp(y + h * (1 - frac) - 5, y, y + h - 10))
                e.hpTxt.Color = hpCol; e.hpTxt.Visible = true
            end
        end

        -- текст
        e.name.Visible = Toggles.NameESP.Value
        if e.name.Visible then e.name.Text = plr.Name; e.name.Position = V2(cx, y - 16); e.name.Color = modeColor(Options.NameESPColor.Value, idx) end
        local below = y + h + 2
        e.dist.Visible = Toggles.DistESP.Value
        if e.dist.Visible then
            e.dist.Text = string.format("%d ст.", math.floor(dist)); e.dist.Position = V2(cx, below); e.dist.Color = modeColor(Options.DistESPColor.Value, idx)
            below += 13
        end
        e.tool.Visible = false
        if Toggles.ToolESP.Value then
            local t = ch:FindFirstChildOfClass("Tool")
            if t then e.tool.Text = t.Name; e.tool.Position = V2(cx, below); e.tool.Color = Color3.fromRGB(200, 200, 210); e.tool.Visible = true end
        end

        -- трейсер
        e.tracer.Visible = Toggles.TracerESP.Value
        if e.tracer.Visible then
            e.tracer.From = tracerOrigin(vp); e.tracer.To = V2(cx, y + h); e.tracer.Color = modeColor(Options.TracerColor.Value, idx)
        end

        -- точка на голове
        e.head.Visible = false
        if Toggles.HeadESP.Value then
            local hd = ch:FindFirstChild("Head")
            if hd then
                local v = cam:WorldToViewportPoint(hd.Position)
                if v.Z > 0 then
                    e.head.Position = V2(v.X, v.Y); e.head.Radius = math.clamp(h * 0.08, 2, 12); e.head.Color = modeColor(Options.HeadESPColor.Value, idx)
                    e.head.Visible = true
                end
            end
        end

        -- скелет
        if Toggles.SkeletonESP.Value then
            local set = hum.RigType == Enum.HumanoidRigType.R15 and R15 or R6
            for i = 1, 14 do
                local l, pair = e.bones[i], set[i]
                l.Visible = false
                if pair then
                    local a, b = ch:FindFirstChild(pair[1]), ch:FindFirstChild(pair[2])
                    if a and b then
                        local av, bv = cam:WorldToViewportPoint(a.Position), cam:WorldToViewportPoint(b.Position)
                        if av.Z > 0 and bv.Z > 0 then setLine(l, V2(av.X, av.Y), V2(bv.X, bv.Y), modeColor(Options.SkeletonESPColor.Value, idx)) end
                    end
                end
            end
        else
            for i = 1, 14 do e.bones[i].Visible = false end
        end
    end

    -- чамсы (Highlight в Roblox упирается в лимит ~31 одновременно — это движок, не мы)
    local function removeChams(plr)
        local c = Chams[plr]
        if c then pcall(function() c.obj:Destroy() end); Chams[plr] = nil end
    end
    local function doChams(plr, ch, root, idx)
        local method = Options.ChamsMethod.Value
        local c = Chams[plr]
        if c and (c.method ~= method or c.char ~= ch or not c.obj.Parent) then removeChams(plr); c = nil end
        if not c then
            local obj
            if method == "Плашка" then
                obj = Instance.new("BillboardGui")
                obj.Adornee = root; obj.Size = UDim2.new(4, 0, 6, 0); obj.LightInfluence = 0; obj.ResetOnSpawn = false
                mk("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 }, obj)
            else
                obj = Instance.new("Highlight")
                obj.Adornee = ch
            end
            obj.Name = rnd(8)
            obj.Parent = guiParent
            c = { obj = obj, method = method, char = ch }
            Chams[plr] = c
        end
        local A, B = Options.ChamsColorA.Value, Options.ChamsColorB.Value
        local pulse = (sin(os.clock() * Options.ChamsSpeed.Value) + 1) / 2
        local col = Toggles.ChamsGradient.Value and A:Lerp(B, pulse) or A
        col = modeColor(col, idx)
        local through = Toggles.ChamsThrough.Value
        if method == "Неон" then
            local o = c.obj
            o.FillColor = col; o.OutlineColor = col:Lerp(Color3.new(1, 1, 1), 0.35)
            o.FillTransparency = 0.8 + 0.12 * pulse
            o.OutlineTransparency = 0
            o.DepthMode = through and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        elseif method == "Плашка" then
            c.obj.AlwaysOnTop = through
            local f = c.obj:FindFirstChild("Fill")
            if f then f.BackgroundColor3 = col; f.BackgroundTransparency = Options.ChamsFill.Value end
        else
            local o = c.obj
            o.FillColor = col
            o.OutlineColor = Toggles.ChamsGradient.Value and col or B
            o.FillTransparency = Options.ChamsFill.Value
            o.OutlineTransparency = Options.ChamsOutline.Value
            o.DepthMode = through and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        end
    end

    local function renderPlayers(cam, vp, dt)
        local espOn, chamsOn = Toggles.ESPEnabled.Value, Toggles.ChamsEnabled.Value
        local hidden = Options.HiddenPlayers.Value or {}
        local teamCheck, maxDist = Toggles.TeamCheck.Value, Options.MaxDist.Value
        local idx = 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= lp then
                idx += 1
                local ch = plr.Character
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                local root = ch and ch:FindFirstChild("HumanoidRootPart")
                local pass = hum ~= nil and root ~= nil and hum.Health > 0
                if pass and teamCheck and lp.Team ~= nil and plr.Team == lp.Team then pass = false end
                if pass and hidden[plr.Name] then pass = false end
                local dist = 0
                if pass then
                    dist = (root.Position - cam.CFrame.Position).Magnitude
                    if dist > maxDist then pass = false end
                end
                local e = ESP[plr]
                if espOn and pass then
                    if not e then e = makeESP(); ESP[plr] = e end
                    drawESP(e, plr, ch, hum, cam, vp, idx, dist, root, dt)
                elseif e then
                    hideESP(e)
                end
                if chamsOn and pass then doChams(plr, ch, root, idx) else removeChams(plr) end
            end
        end
    end

    ----------------------------------------------------------------------
    -- Прицел, хитмаркер, FOV-круг, скоуп
    ----------------------------------------------------------------------
    local Cross = { lines = {}, circle = D("Circle", { NumSides = 32, Filled = false }), dot = D("Circle", { NumSides = 12, Filled = true, Radius = 2 }),
        shadow = {} }
    for i = 1, 24 do Cross.lines[i] = D("Line", { Thickness = 1, ZIndex = 2 }); Cross.shadow[i] = D("Line", { Thickness = 1, ZIndex = 1, Color = Color3.new(0, 0, 0) }) end
    local crossGap = 0

    local function rot(v, a) return V2(v.X * cos(a) - v.Y * sin(a), v.X * sin(a) + v.Y * cos(a)) end

    local function renderCrosshair(vp, dt)
        for i = 1, 24 do Cross.lines[i].Visible = false; Cross.shadow[i].Visible = false end
        Cross.circle.Visible = false; Cross.dot.Visible = false
        if not Toggles.CrossEnabled.Value then return end
        local col = modeColor(Options.CrossColor.Value, 0)
        local c = vp * 0.5
        local size, th, base = Options.CrossSize.Value, Options.CrossThick.Value, Options.CrossGap.Value
        local target = base
        if Toggles.CrossDynamic.Value and lpRoot then
            local v = lpRoot.AssemblyLinearVelocity
            target += Vector3.new(v.X, 0, v.Z).Magnitude * Options.CrossDynK.Value
        end
        crossGap += (target - crossGap) * math.min(1, dt * 12)
        local gap = crossGap
        local style = Options.CrossStyle.Value
        local outline = Toggles.CrossOutline.Value
        local li = 0
        local function seg(a, b)
            li += 1
            local l = Cross.lines[li]
            if l then
                setLine(l, a, b, col, th)
                if outline then setLine(Cross.shadow[li], a, b, Color3.new(0, 0, 0), th + 2, 0.85) end
            end
        end
        if style == "Крест" then
            seg(c + V2(-gap, 0), c + V2(-gap - size, 0)); seg(c + V2(gap, 0), c + V2(gap + size, 0))
            seg(c + V2(0, -gap), c + V2(0, -gap - size)); seg(c + V2(0, gap), c + V2(0, gap + size))
        elseif style == "T" then
            seg(c + V2(-gap, 0), c + V2(-gap - size, 0)); seg(c + V2(gap, 0), c + V2(gap + size, 0))
            seg(c + V2(0, gap), c + V2(0, gap + size))
        elseif style == "Y" then
            for _, d in ipairs({ V2(-0.7071, -0.7071), V2(0.7071, -0.7071), V2(0, 1) }) do
                seg(c + d * gap, c + d * (gap + size))
            end
        elseif style == "Снежинка" then
            for k = 0, 5 do
                local a = math.rad(k * 60)
                local d = V2(cos(a), sin(a))
                seg(c + d * gap, c + d * (gap + size))
                local mid = c + d * (gap + size * 0.6)
                seg(mid, mid + rot(d, math.rad(45)) * size * 0.3)
                seg(mid, mid + rot(d, math.rad(-45)) * size * 0.3)
            end
        elseif style == "Пунктирный круг" then
            local r = size + gap
            for i = 0, 15 do
                local a0 = i / 16 * TAU
                local a1 = a0 + (TAU / 16) * 0.55
                seg(c + V2(cos(a0), sin(a0)) * r, c + V2(cos(a1), sin(a1)) * r)
            end
        else -- Точка+круг
            Cross.dot.Position = c; Cross.dot.Color = col; Cross.dot.Visible = true
            Cross.circle.Position = c; Cross.circle.Radius = size + (crossGap - base); Cross.circle.Color = col
            Cross.circle.Thickness = th; Cross.circle.Visible = true
        end
    end

    local Hit = { t0 = -100 }
    local HitDraw = { lines = {}, circle = D("Circle", { NumSides = 32, Filled = false }), square = D("Square", { Filled = true }) }
    for i = 1, 8 do HitDraw.lines[i] = D("Line", { Thickness = 2 }) end
    local function triggerHit() if Toggles.HitEnabled.Value then Hit.t0 = os.clock() end end

    local function renderHit(vp)
        for _, l in ipairs(HitDraw.lines) do l.Visible = false end
        HitDraw.circle.Visible = false; HitDraw.square.Visible = false
        local age, dur = os.clock() - Hit.t0, Options.HitDur.Value
        if not Toggles.HitEnabled.Value or age < 0 or age >= dur then return end
        local f = age / dur
        local alpha = 1 - f
        local c = vp * 0.5
        local col = modeColor(Options.HitColor.Value, 0)
        local size = Options.HitSize.Value * (1 + 0.4 * f)
        local style, inner = Options.HitStyle.Value, 4
        local function diag(i, sx, sy)
            local d = V2(sx, sy).Unit
            setLine(HitDraw.lines[i], c + d * inner, c + d * (inner + size), col, 2, alpha)
        end
        if style == "X" or style == "Звезда" then
            diag(1, -1, -1); diag(2, 1, -1); diag(3, -1, 1); diag(4, 1, 1)
        end
        if style == "Звезда" then
            setLine(HitDraw.lines[5], c + V2(-inner, 0), c + V2(-inner - size, 0), col, 2, alpha)
            setLine(HitDraw.lines[6], c + V2(inner, 0), c + V2(inner + size, 0), col, 2, alpha)
            setLine(HitDraw.lines[7], c + V2(0, -inner), c + V2(0, -inner - size), col, 2, alpha)
            setLine(HitDraw.lines[8], c + V2(0, inner), c + V2(0, inner + size), col, 2, alpha)
        elseif style == "Круг" then
            local ci = HitDraw.circle
            ci.Position = c; ci.Radius = size; ci.Color = col; ci.Thickness = 2; ci.Transparency = alpha; ci.Visible = true
        elseif style == "Квадрат" then
            local sq = HitDraw.square
            local s = size * 1.6
            sq.Size = V2(s, s); sq.Position = c - V2(s, s) * 0.5; sq.Color = col; sq.Transparency = alpha * 0.6; sq.Visible = true
        end
    end

    local FovRing = makeRing(128)

    local function renderFov(vp)
        if not Toggles.FovEnabled.Value then hideRing(FovRing) return end
        local c = Toggles.FovMouse.Value and UIS:GetMouseLocation() or vp * 0.5
        local baseCol = modeColor(Options.FovColor.Value, 0)
        local glowCol = Toggles.FovGradient.Value and getGradientColor(Options.FovGradStyle.Value, os.clock() * 0.2 * rgbSpeed(), baseCol) or baseCol
        drawRing(FovRing, c, Options.FovRadius.Value, Options.FovThick.Value, Options.FovSegments.Value, baseCol,
            Toggles.FovGradient.Value, Options.FovGradStyle.Value, Toggles.FovGlow.Value,
            math.floor(Options.FovGlowLayers.Value), Options.FovGlowSpread.Value, glowCol)
    end

    local Scope = { sq = {}, ring = D("Circle", { NumSides = 64, Filled = false, Color = Color3.new(0, 0, 0) }),
        h = D("Line", { Thickness = 1, Color = Color3.new(0, 0, 0) }), v = D("Line", { Thickness = 1, Color = Color3.new(0, 0, 0) }) }
    for i = 1, 4 do Scope.sq[i] = D("Square", { Filled = true, Color = Color3.new(0, 0, 0) }) end
    local function renderScope(vp)
        local on = Toggles.ScopeEnabled.Value and Options.ScopeKey:GetState()
        if not on then
            for _, s in ipairs(Scope.sq) do s.Visible = false end
            Scope.ring.Visible = false; Scope.h.Visible = false; Scope.v.Visible = false
            return
        end
        local c = vp * 0.5
        local R = math.min(Options.ScopeRadius.Value, math.min(c.X, c.Y))
        local op = Options.ScopeOpacity.Value
        local rects = {
            { V2(0, 0), V2(vp.X, c.Y - R) },
            { V2(0, c.Y + R), V2(vp.X, vp.Y - (c.Y + R)) },
            { V2(0, c.Y - R), V2(c.X - R, 2 * R) },
            { V2(c.X + R, c.Y - R), V2(vp.X - (c.X + R), 2 * R) },
        }
        for i, r in ipairs(rects) do
            local s = Scope.sq[i]
            s.Position = r[1]; s.Size = V2(math.max(r[2].X, 0), math.max(r[2].Y, 0)); s.Transparency = op
            s.Visible = r[2].X > 0 and r[2].Y > 0
        end
        local T = R * 0.45
        Scope.ring.Position = c; Scope.ring.Radius = R + T / 2; Scope.ring.Thickness = T; Scope.ring.Transparency = op; Scope.ring.Visible = true
        setLine(Scope.h, c + V2(-R, 0), c + V2(R, 0), Color3.new(0, 0, 0), 1, op)
        setLine(Scope.v, c + V2(0, -R), c + V2(0, R), Color3.new(0, 0, 0), 1, op)
    end

    ----------------------------------------------------------------------
    -- Радар и стрелки
    ----------------------------------------------------------------------
    local RADAR_DOTS, ARROWS = 32, 16
    local RadarUI = { bg = D("Square", { Filled = true, Color = Color3.fromRGB(14, 14, 20), Transparency = 0.55, ZIndex = 1 }),
        border = D("Square", { Filled = false, Thickness = 2, ZIndex = 3 }),
        axisH = D("Line", { Thickness = 1, Transparency = 0.25, ZIndex = 2 }),
        axisV = D("Line", { Thickness = 1, Transparency = 0.25, ZIndex = 2 }),
        me = D("Circle", { Filled = true, Radius = 3, NumSides = 12, ZIndex = 4, Color = Color3.new(1, 1, 1) }),
        dots = {} }
    for i = 1, RADAR_DOTS do RadarUI.dots[i] = D("Circle", { Filled = true, Radius = 3, NumSides = 12, ZIndex = 4 }) end
    local ArrowLines = {}
    for i = 1, ARROWS * 3 do ArrowLines[i] = D("Line", { Thickness = 2 }) end

    local function radarTopY()
        return Toggles.RadarEnabled.Value and (20 + Options.RadarSize.Value + 16) or 20
    end

    local function renderRadarAndArrows(cam, vp)
        local radarOn = Toggles.RadarEnabled.Value
        local rSize = Options.RadarSize.Value
        local rPos = V2(vp.X - rSize - 20, 20)
        local rCenter = rPos + V2(rSize / 2, rSize / 2)
        local range = Options.RadarRange.Value
        local half = rSize / 2 - 4
        local scale = half / range

        RadarUI.bg.Visible = radarOn; RadarUI.border.Visible = radarOn
        RadarUI.axisH.Visible = radarOn; RadarUI.axisV.Visible = radarOn; RadarUI.me.Visible = radarOn
        for i = 1, RADAR_DOTS do RadarUI.dots[i].Visible = false end
        if radarOn then
            local bc = modeColor(Options.RadarColor.Value, 0)
            RadarUI.bg.Position = rPos; RadarUI.bg.Size = V2(rSize, rSize)
            RadarUI.border.Position = rPos; RadarUI.border.Size = V2(rSize, rSize); RadarUI.border.Color = bc
            setLine(RadarUI.axisH, rCenter + V2(-half, 0), rCenter + V2(half, 0), bc, 1, 0.25)
            setLine(RadarUI.axisV, rCenter + V2(0, -half), rCenter + V2(0, half), bc, 1, 0.25)
            RadarUI.me.Position = rCenter
        end

        for _, l in ipairs(ArrowLines) do l.Visible = false end
        local arrowOn = Toggles.ArrowsEnabled.Value
        local aRadius, aThick = Options.ArrowsRadius.Value, Options.ArrowsThickness.Value
        local aCenter = vp * 0.5

        local camCF = cam.CFrame
        local camPos = camCF.Position
        local fwd = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
        if fwd.Magnitude < 1e-3 then fwd = Vector3.new(0, 0, -1) end
        fwd = fwd.Unit
        local right = fwd:Cross(Vector3.yAxis)

        local idx, dotI, arrI = 0, 0, 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= lp then
                idx += 1
                local ch = plr.Character
                local hRoot = ch and ch:FindFirstChild("HumanoidRootPart")
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                if hRoot and hum and hum.Health > 0 then
                    local pos = hRoot.Position
                    local dist = (pos - camPos).Magnitude
                    if dist <= Options.MaxDist.Value then
                        if radarOn and dotI < RADAR_DOTS then
                            local rel = pos - camPos
                            local p = V2(rel:Dot(right), -rel:Dot(fwd)) * scale
                            if p.Magnitude > half then p = p.Unit * half end
                            dotI += 1
                            local dot = RadarUI.dots[dotI]
                            dot.Position = rCenter + p
                            dot.Color = modeColor(Options.RadarPlayerColor.Value, idx)
                            dot.Visible = true
                        end
                        if arrowOn and arrI < ARROWS then
                            local _, onScreen = cam:WorldToViewportPoint(pos)
                            if not onScreen then
                                local o = camCF:PointToObjectSpace(pos)
                                local dir = V2(o.X, -o.Y)
                                dir = dir.Magnitude < 1e-3 and V2(0, 1) or dir.Unit
                                local perp = V2(-dir.Y, dir.X)
                                local base = aCenter + dir * aRadius
                                local tip = base + dir * 14
                                local p2, p3 = base + perp * 8, base - perp * 8
                                local col = modeColor(Options.ArrowsColor.Value, idx)
                                local k = arrI * 3
                                setLine(ArrowLines[k + 1], tip, p2, col, aThick)
                                setLine(ArrowLines[k + 2], tip, p3, col, aThick)
                                setLine(ArrowLines[k + 3], p2, p3, col, aThick)
                                arrI += 1
                            end
                        end
                    end
                end
            end
        end
    end

    ----------------------------------------------------------------------
    -- Аимбот и Silent Aim
    ----------------------------------------------------------------------
    local Aim = { line = D("Line", { Thickness = 2 }), target = nil, silentTarget = nil, fovPulse = 0 }
    local AimRing = makeRing(128)
    local SilentRing = makeRing(128)

    local function getAimPart(ch, mode, camPos)
        if mode == "Голова" then return ch:FindFirstChild("Head") end
        if mode == "Торс" then
            return ch:FindFirstChild("UpperTorso") or ch:FindFirstChild("Torso") or ch:FindFirstChild("HumanoidRootPart")
        end
        local bestPart, bestD = nil, math.huge
        for _, name in ipairs({ "Head", "UpperTorso", "Torso", "HumanoidRootPart", "LowerTorso" }) do
            local p = ch:FindFirstChild(name)
            if p then
                local d = (p.Position - camPos).Magnitude
                if d < bestD then bestD, bestPart = d, p end
            end
        end
        return bestPart
    end

    local function findAimTarget(cam, vp, isSilent)
        local best, bestScore = nil, math.huge
        local center = vp * 0.5
        local mode = isSilent and "Голова" or Options.AimTarget.Value
        local maxDist = isSilent and Options.SilentAimDist.Value or Options.AimDist.Value
        local teamCheck = isSilent and Toggles.SilentAimTeam.Value or Toggles.AimTeam.Value
        local visOnly = isSilent and Toggles.SilentAimVis.Value or Toggles.AimVis.Value
        local fovR = isSilent and Options.SilentAimFov.Value or Options.AimFov.Value
        local camPos = cam.CFrame.Position

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= lp then
                local ch = plr.Character
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                local root = ch and ch:FindFirstChild("HumanoidRootPart")
                if hum and root and hum.Health > 0 then
                    local pass = true
                    if teamCheck and lp.Team and plr.Team == lp.Team then pass = false end
                    if pass and (root.Position - camPos).Magnitude > maxDist then pass = false end
                    if pass then
                        local part = getAimPart(ch, mode, camPos)
                        if part and part:IsA("BasePart") and (not visOnly or isVisible(part)) then
                            local v = cam:WorldToViewportPoint(part.Position)
                            if v.Z > 0 then
                                local d2 = (V2(v.X, v.Y) - center).Magnitude
                                if d2 <= fovR and d2 < bestScore then
                                    bestScore, best = d2, { plr = plr, part = part, pos = V2(v.X, v.Y) }
                                end
                            end
                        end
                    end
                end
            end
        end
        return best
    end

    local function renderSilentFov(vp)
        if not (Toggles.SilentAimEnabled.Value and Toggles.SilentAimShowFov.Value) then hideRing(SilentRing) return end
        local baseCol = modeColor(Options.SilentAimColor.Value, 0)
        drawRing(SilentRing, vp * 0.5, Options.SilentAimFov.Value, Options.SilentAimThick.Value, Options.SilentAimSeg.Value, baseCol,
            Toggles.SilentAimGrad.Value, Options.SilentAimGradStyle.Value, Toggles.SilentAimGlow.Value,
            math.floor(Options.SilentAimGlowLayers.Value), Options.SilentAimGlowSpread.Value, baseCol)
    end

    local function renderAimFov(vp, dt)
        if not (Toggles.AimEnabled.Value and Toggles.AimShowFov.Value) then hideRing(AimRing) return end
        local target = (Aim.target and Toggles.AimFovPulse.Value) and Options.AimFovPulseAmp.Value or 0
        Aim.fovPulse += (target - Aim.fovPulse) * math.min(1, dt * 10)
        local baseCol = modeColor(Options.AimColor.Value, 0)
        drawRing(AimRing, vp * 0.5, Options.AimFov.Value + Aim.fovPulse, Options.AimFovThick.Value, Options.AimFovSeg.Value, baseCol,
            Toggles.AimFovGrad.Value, "Радуга", Toggles.AimFovGlow.Value,
            math.floor(Options.AimFovGlowLayers.Value), Options.AimFovGlowSpread.Value, modeColor(Options.GlowAimColor.Value, 0))
    end

    local function renderAimLine(vp)
        Aim.line.Visible = false
        if not (Toggles.AimEnabled.Value and Toggles.AimWall.Value and Aim.target) then return end
        setLine(Aim.line, vp * 0.5, Aim.target.pos, modeColor(Options.AimColor.Value, 0), 1, 0.8)
    end

    ----------------------------------------------------------------------
    -- Silent Aim под конкретную игру (АК-74), по дампу из dex 18.11.2026
    ----------------------------------------------------------------------
    -- ArgsTransform(args, target) -> newArgs | nil
    -- args — это {...} из FireServer с полем .n (реальное число аргументов,
    -- включая возможные nil-дыры). Функция должна вернуть новый массив того же
    -- вида. Пока не задана — вызовы идут как есть, подмены нет.
    local SilentCfg = {
        RemoteName = "ArmoWeaponRemote", -- ПОДТВЕРЖДЕНО логами снифера 18.11.2026
        WeaponName = "AK-74", -- имя Tool. ПРОВЕРЬ: в ArmoPoseRemote весит как string:AK74 (без дефиса) —
        -- это ИД оружия в payload, а не обязательно Tool.Name. Если подмена не включается,
        -- замени на "AK74" или впиши значение print(equippedWeaponName()) из игры.
        ArgsTransform = nil, -- заполняется ниже функцией silentArgsTransform
    }

    local function shallowCopy(t)
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end

    -- Подтверждено по реальным вызовам (ShotLogger, 18.11.2026):
    --   FireServer("Fire", { Character, Direction, FireMode, FiredAt, ImpactSeed,
    --                         Origin, TriggerPressId, Weapon, ZeroingMeters })
    --     Origin ≈ позиция камеры, Direction ≈ направление прицела (клиент сам считает и шлёт).
    --   FireServer("ShotResolved", { BodyPenetrationHits, HitInstance, HitMaterial,
    --                                  HitNormal, HitPosition, HitSpeed, ImpactSeed,
    --                                  PenetrationHits, RicochetHits })
    --     HitInstance/HitPosition — то, во что клиент сам решил, что попал, и докладывает серверу.
    -- НЕ подтверждено и не трогается: валидирует ли сервер Direction/Origin против HitPosition
    -- (проверку трассы на сервере с текущих данных не видно, но полностью не исключена).
    local function silentArgsTransform(args, target)
        local kind = args[1]
        local payload = args[2]
        if typeof(payload) ~= "table" or not target or not target.part or not target.part.Parent then
            return nil -- неизвестный формат или цель пропала — не трогаем вызов
        end

        if kind == "Fire" then
            local origin = payload.Origin
            if typeof(origin) ~= "Vector3" then return nil end
            local dir = target.part.Position - origin
            if dir.Magnitude < 1e-3 then return nil end
            local p = shallowCopy(payload)
            p.Direction = dir.Unit
            print(string.format("[SilentAim DEBUG] Fire press=%s угол_смены=%.1f°", tostring(payload.TriggerPressId),
                math.deg(math.acos(math.clamp(dir.Unit:Dot(payload.Direction), -1, 1)))))
            return { "Fire", p, n = 2 }

        elseif kind == "ShotResolved" then
            local p = shallowCopy(payload)
            p.HitInstance = target.part
            p.HitPosition = target.part.Position
            p.HitMaterial = "Plastic" -- в логах у частей персонажа всегда Plastic
            local cam = Workspace.CurrentCamera
            if cam then
                local n = cam.CFrame.Position - target.part.Position
                if n.Magnitude > 1e-3 then p.HitNormal = n.Unit end
            end
            print("[SilentAim DEBUG] ShotResolved подменён, цель: " .. target.part:GetFullName())
            return { "ShotResolved", p, n = 2 }
        end

        return nil -- прочие сообщения этого ремоута (если появятся) не трогаем
    end
    SilentCfg.ArgsTransform = silentArgsTransform

    local function equippedWeaponName()
        local ch = lp.Character
        local t = ch and ch:FindFirstChildOfClass("Tool")
        return t and t.Name
    end

    local function fmtArg(v)
        local ty = typeof(v)
        local ok, s = pcall(function()
            if ty == "Instance" then return v:GetFullName() end
            if ty == "table" then return "table" end
            return tostring(v)
        end)
        return ty .. ":" .. (ok and s or "?")
    end

    local oldNamecall
    task.spawn(function()
        local ok, res = pcall(function() return hookmetamethod end)
        if not ok or not res then
            notify(BRAND, "hookmetamethod недоступен — Silent Aim и снифер работать не будут на этом экзекьюторе")
            return
        end
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            if State.unloaded then return oldNamecall(self, ...) end
            local method = getnamecallmethod()
            if method == "FireServer" and typeof(self) == "Instance" then
                if Toggles.RemoteSniffer.Value then
                    -- аргументы берём здесь, в vararg-функции, и отдаём в замыкание готовой таблицей
                    local n = select("#", ...)
                    local args = { ... }
                    safe("sniffer", function()
                        local parts = {}
                        for i = 1, n do parts[i] = fmtArg(args[i]) end
                        print(("[Снифер] %s:FireServer(%s)"):format(self:GetFullName(), table.concat(parts, ", ")))
                    end)
                end
                if self.Name == SilentCfg.RemoteName and Toggles.SilentAimEnabled.Value and equippedWeaponName() == SilentCfg.WeaponName then
                    if not SilentCfg.ArgsTransform then
                        if not State.silentWarned then
                            State.silentWarned = true
                            notify("Silent Aim", "Аргументы не настроены. Включи снифер в бою, стрельни, пришли мне строку из консоли (F9).")
                        end
                    else
                        local st = Aim.silentTarget
                        if st and st.part and st.part.Parent then
                            local n = select("#", ...)
                            local args = { ... }
                            args.n = n
                            local pok, newArgs = pcall(SilentCfg.ArgsTransform, args, st)
                            if pok and newArgs then
                                return oldNamecall(self, unpack(newArgs, 1, newArgs.n or #newArgs))
                            end
                        end
                    end
                end
            end
            return oldNamecall(self, ...)
        end)
    end)

    ----------------------------------------------------------------------
    -- Эффекты выстрела
    ----------------------------------------------------------------------
    local Tracers, Sparks, Rings = {}, {}, {}

    local function onShot()
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local m = UIS:GetMouseLocation()
        local ray = cam:ViewportPointToRay(m.X, m.Y)
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.FilterDescendantsInstances = lp.Character and { lp.Character } or {}
        local res = Workspace:Raycast(ray.Origin, ray.Direction * 2000, rp)
        local hitPos = res and res.Position or (ray.Origin + ray.Direction * 500)

        local ch = lp.Character
        local tool = ch and ch:FindFirstChildOfClass("Tool")
        local muzzle = tool and tool:FindFirstChild("Muzzle", true)
        if muzzle and not muzzle:IsA("Attachment") then muzzle = nil end
        local origin
        if muzzle then origin = muzzle.WorldPosition
        elseif tool and tool:FindFirstChild("Handle") then origin = tool.Handle.Position
        elseif ch and ch:FindFirstChild("Head") then origin = ch.Head.Position - Vector3.new(0, 0.5, 0)
        else origin = cam.CFrame.Position end

        if Toggles.BulletTracer.Value and #Tracers < 10 then
            local N, drop = 12, Options.TracerDrop.Value
            local pts, lines, glow = {}, {}, {}
            for i = 0, N do
                local t = i / N
                pts[i + 1] = origin:Lerp(hitPos, t) - Vector3.new(0, drop * 4 * t * (1 - t), 0)
            end
            local withGlow = Toggles.TracerGlow.Value
            for i = 1, N do
                if withGlow then glow[i] = D("Line", { Thickness = 6, ZIndex = 1 }) end
                lines[i] = D("Line", { Thickness = 2, ZIndex = 2 })
            end
            Tracers[#Tracers + 1] = { pts = pts, lines = lines, glow = glow, t0 = os.clock() }
        end
        if Toggles.ImpactSparks.Value and res and #Sparks < 10 then
            local lines, ang = {}, {}
            for i = 1, 6 do lines[i] = D("Line", { Thickness = 1 }); ang[i] = math.random() * TAU end
            Sparks[#Sparks + 1] = { pos = hitPos, t0 = os.clock(), circle = D("Circle", { NumSides = 24, Filled = true }), lines = lines, ang = ang }
        end
        if Toggles.MuzzleFlash.Value and muzzle then
            local light = mk("PointLight", { Brightness = Options.FlashBright.Value, Range = 14, Color = Options.FlashColor.Value }, muzzle)
            task.delay(0.06, function() pcall(function() light:Destroy() end) end)
        end
    end

    local function renderTracers(cam)
        local dur = Options.TracerDur.Value
        for i = #Tracers, 1, -1 do
            local t = Tracers[i]
            local age = os.clock() - t.t0
            if age >= dur then
                for _, l in ipairs(t.lines) do killD(l) end
                for _, l in ipairs(t.glow) do killD(l) end
                table.remove(Tracers, i)
            else
                local alpha, col = 1 - age / dur, modeColor(Options.TracerColor.Value, i)
                local gcol = modeColor(Options.GlowTracerColor.Value, i)
                local sp = {}
                for k, p in ipairs(t.pts) do sp[k] = cam:WorldToViewportPoint(p) end
                for k, l in ipairs(t.lines) do
                    local a, b = sp[k], sp[k + 1]
                    local g = t.glow[k]
                    if a.Z > 0 and b.Z > 0 then
                        setLine(l, V2(a.X, a.Y), V2(b.X, b.Y), col, 2, alpha)
                        if g then setLine(g, V2(a.X, a.Y), V2(b.X, b.Y), gcol, 6, alpha * 0.25) end
                    else
                        l.Visible = false
                        if g then g.Visible = false end
                    end
                end
            end
        end
    end

    local function renderSparks(cam)
        local dur = 0.4
        for i = #Sparks, 1, -1 do
            local s = Sparks[i]
            local age = os.clock() - s.t0
            if age >= dur then
                killD(s.circle); for _, l in ipairs(s.lines) do killD(l) end
                table.remove(Sparks, i)
            else
                local f = age / dur
                local v = cam:WorldToViewportPoint(s.pos)
                local col = modeColor(Options.SparkColor.Value, i)
                if v.Z > 0 then
                    local p = V2(v.X, v.Y)
                    s.circle.Position = p; s.circle.Radius = 3 + f * 12; s.circle.Color = col; s.circle.Transparency = 1 - f; s.circle.Visible = true
                    for k, l in ipairs(s.lines) do
                        local d = V2(cos(s.ang[k]), sin(s.ang[k]))
                        setLine(l, p + d * (4 + f * 8), p + d * (8 + f * 22), col, 1, 1 - f)
                    end
                else
                    s.circle.Visible = false; for _, l in ipairs(s.lines) do l.Visible = false end
                end
            end
        end
    end

    local function addRing(pos)
        if #Rings >= 6 then return end
        Rings[#Rings + 1] = { pos = pos, t0 = os.clock(), c1 = D("Circle", { NumSides = 48, Filled = false, Thickness = 3 }),
            c2 = D("Circle", { NumSides = 48, Filled = true }) }
    end
    local function renderRings(cam, vp)
        local dur = 0.7
        for i = #Rings, 1, -1 do
            local r = Rings[i]
            local age = os.clock() - r.t0
            if age >= dur then
                killD(r.c1); killD(r.c2); table.remove(Rings, i)
            else
                local f = age / dur
                local c = vp * 0.5
                if r.pos then
                    local v = cam:WorldToViewportPoint(r.pos)
                    if v.Z > 0 then c = V2(v.X, v.Y) end
                end
                local col = modeColor(Options.KillColor.Value, i)
                r.c1.Position = c; r.c1.Radius = 10 + f * Options.KillSize.Value; r.c1.Color = col; r.c1.Transparency = 1 - f; r.c1.Visible = true
                r.c2.Position = c; r.c2.Radius = 6 + f * Options.KillSize.Value * 0.4; r.c2.Color = col; r.c2.Transparency = (1 - f) * 0.25; r.c2.Visible = true
            end
        end
    end

    ----------------------------------------------------------------------
    -- GUI: баннер смерти, виньетка
    ----------------------------------------------------------------------
    local Banner = {}
    do
        local sg = keepInst(mk("ScreenGui", { Name = rnd(10), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 998 }, guiParent))
        Banner.gui = sg
        Banner.frame = mk("Frame", { AnchorPoint = V2(0.5, 0), Position = UDim2.new(0.5, 0, 0.12, 0), Size = UDim2.fromOffset(380, 56),
            BackgroundColor3 = Color3.fromRGB(20, 20, 24), BackgroundTransparency = 1, BorderSizePixel = 0 }, sg)
        mk("UICorner", { CornerRadius = UDim.new(0, 10) }, Banner.frame)
        Banner.text = mk("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, TextTransparency = 1, Text = "",
            TextColor3 = Color3.fromRGB(255, 80, 80), Font = Enum.Font.GothamBold, TextSize = 22 }, Banner.frame)
    end
    local function showBanner(msg)
        Banner.text.Text = msg
        Banner.frame.BackgroundTransparency = 0.25
        Banner.text.TextTransparency = 0
        State.bannerId += 1
        local id = State.bannerId
        task.delay(2.5, function()
            if State.unloaded or State.bannerId ~= id then return end
            TweenService:Create(Banner.frame, TweenInfo.new(1), { BackgroundTransparency = 1 }):Play()
            TweenService:Create(Banner.text, TweenInfo.new(1), { TextTransparency = 1 }):Play()
        end)
    end

    local Vig = {}
    do
        local sg = keepInst(mk("ScreenGui", { Name = rnd(10), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 997, Enabled = false }, guiParent))
        Vig.gui = sg
        local function edge(pos, size, anchor, rotation)
            local f = mk("Frame", { Position = pos, Size = size, AnchorPoint = anchor, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0 }, sg)
            local g = mk("UIGradient", { Rotation = rotation }, f)
            return f, g
        end
        Vig.top, Vig.topG = edge(UDim2.fromScale(0, 0), UDim2.new(1, 0, 0.3, 0), V2(0, 0), 90)
        Vig.bot, Vig.botG = edge(UDim2.fromScale(0, 1), UDim2.new(1, 0, 0.3, 0), V2(0, 1), 270)
        Vig.left, Vig.leftG = edge(UDim2.fromScale(0, 0), UDim2.new(0.3, 0, 1, 0), V2(0, 0), 0)
        Vig.right, Vig.rightG = edge(UDim2.fromScale(1, 0), UDim2.new(0.3, 0, 1, 0), V2(1, 0), 180)
    end
    local function applyVignette()
        local s, i = Options.VigStrength.Value, Options.VigIntensity.Value
        Vig.top.Size = UDim2.new(1, 0, s, 0); Vig.bot.Size = UDim2.new(1, 0, s, 0)
        Vig.left.Size = UDim2.new(s, 0, 1, 0); Vig.right.Size = UDim2.new(s, 0, 1, 0)
        local seq = NumberSequence.new(1 - i, 1)
        for _, g in ipairs({ Vig.topG, Vig.botG, Vig.leftG, Vig.rightG }) do g.Transparency = seq end
        Vig.gui.Enabled = Toggles.VignetteEnabled.Value and not State.stealth
    end

    ----------------------------------------------------------------------
    -- Вотермарк в стиле темы библиотеки (карточка + вращающаяся рамка)
    ----------------------------------------------------------------------
    local WM_SEQ = ColorSequence.new({ ColorSequenceKeypoint.new(0, THEME.Accent), ColorSequenceKeypoint.new(0.5, THEME.Accent2), ColorSequenceKeypoint.new(1, THEME.Accent) })
    local WM = { tweens = {}, chips = {} }
    do
        WM.gui = keepInst(mk("ScreenGui", { Name = rnd(10), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 1000 }, guiParent))
        WM.shadow = mk("Frame", { Position = UDim2.fromOffset(12, 14), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
            BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.72, BorderSizePixel = 0 }, WM.gui)
        mk("UICorner", { CornerRadius = UDim.new(0, 14) }, WM.shadow)
        WM.card = mk("Frame", { Position = UDim2.fromOffset(-3, -3), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
            BackgroundColor3 = THEME.Main, BackgroundTransparency = 0.08, BorderSizePixel = 0, ClipsDescendants = true }, WM.shadow)
        mk("UICorner", { CornerRadius = UDim.new(0, 12) }, WM.card)
        WM.stroke = mk("UIStroke", { Thickness = 1.6, Color = Color3.new(1, 1, 1), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, WM.card)
        WM.strokeG = mk("UIGradient", { Color = WM_SEQ }, WM.stroke)
        mk("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0, 0.25) }, WM.card)

        local content = mk("Frame", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1 }, WM.card)
        mk("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 9), PaddingBottom = UDim.new(0, 11) }, content)
        mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10),
            VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }, content)
        WM.content = content

        WM.avatar = mk("ImageLabel", { Size = UDim2.fromOffset(34, 34), BackgroundColor3 = THEME.Main, LayoutOrder = 1 }, content)
        mk("UICorner", { CornerRadius = UDim.new(1, 0) }, WM.avatar)
        mk("UIStroke", { Thickness = 2, Color = THEME.Accent2 }, WM.avatar)

        WM.titleBox = mk("Frame", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, LayoutOrder = 2 }, content)
        mk("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, WM.titleBox)
        WM.title = mk("TextLabel", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1,
            Text = BRAND, TextColor3 = THEME.Font, Font = Enum.Font.GothamBlack, TextSize = 15, LayoutOrder = 1 }, WM.titleBox)
        WM.titleG = mk("UIGradient", { Color = WM_SEQ }, WM.title)
        WM.sub = mk("TextLabel", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1,
            Text = lp.DisplayName, TextColor3 = Color3.fromRGB(150, 150, 170), Font = Enum.Font.GothamMedium, TextSize = 11, LayoutOrder = 2 }, WM.titleBox)

        WM.div = mk("Frame", { Size = UDim2.fromOffset(1, 26), BackgroundColor3 = THEME.Outline, BorderSizePixel = 0, LayoutOrder = 3 }, content)

        local function chip(name, order)
            local f = mk("Frame", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundColor3 = Color3.new(1, 1, 1),
                BackgroundTransparency = 0.92, BorderSizePixel = 0, LayoutOrder = order }, content)
            mk("UICorner", { CornerRadius = UDim.new(0, 7) }, f)
            mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, f)
            local l = mk("TextLabel", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1,
                Text = "", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 13 }, f)
            WM.chips[name] = { frame = f, label = l }
        end
        chip("fps", 4); chip("ping", 5); chip("time", 6)

        WM.stripe = mk("Frame", { AnchorPoint = V2(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = Color3.new(1, 1, 1),
            BorderSizePixel = 0, ZIndex = 3 }, WM.card)
        WM.stripeG = mk("UIGradient", { Color = WM_SEQ }, WM.stripe)

        task.spawn(function()
            local ok, img = pcall(function()
                return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
            end)
            if ok and img and not State.unloaded then WM.avatar.Image = img end
        end)

        -- таскать карточку мышкой, только пока открыто меню, чтоб не мешать игре
        local dragging, dragStart, startPos = false, nil, nil
        connect(WM.card.InputBegan, function(i)
            if Library.Toggled and i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = true; dragStart = i.Position; startPos = WM.shadow.Position
            end
        end)
        connect(UIS.InputChanged, function(i)
            if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
                local d = i.Position - dragStart
                WM.shadow.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
            end
        end)
        connect(UIS.InputEnded, function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
        end)
    end

    local function wmAnimate()
        for _, t in ipairs(WM.tweens) do pcall(function() t:Cancel() end) end
        WM.tweens = {}
        WM.strokeG.Rotation = 0; WM.strokeG.Offset = V2(0, 0); WM.stripeG.Offset = V2(0, 0); WM.titleG.Offset = V2(0, 0)
        if Toggles.WMAnimate.Value and Toggles.WMEnabled.Value then
            local function play(obj, info, goal) local t = TweenService:Create(obj, info, goal); t:Play(); WM.tweens[#WM.tweens + 1] = t end
            play(WM.strokeG, TweenInfo.new(4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 })
            WM.stripeG.Offset = V2(-1, 0); WM.titleG.Offset = V2(-1, 0)
            play(WM.stripeG, TweenInfo.new(2.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Offset = V2(1, 0) })
            play(WM.titleG, TweenInfo.new(3, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Offset = V2(1, 0) })
        end
    end
    local State_WM_Preset = "Полный"
    local function applyWM()
        local p = Options.WMPreset.Value
        State_WM_Preset = p
        WM.gui.Enabled = Toggles.WMEnabled.Value and not State.stealth
        local full, compact = p == "Полный", p == "Компакт"
        WM.avatar.Visible = full
        WM.titleBox.Visible = full or compact
        WM.sub.Visible = full
        WM.div.Visible = full or compact
        WM.chips.time.frame.Visible = full
        WM.chips.ping.frame.Visible = full or compact
        WM.stripe.Visible = true
        wmAnimate()
    end
    local function statColor(v, good, mid, lowerIsBetter)
        if lowerIsBetter then
            if v <= good then return Color3.fromRGB(90, 255, 150) elseif v <= mid then return Color3.fromRGB(255, 210, 80) end
            return Color3.fromRGB(255, 90, 90)
        end
        if v >= good then return Color3.fromRGB(90, 255, 150) elseif v >= mid then return Color3.fromRGB(255, 210, 80) end
        return Color3.fromRGB(255, 90, 90)
    end
    local function updateWMText()
        local fps = math.floor(State.fps + 0.5)
        WM.chips.fps.label.Text = fps .. " FPS"
        WM.chips.fps.label.TextColor3 = statColor(fps, 60, 30, false)
        local ok, v = pcall(function() return Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
        if ok and v then
            local ms = math.floor(v + 0.5)
            WM.chips.ping.label.Text = ms .. " мс"
            WM.chips.ping.label.TextColor3 = statColor(ms, 60, 120, true)
        else
            WM.chips.ping.label.Text = "— мс"; WM.chips.ping.label.TextColor3 = Color3.fromRGB(150, 150, 170)
        end
        WM.chips.time.label.Text = os.date("%H:%M")
    end

    ----------------------------------------------------------------------
    -- Список активных фич справа (как HUD-листы в читерских клиентах на Minecraft)
    ----------------------------------------------------------------------
    local ArrayList = { gui = nil, holder = nil, entries = {} }
    local ARRAY_FEATURES = {
        { id = "ESPEnabled", label = "ESP" },
        { id = "VisCheck", label = "VIS CHECK" },
        { id = "ChamsEnabled", label = "ЧАМСЫ" },
        { id = "AimEnabled", label = "АИМБОТ" },
        { id = "SilentAimEnabled", label = "SILENT AIM" },
        { id = "RemoteSniffer", label = "СНИФЕР" },
        { id = "RadarEnabled", label = "РАДАР" },
        { id = "ArrowsEnabled", label = "СТРЕЛКИ" },
        { id = "CrossEnabled", label = "ПРИЦЕЛ" },
        { id = "FovEnabled", label = "FOV КРУГ" },
        { id = "ScopeEnabled", label = "СКОУП" },
        { id = "VignetteEnabled", label = "ВИНЬЕТКА" },
        { id = "Fullbright", label = "ФУЛБРАЙТ" },
        { id = "FreecamEnabled", label = "ФРИКАМ" },
        { id = "ZoomEnabled", label = "ЗУМ" },
        { id = "BulletTracer", label = "ТРАССЕР" },
        { id = "ImpactSparks", label = "ИСКРЫ" },
        { id = "MuzzleFlash", label = "ВСПЫШКА" },
        { id = "KillEffect", label = "КИЛЛ-ЭФФЕКТ" },
        { id = "DeathNotifier", label = "БАННЕР СМЕРТИ" },
    }
    do
        ArrayList.gui = keepInst(mk("ScreenGui", { Name = rnd(10), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 996 }, guiParent))
        ArrayList.holder = mk("Frame", { AnchorPoint = V2(1, 0), Position = UDim2.new(1, -10, 0, 20), AutomaticSize = Enum.AutomaticSize.XY,
            Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1 }, ArrayList.gui)
        mk("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Right,
            Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, ArrayList.holder)
    end
    local function arrayMakeEntry(order, label)
        local f = mk("Frame", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), BackgroundColor3 = THEME.Main,
            BackgroundTransparency = 0.18, BorderSizePixel = 0, LayoutOrder = order, ClipsDescendants = true }, ArrayList.holder)
        mk("UICorner", { CornerRadius = UDim.new(0, 5) }, f)
        mk("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = THEME.Accent, BorderSizePixel = 0 }, f)
        mk("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, f)
        mk("TextLabel", { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), Position = UDim2.fromOffset(4, 0),
            BackgroundTransparency = 1, Text = label, TextColor3 = THEME.Font, Font = Enum.Font.GothamBold, TextSize = 13 }, f)
        return f
    end
    local function arrayReposition()
        ArrayList.holder.Position = UDim2.new(1, -10, 0, radarTopY())
    end
    local function arrayUpdate()
        if not Toggles.ArrayListEnabled.Value then
            ArrayList.gui.Enabled = false
            return
        end
        ArrayList.gui.Enabled = not State.stealth
        for i, feat in ipairs(ARRAY_FEATURES) do
            local tg = Toggles[feat.id]
            local on = tg ~= nil and tg.Value
            local e = ArrayList.entries[feat.id]
            if on and not e then
                ArrayList.entries[feat.id] = arrayMakeEntry(i, feat.label)
            elseif not on and e then
                pcall(function() e:Destroy() end)
                ArrayList.entries[feat.id] = nil
            end
        end
    end

    ----------------------------------------------------------------------
    -- Мир: свет (устойчивый к сбросам игрой), туман, пост-эффекты, небо, вода
    ----------------------------------------------------------------------
    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    local WaterOrig = terrain and { c = terrain.WaterColor, t = terrain.WaterTransparency, s = terrain.WaterWaveSize, v = terrain.WaterWaveSpeed }
    local OrigClock = Lighting.ClockTime

    local LightSaved = {}
    local function fbActive()
        return Toggles.Fullbright.Value or Options.FullbrightKey:GetState()
    end
    local function lightingTick()
        local used = {}
        local function force(prop, val)
            used[prop] = true
            if LightSaved[prop] == nil then LightSaved[prop] = Lighting[prop] end
            if Lighting[prop] ~= val then Lighting[prop] = val end
        end
        if Toggles.LightOverride.Value then
            force("Brightness", Options.LBright.Value)
            force("Ambient", Options.LAmbient.Value)
            force("OutdoorAmbient", Options.LAmbient.Value)
            force("ExposureCompensation", Options.LExposure.Value)
            force("GlobalShadows", not Toggles.LNoShadows.Value)
        end
        if fbActive() then
            force("Brightness", Options.FBBright.Value)
            force("Ambient", Color3.new(1, 1, 1))
            force("OutdoorAmbient", Color3.new(1, 1, 1))
            force("GlobalShadows", false)
            if not Toggles.TimeCycle.Value then force("ClockTime", Options.FBTime.Value) end
            if Toggles.FBNoFog.Value and not Toggles.FogOverride.Value then force("FogEnd", 1e6); force("FogStart", 1e6 - 1) end
        end
        if Toggles.FogOverride.Value then
            force("FogColor", Options.FogColor.Value)
            force("FogStart", Options.FogStart.Value)
            force("FogEnd", Options.FogEnd.Value)
        end
        if Toggles.TimeCycle.Value then force("ClockTime", (os.clock() * Options.TimeSpeed.Value) % 24) end
        for p, v in pairs(LightSaved) do
            if not used[p] then
                pcall(function() Lighting[p] = v end)
                LightSaved[p] = nil
            end
        end
    end
    local lightBusy = false
    local function lightingTickSafe()
        if lightBusy or State.unloaded then return end
        lightBusy = true
        safe("light", lightingTick)
        lightBusy = false
    end
    local function releaseLighting()
        for p, v in pairs(LightSaved) do
            pcall(function() Lighting[p] = v end)
            LightSaved[p] = nil
        end
    end

    local FX = {}
    local function fx(class)
        local o = FX[class]
        if o and o.Parent then return o end
        o = Instance.new(class); o.Name = rnd(8); o.Parent = Lighting; FX[class] = o
        return o
    end
    local function killFx(class)
        local o = FX[class]
        if o then pcall(function() o:Destroy() end); FX[class] = nil end
    end
    local CCPresets = {
        ["Кино"] = { Saturation = -0.12, Contrast = 0.22, Brightness = -0.02, TintColor = Color3.fromRGB(255, 240, 225) },
        ["Неон"] = { Saturation = 0.7, Contrast = 0.3, Brightness = 0, TintColor = Color3.fromRGB(235, 215, 255) },
        ["Старая плёнка"] = { Saturation = -0.75, Contrast = 0.15, Brightness = 0.03, TintColor = Color3.fromRGB(255, 236, 200) },
    }
    local function applyFX()
        if Toggles.BloomOn.Value then
            local o = fx("BloomEffect"); o.Intensity = Options.BloomInt.Value; o.Size = Options.BloomSize.Value; o.Threshold = Options.BloomThr.Value
        else killFx("BloomEffect") end
        if Toggles.BlurOn.Value then fx("BlurEffect").Size = Options.BlurSize.Value else killFx("BlurEffect") end
        if Toggles.DofOn.Value then
            local o = fx("DepthOfFieldEffect")
            o.FocusDistance = Options.DofFocus.Value; o.InFocusRadius = Options.DofRadius.Value
            o.NearIntensity = Options.DofNear.Value; o.FarIntensity = Options.DofFar.Value
        else killFx("DepthOfFieldEffect") end
        if Toggles.CCOn.Value then
            local o = fx("ColorCorrectionEffect")
            local p = CCPresets[Options.CCStyle.Value]
            if p then
                o.Saturation = p.Saturation; o.Contrast = p.Contrast; o.Brightness = p.Brightness; o.TintColor = p.TintColor
            else
                o.Saturation = Options.CCSat.Value; o.Contrast = Options.CCCon.Value; o.Brightness = Options.CCBri.Value; o.TintColor = Options.CCTint.Value
            end
        else killFx("ColorCorrectionEffect") end
        if Toggles.RaysOn.Value then
            local o = fx("SunRaysEffect"); o.Intensity = Options.RaysInt.Value; o.Spread = Options.RaysSpread.Value
        else killFx("SunRaysEffect") end
    end

    local SkyState = { ours = nil, stash = {}, rotBad = false }
    local function skyAsset(s)
        s = (tostring(s or ""):gsub("%s+", ""))
        if s == "" then return "" end
        if s:match("^%d+$") then return "rbxassetid://" .. s end
        return s
    end
    local function restoreSky()
        if SkyState.ours then pcall(function() SkyState.ours:Destroy() end); SkyState.ours = nil end
        for _, s in ipairs(SkyState.stash) do pcall(function() s.Parent = Lighting end) end
        SkyState.stash = {}
    end
    local function applySky()
        if not Toggles.SkyOn.Value then restoreSky() return end
        if not (SkyState.ours and SkyState.ours.Parent) then
            for _, s in ipairs(Lighting:GetChildren()) do
                if s:IsA("Sky") then SkyState.stash[#SkyState.stash + 1] = s; s.Parent = nil end
            end
            SkyState.ours = mk("Sky", { Name = rnd(8) }, Lighting)
        end
        local o = SkyState.ours
        o.SkyboxBk = skyAsset(Options.SkyBk.Value); o.SkyboxFt = skyAsset(Options.SkyFt.Value)
        o.SkyboxLf = skyAsset(Options.SkyLf.Value); o.SkyboxRt = skyAsset(Options.SkyRt.Value)
        o.SkyboxUp = skyAsset(Options.SkyUp.Value); o.SkyboxDn = skyAsset(Options.SkyDn.Value)
    end

    local Atmo = { obj = nil, created = false }
    local function atmoStart()
        local a = Lighting:FindFirstChildOfClass("Atmosphere")
        if a then
            Atmo.obj = a; Atmo.created = false; Atmo.oc = a.Color; Atmo.od = a.Decay
        else
            Atmo.obj = mk("Atmosphere", { Name = rnd(8) }, Lighting); Atmo.created = true
        end
    end
    local function atmoStop()
        if Atmo.obj then
            if Atmo.created then pcall(function() Atmo.obj:Destroy() end)
            elseif Atmo.oc then pcall(function() Atmo.obj.Color = Atmo.oc; Atmo.obj.Decay = Atmo.od end) end
        end
        Atmo.obj = nil
    end

    local function applyWater()
        if not terrain then return end
        if Toggles.WaterOn.Value then
            terrain.WaterColor = Options.WaterColor.Value; terrain.WaterTransparency = Options.WaterTransp.Value
            terrain.WaterWaveSize = Options.WaterWave.Value; terrain.WaterWaveSpeed = Options.WaterSpeed.Value
        else
            terrain.WaterColor = WaterOrig.c; terrain.WaterTransparency = WaterOrig.t
            terrain.WaterWaveSize = WaterOrig.s; terrain.WaterWaveSpeed = WaterOrig.v
        end
    end

    ----------------------------------------------------------------------
    -- Фрикам
    ----------------------------------------------------------------------
    local Free = { on = false, pos = Vector3.zero, pitch = 0, yaw = 0, saved = nil, root = nil, wasAnchored = false }
    local FREE_KEYS = { Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Q, Enum.KeyCode.E,
        Enum.KeyCode.Space, Enum.KeyCode.LeftShift, Enum.KeyCode.LeftControl, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right }

    local function freecamStart(cam)
        if Free.on then return end
        Free.on = true
        Free.saved = { type = cam.CameraType, subject = cam.CameraSubject, mb = UIS.MouseBehavior }
        local look = cam.CFrame.LookVector
        Free.yaw = math.atan2(-look.X, -look.Z)
        Free.pitch = math.asin(math.clamp(look.Y, -1, 1))
        Free.pos = cam.CFrame.Position
        cam.CameraType = Enum.CameraType.Scriptable
        pcall(function()
            CAS:BindActionAtPriority("VS_FreecamSink", function() return Enum.ContextActionResult.Sink end,
                false, Enum.ContextActionPriority.High.Value, unpack(FREE_KEYS))
        end)
        Free.root = nil
        if Toggles.FreeFreeze.Value and lpRoot then
            Free.root = lpRoot; Free.wasAnchored = lpRoot.Anchored
            pcall(function() lpRoot.Anchored = true end)
        end
    end
    local function freecamStop()
        if not Free.on then return end
        Free.on = false
        pcall(function() CAS:UnbindAction("VS_FreecamSink") end)
        local cam = Workspace.CurrentCamera
        if cam and Free.saved then
            cam.CameraType = Free.saved.type
            if Free.saved.subject then cam.CameraSubject = Free.saved.subject end
        end
        pcall(function() UIS.MouseBehavior = Enum.MouseBehavior.Default end)
        if Free.root then pcall(function() Free.root.Anchored = Free.wasAnchored end); Free.root = nil end
        Free.saved = nil
    end
    local function freecamUpdate(cam, dt)
        local menu = Library.Toggled
        local typing = UIS:GetFocusedTextBox() ~= nil
        UIS.MouseBehavior = menu and Enum.MouseBehavior.Default or Enum.MouseBehavior.LockCenter
        if not menu then
            local d = UIS:GetMouseDelta()
            local k = Options.FreeSens.Value * 0.0025
            Free.yaw -= d.X * k
            Free.pitch = math.clamp(Free.pitch - d.Y * k, -1.55, 1.55)
        end
        local rotCF = CFrame.fromEulerAnglesYXZ(Free.pitch, Free.yaw, 0)
        local mv = Vector3.zero
        if not typing then
            local function down(k) return UIS:IsKeyDown(k) end
            if down(Enum.KeyCode.W) then mv += Vector3.new(0, 0, -1) end
            if down(Enum.KeyCode.S) then mv += Vector3.new(0, 0, 1) end
            if down(Enum.KeyCode.A) then mv += Vector3.new(-1, 0, 0) end
            if down(Enum.KeyCode.D) then mv += Vector3.new(1, 0, 0) end
            if down(Enum.KeyCode.E) or down(Enum.KeyCode.Space) then mv += Vector3.new(0, 1, 0) end
            if down(Enum.KeyCode.Q) or down(Enum.KeyCode.LeftControl) then mv += Vector3.new(0, -1, 0) end
        end
        if mv.Magnitude > 0 then
            local speed = Options.FreeSpeed.Value
            if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then speed *= Options.FreeBoost.Value end
            Free.pos += rotCF:VectorToWorldSpace(mv.Unit) * speed * dt
        end
        cam.CFrame = CFrame.new(Free.pos) * rotCF
    end

    ----------------------------------------------------------------------
    -- UI
    ----------------------------------------------------------------------
    pcall(function()
        ThemeManager:SetDefaultTheme({
            BackgroundColor = THEME.Background, MainColor = THEME.Main, AccentColor = THEME.Accent,
            OutlineColor = THEME.Outline, FontColor = THEME.Font,
        })
    end)

    local Window = Library:CreateWindow({ Title = BRAND, Footer = "Obsidian | Potassium | сборка на отъебись, но работает",
        NotifySide = "Right", ShowCustomCursor = false, Center = true, AutoShow = true })
    local Tabs = {
        ESP = Window:AddTab("ESP (подглядка)", "eye"),
        Combat = Window:AddTab("Бойня", "crosshair"),
        Extras = Window:AddTab("Хуйня и приколы", "sparkles"),
        World = Window:AddTab("Мир (ломаем нахуй)", "globe"),
        UI = Window:AddTab("Настройки меню", "settings"),
    }

    -- ESP
    do
        local G = Tabs.ESP:AddLeftGroupbox("Палим игроков")
        G:AddToggle("ESPEnabled", { Text = "Врубить ESP нахуй", Default = false })
        G:AddToggle("TeamCheck", { Text = "Своих не палим", Default = false })
        G:AddSlider("MaxDist", { Text = "Дальность (чтоб не светить пол-карты)", Default = 1500, Min = 50, Max = 5000, Rounding = 0, Suffix = " ст." })
        G:AddDropdown("HiddenPlayers", { Text = "Скрыть этих рыл", Values = { "-" }, Default = {}, Multi = true })
        G:AddDivider()
        G:AddDropdown("ColorMode", { Text = "Режим цвета", Values = { "Статичный", "Радуга (по времени)", "Радуга (по игрокам)" }, Default = 1 })
        G:AddSlider("RGBSpeed", { Text = "Скорость радуги", Default = 1, Min = 0.1, Max = 5, Rounding = 1 })
        G:AddLabel("Цвет бокса"):AddColorPicker("ESPColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Бокс" })
        G:AddLabel("Цвет ника"):AddColorPicker("NameESPColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Ник" })
        G:AddLabel("Цвет дистанции"):AddColorPicker("DistESPColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Дистанция" })
        G:AddLabel("Цвет скелета"):AddColorPicker("SkeletonESPColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Скелет" })
        G:AddLabel("Цвет точки на башке"):AddColorPicker("HeadESPColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Голова" })
        G:AddLabel("Цвет трейсера"):AddColorPicker("TracerColor", { Default = Color3.fromRGB(255, 220, 90), Title = "Трейсер" })
        G:AddDivider()
        G:AddDropdown("ColorPreset", { Text = "Пресет цвета, для ленивых", Values = { "Зелёный", "Красный", "Голубой", "Маджента", "Жёлтый", "Оранжевый", "Синий", "Розовый", "Белый", "Лайм" }, Default = 1 })
        G:AddButton({ Text = "Закрасить всё одним цветом", Func = function()
            local map = { ["Зелёный"] = Color3.fromRGB(0, 255, 90), ["Красный"] = Color3.fromRGB(255, 50, 50), ["Голубой"] = Color3.fromRGB(0, 230, 255),
                ["Маджента"] = Color3.fromRGB(255, 0, 220), ["Жёлтый"] = Color3.fromRGB(255, 235, 0), ["Оранжевый"] = Color3.fromRGB(255, 140, 0),
                ["Синий"] = Color3.fromRGB(60, 110, 255), ["Розовый"] = Color3.fromRGB(255, 130, 190), ["Белый"] = Color3.new(1, 1, 1), ["Лайм"] = Color3.fromRGB(170, 255, 0) }
            local col = map[Options.ColorPreset.Value]
            if not col then return end
            for _, id in ipairs({ "ESPColor", "NameESPColor", "DistESPColor", "SkeletonESPColor", "HeadESPColor", "TracerColor", "CrossColor", "HitColor", "ChamsColorA", "GlowESPColor", "GlowAimColor", "GlowTracerColor" }) do
                local o = Options[id]
                if o then
                    local ok = pcall(function() o:SetValueRGB(col) end)
                    if not ok then pcall(function() o:SetValue(col) end) end
                end
            end
        end })

        local VC = Tabs.ESP:AddLeftGroupbox("Проверка видимости (vis check)")
        VC:AddToggle("VisCheck", { Text = "Мигать по видимости, а не фиксированным цветом", Default = false,
            Tooltip = "Цвет бокса плавно едет между 'не видно' и 'видно' по рейкасту. Жрёт лишний рейкаст на каждую цель — на забитых серверах может просадить FPS." })
        VC:AddLabel("Цвет когда НЕ видно (стена/угол)"):AddColorPicker("HiddenColor", { Default = Color3.fromRGB(255, 50, 50), Title = "Не видно" })
        VC:AddLabel("Цвет когда ВИДНО (можно стрелять)"):AddColorPicker("VisibleColor", { Default = Color3.fromRGB(0, 255, 90), Title = "Видно" })
        VC:AddSlider("VisCheckSpeed", { Text = "Скорость перехода (больше = резче мигает)", Default = 8, Min = 0.5, Max = 25, Rounding = 1 })

        local E = Tabs.ESP:AddRightGroupbox("Что рисуем на теле")
        E:AddToggle("BoxESP", { Text = "Коробка вокруг тела", Default = true })
        E:AddDropdown("BoxStyle", { Text = "Стиль коробки", Values = { "Полный", "Уголки" }, Default = 2 })
        E:AddToggle("BoxFill", { Text = "Залить коробку", Default = false })
        E:AddDropdown("FillStyle", { Text = "Чем заливать", Values = { "Сплошная", "Полоски" }, Default = 1 })
        E:AddSlider("FillOpacity", { Text = "Прозрачность заливки", Default = 0.2, Min = 0.05, Max = 1, Rounding = 2 })
        E:AddSlider("ScanCount", { Text = "Сколько полосок", Default = 10, Min = 4, Max = SCAN_MAX, Rounding = 0 })
        E:AddToggle("GlowESP", { Text = "Свечение вокруг коробки", Default = false, Tooltip = "Мягкая подсветка толстыми полупрозрачными контурами. Дёшево по FPS, не 384 линии как было раньше." })
        E:AddLabel("Цвет свечения"):AddColorPicker("GlowESPColor", { Default = Color3.fromRGB(140, 100, 255), Title = "Свечение ESP" })
        E:AddSlider("GlowESPLayers", { Text = "Слоёв свечения", Default = 2, Min = 1, Max = 3, Rounding = 0 })
        E:AddSlider("GlowESPSpread", { Text = "Размах свечения", Default = 2, Min = 1, Max = 8, Rounding = 0 })
        E:AddToggle("HealthESP", { Text = "Полоска хп", Default = true })
        E:AddToggle("HealthText", { Text = "Циферки хп рядом с полоской", Default = true })
        E:AddToggle("NameESP", { Text = "Ник пидораса", Default = true })
        E:AddToggle("DistESP", { Text = "Дистанция в студах", Default = false })
        E:AddToggle("ToolESP", { Text = "Что у него в руках", Default = false })
        E:AddToggle("HeadESP", { Text = "Точка прямо на тыкве", Default = false })
        E:AddToggle("SkeletonESP", { Text = "Скелет (кости)", Default = false })
        E:AddToggle("TracerESP", { Text = "Трейсер (нитка до цели)", Default = false })
        E:AddDropdown("TracerOrigin", { Text = "Откуда тянуть нитку", Values = { "Снизу", "Центр", "Сверху", "Мышь" }, Default = 1 })

        local C = Tabs.ESP:AddLeftGroupbox("Чамсы (видно сквозь стены)")
        C:AddToggle("ChamsEnabled", { Text = "Врубить чамсы", Default = false })
        C:AddDropdown("ChamsMethod", { Text = "Метод", Values = { "Highlight", "Неон", "Плашка" }, Default = 1, Tooltip = "Неон = светящийся контур с еле заметной заливкой" })
        C:AddToggle("ChamsThrough", { Text = "Видно сквозь стены, да-да", Default = true })
        C:AddToggle("ChamsGradient", { Text = "Пульсировать между A и B", Default = false })
        C:AddLabel("Цвет A"):AddColorPicker("ChamsColorA", { Default = Color3.fromRGB(255, 60, 60), Title = "Чамсы A" })
        C:AddLabel("Цвет B / контур"):AddColorPicker("ChamsColorB", { Default = Color3.fromRGB(60, 140, 255), Title = "Чамсы B" })
        C:AddSlider("ChamsSpeed", { Text = "Скорость пульса", Default = 2, Min = 0.2, Max = 10, Rounding = 1 })
        C:AddSlider("ChamsFill", { Text = "Прозрачность заливки", Default = 0.5, Min = 0, Max = 1, Rounding = 2 })
        C:AddSlider("ChamsOutline", { Text = "Прозрачность контура", Default = 0, Min = 0, Max = 1, Rounding = 2 })

        local P = Tabs.ESP:AddRightGroupbox("Чтоб не лагало")
        P:AddToggle("AutoLowFPS", { Text = "Само гасить чамсы/скелет/vis-check на лагах", Default = true })
        P:AddSlider("LowFPS", { Text = "Порог FPS (ниже — вырубаем нахуй)", Default = 30, Min = 10, Max = 60, Rounding = 0 })
    end

    -- Бойня
    do
        local A = Tabs.Combat:AddLeftGroupbox("Аимбот")
        A:AddToggle("AimEnabled", { Text = "Врубить аимбот", Default = false })
        A:AddLabel("Кнопка наводки"):AddKeyPicker("AimKey", { Default = "C", Mode = "Hold", Text = "Аим", NoUI = false })
        A:AddDropdown("AimTarget", { Text = "Куда целимся", Values = { "Голова", "Торс", "Ближайшая" }, Default = 1 })
        A:AddSlider("AimFov", { Text = "FOV аима (радиус захвата)", Default = 120, Min = 20, Max = 600, Rounding = 0, Suffix = " px" })
        A:AddSlider("AimSmooth", { Text = "Плавность (больше = медленнее крутит)", Default = 1.5, Min = 0, Max = 20, Rounding = 1 })
        A:AddSlider("AimDist", { Text = "Макс. дистанция", Default = 1000, Min = 50, Max = 5000, Rounding = 0, Suffix = " ст." })
        A:AddToggle("AimTeam", { Text = "Своих не трогаем", Default = true })
        A:AddToggle("AimVis", { Text = "Только если реально видно (рейкаст)", Default = true })
        A:AddToggle("AimWall", { Text = "Рисовать линию до цели", Default = false })
        A:AddLabel("Цвет цели"):AddColorPicker("AimColor", { Default = Color3.fromRGB(255, 80, 80), Title = "Цель аима" })

        local V = Tabs.Combat:AddRightGroupbox("Визуал аима")
        V:AddToggle("AimShowFov", { Text = "Рисовать круг FOV", Default = true })
        V:AddToggle("AimFovGrad", { Text = "Радужный круг", Default = true })
        V:AddToggle("AimFovGlow", { Text = "Свечение круга", Default = true })
        V:AddLabel("Цвет свечения"):AddColorPicker("GlowAimColor", { Default = Color3.fromRGB(255, 80, 80), Title = "Свечение аима" })
        V:AddSlider("AimFovGlowLayers", { Text = "Слоёв свечения", Default = 2, Min = 1, Max = 3, Rounding = 0 })
        V:AddSlider("AimFovGlowSpread", { Text = "Размах свечения", Default = 2, Min = 1, Max = 8, Rounding = 0 })
        V:AddSlider("AimFovThick", { Text = "Толщина круга", Default = 2, Min = 1, Max = 6, Rounding = 0 })
        V:AddSlider("AimFovSeg", { Text = "Гладкость круга", Default = 64, Min = 16, Max = 128, Rounding = 0 })
        V:AddToggle("AimFovPulse", { Text = "Пульс, когда цель поймана", Default = true })
        V:AddSlider("AimFovPulseAmp", { Text = "Сила пульса", Default = 6, Min = 0, Max = 40, Rounding = 0, Suffix = " px" })

        local SM = Tabs.Combat:AddRightGroupbox("Silent Aim (АК-74, под эту игру)")
        SM:AddToggle("SilentAimEnabled", { Text = "Врубить Silent Aim", Default = false,
            Tooltip = "Подменяет аргументы ArmoWeaponRemote:FireServer при экипированном AK-74. Пока не настроен ArgsTransform — тупо пропускает вызов как есть и шлёт одно уведомление." })
        SM:AddToggle("RemoteSniffer", { Text = "Снифер ремоутов (печатает в F9, для настройки)", Default = false,
            Tooltip = "Логирует КАЖДЫЙ FireServer в консоль: имя ремоута + типы и значения аргументов. Включи, выстрели из AK-74, скопируй строку из консоли и пришли мне — впишу реальную подмену." })
        SM:AddSlider("SilentAimDist", { Text = "Макс. дистанция", Default = 1000, Min = 50, Max = 5000, Rounding = 0, Suffix = " ст." })
        SM:AddToggle("SilentAimTeam", { Text = "Своих не трогаем", Default = true })
        SM:AddToggle("SilentAimVis", { Text = "Только если видно", Default = false })
        SM:AddLabel("Цвет круга"):AddColorPicker("SilentAimColor", { Default = Color3.fromRGB(255, 50, 50), Title = "Silent Aim" })
        SM:AddDivider()
        SM:AddToggle("SilentAimShowFov", { Text = "Рисовать круг Silent FOV", Default = true })
        SM:AddToggle("SilentAimGrad", { Text = "Градиент круга", Default = true })
        SM:AddDropdown("SilentAimGradStyle", { Text = "Стиль градиента", Values = { "Радуга", "Огонь", "Лёд", "Токсик", "Закат", "Пульс" }, Default = 1 })
        SM:AddSlider("SilentAimFov", { Text = "Радиус FOV", Default = 150, Min = 20, Max = 800, Rounding = 0, Suffix = " px" })
        SM:AddSlider("SilentAimThick", { Text = "Толщина", Default = 1, Min = 1, Max = 6, Rounding = 0 })
        SM:AddSlider("SilentAimSeg", { Text = "Гладкость", Default = 64, Min = 16, Max = 128, Rounding = 0 })
        SM:AddDivider()
        SM:AddToggle("SilentAimGlow", { Text = "Свечение круга", Default = false })
        SM:AddSlider("SilentAimGlowLayers", { Text = "Слоёв свечения", Default = 2, Min = 1, Max = 3, Rounding = 0 })
        SM:AddSlider("SilentAimGlowSpread", { Text = "Размах свечения", Default = 2, Min = 1, Max = 8, Rounding = 0 })
    end

    -- Хуйня и приколы
    do
        local K0 = Tabs.Extras:AddLeftGroupbox("Камера")
        K0:AddToggle("FreecamEnabled", { Text = "Разрешить фрикам (дух вылетает из тела)", Default = false, Tooltip = "Без этой галки бинд ничего не делает" })
        K0:AddLabel("Бинд фрикама"):AddKeyPicker("FreecamKey", { Default = "F4", Mode = "Toggle", Text = "Фрикам", NoUI = false })
        K0:AddSlider("FreeSpeed", { Text = "Скорость полёта", Default = 60, Min = 5, Max = 400, Rounding = 0, Suffix = " ст/с" })
        K0:AddSlider("FreeBoost", { Text = "Ускорение на Shift (турбо, x)", Default = 3, Min = 1, Max = 10, Rounding = 1 })
        K0:AddSlider("FreeSens", { Text = "Чувствительность мыши", Default = 1, Min = 0.2, Max = 4, Rounding = 2 })
        K0:AddToggle("FreeFreeze", { Text = "Заморозить тело, пока летаешь призраком", Default = true, Tooltip = "Чтоб тебя не отхуярили, пока ты где-то летаешь. Работает только локально у тебя." })
        K0:AddDivider()
        K0:AddToggle("ZoomEnabled", { Text = "Зум по кнопке", Default = true })
        K0:AddLabel("Кнопка зума"):AddKeyPicker("ZoomKey", { Default = "V", Mode = "Hold", Text = "Зум", NoUI = false })
        K0:AddSlider("ZoomFOV", { Text = "FOV при зуме (меньше = ближе)", Default = 25, Min = 5, Max = 70, Rounding = 0, Suffix = " °" })
        K0:AddSlider("ZoomSpeed", { Text = "Плавность зума", Default = 12, Min = 2, Max = 40, Rounding = 0 })
        K0:AddToggle("FOVOverride", { Text = "Свой FOV камеры (без зума)", Default = false })
        K0:AddSlider("CameraFOV", { Text = "FOV камеры", Default = 70, Min = 30, Max = 120, Rounding = 0, Suffix = " °" })

        local X = Tabs.Extras:AddLeftGroupbox("Прицел")
        X:AddToggle("CrossEnabled", { Text = "Свой прицел вместо игрового", Default = false })
        X:AddDropdown("CrossStyle", { Text = "Стиль", Values = { "Точка+круг", "Крест", "T", "Y", "Снежинка", "Пунктирный круг" }, Default = 2 })
        X:AddSlider("CrossSize", { Text = "Размер", Default = 8, Min = 2, Max = 40, Rounding = 0 })
        X:AddSlider("CrossGap", { Text = "Дырка в центре", Default = 4, Min = 0, Max = 30, Rounding = 0 })
        X:AddSlider("CrossThick", { Text = "Толщина", Default = 1, Min = 1, Max = 4, Rounding = 0 })
        X:AddToggle("CrossOutline", { Text = "Чёрная обводка (видно на всём)", Default = true })
        X:AddToggle("CrossDynamic", { Text = "Расходится при беге", Default = true })
        X:AddSlider("CrossDynK", { Text = "Сила расхождения", Default = 0.15, Min = 0, Max = 1, Rounding = 2 })
        X:AddLabel("Цвет"):AddColorPicker("CrossColor", { Default = Color3.fromRGB(0, 255, 90), Title = "Прицел" })

        local H = Tabs.Extras:AddLeftGroupbox("Хитмаркер / попадания")
        H:AddToggle("HitEnabled", { Text = "Хитмаркер на глазок", Default = false, Tooltip = "Срабатывает, когда у кого-то падает хп, а ты в этот момент жмёшь ЛКМ. Не 100% точно, это эвристика, а не чтение урона с сервера." })
        H:AddDropdown("HitStyle", { Text = "Стиль", Values = { "X", "Круг", "Звезда", "Квадрат" }, Default = 1 })
        H:AddSlider("HitSize", { Text = "Размер", Default = 10, Min = 4, Max = 30, Rounding = 0 })
        H:AddSlider("HitDur", { Text = "Длительность", Default = 0.35, Min = 0.1, Max = 1, Rounding = 2, Suffix = " с" })
        H:AddLabel("Цвет"):AddColorPicker("HitColor", { Default = Color3.new(1, 1, 1), Title = "Хитмаркер" })
        H:AddToggle("ImpactSparks", { Text = "Искры в точке попадания", Default = false })
        H:AddLabel("Цвет искр"):AddColorPicker("SparkColor", { Default = Color3.fromRGB(255, 200, 60), Title = "Искры" })

        local T = Tabs.Extras:AddRightGroupbox("Трассеры / вспышка ствола")
        T:AddToggle("BulletTracer", { Text = "Трассер пули с провисом", Default = false })
        T:AddSlider("TracerDrop", { Text = "Провис (сила гравитации на вид)", Default = 3, Min = 0, Max = 15, Rounding = 1, Suffix = " ст." })
        T:AddSlider("TracerDur", { Text = "Сколько живёт", Default = 0.6, Min = 0.1, Max = 3, Rounding = 1, Suffix = " с" })
        T:AddToggle("TracerGlow", { Text = "Свечение трассера", Default = false })
        T:AddLabel("Цвет свечения"):AddColorPicker("GlowTracerColor", { Default = Color3.fromRGB(255, 255, 255), Title = "Свечение трассера" })
        T:AddLabel("Цвет трассера"):AddColorPicker("TracerColor", { Default = Color3.fromRGB(255, 220, 90), Title = "Трассер" })
        T:AddToggle("MuzzleFlash", { Text = "Вспышка у ствола", Default = false, Tooltip = "Нужен Tool с Attachment по имени Muzzle" })
        T:AddSlider("FlashBright", { Text = "Яркость вспышки", Default = 6, Min = 1, Max = 20, Rounding = 0 })
        T:AddLabel("Цвет вспышки"):AddColorPicker("FlashColor", { Default = Color3.fromRGB(255, 200, 120), Title = "Вспышка" })

        local S = Tabs.Extras:AddRightGroupbox("Экран")
        S:AddToggle("FovEnabled", { Text = "Круг на экране", Default = false })
        S:AddToggle("FovGradient", { Text = "Градиент", Default = true })
        S:AddDropdown("FovGradStyle", { Text = "Стиль градиента", Values = { "Радуга", "Огонь", "Лёд", "Токсик", "Закат", "Пульс" }, Default = 1 })
        S:AddToggle("FovMouse", { Text = "Следует за мышью", Default = false })
        S:AddSlider("FovRadius", { Text = "Радиус", Default = 150, Min = 20, Max = 600, Rounding = 0 })
        S:AddSlider("FovThick", { Text = "Толщина", Default = 1, Min = 1, Max = 4, Rounding = 0 })
        S:AddToggle("FovGlow", { Text = "Свечение", Default = false })
        S:AddSlider("FovGlowLayers", { Text = "Слоёв свечения", Default = 2, Min = 1, Max = 3, Rounding = 0 })
        S:AddSlider("FovGlowSpread", { Text = "Размах свечения", Default = 3, Min = 1, Max = 8, Rounding = 0 })
        S:AddSlider("FovSegments", { Text = "Гладкость", Default = 64, Min = 24, Max = 128, Rounding = 0 })
        S:AddLabel("Цвет (без градиента)"):AddColorPicker("FovColor", { Default = Color3.new(1, 1, 1), Title = "Круг" })
        S:AddDivider()
        S:AddToggle("ScopeEnabled", { Text = "Оверлей прицела (скоуп)", Default = false })
        S:AddLabel("Кнопка скоупа"):AddKeyPicker("ScopeKey", { Default = "Z", Mode = "Hold", Text = "Скоуп", NoUI = false })
        S:AddSlider("ScopeRadius", { Text = "Радиус скоупа", Default = 260, Min = 80, Max = 600, Rounding = 0 })
        S:AddSlider("ScopeOpacity", { Text = "Непрозрачность скоупа", Default = 0.9, Min = 0.3, Max = 1, Rounding = 2 })
        S:AddDivider()
        S:AddToggle("VignetteEnabled", { Text = "Виньетка (кино-рамка по краям)", Default = false })
        S:AddSlider("VigStrength", { Text = "Размер виньетки", Default = 0.25, Min = 0.05, Max = 0.5, Rounding = 2 })
        S:AddSlider("VigIntensity", { Text = "Тёмность виньетки", Default = 0.6, Min = 0.1, Max = 1, Rounding = 2 })

        local K = Tabs.Extras:AddRightGroupbox("Радар / стрелки / киллы")
        K:AddToggle("RadarEnabled", { Text = "Радар в углу", Default = false })
        K:AddSlider("RadarSize", { Text = "Размер радара", Default = 150, Min = 100, Max = 300, Rounding = 0 })
        K:AddSlider("RadarRange", { Text = "Радиус охвата", Default = 300, Min = 50, Max = 2000, Rounding = 0, Suffix = " ст." })
        K:AddLabel("Рамка радара"):AddColorPicker("RadarColor", { Default = Color3.fromRGB(150, 60, 255), Title = "Рамка" })
        K:AddLabel("Точки игроков"):AddColorPicker("RadarPlayerColor", { Default = Color3.fromRGB(255, 60, 60), Title = "Точки" })
        K:AddDivider()
        K:AddToggle("ArrowsEnabled", { Text = "Стрелки на тех, кто за спиной", Default = false })
        K:AddSlider("ArrowsRadius", { Text = "Расстояние от центра", Default = 200, Min = 50, Max = 600, Rounding = 0 })
        K:AddSlider("ArrowsThickness", { Text = "Толщина стрелок", Default = 2, Min = 1, Max = 6, Rounding = 0 })
        K:AddLabel("Цвет стрелок"):AddColorPicker("ArrowsColor", { Default = Color3.fromRGB(255, 50, 50), Title = "Стрелки" })
        K:AddDivider()
        K:AddToggle("KillEffect", { Text = "Кольцо, когда рядом кого-то грохнули", Default = false })
        K:AddSlider("KillRadius", { Text = "Макс. дистанция", Default = 200, Min = 20, Max = 1000, Rounding = 0, Suffix = " ст." })
        K:AddSlider("KillSize", { Text = "Размер кольца", Default = 160, Min = 40, Max = 400, Rounding = 0, Suffix = " px" })
        K:AddLabel("Цвет кольца"):AddColorPicker("KillColor", { Default = Color3.fromRGB(255, 70, 70), Title = "Кольцо" })
        K:AddToggle("DeathNotifier", { Text = "Баннер «тебя наказали»", Default = false })
    end

    -- Мир
    do
        local B = Tabs.World:AddLeftGroupbox("Фулбрайт (нахуй темноту)")
        B:AddToggle("Fullbright", { Text = "Фулбрайт (свет на всю котлету)", Default = false, Tooltip = "Белый ambient, отключает тени, фиксирует время. Видно любую подворотню." })
        B:AddLabel("Бинд фулбрайта"):AddKeyPicker("FullbrightKey", { Default = "B", Mode = "Toggle", Text = "Фулбрайт", NoUI = false })
        B:AddSlider("FBBright", { Text = "Яркость", Default = 2.5, Min = 0, Max = 6, Rounding = 1 })
        B:AddSlider("FBTime", { Text = "Время суток", Default = 14, Min = 0, Max = 24, Rounding = 1 })
        B:AddToggle("FBNoFog", { Text = "Убрать туман нахуй", Default = true })

        local L = Tabs.World:AddLeftGroupbox("Свет (игра его больше не сбросит)")
        L:AddToggle("LightOverride", { Text = "Свои настройки света", Default = false, Tooltip = "Значения форсятся каждый кадр и сразу по сигналу изменения — игра с ambient больше не рулит." })
        L:AddSlider("LBright", { Text = "Яркость", Default = 2, Min = 0, Max = 6, Rounding = 1 })
        L:AddSlider("LExposure", { Text = "Экспозиция", Default = 0, Min = -3, Max = 3, Rounding = 1 })
        L:AddLabel("Ambient"):AddColorPicker("LAmbient", { Default = Color3.fromRGB(128, 128, 128), Title = "Ambient" })
        L:AddToggle("LNoShadows", { Text = "Тени нахуй отключить", Default = false })
        L:AddDivider()
        L:AddToggle("TimeCycle", { Text = "Крутить время суток", Default = false })
        L:AddSlider("TimeSpeed", { Text = "Скорость смены", Default = 1, Min = 0.1, Max = 20, Rounding = 1 })
        L:AddDivider()
        L:AddToggle("FogOverride", { Text = "Свой туман", Default = false })
        L:AddLabel("Цвет тумана"):AddColorPicker("FogColor", { Default = Color3.fromRGB(150, 160, 190), Title = "Туман" })
        L:AddSlider("FogStart", { Text = "Начало тумана", Default = 0, Min = 0, Max = 5000, Rounding = 0 })
        L:AddSlider("FogEnd", { Text = "Конец тумана", Default = 1500, Min = 10, Max = 100000, Rounding = 0 })

        local F = Tabs.World:AddRightGroupbox("Пост-обработка (краcивости)")
        F:AddToggle("BloomOn", { Text = "Блум (светится всё яркое)", Default = false })
        F:AddSlider("BloomInt", { Text = "Интенсивность", Default = 0.6, Min = 0, Max = 3, Rounding = 2 })
        F:AddSlider("BloomSize", { Text = "Размер", Default = 24, Min = 0, Max = 100, Rounding = 0 })
        F:AddSlider("BloomThr", { Text = "Порог", Default = 1.5, Min = 0, Max = 4, Rounding = 2 })
        F:AddToggle("BlurOn", { Text = "Размытие", Default = false })
        F:AddSlider("BlurSize", { Text = "Сила размытия", Default = 6, Min = 0, Max = 56, Rounding = 0 })
        F:AddToggle("DofOn", { Text = "Глубина резкости", Default = false })
        F:AddSlider("DofFocus", { Text = "Дистанция фокуса", Default = 60, Min = 0, Max = 500, Rounding = 0 })
        F:AddSlider("DofRadius", { Text = "Радиус резкости", Default = 30, Min = 0, Max = 500, Rounding = 0 })
        F:AddSlider("DofNear", { Text = "Размытие вблизи", Default = 0.3, Min = 0, Max = 1, Rounding = 2 })
        F:AddSlider("DofFar", { Text = "Размытие вдали", Default = 0.3, Min = 0, Max = 1, Rounding = 2 })
        F:AddToggle("CCOn", { Text = "Цветокоррекция", Default = false })
        F:AddDropdown("CCStyle", { Text = "Стиль", Values = { "Свой", "Кино", "Неон", "Старая плёнка" }, Default = 2 })
        F:AddSlider("CCSat", { Text = "Насыщенность (свой)", Default = 0, Min = -1, Max = 1, Rounding = 2 })
        F:AddSlider("CCCon", { Text = "Контраст (свой)", Default = 0, Min = -1, Max = 1, Rounding = 2 })
        F:AddSlider("CCBri", { Text = "Яркость (свой)", Default = 0, Min = -0.5, Max = 0.5, Rounding = 2 })
        F:AddLabel("Оттенок (свой)"):AddColorPicker("CCTint", { Default = Color3.new(1, 1, 1), Title = "Оттенок" })
        F:AddToggle("RaysOn", { Text = "Лучи солнца", Default = false })
        F:AddSlider("RaysInt", { Text = "Яркость лучей", Default = 0.25, Min = 0, Max = 1, Rounding = 2 })
        F:AddSlider("RaysSpread", { Text = "Разброс лучей", Default = 1, Min = 0, Max = 1, Rounding = 2 })

        local K = Tabs.World:AddRightGroupbox("Небо / атмосфера / вода")
        K:AddToggle("SkyOn", { Text = "Своё небо (скайбокс)", Default = false })
        K:AddInput("SkyBk", { Text = "Сзади", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddInput("SkyFt", { Text = "Спереди", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddInput("SkyLf", { Text = "Слева", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddInput("SkyRt", { Text = "Справа", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddInput("SkyUp", { Text = "Сверху", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddInput("SkyDn", { Text = "Снизу", Default = "", Placeholder = "rbxassetid://... или просто id", Finished = true })
        K:AddButton({ Text = "Применить небо", Func = function() applySky() end })
        K:AddToggle("SkyRotate", { Text = "Вращать небо", Default = false })
        K:AddSlider("SkyRotSpeed", { Text = "Скорость вращения", Default = 5, Min = 0.5, Max = 60, Rounding = 1, Suffix = " °/с" })
        K:AddDivider()
        K:AddToggle("AtmoCycle", { Text = "Радужная атмосфера (треш-режим)", Default = false })
        K:AddDivider()
        K:AddToggle("WaterOn", { Text = "Своя вода", Default = false })
        K:AddLabel("Цвет воды"):AddColorPicker("WaterColor", { Default = Color3.fromRGB(20, 120, 200), Title = "Вода" })
        K:AddSlider("WaterTransp", { Text = "Прозрачность", Default = 0.3, Min = 0, Max = 1, Rounding = 2 })
        K:AddSlider("WaterWave", { Text = "Размер волн", Default = 0.15, Min = 0, Max = 1, Rounding = 2 })
        K:AddSlider("WaterSpeed", { Text = "Скорость волн", Default = 10, Min = 0, Max = 100, Rounding = 0 })
    end

    -- Настройки меню
    do
        local W = Tabs.UI:AddLeftGroupbox("Вотермарка")
        W:AddToggle("WMEnabled", { Text = "Показывать вотермарку", Default = true })
        W:AddDropdown("WMPreset", { Text = "Пресет", Values = { "Минимум", "Компакт", "Полный" }, Default = 3 })
        W:AddToggle("WMAnimate", { Text = "Анимация (крутящаяся рамка)", Default = true })
        W:AddLabel("Открыто меню — вотермарку можно таскать мышкой")

        local AL = Tabs.UI:AddLeftGroupbox("Список активных фич (справа)")
        AL:AddToggle("ArrayListEnabled", { Text = "Показывать список включённого, как у майнкрафт-читеров", Default = true })

        local M = Tabs.UI:AddRightGroupbox("Меню")
        M:AddLabel("Стелс (спрятать всё + меню)"):AddKeyPicker("StealthKey", { Default = "End", Mode = "Toggle", Text = "Стелс", NoUI = false })
        M:AddLabel("Открыть/закрыть меню"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Кнопка меню" })
        M:AddButton({ Text = "Выгрузить всё нахуй", Func = function() Library:Unload() end })
        Library.ToggleKeybind = Options.MenuKeybind
    end

    ----------------------------------------------------------------------
    -- Обработчики
    ----------------------------------------------------------------------
    local function bind(ids, fn)
        for _, id in ipairs(ids) do
            local o = Options[id] or Toggles[id]
            if o then o:OnChanged(fn) end
        end
    end

    bind({ "Fullbright", "FBBright", "FBTime", "FBNoFog", "LightOverride", "LBright", "LExposure", "LAmbient", "LNoShadows",
        "FogOverride", "FogColor", "FogStart", "FogEnd", "TimeCycle" }, lightingTickSafe)
    bind({ "BloomOn", "BloomInt", "BloomSize", "BloomThr", "BlurOn", "BlurSize", "DofOn", "DofFocus", "DofRadius", "DofNear", "DofFar",
        "CCOn", "CCStyle", "CCSat", "CCCon", "CCBri", "CCTint", "RaysOn", "RaysInt", "RaysSpread" }, applyFX)
    bind({ "SkyOn", "SkyBk", "SkyFt", "SkyLf", "SkyRt", "SkyUp", "SkyDn" }, applySky)
    bind({ "AtmoCycle" }, function() if Toggles.AtmoCycle.Value then atmoStart() else atmoStop() end end)
    bind({ "WaterOn", "WaterColor", "WaterTransp", "WaterWave", "WaterSpeed" }, applyWater)
    bind({ "VignetteEnabled", "VigStrength", "VigIntensity" }, applyVignette)
    bind({ "WMEnabled", "WMPreset", "WMAnimate" }, applyWM)

    for _, feat in ipairs(ARRAY_FEATURES) do
        if Toggles[feat.id] then Toggles[feat.id]:OnChanged(arrayUpdate) end
    end
    bind({ "ArrayListEnabled" }, arrayUpdate)
    bind({ "RadarEnabled", "RadarSize" }, arrayReposition)

    -- Лечим сброс ambient/яркости/тумана: реагируем сразу, как только игра что-то меняет
    for _, p in ipairs({ "Ambient", "OutdoorAmbient", "Brightness", "ClockTime", "GlobalShadows", "FogEnd", "FogStart", "FogColor", "ExposureCompensation" }) do
        connect(Lighting:GetPropertyChangedSignal(p), lightingTickSafe)
    end

    ----------------------------------------------------------------------
    -- События игроков (хит, килл-кольцо, баннер смерти, список)
    ----------------------------------------------------------------------
    local Watchers = {}
    local function onVictimDeath(plr, ch)
        if not Toggles.KillEffect.Value then return end
        local root = ch:FindFirstChild("HumanoidRootPart")
        if not root then return end
        if lpRoot and (root.Position - lpRoot.Position).Magnitude > Options.KillRadius.Value then return end
        addRing(root.Position)
    end
    local function watchPlayer(plr)
        if plr == lp then return end
        local function hook(ch)
            task.spawn(function()
                local hum = ch:WaitForChild("Humanoid", 5)
                if not hum or State.unloaded then return end
                local last = hum.Health
                Watchers[#Watchers + 1] = hum.HealthChanged:Connect(function(h)
                    if h < last and (UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) or os.clock() - State.lastClick < 0.3) then triggerHit() end
                    last = h
                end)
                Watchers[#Watchers + 1] = hum.Died:Connect(function() onVictimDeath(plr, ch) end)
            end)
        end
        if plr.Character then hook(plr.Character) end
        connect(plr.CharacterAdded, hook)
    end
    local function hookLocal(ch)
        task.spawn(function()
            local hum = ch:WaitForChild("Humanoid", 5)
            if not hum or State.unloaded then return end
            Watchers[#Watchers + 1] = hum.Died:Connect(function()
                if not Toggles.DeathNotifier.Value then return end
                local msg = "Тебя наказали"
                local tag = hum:FindFirstChild("creator")
                if tag and tag:IsA("ObjectValue") and tag.Value and tag.Value:IsA("Player") then msg = tag.Value.Name .. " тебя наказал" end
                showBanner(msg)
            end)
        end)
    end
    local function refreshPlayerList()
        local names = {}
        for _, p in ipairs(Players:GetPlayers()) do if p ~= lp then names[#names + 1] = p.Name end end
        if #names == 0 then names[1] = "-" end
        pcall(function() Options.HiddenPlayers:SetValues(names) end)
    end

    for _, p in ipairs(Players:GetPlayers()) do watchPlayer(p) end
    connect(Players.PlayerAdded, function(p) watchPlayer(p); task.defer(refreshPlayerList) end)
    connect(Players.PlayerRemoving, function(p)
        if ESP[p] then destroyESP(ESP[p]); ESP[p] = nil end
        removeChams(p)
        task.defer(refreshPlayerList)
    end)
    if lp.Character then hookLocal(lp.Character) end
    connect(lp.CharacterAdded, hookLocal)
    refreshPlayerList()

    connect(UIS.InputBegan, function(input, gpe)
        if gpe or State.stealth then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            State.lastClick = os.clock()
            safe("onShot", onShot)
        end
    end)

    ----------------------------------------------------------------------
    -- Стелс, защита от лагов и от "угона" камеры чужим интерфейсом, главные циклы
    ----------------------------------------------------------------------
    local function setStealth(on)
        if on then
            for d in pairs(Draws) do d.Visible = false end
            for p in pairs(Chams) do removeChams(p) end
            State.menuWas = Library.Toggled
            if Library.Toggled then pcall(function() Library:Toggle(false) end) end
        elseif State.menuWas then
            pcall(function() Library:Toggle(true) end)
        end
        WM.gui.Enabled = (not on) and Toggles.WMEnabled.Value
        Vig.gui.Enabled = (not on) and Toggles.VignetteEnabled.Value
        Banner.gui.Enabled = not on
        if ArrayList.gui then ArrayList.gui.Enabled = (not on) and Toggles.ArrayListEnabled.Value end
    end

    -- ЭВРИСТИКА против бага "открыл интерфейс — всё сломалось и фпс лёг":
    -- если игра на время смены интерфейса подменяет Workspace.CurrentCamera.CameraType
    -- (например под 3D-превью оружия/инвентаря), наш код продолжает курочить
    -- ambient/лупить рейкасты через ЭТУ камеру с её координатами — отсюда и "всё
    -- резетнулось", и просадка FPS от посыпавшихся pcall на каждый кадр. Пока не
    -- подтверждено, что причина именно в этом — ниже стоит принт для проверки.
    local function camHijacked(cam)
        return cam.CameraType ~= Enum.CameraType.Custom
    end

    -- Аимбот: после камеры игры
    RunService:BindToRenderStep("VisualsAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
        if State.unloaded or State.stealth or Free.on then return end
        local cam = Workspace.CurrentCamera
        if not cam or camHijacked(cam) then return end
        local vp = cam.ViewportSize
        local active = Toggles.AimEnabled.Value and Options.AimKey:GetState()

        if active then
            local target = findAimTarget(cam, vp, false)
            Aim.target = target
            if target then
                local lch = lp.Character
                local lhum = lch and lch:FindFirstChildOfClass("Humanoid")
                if lhum and cam.CameraSubject ~= lhum then cam.CameraSubject = lhum end
                local cur = cam.CFrame
                local goal = CFrame.new(cur.Position, target.part.Position)
                local smooth = math.clamp(Options.AimSmooth.Value, 0, 20)
                local k = smooth <= 0 and 1 or math.clamp(1 / (1 + smooth * 3), 0.02, 1)
                cam.CFrame = cur:Lerp(goal, k)
            end
        else
            Aim.target = nil
        end
    end)

    -- Фрикам + FOV/зум: ещё позже, чтобы перебить игру
    RunService:BindToRenderStep("VisualsCam", Enum.RenderPriority.Camera.Value + 2, function(dt)
        if State.unloaded then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end

        local wantFree = Toggles.FreecamEnabled.Value and Options.FreecamKey:GetState() and not State.stealth
        if wantFree and not Free.on then freecamStart(cam)
        elseif not wantFree and Free.on then freecamStop() end
        if Free.on then safe("freecam", freecamUpdate, cam, dt); return end

        if camHijacked(cam) then return end -- чужая камера (возможно превью интерфейса) — не трогаем её FOV

        local desired
        if not State.stealth and Toggles.ZoomEnabled.Value and Options.ZoomKey:GetState() then desired = Options.ZoomFOV.Value
        elseif not State.stealth and Toggles.FOVOverride.Value then desired = Options.CameraFOV.Value end
        local a = math.min(1, dt * Options.ZoomSpeed.Value)
        if desired then
            if not State.fovCtl then State.fov = cam.FieldOfView; State.fovCtl = true end
            State.fov += (desired - State.fov) * a
            cam.FieldOfView = State.fov
        elseif State.fovCtl then
            State.fov += (State.baseFov - State.fov) * a
            cam.FieldOfView = State.fov
            if math.abs(State.fov - State.baseFov) < 0.15 then
                cam.FieldOfView = State.baseFov; State.fovCtl = false
            end
        else
            State.baseFov = cam.FieldOfView
        end
    end)

    connect(RunService.RenderStepped, function(dt)
        if State.unloaded then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize

        State.fps = State.fps * 0.9 + (1 / math.max(dt, 1e-4)) * 0.1

        -- инструментация для бага с инвентарём: печатаем, когда меняется тип камеры
        if cam.CameraType ~= State.lastCamType then
            State.lastCamType = cam.CameraType
            print(("[%s] CameraType -> %s (%s)"):format(BRAND, tostring(cam.CameraType), os.date("%H:%M:%S")))
        end

        local st = Options.StealthKey:GetState()
        if st ~= State.stealth then State.stealth = st; setStealth(st) end
        if st then return end

        if camHijacked(cam) and not Free.on then
            if not State.hijackHidden then
                State.hijackHidden = true
                for d in pairs(Draws) do d.Visible = false end
            end
            return
        else
            State.hijackHidden = false
        end

        local lch = lp.Character
        lpRoot = lch and lch:FindFirstChild("HumanoidRootPart")

        lightingTickSafe()

        if Toggles.SilentAimEnabled.Value then Aim.silentTarget = findAimTarget(cam, vp, true) else Aim.silentTarget = nil end

        if Toggles.AutoLowFPS.Value and (Toggles.ChamsEnabled.Value or Toggles.SkeletonESP.Value or Toggles.VisCheck.Value) and State.fps < Options.LowFPS.Value then
            State.lowFpsT += dt
            if State.lowFpsT > 2 then
                State.lowFpsT = 0
                Toggles.ChamsEnabled:SetValue(false); Toggles.SkeletonESP:SetValue(false); Toggles.VisCheck:SetValue(false)
                notify("Лаги", "Чамсы, скелет и vis-check выключены — FPS просел")
            end
        else
            State.lowFpsT = 0
        end

        safe("players", renderPlayers, cam, vp, dt)
        safe("radar", renderRadarAndArrows, cam, vp)
        safe("arraypos", arrayReposition)
        safe("aimFov", renderAimFov, vp, dt)
        safe("silentFov", renderSilentFov, vp)
        safe("aimLine", renderAimLine, vp)
        safe("crosshair", renderCrosshair, vp, dt)
        safe("hit", renderHit, vp)
        safe("fov", renderFov, vp)
        safe("scope", renderScope, vp)
        safe("tracers", renderTracers, cam)
        safe("sparks", renderSparks, cam)
        safe("rings", renderRings, cam, vp)

        if Toggles.AtmoCycle.Value then
            if not (Atmo.obj and Atmo.obj.Parent) then atmoStart() end
            Atmo.obj.Color = rainbowTime(0):Lerp(Color3.new(1, 1, 1), 0.4)
            Atmo.obj.Decay = rainbowTime(0.25)
        end
        if Toggles.SkyOn.Value and Toggles.SkyRotate.Value and SkyState.ours and not SkyState.rotBad then
            local ok = pcall(function() SkyState.ours.SkyboxOrientation = Vector3.new(0, (os.clock() * Options.SkyRotSpeed.Value) % 360, 0) end)
            if not ok then SkyState.rotBad = true; notify("Скайбокс", "SkyboxOrientation тут недоступен") end
        end
        local now = os.clock()
        if now - State.wmTick > 0.25 then State.wmTick = now; safe("wm", updateWMText) end
    end)

    -- Пост-эффекты и небо игра может сносить: раз в 0.5 с возвращаем
    task.spawn(function()
        while not State.unloaded do
            task.wait(0.5)
            if State.unloaded then break end
            local cam = Workspace.CurrentCamera
            if cam and camHijacked(cam) and not Free.on then continue end
            safe("fx", applyFX)
            if Toggles.SkyOn.Value and SkyState.ours and not SkyState.ours.Parent then safe("sky", applySky) end
        end
    end)

    ----------------------------------------------------------------------
    -- Выгрузка
    ----------------------------------------------------------------------
    local function cleanup()
        if State.unloaded then return end
        State.unloaded = true
        pcall(function() RunService:UnbindFromRenderStep("VisualsAim") end)
        pcall(function() RunService:UnbindFromRenderStep("VisualsCam") end)
        pcall(freecamStop)
        for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
        for _, c in ipairs(Watchers) do pcall(function() c:Disconnect() end) end
        for _, t in ipairs(WM.tweens) do pcall(function() t:Cancel() end) end
        for _, e in pairs(ESP) do destroyESP(e) end
        for p in pairs(Chams) do removeChams(p) end
        for d in pairs(Draws) do killD(d) end
        for class in pairs(FX) do killFx(class) end
        restoreSky(); atmoStop()
        releaseLighting()
        pcall(function() Lighting.ClockTime = OrigClock end)
        pcall(function()
            local cam = Workspace.CurrentCamera
            if cam and State.fovCtl then cam.FieldOfView = State.baseFov end
        end)
        pcall(function() if terrain and WaterOrig then
            terrain.WaterColor = WaterOrig.c; terrain.WaterTransparency = WaterOrig.t
            terrain.WaterWaveSize = WaterOrig.s; terrain.WaterWaveSpeed = WaterOrig.v
        end end)
        for _, i in ipairs(Instances) do pcall(function() i:Destroy() end) end
        env.HuinyaWareUnload = nil
    end
    Library:OnUnload(cleanup)
    env.HuinyaWareUnload = function() pcall(function() Library:Unload() end); cleanup() end

    ----------------------------------------------------------------------
    -- Темы / конфиги
    ----------------------------------------------------------------------
    ThemeManager:SetLibrary(Library)
    SaveManager:SetLibrary(Library)
    SaveManager:IgnoreThemeSettings()
    SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
    ThemeManager:SetFolder("XyinyaWareZov")
    SaveManager:SetFolder("XyinyaWareZov/configs")
    SaveManager:BuildConfigSection(Tabs.UI)
    ThemeManager:ApplyToTab(Tabs.UI)
    SaveManager:LoadAutoloadConfig()

    applyWM()
    applyVignette()
    applyFX()
    arrayUpdate()
    notify(BRAND, "Загружен, ёпта. Меню: RightShift | Стелс: End | Аим: C | Зум: V | Фрикам: F4 | Фулбрайт: B")