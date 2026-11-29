local EspLib = {}

local ctx
local Settings, Players, RunService, Workspace, CollectionService, LocalPlayer, HttpService
local Camera
local Drawing
local trackConn, trackSpawn, trackDrawing, trackHumanoid, isFriendly, parentGui

local Esp = {
    objects = {},
    newText = nil,
    ready = false,
}

local PIXEL_FONT_URL = "https://raw.githubusercontent.com/blazerlo/library/refs/heads/main/smallest-pixel7.ttf"

local NAME_SIZE = 12
local HEALTH_SEGMENTS = 24

local function healthGradient(t)
    local toMiddle = 1 - math.abs(2 * math.clamp(t, 0, 1) - 1)
    return Settings.EHealthC1:Lerp(Settings.EHealthC2, toMiddle)
end

local function newDrawing(kind)
    if not Drawing then
        return nil
    end
    local ok, obj = pcall(Drawing.new, kind)
    return (ok and trackDrawing(obj)) or nil
end

function Esp.createPixelTextFactory()
    assert(type(writefile) == "function" and type(getcustomasset) == "function",
        "the pixel font needs writefile and getcustomasset")

    local FONT_DIR = "outlaw\\file\\cache"
    local ttfPath = FONT_DIR .. "\\smallest-pixel7.ttf"
    local jsonPath = FONT_DIR .. "\\smallest-pixel7.font.json"
    pcall(function()
        if not isfolder("outlaw") then makefolder("outlaw") end
        if not isfolder("outlaw\\file") then makefolder("outlaw\\file") end
        if not isfolder(FONT_DIR) then makefolder(FONT_DIR) end
    end)
    if not (type(isfile) == "function" and isfile(ttfPath)) then
        local data = game:HttpGet(PIXEL_FONT_URL)
        assert(type(data) == "string" and #data > 100, "empty font download")
        writefile(ttfPath, data)
    end
    writefile(jsonPath, HttpService:JSONEncode({
        name = "Smallest Pixel-7",
        faces = { { name = "Regular", weight = 400, style = "normal", assetId = getcustomasset(ttfPath) } },
    }))
    local pixelFont = Font.new(getcustomasset(jsonPath))

    local gui = Instance.new("ScreenGui")
    gui.Name = "outlawPixelESP"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 20
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    parentGui(gui)

    return function()
        local label = Instance.new("TextLabel")
        label.Name = "ESPText"
        label.BackgroundTransparency = 1
        label.BorderSizePixel = 0
        label.FontFace = pixelFont
        label.TextYAlignment = Enum.TextYAlignment.Top
        label.Size = UDim2.fromOffset(2048, 128)
        label.Visible = false
        label.Parent = gui

        local values = {
            Text = "", Size = 12, Font = 3, Center = false,
            Position = Vector2.zero, Color = Color3.new(1, 1, 1),
            Outline = false, OutlineColor = Color3.new(0, 0, 0),
            Transparency = 1, Visible = false, ZIndex = 1,
        }
        local removed = false

        local function applyPosition()
            label.Position = UDim2.fromOffset(values.Position.X - ((values.Center and 1024) or 0), values.Position.Y)
        end
        local function applyTransparency()
            label.TextStrokeTransparency = (values.Outline and 1 - values.Transparency) or 1
            label.TextTransparency = 1 - values.Transparency
        end
        local appliers = {
            Text = function() label.Text = tostring(values.Text) end,
            Size = function() label.TextSize = values.Size end,
            Color = function() label.TextColor3 = values.Color end,
            OutlineColor = function() label.TextStrokeColor3 = values.OutlineColor end,
            Outline = applyTransparency,
            Transparency = applyTransparency,
            Position = applyPosition,
            Center = function()
                label.TextXAlignment = (values.Center and Enum.TextXAlignment.Center) or Enum.TextXAlignment.Left
                applyPosition()
            end,
            ZIndex = function() label.ZIndex = math.max(1, values.ZIndex) end,
            Visible = function() label.Visible = values.Visible end,
        }

        local function render()
            for _, apply in pairs(appliers) do
                apply()
            end
        end

        local function remove()
            if not removed then
                removed = true
                label:Destroy()
            end
        end

        render()
        return setmetatable({}, {
            __index = function(_, key)
                if key == "Remove" or key == "Destroy" then
                    return remove
                end
                if key == "TextBounds" then
                    return label.TextBounds
                end
                return values[key]
            end,
            __newindex = function(_, key, value)
                if values[key] ~= value then
                    values[key] = value
                    local apply = appliers[key]
                    if apply and not removed then
                        apply()
                    end
                end
            end,
        })
    end
end

local function newEspText(size)
    local text = Esp.newText and Esp.newText()
    if text then
        text.Size = size
        text.Center = true
        text.Outline = true
        text.OutlineColor = Color3.new(0, 0, 0)
        text.Transparency = 1
        text.Visible = false
    end
    return text
end

local function newEspLine()
    local line = newDrawing("Line")
    if line then
        line.Thickness = 1
        line.Transparency = 1
        line.Visible = false
    end
    return line
end

local function newEspSquare(filled)
    local square = newDrawing("Square")
    if square then
        square.Filled = filled
        square.Thickness = 1
        square.Transparency = 1
        square.Visible = false
    end
    return square
end

local function forEachDrawing(esp, fn)
    for key, value in pairs(esp) do
        if key == "corners" or key == "healthSegments" then
            for _, drawing in ipairs(value) do
                fn(drawing)
            end
        else
            fn(value)
        end
    end
end

local function getEsp(player)
    local esp = Esp.objects[player]
    if esp then
        return esp
    end

    esp = {
        box = newEspSquare(false),
        fill = newEspSquare(true),
        healthBg = newEspSquare(true),
        tracer = newEspLine(),
        viewAngle = newEspLine(),
        name = newEspText(12),
        health = newEspText(10),
        distance = newEspText(10),
        weapon = newEspText(10),
        corners = {},
        healthSegments = {},
    }

    if esp.healthBg then
        esp.healthBg.Color = Color3.new(0, 0, 0)
    end
    if esp.health then
        esp.health.Center = false
    end

    Esp.objects[player] = esp
    return esp
end

local visibleLastFrame = setmetatable({}, { __mode = "k" })

local function hideEsp(esp)
    local visible = visibleLastFrame[esp]
    if visible then
        for drawing in pairs(visible) do
            drawing.Visible = false
        end
        visibleLastFrame[esp] = nil
    end
end

local function anyEspEnabled()
    return Settings.EB or Settings.EFill or Settings.EH or Settings.EHText or Settings.EN
        or Settings.ED or Settings.EW or Settings.ETracer or Settings.EViewAngle
end

local playerRemovingConn = nil

local function initPlayerRemoving()
    if playerRemovingConn then
        return
    end
    playerRemovingConn = trackConn(Players.PlayerRemoving, function(player)
        local esp = Esp.objects[player]
        if esp then
            forEachDrawing(esp, function(drawing)
                pcall(function()
                    drawing:Remove()
                end)
            end)
        end
        Esp.objects[player] = nil
    end)
end

local function getBoxBounds(head, root)
    local headPos = head.Position + Vector3.new(0, 0.5, 0)
    local footPos = root.Position - Vector3.new(0, 2.8, 0)
    local headScreen = Camera:WorldToViewportPoint(headPos)
    local footScreen = Camera:WorldToViewportPoint(footPos)
    if headScreen.Z <= 0 or footScreen.Z <= 0 then
        return nil
    end
    local height = math.max(footScreen.Y - headScreen.Y, 14)
    local width = math.max(height * 0.45, 7)
    local centerX = (headScreen.X + footScreen.X) / 2
    return centerX - width / 2, headScreen.Y, centerX + width / 2, headScreen.Y + height
end

local function setLine(line, from, to, color, shown)
    if line then
        line.From = from
        line.To = to
        line.Color = color
        line.Visible = true
        if shown then
            shown[line] = true
        end
    end
end

local function drawCornerBox(corners, left, top, right, bottom, color, shown)
    if #corners == 0 then
        for i = 1, 8 do
            corners[i] = newEspLine()
        end
    end
    local length = math.min(right - left, bottom - top) * 0.15
    setLine(corners[1], Vector2.new(left, top), Vector2.new(left + length, top), color, shown)
    setLine(corners[2], Vector2.new(left, top), Vector2.new(left, top + length), color, shown)
    setLine(corners[3], Vector2.new(right - length, top), Vector2.new(right, top), color, shown)
    setLine(corners[4], Vector2.new(right, top), Vector2.new(right, top + length), color, shown)
    setLine(corners[5], Vector2.new(left, bottom - length), Vector2.new(left, bottom), color, shown)
    setLine(corners[6], Vector2.new(left, bottom), Vector2.new(left + length, bottom), color, shown)
    setLine(corners[7], Vector2.new(right, bottom - length), Vector2.new(right, bottom), color, shown)
    setLine(corners[8], Vector2.new(right, bottom - length), Vector2.new(right, bottom), color, shown)
end

local function setText(text, value, position, size, color, shown)
    text.Text = value
    text.Position = position
    text.Size = size
    text.Color = color
    text.Visible = true
    if shown then
        shown[text] = true
    end
end

local function setSquare(square, position, size, color, shown)
    square.Position = position
    square.Size = size
    square.Color = color
    square.Visible = true
    shown[square] = true
end

local function updatePlayerEsp(player, originPos)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local head = character and character:FindFirstChild("Head")
    local alive = humanoid and root and head and humanoid.Health > 0

    if alive then
        trackHumanoid(humanoid)
    end
    local distance = (alive and (originPos - root.Position).Magnitude) or math.huge
    if not alive or distance > Settings.ESPDist or not anyEspEnabled()
        or (Settings.ETeamCheck and isFriendly(player)) then
        local existing = Esp.objects[player]
        if existing then
            hideEsp(existing)
        end
        return
    end
    local esp = getEsp(player)

    local left, top, right, bottom = getBoxBounds(head, root)
    if not left then
        hideEsp(esp)
        return
    end
    local shown = {}

    local width, height = right - left, bottom - top
    local centerX = left + width / 2
    local subSize = (distance > 800 and 11) or 10

    if Settings.EB then
        if Settings.ECorner then
            drawCornerBox(esp.corners, left, top, right, bottom, Settings.EC, shown)
        elseif esp.box then
            setSquare(esp.box, Vector2.new(left, top), Vector2.new(width, height), Settings.EC, shown)
        end
    end
    if Settings.EFill and esp.fill then
        esp.fill.Transparency = Settings.EFillOpacity
        setSquare(esp.fill, Vector2.new(left, top), Vector2.new(width, height), Settings.EFillC, shown)
    end

    local healthPct = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
    local fillTop = top + height * (1 - healthPct)
    if Settings.EH and esp.healthBg then
        if #esp.healthSegments == 0 then
            for i = 1, HEALTH_SEGMENTS do
                esp.healthSegments[i] = newEspSquare(true)
            end
        end
        setSquare(esp.healthBg, Vector2.new(left - 6, top - 1), Vector2.new(4, height + 2), Color3.new(0, 0, 0), shown)
        for i, segment in ipairs(esp.healthSegments) do
            local segTop = top + height * (i - 1) / HEALTH_SEGMENTS
            local segBottom = top + height * i / HEALTH_SEGMENTS
            local from = math.max(segTop, fillTop)
            if segBottom - from > 0.01 then
                local t = ((segTop + segBottom) / 2 - top) / height
                setSquare(segment, Vector2.new(left - 5, from), Vector2.new(2, segBottom - from), healthGradient(t), shown)
            end
        end
    end
    if Settings.EHText and esp.health then
        local hpText = tostring(math.ceil(humanoid.Health))
        esp.health.Text = hpText
        local textX = ((Settings.EH and left - 8) or left - 3) - esp.health.TextBounds.X
        setText(esp.health, hpText, Vector2.new(textX, fillTop - 2), subSize, Settings.EHTextC, shown)
    end

    if Settings.EN and esp.name then
        setText(esp.name, player.Name, Vector2.new(centerX, top - NAME_SIZE - 3), NAME_SIZE, Settings.ENameC, shown)
    end

    local textY = bottom + 3
    if Settings.ED and esp.distance then
        setText(esp.distance, math.floor(distance) .. "m", Vector2.new(centerX, textY), subSize, Settings.EDistC, shown)
        textY = textY + subSize + 2
    end
    if Settings.EW and esp.weapon then
        local tool = character:FindFirstChildOfClass("Tool")
        setText(esp.weapon, (tool and tool.Name) or "None", Vector2.new(centerX, textY), subSize, Settings.EWeaponC, shown)
    end

    if Settings.ETracer then
        local rootScreen = Camera:WorldToViewportPoint(root.Position)
        if rootScreen.Z > 0 then
            local viewport = Camera.ViewportSize
            setLine(esp.tracer, Vector2.new(viewport.X / 2, viewport.Y), Vector2.new(rootScreen.X, rootScreen.Y), Settings.ETracerC, shown)
        end
    end

    if Settings.EViewAngle then
        local from = Camera:WorldToViewportPoint(head.Position)
        local to = Camera:WorldToViewportPoint(head.Position + head.CFrame.LookVector * 4)
        if from.Z > 0 and to.Z > 0 then
            setLine(esp.viewAngle, Vector2.new(from.X, from.Y), Vector2.new(to.X, to.Y), Settings.EViewAngleC, shown)
        end
    end

    local previous = visibleLastFrame[esp]
    if previous then
        for drawing in pairs(previous) do
            if not shown[drawing] then
                drawing.Visible = false
            end
        end
    end
    visibleLastFrame[esp] = shown
end

local function updateEsp()
    if not Drawing or not Esp.ready or not Camera then
        return
    end
    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    local originPos = (myRoot and myRoot.Position) or Camera.CFrame.Position

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            updatePlayerEsp(player, originPos)
        end
    end
end

local backpackTargets = {}
local backpackLabels = {}
local backpackPositions = setmetatable({}, { __mode = "k" })

local function normalizeName(text)
    return (tostring(text or ""):lower():gsub("[^%w]", ""))
end

local function isDroppedContainerName(text)
    local name = normalizeName(text)
    if name:find("droppedcontainer", 1, true) or name:find("dropcontainer", 1, true) then
        return true
    end
    return name:find("dropped", 1, true) ~= nil and name:find("container", 1, true) ~= nil
end

local BACKPACK_KEYWORDS = {
    "backpack", "back pack", "back_pack", "back-pack", "backpk",
    "rucksack", "knapsack", "bagpack", "lootbag", "dropbag", "bag", "pack",
}

local function isBackpackName(text)
    if isDroppedContainerName(text) then
        return true
    end
    local lower = normalizeName(text)
    for _, keyword in ipairs(BACKPACK_KEYWORDS) do
        if lower:find(normalizeName(keyword), 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function getDrawableObject(obj)
    if obj:IsA("BasePart") or obj:IsA("Model") or obj:IsA("Tool") then
        return obj
    end
    local ok, descendants = pcall(function()
        return obj:GetDescendants()
    end)
    if ok then
        for _, child in ipairs(descendants) do
            if child:IsA("BasePart") or child:IsA("Model") or child:IsA("Tool") then
                return child
            end
        end
    end
    return nil
end

local function isInsideCharacter(obj)
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if character and obj:IsDescendantOf(character) then
            return true
        end
    end
    return false
end

local function getWorldPosition(obj)
    if obj:IsA("BasePart") then
        return obj.Position
    end
    if obj:IsA("Model") then
        local ok, pivot = pcall(function()
            return obj:GetPivot()
        end)
        if ok then
            return pivot.Position
        end
        return nil
    end
    if obj:IsA("Tool") then
        local handle = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
        if handle then
            return handle.Position
        end
    end
    return nil
end

local function getCachedWorldPosition(obj)
    local position = backpackPositions[obj]
    if not position then
        position = getWorldPosition(obj)
        if position then
            backpackPositions[obj] = position
        end
    end
    return position
end

local function hasBackpackAttribute(obj)
    local ok, attributes = pcall(function()
        return obj:GetAttributes()
    end)
    if not ok then
        return false
    end
    for _, value in pairs(attributes) do
        if type(value) == "string" and isBackpackName(value) then
            return true
        end
    end
    return false
end

local candidates = setmetatable({}, { __mode = "k" })
local candidateConnection = nil
local workspaceChildConn = nil
local candidatesEnabled = false

local function considerCandidate(obj, allowAttributes)
    if obj:IsA("ProximityPrompt") then
        if isBackpackName(obj.ObjectText) or isBackpackName(obj.ActionText) then
            local holder = obj.Parent
            if holder and (holder:IsA("BasePart") or holder:IsA("Model")) then
                local model = holder:FindFirstAncestorOfClass("Model")
                candidates[(model and model ~= Workspace and model) or holder] = true
            end
        end
        return
    end
    if not (obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Tool")) then
        return
    end
    if isBackpackName(obj.Name) or (allowAttributes and hasBackpackAttribute(obj)) then
        candidates[obj] = true
    end
end

local function enableCandidates()
    if candidateConnection then
        return
    end

    candidateConnection = trackConn(Workspace.DescendantAdded, function(obj)
        if candidatesEnabled then
            pcall(considerCandidate, obj, false)
        end
    end)
    workspaceChildConn = trackConn(Workspace.ChildAdded, function(obj)
        if candidatesEnabled then
            pcall(considerCandidate, obj, true)
        end
    end)
    for _, obj in ipairs(Workspace:GetChildren()) do
        if not candidatesEnabled then
            return
        end
        pcall(considerCandidate, obj, true)
    end
end

local function disableCandidates()
    if candidateConnection then
        candidateConnection:Disconnect()
        candidateConnection = nil
    end
    if workspaceChildConn then
        workspaceChildConn:Disconnect()
        workspaceChildConn = nil
    end
    candidates = setmetatable({}, { __mode = "k" })
end

local function scanForBackpacks()
    local found = {}

    local function add(obj)
        if found[obj] then
            return
        end
        local parent = obj.Parent
        while parent and parent ~= Workspace do
            if found[parent] then
                return
            end
            parent = parent.Parent
        end
        if isInsideCharacter(obj) then
            return
        end
        found[obj] = true
    end

    local function addDropped(obj)
        local drawable = getDrawableObject(obj)
        if drawable then
            add(drawable)
        end
        for _, child in ipairs(obj:GetChildren()) do
            if isDroppedContainerName(child.Name) then
                local childDrawable = getDrawableObject(child)
                if childDrawable then
                    add(childDrawable)
                end
            end
        end
    end

    for _, obj in ipairs(Workspace:GetChildren()) do
        if isDroppedContainerName(obj.Name) then
            addDropped(obj)
        elseif (obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Tool"))
            and isBackpackName(obj.Name) then
            add(obj)
        end
    end

    for obj in pairs(candidates) do
        if obj.Parent and obj:IsDescendantOf(Workspace) then
            add(obj)
        else
            candidates[obj] = nil
        end
    end

    for _, tag in ipairs(CollectionService:GetAllTags()) do
        if isBackpackName(tag) then
            for _, obj in ipairs(CollectionService:GetTagged(tag)) do
                if obj:IsDescendantOf(Workspace) and (obj:IsA("Model") or obj:IsA("BasePart") or obj:IsA("Tool")) then
                    add(obj)
                end
            end
        end
    end

    return found
end

local function getBackpackLabel(obj)
    local label = backpackLabels[obj]
    if not label then
        label = { name = newEspText(12), distance = newEspText(10) }
        if label.name then
            label.name.Text = "back pack"
        end
        backpackLabels[obj] = label
    end
    return label
end

local function updateBackpackLabel(label, screenPos, distance, color)
    if label.name then
        label.name.Position = Vector2.new(screenPos.X, screenPos.Y)
        label.name.Color = color
        label.name.Visible = true
    end
    if label.distance then
        local text = math.floor(distance) .. " m"
        if label.distText ~= text then
            label.distText = text
            label.distance.Text = text
        end
        label.distance.Position = Vector2.new(screenPos.X, screenPos.Y + 14)
        label.distance.Color = color
        label.distance.Visible = true
    end
end

local function setBackpackLabelVisible(label, visible)
    if label.name then
        label.name.Visible = visible
    end
    if label.distance then
        label.distance.Visible = visible
    end
end

local function removeBackpackLabel(label)
    if label.name then
        pcall(function()
            label.name:Remove()
        end)
    end
    if label.distance then
        pcall(function()
            label.distance:Remove()
        end)
    end
end

local MAX_BACKPACK_LABELS = 40

local function updateBackpackEsp()
    if not Drawing or not Esp.ready or not Camera then
        return
    end
    if not Settings.BPEsp then
        if next(backpackLabels) then
            for obj, label in pairs(backpackLabels) do
                removeBackpackLabel(label)
                backpackLabels[obj] = nil
                backpackPositions[obj] = nil
            end
        end
        return
    end

    local cameraPos = Camera.CFrame.Position
    local maxDistance = Settings.BPEspDist or 3000
    local shownObjects = {}
    local remaining = MAX_BACKPACK_LABELS

    for obj in pairs(backpackTargets) do
        if remaining <= 0 then
            break
        end
        if obj.Parent then
            local position = getCachedWorldPosition(obj)
            if position then
                local distance = (position - cameraPos).Magnitude
                if distance <= maxDistance then
                    local screenPos, onScreen = Camera:WorldToViewportPoint(position)
                    if onScreen and screenPos.Z > 0 then
                        local label = getBackpackLabel(obj)
                        updateBackpackLabel(label, screenPos, distance, Settings.BPEspColor)
                        shownObjects[obj] = true
                        remaining = remaining - 1
                    end
                end
            end
        end
    end

    for obj, label in pairs(backpackLabels) do
        if not shownObjects[obj] then
            setBackpackLabelVisible(label, false)
            if not obj.Parent or not backpackTargets[obj] then
                removeBackpackLabel(label)
                backpackLabels[obj] = nil
                backpackPositions[obj] = nil
            end
        end
    end
end

local function tickBackpacks()
    if Settings.BPEsp ~= candidatesEnabled then
        candidatesEnabled = Settings.BPEsp
        if candidatesEnabled then
            pcall(enableCandidates)
        else
            pcall(disableCandidates)
            backpackTargets = {}
        end
    end
    if candidatesEnabled then
        local ok, found = pcall(scanForBackpacks)
        if ok and found then
            backpackTargets = found
        end
    end
end

function EspLib.Init(context)
    if ctx then
        return
    end
    ctx = context
    Settings = context.Settings
    Players = context.Players
    RunService = context.RunService
    Workspace = context.Workspace
    CollectionService = context.CollectionService
    LocalPlayer = context.LocalPlayer
    HttpService = context.HttpService
    Drawing = context.Drawing
    trackConn = context.trackConn
    trackSpawn = context.trackSpawn
    trackDrawing = context.trackDrawing
    trackHumanoid = context.trackHumanoid
    isFriendly = context.isFriendly
    parentGui = context.parentGui
    Camera = context.getCamera and context.getCamera()

    trackSpawn(function()
        local ok, factory = pcall(Esp.createPixelTextFactory)
        if ok then
            Esp.newText = factory
        else
            warn("[outlaw ESP] pixel font unavailable, using the Drawing font: " .. tostring(factory))
            Esp.newText = function()
                local text = newDrawing("Text")
                if text then
                    text.Font = 3
                end
                return text
            end
        end
        Esp.ready = true
    end)

    initPlayerRemoving()
end

function EspLib.Update()
    if not ctx then
        return
    end
    Camera = ctx.getCamera and ctx.getCamera() or Camera
    updateEsp()
    updateBackpackEsp()
end

function EspLib.TickBackpacks()
    if ctx then
        pcall(tickBackpacks)
    end
end

function EspLib.Shutdown()
    if playerRemovingConn then
        pcall(function()
            playerRemovingConn:Disconnect()
        end)
        playerRemovingConn = nil
    end
    pcall(disableCandidates)

    for player, esp in pairs(Esp.objects) do
        forEachDrawing(esp, function(drawing)
            pcall(function()
                drawing:Remove()
            end)
        end)
        Esp.objects[player] = nil
    end
    for obj, label in pairs(backpackLabels) do
        removeBackpackLabel(label)
        backpackLabels[obj] = nil
        backpackPositions[obj] = nil
    end
    backpackTargets = {}
    visibleLastFrame = setmetatable({}, { __mode = "k" })
    candidatesEnabled = false
    Esp.ready = false
    ctx = nil
end

return EspLib
