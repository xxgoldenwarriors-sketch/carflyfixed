-- =====================================================================
-- Car Mods — creates its own "Car mods" tab in the WindUI window
-- =====================================================================

if _G.carMods then
    if _G.Functions and _G.Functions.notif then
        _G.Functions.notif("Car mods", "already loaded", 5)
    end
    return
end

-- =====================================================================
-- 1. Load extraFunctions.lua (creates WindUI window + _G.Functions + _G.Tabs)
-- =====================================================================

loadstring(game:HttpGet("https://raw.githubusercontent.com/adamMasMusic/ERX/refs/heads/main/extraFunctions.lua"))()

-- =====================================================================
-- 2. Load structure.lua in background (non-blocking; only needed by OTHER scripts)
-- =====================================================================

task.spawn(function()
    local ok, err = pcall(function()
        local src = game:HttpGet("https://raw.githubusercontent.com/adamMasMusic/ERX/refs/heads/main/structure.lua")

        -- Patch 1: wait for _G.Tabs and all four base tabs
        src = src:gsub(
            "until _G%.WindUI and _G%.Functions",
            "until _G.WindUI and _G.Functions and _G.Tabs and _G.Tabs.Main and _G.Tabs.LocalPlayer and _G.Tabs.Trolling and _G.Tabs.VehicleMods"
        )

        -- Patch 2: nil-safe element iteration
        src = src:gsub(
            "for _, item in Tabs%.([%w_]+)%.Elements do",
            "for _, item in ((Tabs.%1 and (Tabs.%1.UIElements or Tabs.%1.Elements)) or {}) do"
        )

        -- Patch 3: rename old .Elements -> .UIElements if used elsewhere
        src = src:gsub("%.Elements(%W)", ".UIElements%1")

        local fn = loadstring(src, "@structure.lua")
        if fn then fn() end
    end)
    if not ok then
        warn("[CarMods] structure.lua failed (non-fatal, car mods still works):", err)
    end
end)

-- =====================================================================
-- 3. Services
-- =====================================================================

local players = game:GetService("Players")
local runService = game:GetService("RunService")
local userInputService = game:GetService("UserInputService")
local replicatedStorage = game:GetService("ReplicatedStorage")
local lighting = game:GetService("Lighting")
local guiService = game:GetService("GuiService")

-- =====================================================================
-- 4. Wait for WindUI + Window + Functions (NOT structure)
-- =====================================================================

repeat task.wait() until _G.ExtraFuctions and _G.WindUI and _G.Window and _G.Functions

_G.HelicopterFly = true

local WindUI  = _G.WindUI
local Window  = _G.Window
local lp      = players.LocalPlayer

local ConfigManager = (Window and Window.ConfigManager) or WindUI.ConfigManager
local CarModsConfig
if ConfigManager and type(ConfigManager.CreateConfig) == "function" then
    local ok, cfg = pcall(function() return ConfigManager:CreateConfig("ERXCarMods") end)
    if ok then CarModsConfig = cfg end
end

local function registerConfig(name, element)
    if not CarModsConfig then return end
    pcall(function() CarModsConfig:Register(name, element) end)
end
local function saveConfigFile()
    if not CarModsConfig then return end
    pcall(function() CarModsConfig:Save() end)
end
local function loadConfigFile()
    if not CarModsConfig then return end
    pcall(function() CarModsConfig:Load() end)
end

-- =====================================================================
-- 5. CREATE THE NEW TAB
-- =====================================================================

local carModsTab = Window:Tab({
    Title = "Car mods",
    Icon  = "car",
})

-- =====================================================================
-- 6. Shared state & helpers
-- =====================================================================

local speed = 200
local multiplier = 2
local keys = { W = false, A = false, S = false, D = false, Q = false, E = false, LeftShift = false }
local moves = {
    W = Vector3.new(0,0,-1), A = Vector3.new(-1,0,0),
    S = Vector3.new(0,0,1),  D = Vector3.new(1,0,0),
    Q = Vector3.new(0,-1,0), E = Vector3.new(0,1,0),
}

local angle, angleSpeed = 0, 360
local savedSprings = {}

local function disableSprings(car)
    savedSprings = {}
    if not car or not car:FindFirstChild("Wheels") then return end
    for _, wheel in car.Wheels:GetChildren() do
        for _, sp in wheel:GetDescendants() do
            if sp:IsA("SpringConstraint") then
                savedSprings[sp] = sp.Enabled
                sp.Enabled = false
            end
        end
    end
end

local function restoreSprings()
    for sp, was in pairs(savedSprings) do
        pcall(function() sp.Enabled = was end)
    end
    savedSprings = {}
end

local function orbitWheels(dt)
    local car = _G.Functions.getPlayerCar()
    if not car or not _G.Functions.isPlayerInOwnCar() then return end
    local pp = car.PrimaryPart or car:FindFirstChildWhichIsA("BasePart")
    if not pp then return end
    local r = _G.helicopterDistance or 10
    local amount = #car.Wheels:GetChildren()
    for i, wheel in car.Wheels:GetChildren() do
        local a = math.rad(angle + (360 * i / amount))
        local lx = math.cos(a) * r
        local lz = math.sin(a) * r
        pcall(function()
            wheel.CFrame = pp.CFrame * CFrame.new(lx, _G.helicopterHeight or 10, lz)
        end)
    end
    angle += angleSpeed * dt
end

local controlledCFrame = nil

local function controlledFly(dt)
    local car = _G.Functions.getPlayerCar()
    if not car then return end
    local char = _G.Functions.getChar()
    local isInOwnCar = _G.Functions.isPlayerInOwnCar()
    if char.Humanoid.Sit and not isInOwnCar then return end
    if not isInOwnCar then controlledCFrame = nil; return end

    workspace.CurrentCamera.CameraSubject = lp.Character
    _G.Functions.togglePlayerCar(false)

    if not controlledCFrame then controlledCFrame = car:GetPivot() end

    local pos = controlledCFrame.Position
    local newPos, lean, moveFrame = nil, CFrame.identity, nil

    if _G.HelicopterFly then
        local _, camY = workspace.CurrentCamera.CFrame:ToOrientation()
        newPos = CFrame.new(pos) * CFrame.Angles(0, camY, 0)
        moveFrame = workspace.CurrentCamera.CFrame.Rotation
        if keys.W then lean *= CFrame.Angles(math.rad(-15), 0, 0) end
        if keys.S then lean *= CFrame.Angles(math.rad(15), 0, 0) end
        if keys.A then lean *= CFrame.Angles(0, 0, math.rad(15)) end
        if keys.D then lean *= CFrame.Angles(0, 0, math.rad(-15)) end
    else
        newPos = CFrame.new(pos) * workspace.CurrentCamera.CFrame.Rotation
        moveFrame = newPos
    end

    local planarMove, vertMove = Vector3.zero, 0
    for key, value in keys do
        if value and moves[key] then
            if key == "Q" or key == "E" then
                vertMove += moves[key].Y
            else
                planarMove += moves[key]
            end
        end
    end

    local currentSpeed = keys.LeftShift and (speed * multiplier) or speed
    local world = Vector3.zero
    if planarMove.Magnitude > 0 then
        world += moveFrame:VectorToWorldSpace(planarMove.Unit)
    end
    world += Vector3.new(0, vertMove, 0)
    if world.Magnitude > 0 then
        newPos = newPos + world.Unit * currentSpeed * dt
    end

    controlledCFrame = newPos

    local primary = car.PrimaryPart
    if primary then
        primary.AssemblyLinearVelocity = Vector3.zero
        primary.AssemblyAngularVelocity = Vector3.zero
    end

    if _G.HelicopterFly then
        car:PivotTo(newPos * lean)
        orbitWheels(dt)
    else
        car:PivotTo(newPos)
    end
end

local bounceTime = 0
local function carBounce(dt)
    local car = _G.Functions.getPlayerCar()
    if not car or not _G.Functions.isPlayerInOwnCar() then return end
    bounceTime += dt * _G.carBounceSpeed
    local t = bounceTime % 1
    local offset = (t < 0.5 and t * 2 or (1 - t) * 2) * _G.carBounceHeight
    for _, wheel in car.Wheels:GetChildren() do
        if _G.carBounceInverted then
            _G.Functions.applyAxleOffset(wheel, { Y = offset - _G.carBounceStart })
        else
            _G.Functions.applyAxleOffset(wheel, { Y = -offset - _G.carBounceStart })
        end
    end
end

local invertConns, invertCar = {}, nil
local function cleanupInvertConns()
    for _, data in pairs(invertConns) do
        if data.conn then data.conn:Disconnect() end
    end
    invertConns, invertCar = {}, nil
end

local function setupInvertForCar()
    cleanupInvertConns()
    local car = _G.Functions.getPlayerCar()
    if not car or not car:FindFirstChild("Wheels") then return end
    invertCar = car
    for _, wheel in car.Wheels:GetChildren() do
        if wheel:IsA("BasePart") then
            local av = wheel:FindFirstChild("#AV")
            if av then
                local data = { ignoring = false }
                data.conn = av:GetPropertyChangedSignal("AngularVelocity"):Connect(function()
                    if not _G.invertWheelSpeed or data.ignoring then return end
                    data.ignoring = true
                    av.AngularVelocity = -av.AngularVelocity
                    data.ignoring = false
                end)
                table.insert(invertConns, data)
            end
        end
    end
end

local function findWSManager()
    local found = {}
    for _, obj in getgc(true) do
        if type(obj) == "table" and rawget(obj, "activeLayers") ~= nil then
            local ok, mt = pcall(getrawmetatable, obj)
            if ok and type(mt) == "table"
                and type(rawget(mt, "removeLayer")) == "function"
                and type(rawget(mt, "getLayerById")) == "function"
                and type(rawget(mt, "addLayer")) == "function"
            then
                table.insert(found, obj)
            end
        end
    end
    return found
end

local function exitModShop()
    if not lp.PlayerGui:FindFirstChild("ModShopUI") then return end
    local g = getrenv()._G
    guiService.TouchControlsEnabled = true
    g.InModShop = false
    g.InMenu = nil
    lp.Character.HumanoidRootPart.Anchored = false
    for _, manager in findWSManager() do
        for _, layer in manager.activeLayers do
            if layer.id == "ModShop" then manager:removeLayer("ModShop"); break end
        end
    end
    replicatedStorage.FE:WaitForChild("ExitModShop"):FireServer(nil, { Accessories = {}, Texture = "Standard" })
    lp.PlayerGui.ModShopUI.FinishedModifying:Fire()
    task.wait(0.2)
    lp.PlayerGui.GameGui.Enabled = true
    lp.PlayerGui.GameMenus.Enabled = true
    g.SetBackpackEnabled(true)
    workspace.CurrentCamera.CameraType = "Custom"
    workspace.CurrentCamera.CameraSubject = lp.Character.Humanoid
    workspace.CurrentCamera.FieldOfView = 70
    if workspace.LoadedInteriors:FindFirstChild("ModShop") then
        workspace.LoadedInteriors.ModShop:Destroy()
    end
    if workspace.LoadedInteriors:FindFirstChild("ModShopPlayerHolder") then
        workspace.LoadedInteriors.ModShopPlayerHolder:Destroy()
    end
end

local function quickRepairCar()
    if not _G.Functions.isPlayerInOwnCar() then return end
    local car = _G.Functions.getPlayerCar()
    local old = car:GetPivot()
    car:PivotTo(CFrame.new(-673, 25, 157))
    repeat task.wait() until getrenv()._G.InModShop == true
    print(replicatedStorage.FE:WaitForChild("ModShop"):InvokeServer(car.Name, "RepairVehicle"))
    exitModShop()
    repeat task.wait() until _G.Functions.isDriving() and _G.Functions.isPlayerInOwnCar()
    car = _G.Functions.getPlayerCar()
    car:PivotTo(old)
end

-- =====================================================================
-- 7. SECTION: Car fly
-- =====================================================================

carModsTab:Section({ Title = "Car fly" })

local carFlyToggle = carModsTab:Toggle({
    Title = "Enable Car Fly",
    Desc = "Weeeeeeeeeeeeeeee",
    Default = false,
    Callback = function(state)
        if not state then
            restoreSprings()
            if _G.Functions.isDriving() then
                _G.Functions.togglePlayerCar(true)
            end
        else
            disableSprings(_G.Functions.getPlayerCar())
        end
        controlledCFrame = nil
        _G.carFlyEnabled = state
    end,
})

local carFlySpeed = carModsTab:Slider({
    Title = "Car fly speed",
    Desc = "Sets how fast you fly duh",
    Step = 20,
    Value = { Min = 50, Max = 1000, Default = 200 },
    Callback = function(value) speed = value end,
})
registerConfig("carFlySpeed", carFlySpeed)

local carFlyBoost = carModsTab:Slider({
    Title = "Car fly boost speed",
    Desc = "Sets the multiplier of how fast you go when you press Left Shift",
    Step = 0.2,
    Value = { Min = 1, Max = 10, Default = 2 },
    Callback = function(value) multiplier = value end,
})
registerConfig("carFlyBoost", carFlyBoost)

local carFlyHelicopterToggle = carModsTab:Toggle({
    Title = "Enable Helicopter mode",
    Desc = "Helicopter helicopter",
    Default = false,
    Callback = function(state) _G.HelicopterFly = state end,
})

local carFlyHelicopterDistance = carModsTab:Slider({
    Title = "Helicopter distance",
    Desc = "idfk how to explain this",
    Step = 1,
    Value = { Min = 1, Max = 50, Default = 10 },
    Callback = function(value) _G.helicopterDistance = value end,
})
registerConfig("carFlyHelicopterDistance", carFlyHelicopterDistance)

local carFlyHelicopterHeight = carModsTab:Slider({
    Title = "Helicopter height",
    Desc = "idfk how to explain this",
    Step = 1,
    Value = { Min = -20, Max = 20, Default = 10 },
    Callback = function(value) _G.helicopterHeight = value end,
})
registerConfig("carFlyHelicopterHeight", carFlyHelicopterHeight)

local carFlyKeybindEnabled = false
local carFlyKeybindToggle = carModsTab:Toggle({
    Title = "Enable Car Fly Keybind",
    Desc = "Enable the keybind for car fly",
    Default = false,
    Callback = function(state) carFlyKeybindEnabled = state end,
})
registerConfig("carFlyKeybindToggle", carFlyKeybindToggle)

local currentFlyKeybind = Enum.KeyCode.F
local carFlyKeybind = carModsTab:Keybind({
    Title = "Car Fly Keybind",
    Desc = "Toggle weeeeeeeeeeeeeeeeeeeeeee",
    Value = "F",
    Callback = function(v) currentFlyKeybind = Enum.KeyCode[v] end,
})
registerConfig("carFlyKeybind", carFlyKeybind)

-- =====================================================================
-- 8. SECTION: Bounce
-- =====================================================================

carModsTab:Section({ Title = "Bounce" })

_G.carBounceEnabled = false
local carBounceEnabledToggle = carModsTab:Toggle({
    Title = "Enable Car Bounce",
    Desc = "Bouncy bounce",
    Default = false,
    Callback = function(state) _G.carBounceEnabled = state end,
})

_G.carBounceInverted = false
local carBounceInvertToggle = carModsTab:Toggle({
    Title = "Invert Car Bounce",
    Default = false,
    Callback = function(state) _G.carBounceInverted = state end,
})

_G.carBounceHeight = 3
local carBounceHeightSlider = carModsTab:Slider({
    Title = "Car bounce height",
    Desc = "Tall car",
    Step = 0.2,
    Value = { Min = 0, Max = 30, Default = 1 },
    Callback = function(value) _G.carBounceHeight = value end,
})
registerConfig("carBounceHeightSlider", carBounceHeightSlider)

_G.carBounceSpeed = 0.5
local carBounceSpeedSlider = carModsTab:Slider({
    Title = "Car bounce speed",
    Desc = "Bounce speed",
    Step = 0.1,
    Value = { Min = 0, Max = 20, Default = 0.5 },
    Callback = function(value) _G.carBounceSpeed = value end,
})
registerConfig("carBounceSpeedSlider", carBounceSpeedSlider)

_G.carBounceStart = 0
local carBounceStartSlider = carModsTab:Slider({
    Title = "Car bounce start height",
    Desc = "Basically ride height but for bounce",
    Step = 0.1,
    Value = { Min = -30, Max = 30, Default = 0 },
    Callback = function(value) _G.carBounceStart = value end,
})
registerConfig("carBounceStartSlider", carBounceStartSlider)

-- =====================================================================
-- 9. SECTION: Wheel mods
-- =====================================================================

carModsTab:Section({ Title = "Wheel mods" })

local camber = carModsTab:Slider({
    Title = "Apply camber",
    Desc = "Modifies the camber of the wheels",
    Step = 1,
    Value = { Min = -90, Max = 90, Default = 0 },
    Callback = function(value)
        local car = _G.Functions.getPlayerCar()
        if not car then return end
        for _, wheel in car.Wheels:GetChildren() do
            _G.Functions.applyCamber(wheel, value)
        end
    end,
})

local rideHeight = carModsTab:Slider({
    Title = "Ride height",
    Desc = "Modifies the wheels for a custom ride height offset",
    Step = 0.1,
    Value = { Min = -30, Max = 30, Default = 0 },
    Callback = function(value)
        local car = _G.Functions.getPlayerCar()
        if not car then return end
        for _, wheel in car.Wheels:GetChildren() do
            _G.Functions.applyAxleOffset(wheel, { Y = -value })
        end
    end,
})

local wheelWidth = carModsTab:Slider({
    Title = "Wheel width",
    Desc = "Modifies the wheels for a custom wheel width",
    Step = 0.1,
    Value = { Min = -20, Max = 20, Default = 0 },
    Callback = function(value)
        local car = _G.Functions.getPlayerCar()
        if not car then return end
        for _, wheel in car.Wheels:GetChildren() do
            _G.Functions.applyAxleOffset(wheel, { X = value })
        end
    end,
})

local function makeRideHeightSlider(title, wheelName)
    return carModsTab:Slider({
        Title = title,
        Step = 0.1,
        Value = { Min = -30, Max = 30, Default = 0 },
        Callback = function(value)
            local car = _G.Functions.getPlayerCar()
            if not car then return end
            for _, wheel in car.Wheels:GetChildren() do
                if wheel.Name == wheelName then
                    _G.Functions.applyAxleOffset(wheel, { Y = -value })
                end
            end
        end,
    })
end
local rideHeightFL = makeRideHeightSlider("Ride height front left",  "FL")
local rideHeightFR = makeRideHeightSlider("Ride height front right", "FR")
local rideHeightRL = makeRideHeightSlider("Ride height rear left",   "RL")
local rideHeightRR = makeRideHeightSlider("Ride height rear right",  "RR")

-- =====================================================================
-- 10. SECTION: Utility
-- =====================================================================

carModsTab:Section({ Title = "Utility" })

_G.deadDrive = false
local deadDriveToggle = carModsTab:Toggle({
    Title = "Dead drive",
    Desc = "Drive the car when it breaks or you die",
    Default = false,
    Callback = function(state) _G.deadDrive = state end,
})
registerConfig("deadDriveToggle", deadDriveToggle)

local fixCarButton = carModsTab:Button({
    Title = "Fix car",
    Desc = "Fixes your car by using the mod shop",
    Callback = function()
        if not lp:FindFirstChild("Is_Wanted") and _G.Functions.isDriving() and _G.Functions.isPlayerInOwnCar() then
            quickRepairCar()
        else
            _G.Functions.notif("Car mods", "You are wanted!")
        end
    end,
})

-- =====================================================================
-- 11. SECTION: Trolling
-- =====================================================================

carModsTab:Section({ Title = "Trolling" })

_G.earRapePlayerSelected = nil
local earRapePlayerDropdown = carModsTab:Dropdown({
    Title = "Earape Player",
    Desc = "Select what player to earrape",
    Values = {},
    Value = nil,
    AllowNone = true,
    Callback = function(option) _G.earRapePlayerSelected = option end,
})

_G.earRapePlayer = false
local earRapePlayerToggle = carModsTab:Toggle({
    Title = "Earrape Player",
    Desc = "This shit dont work basically but its here (you gotta be close to the player use fly and not move)",
    Default = false,
    Callback = function(state) _G.earRapePlayer = state end,
})

local function updateEarrapePlayers()
    local tempPlayers = {}
    for _, player in players:GetChildren() do
        if player.Name ~= lp.Name then table.insert(tempPlayers, player.Name) end
    end
    if earRapePlayerDropdown and type(earRapePlayerDropdown.Refresh) == "function" then
        pcall(function() earRapePlayerDropdown:Refresh(tempPlayers) end)
    end
end
updateEarrapePlayers()

-- =====================================================================
-- 12. SECTION: Random
-- =====================================================================

carModsTab:Section({ Title = "Random" })

local invertWheelSpeedToggle = carModsTab:Toggle({
    Title = "Invert drive directions",
    Desc = "Forward becomes reverse",
    Default = false,
    Callback = function(state)
        _G.invertWheelSpeed = state
        if state then
            setupInvertForCar()
            workspace.CurrentCamera.CameraSubject = _G.Functions.getChar()
        else
            cleanupInvertConns()
        end
    end,
})

local driveUpsideDownButton = carModsTab:Button({
    Title = "Drive car upside down",
    Desc = "Flips your car and puts your wheels above it to drive upside down",
    Callback = function()
        if not _G.Functions.isDriving() then return end
        local car = _G.Functions.getPlayerCar()
        local pos = car:GetPivot() * CFrame.new(0, 22, 0) * CFrame.Angles(0, math.pi, math.pi)
        _G.Functions.makeWeightlessCar(true)
        for _, wheel in car.Wheels:GetChildren() do wheel.CanCollide = false end
        car:PivotTo(pos)
        if rideHeight and type(rideHeight.Set) == "function" then
            pcall(function() rideHeight:Set(-15) end)
        end
        for _ = 1, 120 do
            car:PivotTo(pos)
            task.wait()
        end
        for _, wheel in car.Wheels:GetChildren() do wheel.CanCollide = true end
        workspace.CurrentCamera.CameraSubject = _G.Functions.getChar()
        game:GetService("ReplicatedStorage"):WaitForChild("FE"):WaitForChild("ChangeClientSetting"):InvokeServer("AutoCarFlipSetting", false)
        _G.Functions.invertSteering()
        if invertWheelSpeedToggle and type(invertWheelSpeedToggle.Set) == "function" then
            pcall(function() invertWheelSpeedToggle:Set(true) end)
        end
    end,
})

local flipped = false
local previousFlipCar = nil
local swapWheelsButton = carModsTab:Button({
    Title = "Swap front and rear wheels",
    Callback = function()
        if not _G.Functions.isPlayerInOwnCar() then return end
        local car = _G.Functions.getPlayerCar()
        local pos = car:GetPivot()
        flipped = not flipped
        if previousFlipCar ~= car then flipped = false end
        previousFlipCar = car
        if car.Wheels:FindFirstChild("FL") and car.Wheels:FindFirstChild("RL") then
            local a = (car.Wheels.FL.Position - car.Wheels.RL.Position).Magnitude
            if flipped then
                _G.Functions.applyAxleOffset(car.Wheels.FL, { Z = 0 })
                _G.Functions.applyAxleOffset(car.Wheels.RL, { Z = 0 })
            else
                _G.Functions.applyAxleOffset(car.Wheels.FL, { Z = a })
                _G.Functions.applyAxleOffset(car.Wheels.RL, { Z = -a })
            end
        end
        if car.Wheels:FindFirstChild("FR") and car.Wheels:FindFirstChild("RR") then
            local a = (car.Wheels.FL.Position - car.Wheels.RL.Position).Magnitude
            if flipped then
                _G.Functions.applyAxleOffset(car.Wheels.FR, { Z = 0 })
                _G.Functions.applyAxleOffset(car.Wheels.RR, { Z = 0 })
            else
                _G.Functions.applyAxleOffset(car.Wheels.FR, { Z = a })
                _G.Functions.applyAxleOffset(car.Wheels.RR, { Z = -a })
            end
        end
        car:PivotTo(pos)
    end,
})

local tricycleButton = carModsTab:Button({
    Title = "Make your car a threewheeler",
    Desc = "Merges the front wheels",
    Callback = function()
        if not _G.Functions.isDriving() then return end
        local car = _G.Functions.getPlayerCar()
        if car.Wheels:FindFirstChild("FL") and car.Wheels:FindFirstChild("FR") then
            local a = (car.Wheels.FL.Position - car.Wheels.FR.Position).Magnitude
            if flipped then
                _G.Functions.applyAxleOffset(car.Wheels.FL, { X = 0 })
                _G.Functions.applyAxleOffset(car.Wheels.FR, { X = 0 })
            else
                _G.Functions.applyAxleOffset(car.Wheels.FL, { X = -(a/2) })
                _G.Functions.applyAxleOffset(car.Wheels.FR, { X = -(a/2) })
            end
        end
    end,
})

local previousWeightless, previousWeightlessCar = false, nil
local makeWeightlessButton = carModsTab:Button({
    Title = "Makes your car weightless",
    Desc = "Usefull if you want really tall ride height since it makes it hard to flip",
    Callback = function()
        if not _G.Functions.isDriving() then return end
        local car = _G.Functions.getPlayerCar()
        if previousWeightlessCar == car and previousWeightless then
            _G.Functions.makeWeightlessCar(false)
        elseif previousWeightlessCar == car and not previousWeightless then
            _G.Functions.makeWeightlessCar(true)
        else
            previousWeightlessCar = nil
            _G.Functions.makeWeightlessCar(true)
        end
        previousWeightlessCar = car
        previousWeightless = not previousWeightless
    end,
})

local invertSteeringButton = carModsTab:Button({
    Title = "Invert steering",
    Callback = function() _G.Functions.invertSteering() end,
})

local flipCarInPlaceButton = carModsTab:Button({
    Title = "Flip car",
    Callback = function()
        if not _G.Functions.isDriving() then return end
        local car = _G.Functions.getPlayerCar()
        local pivot = car:GetPivot()
        local newPos = pivot.Position + Vector3.new(0, 5, 0)
        car:PivotTo(CFrame.new(newPos) * (pivot - pivot.Position) * CFrame.Angles(0, 0, math.pi))
    end,
})

-- =====================================================================
-- 13. SECTION: Other
-- =====================================================================

carModsTab:Section({ Title = "Other" })

local saveConfigButton = carModsTab:Button({
    Title = "Save Config",
    Desc = "Saves your config so it can be loaded next time",
    Callback = function() saveConfigFile() end,
})

loadConfigFile()

-- =====================================================================
-- 14. Input handling & loops
-- =====================================================================

userInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if carFlyKeybindEnabled and input.KeyCode == currentFlyKeybind then
        if carFlyToggle and type(carFlyToggle.Set) == "function" then
            pcall(function() carFlyToggle:Set(not _G.carFlyEnabled) end)
        end
    end
    local key = input.KeyCode.Name
    if keys[key] ~= nil then keys[key] = true end
end)

userInputService.InputEnded:Connect(function(input)
    local key = input.KeyCode.Name
    if keys[key] ~= nil then keys[key] = false end
end)

local lastDriving, debounce = 0, false
runService.Heartbeat:Connect(function()
    local char = _G.Functions.getChar()
    local car = _G.Functions.getPlayerCar()
    if not car or not char:FindFirstChild("Humanoid") then return end
    if _G.deadDrive and not debounce and (os.time() - lastDriving) < 2
        and char.Humanoid.Health <= 0.2 and not _G.Functions.isPlayerInOwnCar()
    then
        debounce = true
        repeat task.wait() until char.Humanoid.SeatPart == nil
        task.wait(0.5)
        car.DriverSeat:Sit(char.Humanoid)
        for _, part in char:GetChildren() do
            if part:IsA("BasePart") and string.find(part.Name, "Leg") then
                part.CanCollide = false
            end
        end
    end
    if _G.deadDrive and car:FindFirstChild("Control_Values") and car.Control_Values.Health.Value <= 0 then
        car.Control_Values.Health.Value = 69
    end
    if _G.Functions.isDriving() then
        lastDriving = os.time()
        debounce = false
    end
    if _G.deadDrive then
        if lighting.HealthBlur.Enabled then lighting.HealthBlur.Enabled = false end
        if lighting.HealthColor.Enabled then lighting.HealthColor.Enabled = false end
        if lp.PlayerGui.GameGui.HealthDamage.Visible then lp.PlayerGui.GameGui.HealthDamage.Visible = false end
    end
end)

runService.Heartbeat:Connect(function()
    if not _G.invertWheelSpeed then return end
    local car = _G.Functions.getPlayerCar()
    if car ~= invertCar then
        if car and _G.Functions.isDriving() then
            setupInvertForCar()
        else
            cleanupInvertConns()
        end
    end
end)

runService.Heartbeat:Connect(function(dt)
    if _G.carFlyEnabled then controlledFly(dt) end
    if _G.carBounceEnabled then carBounce(dt) end
    if _G.earRapePlayer and _G.earRapePlayerSelected
        and players:FindFirstChild(_G.earRapePlayerSelected)
        and _G.Functions.isDriving()
    then
        local car = _G.Functions.getPlayerCar()
        if not car or not car:FindFirstChild("Wheels") then return end
        local remote = car:FindFirstChild("Input_Events"):FindFirstChild("Drift")
        local target = players:FindFirstChild(_G.earRapePlayerSelected)
        local targetCharacter = target and target.Character
        if not targetCharacter then return end
        if _G.earRapePlayerAllWheels then
            for _, wheel in car.Wheels:GetChildren() do
                wheel.Arm:PivotTo(targetCharacter:GetPivot())
                wheel.CanCollide = false
            end
        else
            _G.Functions.setWheelWorldPosition(car.Wheels.FR, targetCharacter:GetPivot().Position)
            for _, wheel in car.Wheels:GetChildren() do
                wheel.CanCollide = (wheel.Name ~= "FR")
            end
        end
        if remote then remote:FireServer(math.huge, math.huge) end
    end
end)

_G.carMods = true
