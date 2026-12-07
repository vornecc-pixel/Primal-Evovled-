--!nonstrict
-- PRIMAL EVOLVED // FULL SOURCE — everything lives in this one file.
-- Sections, top to bottom: PrimalUI library (embedded), PE_Creature, PE_Features,
-- PE_Players, PE_Hub, Progression suite. Each module body keeps its own function
-- scope (per-script local limits) — edit in place, no build step.

-- ================= PrimalUI library (embedded) =================
local __PE_UI = (function()
--[[
    Primal UI Library v1.5.0
    A dark, gamesense-style Roblox UI library.

    Features:
      - Windows, tabs (animated switching + Ctrl+1..9 shortcuts), sections
      - Toggles, Sliders, Dropdowns, MultiDropdowns, Buttons, TextBoxes, Keybinds, ColorPickers
      - Custom notifications (load / toggle / config events)
      - Config system: Save / Load / Delete / List / Autoload (file or in-memory fallback)
      - Keybind list widget, watermark (FPS / ping), feature search, tooltips
      - Menu toggle key, Unload
      - Keybinds support keyboard AND mouse buttons (Mouse1/2/3)
]]

local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local RunService       = game:GetService("RunService")
local HttpService      = game:GetService("HttpService")
local TextService      = game:GetService("TextService")
local Players          = game:GetService("Players")
local LocalPlayer      = Players.LocalPlayer

--==================================================
-- Library table
--==================================================
local ui = {
    Version       = "1.5.0",
    Flags         = {},   -- flag -> { Type, Serialize, Apply }
    Keybinds      = {},   -- keybind registry (for the keybind list)
    Connections   = {},   -- every rbx connection, for clean Unload
    ConfigFolder  = "overtonight.ovx/Configs",
    Unloaded      = false,
    Animations    = { Enabled = true, Style = "Fade" }, -- Fade | Slide | Scale | Bounce | Slide Left
}

local THEME = {
    WindowBg      = Color3.fromRGB(21, 21, 21),
    HolderBg      = Color3.fromRGB(14, 14, 14),
    ElementBg     = Color3.fromRGB(19, 19, 19),
    ToggleBg      = Color3.fromRGB(18, 18, 18),
    Border        = Color3.fromRGB(29, 29, 29),
    ElementBorder = Color3.fromRGB(30, 30, 30),
    Accent        = Color3.fromRGB(91, 134, 198),
    TextOn        = Color3.fromRGB(255, 255, 255),
    TextOff       = Color3.fromRGB(200, 200, 200),
}

--==================================================
-- Theme presets
-- Any element created with a THEME color is auto-bound to that
-- role (see create()), so presets reskin the whole UI live —
-- including elements added to the library later.
--==================================================
local THEME_DEFAULTS = {}
for k, v in pairs(THEME) do THEME_DEFAULTS[k] = v end

ui.ThemeName = "Default Blue"
ui.ThemeHooks = {} -- stateful elements register refresh callbacks here

ui.Themes = {
    ["Default Blue"] = {},
    ["Violet"]  = { Accent = Color3.fromRGB(150, 100, 210) },
    ["Emerald"] = { Accent = Color3.fromRGB(95, 185, 120) },
    ["Crimson"] = { Accent = Color3.fromRGB(205, 85, 90) },
    ["Aqua"]    = { Accent = Color3.fromRGB(85, 185, 205) },
    ["Amber"]   = { Accent = Color3.fromRGB(215, 165, 85) },
    ["Rose"]    = { Accent = Color3.fromRGB(220, 105, 165) },
    ["Mono"]    = { Accent = Color3.fromRGB(200, 200, 200) },
    ["Light"]   = {
        WindowBg      = Color3.fromRGB(226, 226, 230),
        HolderBg      = Color3.fromRGB(238, 238, 242),
        ElementBg     = Color3.fromRGB(233, 233, 237),
        ToggleBg      = Color3.fromRGB(236, 236, 239),
        Border        = Color3.fromRGB(198, 198, 204),
        ElementBorder = Color3.fromRGB(203, 203, 209),
        TextOn        = Color3.fromRGB(28, 28, 32),
        TextOff       = Color3.fromRGB(95, 95, 100),
    },
}
ui.ThemeOrder = { "Default Blue", "Violet", "Emerald", "Crimson", "Aqua", "Amber", "Rose", "Mono", "Light" }

-- obj -> { {role=..., prop=...}, ... } (weak keys: dead guis clean up)
local THEME_OBJECTS = setmetatable({}, { __mode = "k" })

local function bindThemeRole(obj, prop, role)
    THEME_OBJECTS[obj] = THEME_OBJECTS[obj] or {}
    table.insert(THEME_OBJECTS[obj], { role = role, prop = prop })
end

function ui:ListThemes()
    local names = {}
    for _, name in ipairs(self.ThemeOrder) do table.insert(names, name) end
    return names
end

function ui:AddTheme(name, preset)
    if not self.Themes[name] then table.insert(self.ThemeOrder, name) end
    self.Themes[name] = preset
    if self.ThemesChanged then self.ThemesChanged() end
end

function ui:SetTheme(name)
    local preset = self.Themes[name]
    if not preset then return false end
    self.ThemeName = name
    for role in pairs(THEME_DEFAULTS) do
        THEME[role] = preset[role] or THEME_DEFAULTS[role]
    end
    for obj, bindings in pairs(THEME_OBJECTS) do
        for _, b in ipairs(bindings) do
            pcall(function() obj[b.prop] = THEME[b.role] end)
        end
    end
    for _, hook in ipairs(self.ThemeHooks) do pcall(hook) end
    self:RefreshKeybindList()
    return true
end

--==================================================
-- Font system: built-in families + downloadable custom fonts.
-- Every text element created via create() is auto-registered,
-- so ui:SetFont() reskins the whole UI live — including
-- anything added to the library later.
--==================================================
local FONT_REGISTRY = {
    -- built-in Roblox families (no download required)
    { Name = "Zekton",        Id = "rbxasset://fonts/families/Zekton.json" },
    { Name = "Michroma",      Id = "rbxasset://fonts/families/Michroma.json" },
    { Name = "Sarpanch",      Id = "rbxasset://fonts/families/Sarpanch.json" },
    { Name = "Oswald",        Id = "rbxasset://fonts/families/Oswald.json" },
    { Name = "Ubuntu",        Id = "rbxasset://fonts/families/Ubuntu.json" },
    { Name = "Nunito",        Id = "rbxasset://fonts/families/Nunito.json" },
    { Name = "Roboto Mono",   Id = "rbxasset://fonts/families/RobotoMono.json" },
    { Name = "Source Sans",   Id = "rbxasset://fonts/families/SourceSansPro.json" },
    { Name = "Titillium Web", Id = "rbxasset://fonts/families/TitilliumWeb.json" },
    { Name = "Kalam",         Id = "rbxasset://fonts/families/Kalam.json" },
    { Name = "Inconsolata",   Id = "rbxasset://fonts/families/Inconsolata.json" },
}

local FONT         = nil -- current font (mutable, see ui:SetFont)
do
    local ok, f = pcall(Font.new, FONT_REGISTRY[1].Id)
    FONT = (ok and f) or Font.default
end
local FONT_CACHE   = {}                            -- name -> Font object
local TEXT_OBJECTS = setmetatable({}, { __mode = "k" }) -- weak: dead guis clean themselves up

function ui:ListFonts()
    local names = {}
    for _, entry in ipairs(FONT_REGISTRY) do
        table.insert(names, entry.Name)
    end
    return names
end

function ui:SetFont(name)
    for _, entry in ipairs(FONT_REGISTRY) do
        if entry.Name == name then
            local font = FONT_CACHE[name]
            if not font then
                if not entry.Id then return false end -- custom font that failed to load
                local ok, result = pcall(Font.new, entry.Id)
                if not ok then
                    self:Notify({ Title = "Fonts", Text = "Font unavailable: " .. name, Type = "error" })
                    return false
                end
                font = result
                FONT_CACHE[name] = font
            end
            FONT = font -- future elements pick this up
            for obj in pairs(TEXT_OBJECTS) do -- existing elements reskin live
                pcall(function() obj.FontFace = font end)
            end
            return true
        end
    end
    return false
end

-- Register a downloadable custom font (TTF). Needs getcustomasset + writefile.
-- regularUrl is required, boldUrl is optional (falls back to regular).
function ui:RegisterFont(name, regularUrl, boldUrl)
    if typeof(getcustomasset) ~= "function" or typeof(writefile) ~= "function" then
        self:Notify({ Title = "Fonts", Text = "Custom fonts need getcustomasset + writefile", Type = "warning" })
        return false
    end

    local ok = pcall(function()
        local folder = "overtonight.ovx/Fonts"
        if typeof(makefolder) == "function" and (typeof(isfolder) ~= "function" or not isfolder(folder)) then
            makefolder(folder)
        end

        local function ensureFile(fileName, url)
            local path = folder .. "/" .. fileName
            if typeof(isfile) ~= "function" or not isfile(path) then
                writefile(path, game:HttpGet(url))
            end
            return getcustomasset(path)
        end

        local regularAsset = ensureFile(name .. "-Regular.ttf", regularUrl)
        local boldAsset    = boldUrl and ensureFile(name .. "-Bold.ttf", boldUrl) or regularAsset

        local familyPath = folder .. "/" .. name .. ".json"
        writefile(familyPath, HttpService:JSONEncode({
            name = name,
            faces = {
                { name = "Regular", weight = 400, style = "normal", assetId = regularAsset },
                { name = "Bold",    weight = 700, style = "normal", assetId = boldAsset },
            },
        }))

        FONT_CACHE[name] = Font.new(getcustomasset(familyPath))
        table.insert(FONT_REGISTRY, { Name = name, Custom = true })
    end)

    if not ok then
        self:Notify({ Title = "Fonts", Text = "Failed to load font '" .. name .. "'", Type = "error" })
        return false
    end
    if self.FontsChanged then self.FontsChanged() end
    return true
end

local NOTIF_COLORS = {
    info    = THEME.Accent,
    success = Color3.fromRGB(111, 184, 116),
    warning = Color3.fromRGB(214, 178, 92),
    error   = Color3.fromRGB(205, 92, 92),
}

local ACTIVE_GREEN = Color3.fromRGB(111, 184, 116) -- keybind list "on" color

local MOUSE_NAMES = {
    [Enum.UserInputType.MouseButton1] = "Mouse1",
    [Enum.UserInputType.MouseButton2] = "Mouse2",
    [Enum.UserInputType.MouseButton3] = "Mouse3",
}

--==================================================
-- Helpers
--==================================================
local function create(class, props)
    local instance = Instance.new(class)
    -- auto-register text elements so ui:SetFont() covers everything,
    -- including elements added to the library in the future
    if class == "TextLabel" or class == "TextButton" or class == "TextBox" then
        TEXT_OBJECTS[instance] = true
    end
    for prop, value in pairs(props) do
        instance[prop] = value
    end
    -- auto theme binding: any Color3 property matching a THEME role color
    -- is bound to that role so ui:SetTheme() recolors it live
    for prop, value in pairs(props) do
        if typeof(value) == "Color3" then
            for role, roleColor in pairs(THEME) do
                if value == roleColor then
                    bindThemeRole(instance, prop, role)
                    break
                end
            end
        end
    end
    return instance
end

local function tween(obj, info, props)
    TweenService:Create(obj, info, props):Play()
end

function ui:Connect(signal, fn)
    local conn = signal:Connect(fn)
    table.insert(self.Connections, conn)
    return conn
end

local function isTyping()
    return UserInputService:GetFocusedTextBox() ~= nil
end

-- shared mouse helpers
local Mouse = LocalPlayer:GetMouse()

local function isMouseOverGui(gui)
    local guiPos   = gui.AbsolutePosition
    local guiSize  = gui.AbsoluteSize
    local mousePos = Vector2.new(Mouse.X, Mouse.Y)
    return mousePos.X >= guiPos.X and mousePos.X <= guiPos.X + guiSize.X
       and mousePos.Y >= guiPos.Y and mousePos.Y <= guiPos.Y + guiSize.Y
end

local NUMBER_KEYS = {
    Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three,
    Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six,
    Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine,
}

-- generic widget dragging: drags from ANY non-interactive spot on the handle
-- (interactive controls sink the click -> gameProcessed -> no drag)
local function makeDraggable(frame, handle, onDragEnd)
    handle = handle or frame
    local dragging, dragStart, startPos = false, nil, nil
    ui:Connect(UserInputService.InputBegan, function(input, gameProcessed)
        if gameProcessed then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1
            and frame.Visible and isMouseOverGui(handle) then
            dragging  = true
            dragStart = input.Position
            startPos  = frame.Position
        end
    end)
    ui:Connect(UserInputService.InputChanged, function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
                                       startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
    ui:Connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 and dragging then
            dragging = false
            if onDragEnd then onDragEnd() end
        end
    end)
end

--==================================================
-- Animations (5 styles, optional)
--==================================================
local function getUIScale(gui)
    local s = gui:FindFirstChildOfClass("UIScale")
    if not s then s = create("UIScale", { Parent = gui, Scale = 1 }) end
    return s
end

-- animates a gui into view using the configured style
function ui:AnimateIn(gui, basePos)
    local scaleObj = getUIScale(gui)
    local isCanvas = gui:IsA("CanvasGroup")
    basePos = basePos or gui.Position

    -- reset to final state
    scaleObj.Scale = 1
    gui.Position = basePos
    if isCanvas then gui.GroupTransparency = 0 end
    if not self.Animations.Enabled then return end

    local style = self.Animations.Style
    local guiProps = {}
    local scaleFrom = nil
    local info

    if style == "Fade" then
        info = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        if isCanvas then
            gui.GroupTransparency = 1
            guiProps.GroupTransparency = 0
        else
            scaleFrom = 0.98
        end
    elseif style == "Slide" then
        info = TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        gui.Position = basePos + UDim2.new(0, 0, 0, 8)
        guiProps.Position = basePos
        if isCanvas then
            gui.GroupTransparency = 1
            guiProps.GroupTransparency = 0
        end
    elseif style == "Scale" then
        info = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        scaleFrom = 0.96
        if isCanvas then
            gui.GroupTransparency = 0.6
            guiProps.GroupTransparency = 0
        end
    elseif style == "Bounce" then
        info = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        scaleFrom = 0.94
        if isCanvas then
            gui.GroupTransparency = 0.4
            guiProps.GroupTransparency = 0
        end
    elseif style == "Slide Left" then
        info = TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        gui.Position = basePos + UDim2.new(0, -14, 0, 0)
        guiProps.Position = basePos
        if isCanvas then
            gui.GroupTransparency = 1
            guiProps.GroupTransparency = 0
        end
    end

    if scaleFrom then
        scaleObj.Scale = scaleFrom
        tween(scaleObj, info, { Scale = 1 })
    end
    if next(guiProps) then
        tween(gui, info, guiProps)
    end
end

--==================================================
-- File system (executor) with in-memory fallback
--==================================================
local memoryStore = {}
local hasFS = typeof(writefile) == "function" and typeof(readfile) == "function"

local function fs_ensureFolder()
    if hasFS and typeof(makefolder) == "function" then
        pcall(function()
            if typeof(isfolder) ~= "function" or not isfolder(ui.ConfigFolder) then
                makefolder(ui.ConfigFolder)
            end
        end)
    end
end

local function fs_write(path, content)
    if hasFS then
        fs_ensureFolder()
        return pcall(writefile, path, content)
    end
    memoryStore[path] = content
    return true
end

local function fs_read(path)
    if hasFS then
        local ok, res = pcall(function()
            if typeof(isfile) == "function" and not isfile(path) then return nil end
            return readfile(path)
        end)
        if ok then return res end
        return nil
    end
    return memoryStore[path]
end

local function fs_delete(path)
    if hasFS then
        if typeof(delfile) == "function" then return pcall(delfile, path) end
        return false
    end
    memoryStore[path] = nil
    return true
end

local function fs_list()
    local names = {}
    if hasFS and typeof(listfiles) == "function" then
        pcall(function()
            for _, path in ipairs(listfiles(ui.ConfigFolder)) do
                local name = path:match("([^/\\]+)%.json$")
                if name and name ~= "_index" then
                    table.insert(names, name)
                end
            end
        end)
    else
        for path in pairs(memoryStore) do
            local name = path:match("([^/\\]+)%.json$")
            if name then table.insert(names, name) end
        end
    end
    table.sort(names)
    return names
end

--==================================================
-- Notifications (compact, content-sized, screen-relative)
--==================================================
function ui:Notify(options)
    if typeof(options) == "string" then options = { Text = options } end
    options = options or {}
    local holder = ui.NotificationHolder
    if not holder then return end

    local title    = options.Title
    local text     = options.Text or ""
    local duration = options.Duration or 3
    local nType    = options.Type or "info"
    -- "info" bars follow the current accent so themes apply to notifications too
    local color    = (nType == "info") and THEME.Accent or (NOTIF_COLORS[nType] or THEME.Accent)
    local hasBoth  = title and title ~= "" and text ~= ""

    -- measure content -> card is only as wide as it needs to be,
    -- and never wider than a fraction of the screen
    local viewport  = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local maxWidth  = math.clamp(math.floor(viewport.X * 0.22), 140, 230)
    local longest   = (title and #title > #text) and title or text
    -- some executors' Font objects fail GetTextSize's cast -> fall back to an estimate
    local okSize, measured = pcall(function()
        return TextService:GetTextSize(longest, 12, FONT, Vector2.new(10000, 10000))
    end)
    local textWidth = (okSize and measured and measured.X) or (#longest * 7)
    local width     = math.clamp(math.ceil(textWidth) + 24, 118, maxWidth)
    local height    = hasBoth and 38 or 22

    local wrapper = create("Frame", {
        Name = "Notification",
        Parent = holder,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, height),
        ClipsDescendants = true,
    })

    local card = create("Frame", {
        Name = "Card",
        Parent = wrapper,
        AnchorPoint = Vector2.new(1, 0), -- right-aligned inside the holder
        BackgroundColor3 = THEME.ElementBg,
        BorderColor3 = THEME.ElementBorder,
        Size = UDim2.new(0, width, 1, 0),
        Position = UDim2.new(1, width + 24, 0, 0), -- slides in from the right
    })

    create("Frame", { -- type accent bar
        Name = "TypeBar",
        Parent = card,
        BorderSizePixel = 0,
        BackgroundColor3 = color,
        Size = UDim2.new(0, 2, 1, 0),
    })

    if hasBoth then
        create("TextLabel", {
            Name = "Title", Parent = card, BackgroundTransparency = 1,
            Position = UDim2.new(0, 9, 0, 3), Size = UDim2.new(1, -12, 0, 13),
            FontFace = FONT, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
            TextColor3 = THEME.TextOn, Text = title, TextTruncate = Enum.TextTruncate.AtEnd,
        })
        create("TextLabel", {
            Name = "Text", Parent = card, BackgroundTransparency = 1,
            Position = UDim2.new(0, 9, 0, 17), Size = UDim2.new(1, -12, 0, 18),
            FontFace = FONT, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextColor3 = THEME.TextOff, Text = text, TextTruncate = Enum.TextTruncate.AtEnd,
        })
    else
        create("TextLabel", {
            Name = "Text", Parent = card, BackgroundTransparency = 1,
            Position = UDim2.new(0, 9, 0, 0), Size = UDim2.new(1, -12, 1, 0),
            FontFace = FONT, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
            TextColor3 = THEME.TextOff, Text = text, TextTruncate = Enum.TextTruncate.AtEnd,
        })
    end

    if self.Animations.Enabled then
        tween(card, TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
              { Position = UDim2.new(1, 0, 0, 0) })
    else
        card.Position = UDim2.new(1, 0, 0, 0)
    end

    task.delay(duration, function()
        if ui.Unloaded or not card.Parent then return end
        if ui.Animations.Enabled then
            local t = TweenService:Create(card,
                TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
                { Position = UDim2.new(1, width + 24, 0, 0) })
            t:Play()
            t.Completed:Wait()
        end
        wrapper:Destroy()
    end)
end

--==================================================
-- Keybind handler (keyboard + mouse buttons)
--==================================================
local function createKeybindHandler(keybindButton, options)
    options = options or {}
    local handler = {}
    local listening       = false
    local suppressClick   = false
    local boundEnum       = options.Default or Enum.KeyCode.Unknown -- KeyCode OR UserInputType
    local bindType        = options.Mode or "Toggle"                -- "Toggle" | "Hold" | "Always"
    local holdActive      = false

    local function displayName(enumItem)
        if not enumItem or enumItem == Enum.KeyCode.Unknown then return "None" end
        if enumItem.EnumType == Enum.KeyCode then return enumItem.Name end
        return MOUSE_NAMES[enumItem] or enumItem.Name
    end

    local function updateButton()
        keybindButton.Text = "[" .. displayName(boundEnum) .. "]"
    end

    local function matches(input)
        if not boundEnum or boundEnum == Enum.KeyCode.Unknown then return false end
        if boundEnum.EnumType == Enum.KeyCode then
            return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == boundEnum
        end
        return input.UserInputType == boundEnum
    end

    local function fire(pressed)
        if options.Callback then
            task.spawn(options.Callback, boundEnum, bindType, pressed)
        end
    end

    local function setKey(enumItem)
        boundEnum = enumItem or Enum.KeyCode.Unknown
        listening = false
        updateButton()
        if handler.Changed then handler.Changed() end
    end

    -- left click: start/stop listening
    ui:Connect(keybindButton.MouseButton1Click, function()
        if suppressClick then suppressClick = false return end
        if listening then
            listening = false
            updateButton()
        else
            listening = true
            keybindButton.Text = "[...]"
        end
    end)

    -- right click: mode picker (Toggle / Hold / Always)
    ui:Connect(keybindButton.MouseButton2Click, function()
        local modeWindow = keybindButton:FindFirstChild("KeybindModeWindow")
        if not modeWindow then
            modeWindow = create("Frame", {
                Name = "KeybindModeWindow",
                Parent = keybindButton,
                Visible = false,
                ZIndex = 50,
                BackgroundColor3 = THEME.ElementBg,
                Size = UDim2.new(0, 48, 0, 45),
                Position = UDim2.new(0, -5, 0, 16),
                BorderColor3 = THEME.ElementBorder,
            })
            create("UIListLayout", { Parent = modeWindow, SortOrder = Enum.SortOrder.LayoutOrder })

            local function createOption(text, value)
                local opt = create("TextButton", {
                    Text = text,
                    ZIndex = 51,
                    Size = UDim2.new(1, 0, 0, 15),
                    BackgroundTransparency = 1,
                    TextColor3 = bindType == value and THEME.TextOn or THEME.TextOff,
                    FontFace = FONT,
                    TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    Parent = modeWindow,
                })
                create("UIPadding", { Parent = opt, PaddingLeft = UDim.new(0, 4) })
                ui:Connect(opt.MouseButton1Click, function()
                    bindType = value
                    modeWindow.Visible = false
                    for _, child in ipairs(modeWindow:GetChildren()) do
                        if child:IsA("TextButton") then
                            child.TextColor3 = child.Text == text and THEME.TextOn or THEME.TextOff
                        end
                    end
                    if bindType == "Always" then fire(true) end
                    if handler.Changed then handler.Changed() end
                end)
            end

            createOption("Toggle", "Toggle")
            createOption("Hold", "Hold")
            createOption("Always", "Always")

            table.insert(ui.ThemeHooks, function()
                for _, child in ipairs(modeWindow:GetChildren()) do
                    if child:IsA("TextButton") then
                        child.TextColor3 = child.Text == bindType and THEME.TextOn or THEME.TextOff
                    end
                end
            end)
        end
        modeWindow.Visible = not modeWindow.Visible
        if modeWindow.Visible then ui:AnimateIn(modeWindow) end
    end)

    -- input capture / activation
    ui:Connect(UserInputService.InputBegan, function(input, gameProcessed)
        if listening then
            if gameProcessed then return end
            if input.UserInputType == Enum.UserInputType.Keyboard then
                if input.KeyCode == Enum.KeyCode.Escape then
                    listening = false          -- cancel, keep old bind
                    updateButton()
                elseif input.KeyCode == Enum.KeyCode.BackSpace or input.KeyCode == Enum.KeyCode.Delete then
                    setKey(Enum.KeyCode.Unknown) -- clear bind
                else
                    setKey(input.KeyCode)
                end
            elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
                suppressClick = true           -- don't let the click re-open listening
                setKey(Enum.UserInputType.MouseButton1)
            elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
                setKey(Enum.UserInputType.MouseButton2)
            end
            return
        end

        -- activation path
        if isTyping() then return end
        if bindType == "Always" then return end
        if matches(input) then
            if bindType == "Toggle" then
                fire(true)
            elseif bindType == "Hold" then
                holdActive = true
                fire(true)
            end
        end
    end)

    ui:Connect(UserInputService.InputEnded, function(input)
        if bindType == "Hold" and holdActive and matches(input) then
            holdActive = false
            fire(false)
        end
    end)

    function handler.Get()        return boundEnum, bindType end
    function handler.Set(enumItem) setKey(enumItem) end
    function handler.SetMode(mode) bindType = mode if handler.Changed then handler.Changed() end end
    function handler.GetMode()    return bindType end
    function handler.Display()    return displayName(boundEnum) end
    function handler.IsBound()    return boundEnum ~= nil and boundEnum ~= Enum.KeyCode.Unknown end

    updateButton()
    return handler
end

--==================================================
-- Config system
--==================================================
function ui:ListConfigs()
    return fs_list()
end

-- HUD overlay panels (watermark, keybind list, creature/player cards...).
-- Registered panels are draggable and their positions ride along inside
-- every config file (under "__hud"), and are auto-saved on every move.
ui.HudPanels    = {} -- id -> { frame = GuiObject, default = UDim2 }
ui.HudPositions = {} -- id -> { xScale, xOffset, yScale, yOffset } (JSON-safe)

function ui:RegisterHudPanel(id, frame, handle)
    if typeof(id) ~= "string" or typeof(frame) ~= "Instance" then return end
    self.HudPanels[id] = { frame = frame, default = frame.Position }
    local p = self.HudPositions[id]
    if p and #p == 4 then -- a config was loaded before this panel existed
        frame.Position = UDim2.new(p[1], p[2], p[3], p[4])
    end
    makeDraggable(frame, handle, function() self:_OnHudMoved(id) end)
end

function ui:_ApplyHudPositions()
    for id, p in pairs(self.HudPositions) do
        local entry = self.HudPanels[id]
        if entry and #p == 4 and entry.frame and entry.frame.Parent then
            entry.frame.Position = UDim2.new(p[1], p[2], p[3], p[4])
        end
    end
end

function ui:_OnHudMoved(id)
    local entry = self.HudPanels[id]
    if not entry or not entry.frame or not entry.frame.Parent then return end
    local pos = entry.frame.Position
    self.HudPositions[id] = { pos.X.Scale, pos.X.Offset, pos.Y.Scale, pos.Y.Offset }
    -- "config always saves where HUD are placed": persist immediately
    local name = self.ActiveConfig
    if not name or name == "" then
        name = "default"
        self.ActiveConfig = name
        local al = self:GetAutoload()
        if not al or al == "" then self:SetAutoload(name) end -- bring it back next session
    end
    pcall(function() self:SaveConfig(name) end)
end

function ui:ResetHudPositions()
    table.clear(self.HudPositions)
    for _, entry in pairs(self.HudPanels) do
        if entry.frame and entry.frame.Parent then entry.frame.Position = entry.default end
    end
    local name = self.ActiveConfig
    if name and name ~= "" then pcall(function() self:SaveConfig(name) end) end
end

function ui:SaveConfig(name)
    if not name or name == "" then name = "default" end
    local data = {}
    for flag, el in pairs(self.Flags) do
        local ok, value = pcall(el.Serialize)
        if ok then data[flag] = { Type = el.Type, Value = value } end
    end
    data.__hud = self.HudPositions -- HUD overlay placement rides along in every config
    local ok = fs_write(self.ConfigFolder .. "/" .. name .. ".json", HttpService:JSONEncode(data))
    if ok then self.ActiveConfig = name end
    return ok
end

function ui:LoadConfig(name, silent)
    local raw = fs_read(self.ConfigFolder .. "/" .. name .. ".json")
    if not raw then return false end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
    if not ok or typeof(data) ~= "table" then return false end
    for flag, entry in pairs(data) do
        local el = self.Flags[flag]
        if el and el.Apply and typeof(entry) == "table" then
            pcall(el.Apply, entry.Value)
        end
    end
    if typeof(data.__hud) == "table" then
        for id, p in pairs(data.__hud) do
            if typeof(p) == "table" and #p == 4 then self.HudPositions[id] = p end
        end
        self:_ApplyHudPositions()
    end
    self.ActiveConfig = name
    return true
end

function ui:DeleteConfig(name)
    return fs_delete(self.ConfigFolder .. "/" .. name .. ".json")
end

function ui:SetAutoload(name)
    fs_ensureFolder()
    return fs_write(self.ConfigFolder .. "/autoload.txt", name)
end

function ui:GetAutoload()
    return fs_read(self.ConfigFolder .. "/autoload.txt")
end

function ui:ClearAutoload()
    return fs_delete(self.ConfigFolder .. "/autoload.txt")
end

--==================================================
-- Animated ASCII background (matrix-style characters w/ accent sparkles)
--==================================================
local ASCII_CHARS = { "0","1","2","3","4","5","6","7","8","9","%","*","#",":",";","+","=","/","-","." }
ui.AsciiBgEnabled = true

local function hexOf(c)
    return string.format("#%02X%02X%02X",
        math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

function ui:_BuildAsciiBackground(holder)
    -- lives INSIDE the window only, behind all sections
    local label = create("TextLabel", {
        Name = "AsciiBackground",
        Parent = holder,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json"), -- must stay monospace
        TextSize = 13,
        RichText = true,
        Text = "",
        TextColor3 = Color3.fromRGB(38, 38, 44),
        TextTransparency = 0.55, -- subtle: background texture, not a feature
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ClipsDescendants = true,
        ZIndex = 1,
    })
    TEXT_OBJECTS[label] = nil -- exempt from ui:SetFont (grid alignment needs monospace)

    self.AsciiBgLabel = label

    local rng = Random.new()
    local cols, rows = 90, 26
    local function measure()
        local size = label.AbsoluteSize
        cols = math.clamp(math.floor(size.X / 7.5), 20, 120)
        rows = math.clamp(math.floor(size.Y / 14), 10, 60)
    end
    measure()

    local elapsed, ticks = 0, 0
    self:Connect(RunService.Heartbeat, function(dt)
        if not self.AsciiBgEnabled or not label.Visible then return end
        -- no work while the window (or any ancestor) is hidden
        local p = label.Parent
        while p do
            if p:IsA("GuiObject") and not p.Visible then return end
            if p:IsA("LayerCollector") and not p.Enabled then return end
            p = p.Parent
        end
        elapsed += dt
        if elapsed < 1/7 then return end -- ~7 updates/sec
        elapsed = 0
        ticks += 1
        if ticks % 30 == 0 then measure() end -- track window resizes

        local accent  = THEME.Accent
        local dimHex  = hexOf(accent:Lerp(THEME.HolderBg, 0.72))
        local glowHex = hexOf(accent:Lerp(THEME.HolderBg, 0.25))
        label.TextColor3 = THEME.HolderBg:Lerp(THEME.TextOff, 0.10) -- barely above background

        local parts = table.create(cols * rows + rows)
        local n = 0
        for _ = 1, rows do
            for _ = 1, cols do
                local ch = ASCII_CHARS[rng:NextInteger(1, #ASCII_CHARS)]
                local roll = rng:NextNumber()
                if roll < 0.006 then      -- rare bright accent sparkle
                    ch = '<font color="' .. glowHex .. '">' .. ch .. "</font>"
                elseif roll < 0.028 then  -- dim accent sparkle
                    ch = '<font color="' .. dimHex .. '">' .. ch .. "</font>"
                end
                n += 1
                parts[n] = ch
            end
            n += 1
            parts[n] = "\n"
        end
        label.Text = table.concat(parts)
    end)
end

function ui:SetAsciiBackground(state)
    self.AsciiBgEnabled = state
    if self.AsciiBgLabel then
        self.AsciiBgLabel.Visible = state
    end
end

--==================================================
-- HUD overlay style — matches the creature/dino ESP card:
-- translucent dark-teal panel, 1px teal stroke, corner brackets.
-- Deliberately NOT theme-bound: HUD keeps the in-game look.
--==================================================
local HUD_PANEL  = Color3.fromRGB(6, 38, 43)
local HUD_ACCENT = Color3.fromRGB(0, 146, 138)
local HUD_HI     = Color3.fromRGB(0, 190, 176)

local function hudStyleFrame(frame)
    frame.BackgroundColor3 = HUD_PANEL
    frame.BackgroundTransparency = 0.28
    frame.BorderSizePixel = 0
    create("UIStroke", { Parent = frame, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Color = HUD_ACCENT, Thickness = 1 })
    for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
        for _, dims in ipairs({ { 14, 2 }, { 2, 14 } }) do
            create("Frame", {
                Parent = frame, BorderSizePixel = 0, BackgroundColor3 = HUD_ACCENT,
                AnchorPoint = Vector2.new(c[1], c[2]), Position = UDim2.new(c[1], 0, c[2], 0),
                Size = UDim2.fromOffset(dims[1], dims[2]),
            })
        end
    end
end

--==================================================
-- Keybind list widget
--==================================================
function ui:_BuildKeybindList(screenGui)
    local frame = create("Frame", {
        Name = "KeybindList",
        Parent = screenGui,
        Size = UDim2.new(0, 190, 0, 24),
        Position = UDim2.new(0, 16, 0.35, 0),
    })
    hudStyleFrame(frame)

    local title = create("TextLabel", {
        Name = "Title",
        Parent = frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 20),
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = HUD_HI,
        Text = "KEYBINDS",
    })

    create("Frame", {
        Name = "Accent",
        Parent = frame,
        BorderSizePixel = 0,
        BackgroundColor3 = HUD_ACCENT,
        BackgroundTransparency = 0.45,
        Size = UDim2.new(1, -20, 0, 1),
        Position = UDim2.new(0, 10, 0, 20),
    })

    local rows = create("Frame", {
        Name = "Rows",
        Parent = frame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 24),
        Size = UDim2.new(1, 0, 0, 0),
    })
    create("UIListLayout", { Parent = rows, SortOrder = Enum.SortOrder.LayoutOrder })

    ui:RegisterHudPanel("keybinds", frame) -- draggable + position saved to config

    self.KeybindListFrame = frame
    self.KeybindListRows  = rows
    self:RefreshKeybindList()
end

function ui:RefreshKeybindList()
    local rows = self.KeybindListRows
    if not rows then return end
    for _, child in ipairs(rows:GetChildren()) do
        if child:IsA("Frame") then child:Destroy() end
    end

    local count = 0
    for _, entry in ipairs(self.Keybinds) do
        if entry.IsBound() then
            count += 1
            local active = entry.IsActive()
            local row = create("Frame", {
                Name = "Row",
                Parent = rows,
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 16),
                LayoutOrder = count,
            })
            create("TextLabel", {
                Name = "Name",
                Parent = row,
                BackgroundTransparency = 1,
                Position = UDim2.new(0, 6, 0, 0),
                Size = UDim2.new(1, -60, 1, 0),
                FontFace = FONT,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextColor3 = active and ACTIVE_GREEN or THEME.TextOn, -- green on, white off
                Text = entry.Name,
                TextTruncate = Enum.TextTruncate.AtEnd,
            })
            create("TextLabel", {
                Name = "Key",
                Parent = row,
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -6, 1, 0),
                FontFace = FONT,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextColor3 = active and ACTIVE_GREEN or THEME.TextOn, -- green on, white off
                Text = "[" .. entry.Display() .. "] " .. entry.Mode():sub(1, 3),
            })
        end
    end

    if self.KeybindListFrame then
        self.KeybindListFrame.Size = UDim2.new(0, 190, 0, 24 + math.max(count, 1) * 16)
        if count == 0 then
            local row = create("Frame", { Parent = rows, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16) })
            create("TextLabel", {
                Parent = row, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0),
                FontFace = FONT, TextSize = 12, TextColor3 = THEME.TextOff, Text = "No binds set",
            })
        end
    end
end

function ui:SetKeybindListVisible(state)
    if self.KeybindListFrame then self.KeybindListFrame.Visible = state end
end

--==================================================
-- Watermark (name | fps | ping)
--==================================================
function ui:_BuildWatermark(screenGui, text)
    local frame = create("Frame", {
        Name = "Watermark",
        Parent = screenGui,
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.new(0, 0, 0, 20),
        Position = UDim2.new(0, 16, 0, 16),
    })
    hudStyleFrame(frame)
    create("Frame", {
        Parent = frame, BorderSizePixel = 0, BackgroundColor3 = HUD_ACCENT,
        BackgroundTransparency = 0.45,
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 0, -1),
    })

    local label = create("TextLabel", {
        Name = "Text",
        Parent = frame,
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.new(0, 0, 1, 0),
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = THEME.TextOn,
        Text = text,
    })
    create("UIPadding", { Parent = label, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) })

    local frames, elapsed = 0, 0
    local fps = 60
    ui:Connect(RunService.RenderStepped, function(dt)
        frames += 1
        elapsed += dt
        if elapsed >= 0.5 then
            fps = math.floor(frames / elapsed + 0.5)
            frames, elapsed = 0, 0
            local ping = 0
            pcall(function() ping = math.floor(LocalPlayer:GetNetworkPing() * 1000 + 0.5) end)
            label.Text = string.format("%s  |  %d fps  |  %d ms", text, fps, ping)
        end
    end)

    self.WatermarkFrame = frame
    ui:RegisterHudPanel("watermark", frame) -- draggable + position saved to config
end

function ui:SetWatermarkVisible(state)
    if self.WatermarkFrame then self.WatermarkFrame.Visible = state end
end

--==================================================
-- Unload
--==================================================
function ui:Unload()
    self.Unloaded = true
    for _, conn in ipairs(self.Connections) do
        pcall(function() conn:Disconnect() end)
    end
    self.Connections = {}
    -- hand the cursor back to the game (mouse-unlock loop is in Connections)
    pcall(function() UserInputService.MouseBehavior = Enum.MouseBehavior.Default end)
    pcall(function() UserInputService.MouseIconEnabled = true end)
    for _, gui in ipairs(self.Guis or {}) do
        pcall(function() gui:Destroy() end)
    end
    self.Flags = {}
    self.Keybinds = {}
end

--==================================================
-- Flag registration
--==================================================
local function registerFlag(flag, elType, serialize, apply)
    if not flag or flag == "" then return end
    ui.Flags[flag] = { Type = elType, Serialize = serialize, Apply = apply }
end

local function colorToTable(c)
    return { R = math.floor(c.R * 255 + 0.5), G = math.floor(c.G * 255 + 0.5), B = math.floor(c.B * 255 + 0.5) }
end

local function tableToColor(t)
    if typeof(t) ~= "table" then return Color3.new(1, 1, 1) end
    return Color3.fromRGB(t.R or 255, t.G or 255, t.B or 255)
end

local function enumToTable(e, mode)
    if not e or e == Enum.KeyCode.Unknown then return { Key = "Unknown", Type = "KeyCode", Mode = mode } end
    return { Key = e.Name, Type = tostring(e.EnumType), Mode = mode }
end

local function tableToEnum(t)
    if typeof(t) ~= "table" or not t.Key or t.Key == "Unknown" then return Enum.KeyCode.Unknown end
    local ok, item = pcall(function()
        if t.Type == "UserInputType" then return Enum.UserInputType[t.Key] end
        return Enum.KeyCode[t.Key]
    end)
    if ok and item then return item end
    return Enum.KeyCode.Unknown
end

--==================================================
-- Window
--==================================================
function ui:Window(options)
    options = options or {}
    local window = {
        title      = options.title or "overtonight.ovx",
        size       = options.size or Vector2.new(832, 475), -- 1.5x wider than classic 555
        toggleKey  = options.toggleKey or Enum.KeyCode.Insert,
        tabs       = {},
        elementIndex = {}, -- for search
        visible    = true,
    }

    -- parent exploit GUIs to the hidden container when the executor offers one, so game
    -- scripts scanning PlayerGui (GuiSentinel etc.) never see the menu
    -- Weak executors may expose gethui() but still reject parenting into it
    -- ("lacking capability Plugin"). So: create unparented, then pcall-test
    -- the ACTUAL Parent assignment, falling back to PlayerGui (always works).
    local screenGui = create("ScreenGui", {
        Name = "PrimalUI",
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
    })
    local parented = false
    if typeof(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then
            parented = pcall(function() screenGui.Parent = h end) and screenGui.Parent == h
        end
    end
    if not parented then
        screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end
    ui.Guis = ui.Guis or {}
    table.insert(ui.Guis, screenGui)
    window.screenGui = screenGui

    --------------------------------------------------
    -- Notification holder (bottom-right stack)
    --------------------------------------------------
    ui.NotificationHolder = create("Frame", {
        Name = "Notifications",
        Parent = screenGui,
        BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -16, 1, -16),
        Size = UDim2.new(0, 250, 0.8, 0),
    })
    create("UIListLayout", {
        Parent = ui.NotificationHolder,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Bottom,
        Padding = UDim.new(0, 6),
    })

    --------------------------------------------------
    -- Main frame (CanvasGroup so the whole window can fade/scale)
    --------------------------------------------------
    local mainFrame = create("CanvasGroup", {
        Name = "Main",
        Parent = screenGui,
        BackgroundColor3 = THEME.WindowBg,
        BorderMode = Enum.BorderMode.Inset,
        GroupTransparency = 0,
        Size = UDim2.new(0, window.size.X, 0, window.size.Y),
        Position = UDim2.new(0.5, -window.size.X / 2, 0.5, -window.size.Y / 2),
        BorderColor3 = THEME.Border,
    })
    create("UIStroke", { Name = "MainOutline", Parent = mainFrame,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Miter,
        Color = Color3.fromRGB(0, 0, 0) })
    window.frame = mainFrame

    -- Holder
    local holder = create("Frame", {
        Name = "Holder",
        Parent = mainFrame,
        BorderSizePixel = 0,
        BackgroundColor3 = THEME.HolderBg,
        BackgroundTransparency = 0.12, -- slightly see-through, keeps the game from bleeding through too much
        Size = UDim2.new(1, 0, 1, -48),
        Position = UDim2.new(0, 0, 0, 24),
    })
    create("Frame", { Name = "TopAccentLine", Parent = holder, BorderSizePixel = 0,
        BackgroundColor3 = THEME.Accent, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 0, -1), ZIndex = 3 })
    create("Frame", { Name = "BottomAccentLine", Parent = holder, BorderSizePixel = 0,
        BackgroundColor3 = THEME.Accent, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0), ZIndex = 3 })

    -- animated ASCII background (inside the window only, behind all content)
    ui:_BuildAsciiBackground(holder)

    -- Tabs container
    local tabsContainer = create("Frame", {
        Name = "Tabs",
        Parent = mainFrame,
        BorderSizePixel = 0,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -190, 0, 24),
    })
    create("UIPadding", { Parent = tabsContainer, PaddingLeft = UDim.new(0, 5), PaddingBottom = UDim.new(0, 3) })
    create("UIListLayout", { Parent = tabsContainer, Padding = UDim.new(0, 9),
        SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = Enum.FillDirection.Horizontal })

    -- Search box (top-right)
    local searchBox = create("TextBox", {
        Name = "SearchBox",
        Parent = mainFrame,
        BackgroundColor3 = THEME.ElementBg,
        BorderColor3 = THEME.ElementBorder,
        Size = UDim2.new(0, 170, 0, 16),
        Position = UDim2.new(1, -178, 0, 4),
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = THEME.TextOn,
        PlaceholderColor3 = THEME.TextOff,
        PlaceholderText = "Search features...",
        Text = "",
        ClearTextOnFocus = false,
    })

    -- Search results layer (covers holder while searching)
    local searchResults = create("Frame", {
        Name = "SearchResults",
        Parent = holder,
        BackgroundColor3 = THEME.HolderBg,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0),
        Visible = false,
        ZIndex = 20,
    })
    create("UIPadding", { Parent = searchResults, PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 8) })
    create("UIListLayout", { Parent = searchResults, Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder })

    -- Bottom bar: title left, welcome center, version right
    create("TextLabel", {
        Name = "TitleText", Parent = mainFrame, BorderSizePixel = 0, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(0.33, 0, 0, 24), Position = UDim2.new(0, 5, 1, -24),
        Text = window.title, FontFace = FONT, TextColor3 = THEME.TextOn,
    })
    create("TextLabel", {
        Name = "WelcomeText", Parent = mainFrame, BorderSizePixel = 0, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Center, BackgroundTransparency = 1,
        Size = UDim2.new(0.34, 0, 0, 24), Position = UDim2.new(0.33, 0, 1, -24),
        Text = "Welcome boss, UID -1", FontFace = FONT, TextColor3 = THEME.TextOn,
    })
    create("TextLabel", {
        Name = "VersionText", Parent = mainFrame, BorderSizePixel = 0, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
        Size = UDim2.new(0.33, -5, 0, 24), Position = UDim2.new(0.67, 0, 1, -24),
        Text = "v" .. ui.Version, FontFace = FONT, TextColor3 = THEME.TextOn,
    })

    --------------------------------------------------
    -- Tooltip (shared)
    --------------------------------------------------
    local tooltip = create("TextLabel", {
        Name = "Tooltip",
        Parent = screenGui,
        BackgroundColor3 = THEME.ElementBg,
        BorderColor3 = THEME.ElementBorder,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = THEME.TextOff,
        AutomaticSize = Enum.AutomaticSize.XY,
        Visible = false,
        ZIndex = 100,
        Text = "",
    })
    create("UIPadding", { Parent = tooltip, PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
        PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3) })

    local function attachTooltip(guiObject, text)
        if not text or text == "" then return end
        ui:Connect(guiObject.MouseEnter, function()
            tooltip.Text = text
            tooltip.Visible = true
        end)
        ui:Connect(guiObject.MouseMoved, function(x, y)
            tooltip.Position = UDim2.new(0, x + 14, 0, y + 14)
        end)
        ui:Connect(guiObject.MouseLeave, function()
            tooltip.Visible = false
        end)
    end
    window.attachTooltip = attachTooltip

    --------------------------------------------------
    -- Drag + resize
    --------------------------------------------------
    local dragData   = { dragging = false, dragStart = Vector2.zero, startPos = UDim2.new() }
    local resizeData = { resizing = false, resizeStart = Vector2.zero, startSize = UDim2.new() }

    local resizeHandle = create("Frame", {
        Name = "ResizeHandle", Parent = mainFrame, BackgroundTransparency = 1,
        Size = UDim2.new(0, 25, 0, 25), Position = UDim2.new(1, -25, 1, -25), ZIndex = 60,
    })

    ui:Connect(resizeHandle.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            resizeData.resizing = true
            dragData.dragging = false
            resizeData.resizeStart = input.Position
            resizeData.startSize = mainFrame.Size
            dragData.startPos = mainFrame.Position
        end
    end)

    -- drag from anywhere on the window that isn't an interactive control
    ui:Connect(UserInputService.InputBegan, function(input, gameProcessed)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            and not gameProcessed
            and window.visible
            and not resizeData.resizing
            and isMouseOverGui(mainFrame)
            and not isMouseOverGui(resizeHandle) then
            dragData.dragging = true
            dragData.dragStart = input.Position
            dragData.startPos = mainFrame.Position
        end
    end)

    ui:Connect(UserInputService.InputChanged, function(input)
        if resizeData.resizing and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - resizeData.resizeStart
            mainFrame.Size = UDim2.new(0, math.max(600, resizeData.startSize.X.Offset + delta.X),
                                       0, math.max(300, resizeData.startSize.Y.Offset + delta.Y))
            mainFrame.Position = dragData.startPos
        elseif dragData.dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragData.dragStart
            mainFrame.Position = UDim2.new(dragData.startPos.X.Scale, dragData.startPos.X.Offset + delta.X,
                                           dragData.startPos.Y.Scale, dragData.startPos.Y.Offset + delta.Y)
        end
    end)

    ui:Connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragData.dragging = false
            resizeData.resizing = false
        end
    end)

    --------------------------------------------------
    -- Menu toggle key (show/hide)
    --------------------------------------------------
    function window:SetToggleKey(keyCode)
        window.toggleKey = keyCode
    end

    --------------------------------------------------
    -- Free the mouse while the menu is open.
    -- Shift-lock / first-person scripts re-lock the cursor every frame,
    -- so it has to be forced on Heartbeat for as long as the UI is up,
    -- then restored to whatever it was when the menu closes.
    --------------------------------------------------
    local mouseConn = nil
    local savedBehavior, savedIcon = nil, nil
    local function setMouseFree(free)
        if free then
            if mouseConn then return end
            pcall(function()
                savedBehavior = UserInputService.MouseBehavior
                savedIcon = UserInputService.MouseIconEnabled
            end)
            mouseConn = ui:Connect(RunService.Heartbeat, function()
                UserInputService.MouseBehavior = Enum.MouseBehavior.Default
                UserInputService.MouseIconEnabled = true
            end)
        else
            if mouseConn then pcall(function() mouseConn:Disconnect() end) mouseConn = nil end
            if savedBehavior then pcall(function() UserInputService.MouseBehavior = savedBehavior end) savedBehavior = nil end
            if savedIcon ~= nil then pcall(function() UserInputService.MouseIconEnabled = savedIcon end) savedIcon = nil end
        end
    end

    function window:SetVisible(state)
        window.visible = state
        mainFrame.Visible = state -- ASCII bg is a child, hides with the window
        setMouseFree(state)
        if state then ui:AnimateIn(mainFrame) end
    end

    if window.visible then setMouseFree(true) end -- window starts open

    ui:Connect(UserInputService.InputBegan, function(input, gameProcessed)
        if gameProcessed or isTyping() then return end
        if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == window.toggleKey then
            window:SetVisible(not window.visible)
        end
    end)

    --------------------------------------------------
    -- Search logic
    --------------------------------------------------
    local function restoreSearch()
        for _, entry in ipairs(window.elementIndex) do
            entry.Frame.Parent = entry.Parent
            entry.Frame.LayoutOrder = entry.Order
        end
        searchResults.Visible = false
        for _, t in ipairs(window.tabs) do
            t.content.Visible = t.active
        end
    end

    ui:Connect(searchBox:GetPropertyChangedSignal("Text"), function()
        local query = string.lower(searchBox.Text)
        if query == "" then
            restoreSearch()
            return
        end
        for _, t in ipairs(window.tabs) do t.content.Visible = false end
        searchResults.Visible = true
        ui:AnimateIn(searchResults)
        local order = 0
        for _, entry in ipairs(window.elementIndex) do
            if string.find(string.lower(entry.Title), query, 1, true) then
                order += 1
                entry.Frame.Parent = searchResults
                entry.Frame.LayoutOrder = order
            end
        end
    end)

    --------------------------------------------------
    -- Widgets attached to the window
    --------------------------------------------------
    ui:_BuildKeybindList(screenGui)
    ui:_BuildWatermark(screenGui, window.title)

    --------------------------------------------------
    -- Tab switching (animated) + shortcuts
    --------------------------------------------------
    local function switchTab(tab)
        if window.activeTab == tab then return end
        for _, otherTab in ipairs(window.tabs) do
            otherTab.active = false
            otherTab.content.Visible = false
            tween(otherTab.tabButton, TweenInfo.new(0.15), { TextColor3 = THEME.TextOff })
        end
        tab.active = true
        window.activeTab = tab
        tab.content.Visible = true
        ui:AnimateIn(tab.content)
        tween(tab.tabButton, TweenInfo.new(0.15), { TextColor3 = THEME.TextOn })
    end
    window.switchTab = switchTab

    -- Ctrl+1..9 switches tabs
    ui:Connect(UserInputService.InputBegan, function(input, gameProcessed)
        if gameProcessed or isTyping() then return end
        if input.UserInputType == Enum.UserInputType.Keyboard
            and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
            for i, keyCode in ipairs(NUMBER_KEYS) do
                if input.KeyCode == keyCode and window.tabs[i] then
                    switchTab(window.tabs[i])
                    break
                end
            end
        end
    end)

    --------------------------------------------------
    -- Window methods
    --------------------------------------------------
    function window:Tab(name)
        -- same name = same tab: callers (hub groups, suite) share one instance
        self.tabsByName = self.tabsByName or {}
        if self.tabsByName[name] then return self.tabsByName[name] end
        local tab = { name = name, sections = {}, active = false }
        self.tabsByName[name] = tab

        local tabButton = create("TextButton", {
            Name = "TabButton_" .. name,
            Parent = tabsContainer,
            BorderSizePixel = 0,
            TextSize = 12,
            TextColor3 = THEME.TextOff,
            BackgroundTransparency = 1,
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.new(0, 0, 1, 0),
            Text = name,
            FontFace = FONT,
        })

        -- CanvasGroup enables smooth GroupTransparency fade animation
        tab.content = create("CanvasGroup", {
            Name = name .. "Content",
            Parent = holder,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 1, 0),
            Visible = false,
            GroupTransparency = 0,
            ZIndex = 2, -- above the ASCII background
        })

        tabButton.MouseButton1Click:Connect(function() switchTab(tab) end)

        table.insert(ui.ThemeHooks, function()
            tabButton.TextColor3 = tab.active and THEME.TextOn or THEME.TextOff
        end)

        if #window.tabs == 0 then
            tab.active = true
            window.activeTab = tab
            tab.content.Visible = true
            tabButton.TextColor3 = THEME.TextOn
        end

        tab.tabButton = tabButton
        table.insert(window.tabs, tab)

        ------------------------------------------------
        -- Sub-tabs: named pages inside a tab, picked from a
        -- slim bar under the tab bar. With a single sub-page
        -- the bar stays hidden and the page fills the tab.
        ------------------------------------------------
        tab.subs = {}
        tab.subOrder = 0

        local subBar = create("Frame", {
            Name = "SubTabBar", Parent = tab.content, BackgroundTransparency = 1,
            Size = UDim2.new(1, -24, 0, 18), Position = UDim2.new(0, 12, 0, 4), Visible = false,
        })
        create("UIListLayout", { Parent = subBar, FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder })

        local subContainer = create("Frame", {
            Name = "SubPages", Parent = tab.content, BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 1, 0), Position = UDim2.new(0, 0, 0, 0),
        })

        local function layoutSubs()
            local many = tab.subOrder > 1
            subBar.Visible = many
            subContainer.Position = many and UDim2.new(0, 0, 0, 24) or UDim2.new(0, 0, 0, 0)
            subContainer.Size     = many and UDim2.new(1, 0, 1, -24) or UDim2.new(1, 0, 1, 0)
        end

        function tab:SetSubTab(name)
            local sub = tab.subs[name]
            if not sub or tab.activeSub == sub then return end
            if tab.activeSub then
                tab.activeSub.page.Visible = false
                tab.activeSub.button.TextColor3 = THEME.TextOff
                tab.activeSub.underline.Visible = false
            end
            tab.activeSub = sub
            sub.page.Visible = true
            sub.button.TextColor3 = THEME.Accent
            sub.underline.Visible = true
            ui:AnimateIn(sub.page)
        end

        function tab:SubTab(name)
            if tab.subs[name] then return tab.subs[name] end
            tab.subOrder += 1
            local sub = { name = name, columns = {}, sections = {}, sectionOrder = 0 }

            local underline
            local btn = create("TextButton", {
                Name = "SubTab_" .. name, Parent = subBar, BackgroundTransparency = 1,
                BorderSizePixel = 0, TextSize = 12, FontFace = FONT, LayoutOrder = tab.subOrder,
                TextColor3 = THEME.TextOff, Text = name,
                AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0),
            })
            underline = create("Frame", {
                Name = "Underline", Parent = btn, BorderSizePixel = 0, Visible = false,
                BackgroundColor3 = THEME.Accent, Size = UDim2.new(1, 0, 0, 1),
                Position = UDim2.new(0, 0, 1, -2),
            })

            local page = create("Frame", {
                Name = "SubPage_" .. name, Parent = subContainer, BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 1, 0), Visible = false,
            })

            sub.button, sub.underline, sub.page = btn, underline, page

            ------------------------------------------------
            -- Section columns: each side is a scrollable vertical
            -- stack of auto-height section cards (any number per page)
            ------------------------------------------------
            local function getColumn(side)
                if sub.columns[side] then return sub.columns[side] end
                local col = create("ScrollingFrame", {
                    Name = side .. "Column",
                    Parent = page,
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    AutomaticCanvasSize = Enum.AutomaticSize.Y,
                    CanvasSize = UDim2.new(),
                    ScrollBarThickness = 2,
                    ScrollBarImageColor3 = THEME.Accent,
                    ScrollingDirection = Enum.ScrollingDirection.Y,
                    Size = UDim2.new(0.5, -19, 1, -22),
                    Position = (side == "right") and UDim2.new(0.5, 7, 0, 11) or UDim2.new(0, 12, 0, 11),
                })
                create("UIListLayout", { Parent = col, Padding = UDim.new(0, 10),
                    SortOrder = Enum.SortOrder.LayoutOrder })
                create("UIPadding", { Parent = col, PaddingBottom = UDim.new(0, 6) })
                sub.columns[side] = col
                return col
            end

            ------------------------------------------------
            -- Section
            ------------------------------------------------
            function sub:Section(name, side)
            local section = { name = name, elements = {}, side = side or "left", order = 0 }
            local column = getColumn(section.side)
            sub.sectionOrder += 1
            local sectionOrder = sub.sectionOrder

            local sectionFrame = create("Frame", {
                Name = "Section_" .. name,
                Parent = column,
                BackgroundColor3 = THEME.WindowBg,
                BackgroundTransparency = 0.03, -- ASCII field barely shows through
                BorderMode = Enum.BorderMode.Inset,
                AutomaticSize = Enum.AutomaticSize.Y,
                Size = UDim2.new(1, 0, 0, 24),
                LayoutOrder = sectionOrder,
                BorderColor3 = THEME.Border,
            })
            create("UIStroke", { Parent = sectionFrame, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                LineJoinMode = Enum.LineJoinMode.Miter, Color = Color3.fromRGB(0, 0, 0) })

            local accentLine = create("Frame", {
                Name = "SectionAccentLine", Parent = sectionFrame, BorderSizePixel = 0,
                BackgroundColor3 = THEME.Accent, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 0, 23),
            })

            local titleLabel = create("TextLabel", {
                Name = "SectionTitle", Parent = accentLine, BorderSizePixel = 0, TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 23), Position = UDim2.new(0, 0, 0, -23),
                Text = name, FontFace = FONT, TextColor3 = THEME.TextOn,
            })
            create("UIPadding", { Parent = titleLabel, PaddingLeft = UDim.new(0, 5), PaddingBottom = UDim.new(0, 2) })

            local sectionContent = create("Frame", {
                Name = "SectionContent", Parent = sectionFrame, BackgroundTransparency = 1,
                AutomaticSize = Enum.AutomaticSize.Y,
                Size = UDim2.new(1, 0, 0, 0), Position = UDim2.new(0, 0, 0, 24),
            })
            create("UIPadding", { Parent = sectionContent, PaddingTop = UDim.new(0, 5) })
            create("UIListLayout", { Parent = sectionContent, Padding = UDim.new(0, 7),
                SortOrder = Enum.SortOrder.LayoutOrder })

            -- register an element for the search index
            local function indexElement(frame, title)
                section.order += 1
                frame.LayoutOrder = section.order
                table.insert(window.elementIndex, {
                    Frame = frame, Title = title, Parent = sectionContent, Order = section.order,
                    Tab = tab.name, Section = name,
                })
            end

            ------------------------------------------------
            -- Label (single line of text; accent = highlighted)
            ------------------------------------------------
            function section:Label(options)
                options = options or {}
                if type(options) == "string" then options = { text = options } end
                local frame = create("Frame", { Name = "Label", Parent = sectionContent, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, options.height or 18) })
                local l = create("TextLabel", { Parent = frame, BackgroundTransparency = 1, Size = UDim2.new(1, -28, 1, 0),
                    Position = UDim2.new(0, 14, 0, 0), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
                    TextWrapped = true, Text = tostring(options.text or ""), FontFace = FONT,
                    TextColor3 = options.accent and THEME.Accent or THEME.TextOff })
                indexElement(frame, tostring(options.text or ""))
                local label = { frame = frame, label = l }
                function label:Set(t) l.Text = tostring(t) end
                table.insert(ui.ThemeHooks, function()
                    l.TextColor3 = options.accent and THEME.Accent or THEME.TextOff
                end)
                return label
            end

            ------------------------------------------------
            -- Custom (empty canvas the caller fills, e.g. 3D preview)
            ------------------------------------------------
            function section:Custom(height)
                local frame = create("Frame", { Name = "Custom", Parent = sectionContent, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, height or 100) })
                indexElement(frame, "custom")
                return frame
            end

            ------------------------------------------------
            -- Toggle
            ------------------------------------------------
            function section:Toggle(options)
                options = options or {}
                local toggle = {
                    title    = options.title or "Toggle",
                    default  = options.default or false,
                    callback = options.callback or function() end,
                    notify   = options.notify ~= false,
                    state    = false,
                }

                local toggleButton = create("TextButton", {
                    Name = "Toggle_" .. toggle.title,
                    Parent = sectionContent,
                    BorderSizePixel = 0,
                    TextSize = 14,
                    AutoButtonColor = false,
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 10),
                    Text = "",
                    ZIndex = 15,
                })

                local toggleIndicator = create("Frame", {
                    Name = "Toggle", Parent = toggleButton,
                    BackgroundColor3 = THEME.ToggleBg,
                    Size = UDim2.new(0, 10, 0, 10),
                    Position = UDim2.new(0, 14, 0, 3),
                    BorderColor3 = THEME.Border,
                })

                local toggleAccent = create("Frame", {
                    Name = "ToggleAccent", Parent = toggleIndicator, BorderSizePixel = 0,
                    BackgroundColor3 = THEME.Accent, Size = UDim2.new(1, 0, 1, 0), Visible = false,
                })
                create("UIGradient", { Parent = toggleAccent, Rotation = -90, Color = ColorSequence.new{
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 192, 205)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)) } })

                -- glow while the toggle is on (soft outer halo + sharper inner ring)
                local glowOuter = create("UIStroke", {
                    Name = "GlowOuter", Parent = toggleIndicator,
                    Color = THEME.Accent, Thickness = 4, Transparency = 1,
                    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                })
                local glowInner = create("UIStroke", {
                    Name = "GlowInner", Parent = toggleIndicator,
                    Color = THEME.Accent, Thickness = 1, Transparency = 1,
                    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                })

                local titleLabel = create("TextLabel", {
                    Name = "Title", Parent = toggleButton, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 1, 0), Position = UDim2.new(0, 31, 0, 2),
                    Text = toggle.title, FontFace = FONT, TextColor3 = THEME.TextOff,
                })

                function toggle:Set(state, silent)
                    state = not not state
                    local changed = state ~= toggle.state
                    toggle.state = state
                    toggleAccent.Visible = state
                    tween(titleLabel, TweenInfo.new(0.12),
                        { TextColor3 = state and THEME.TextOn or THEME.TextOff })
                    -- glow
                    if ui.Animations.Enabled then
                        tween(glowOuter, TweenInfo.new(0.15), { Transparency = state and 0.82 or 1 })
                        tween(glowInner, TweenInfo.new(0.15), { Transparency = state and 0.30 or 1 })
                    else
                        glowOuter.Transparency = state and 0.82 or 1
                        glowInner.Transparency = state and 0.30 or 1
                    end
                    task.spawn(toggle.callback, state)
                    if changed and not silent and toggle.notify then
                        ui:Notify({
                            Title = toggle.title,
                            Text  = state and "Enabled" or "Disabled",
                            Type  = state and "success" or "info",
                            Duration = 2,
                        })
                    end
                    ui:RefreshKeybindList()
                end

                function toggle:Get() return toggle.state end

                toggleButton.MouseButton1Click:Connect(function()
                    toggle:Set(not toggle.state)
                end)

                attachTooltip(toggleButton, options.tooltip)
                table.insert(ui.ThemeHooks, function()
                    titleLabel.TextColor3 = toggle.state and THEME.TextOn or THEME.TextOff
                end)
                registerFlag(options.flag, "Toggle",
                    function() return toggle.state end,
                    function(v) toggle:Set(not not v, true) end)
                indexElement(toggleButton, toggle.title)

                -- attached color picker
                function toggle:ColorPicker(cpOptions)
                    cpOptions = cpOptions or {}
                    local colorpicker = section:_buildColorPicker(toggleButton, cpOptions, UDim2.new(1, -24, 0, 3))
                    toggle.colorpicker = colorpicker
                    return colorpicker
                end

                -- attached keybind
                function toggle:Keybind(kbOptions)
                    kbOptions = kbOptions or {}
                    local keybind = {
                        title    = kbOptions.title or (toggle.title .. " Key"),
                        default  = kbOptions.default or Enum.KeyCode.Unknown,
                        bindType = kbOptions.bindType or "Toggle",
                        callback  = kbOptions.callback,
                    }

                    local keybindButton = create("TextButton", {
                        Name = "KeybindButton", Parent = toggleButton, TextSize = 12,
                        AutoButtonColor = false, TextColor3 = THEME.TextOff,
                        BackgroundTransparency = 1, FontFace = FONT,
                        Size = UDim2.new(0, 60, 0, 18), Position = UDim2.new(1, -52, 0, -3),
                        Text = "[None]",
                    })

                    local handler = createKeybindHandler(keybindButton, {
                        Default = keybind.default,
                        Mode    = keybind.bindType,
                        Callback = function(enumItem, mode, pressed)
                            if mode == "Toggle" then
                                toggle:Set(not toggle.state)
                            elseif mode == "Hold" then
                                toggle:Set(pressed)
                            elseif mode == "Always" then
                                toggle:Set(true)
                            end
                            if keybind.callback then keybind.callback(enumItem, mode, pressed) end
                        end,
                    })

                    function keybind:Set(enumItem) handler.Set(enumItem) end
                    function keybind:Get() return handler.Get() end

                    local entry = {
                        Name = keybind.title,
                        Display = handler.Display,
                        Mode = handler.GetMode,
                        IsBound = handler.IsBound,
                        IsActive = function() return toggle.state end,
                    }
                    table.insert(ui.Keybinds, entry)
                    handler.Changed = function() ui:RefreshKeybindList() end

                    registerFlag(kbOptions.flag or (options.flag and options.flag .. "_Keybind"), "Keybind",
                        function() local e, m = handler.Get() return enumToTable(e, m) end,
                        function(v) local e = tableToEnum(v) handler.Set(e) if typeof(v) == "table" and v.Mode then handler.SetMode(v.Mode) end end)

                    toggle.keybind = keybind
                    ui:RefreshKeybindList()
                    return keybind
                end

                if toggle.default then toggle:Set(true, true) end
                return toggle
            end

            ------------------------------------------------
            -- Button
            ------------------------------------------------
            function section:Button(options)
                options = options or {}
                local button = { title = options.title or "Button", callback = options.callback or function() end }

                local buttonFrame = create("Frame", {
                    Name = "Button_" .. button.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22),
                })

                local buttonElement = create("TextButton", {
                    Name = "Button", Parent = buttonFrame, TextSize = 12,
                    TextColor3 = THEME.TextOff, BackgroundColor3 = THEME.ElementBg, FontFace = FONT,
                    Size = UDim2.new(1, -28, 0, 18), Position = UDim2.new(0, 14, 0, 2),
                    BorderColor3 = THEME.ElementBorder, Text = button.title,
                })

                buttonElement.MouseButton1Click:Connect(function() task.spawn(button.callback) end)
                buttonElement.MouseEnter:Connect(function() tween(buttonElement, TweenInfo.new(0.1), { TextColor3 = THEME.TextOn }) end)
                buttonElement.MouseLeave:Connect(function() tween(buttonElement, TweenInfo.new(0.1), { TextColor3 = THEME.TextOff }) end)

                table.insert(ui.ThemeHooks, function()
                    buttonElement.TextColor3 = THEME.TextOff
                end)

                attachTooltip(buttonElement, options.tooltip)
                indexElement(buttonFrame, button.title)
                return button
            end

            ------------------------------------------------
            -- TextBox
            ------------------------------------------------
            function section:TextBox(options)
                options = options or {}
                local textbox = {
                    title       = options.title or "Textbox",
                    placeholder = options.placeholder or "Enter text...",
                    callback    = options.callback or function() end,
                    default     = options.default or "",
                }

                local textboxFrame = create("Frame", {
                    Name = "TextBox_" .. textbox.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34),
                })

                create("TextLabel", {
                    Name = "Title", Parent = textboxFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 13, 0, 2),
                    Text = textbox.title, FontFace = FONT, TextColor3 = THEME.TextOn,
                })

                local textboxElement = create("TextBox", {
                    Name = "Box", Parent = textboxFrame, TextSize = 12,
                    TextColor3 = THEME.TextOff, PlaceholderColor3 = THEME.TextOff,
                    BackgroundColor3 = THEME.ElementBg, FontFace = FONT,
                    Size = UDim2.new(1, -28, 0, 18), Position = UDim2.new(0, 14, 0, 14),
                    BorderColor3 = THEME.ElementBorder, PlaceholderText = textbox.placeholder,
                    Text = textbox.default, ClearTextOnFocus = false,
                })

                textboxElement.FocusLost:Connect(function(enterPressed)
                    if enterPressed then task.spawn(textbox.callback, textboxElement.Text) end
                end)

                function textbox:Set(text) textboxElement.Text = text end
                function textbox:Get() return textboxElement.Text end

                attachTooltip(textboxElement, options.tooltip)
                registerFlag(options.flag, "TextBox",
                    function() return textboxElement.Text end,
                    function(v) textbox:Set(tostring(v or "")) end)
                indexElement(textboxFrame, textbox.title)
                return textbox
            end

            ------------------------------------------------
            -- Slider
            ------------------------------------------------
            function section:Slider(options)
                options = options or {}
                local slider = {
                    title    = options.title or "Slider",
                    min      = options.min or 0,
                    max      = options.max or 100,
                    default  = options.default or options.min or 0,
                    suffix   = options.suffix or "",
                    callback = options.callback or function() end,
                    precise  = options.precise or false,
                    value    = options.default or options.min or 0,
                    dragging = false,
                }

                local sliderFrame = create("Frame", {
                    Name = "Slider_" .. slider.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 27),
                })

                create("TextLabel", {
                    Name = "Title", Parent = sliderFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 13, 0, 2),
                    Text = slider.title, FontFace = FONT, TextColor3 = THEME.TextOn,
                })

                local valueLabel = create("TextLabel", {
                    Name = "Value", Parent = sliderFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
                    Size = UDim2.new(1, -30, 0, 10), Position = UDim2.new(0, 17, 0, 2),
                    FontFace = FONT, TextColor3 = THEME.TextOn, Text = "",
                })

                local sliderTrack = create("TextButton", {
                    Name = "SliderTrack", Parent = sliderFrame, AutoButtonColor = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(1, -28, 0, 8),
                    Position = UDim2.new(0, 14, 0, 18), BorderColor3 = THEME.ElementBorder,
                    Text = "", ZIndex = 2,
                })

                local sliderFill = create("TextButton", {
                    Name = "SliderFill", Parent = sliderTrack, BorderSizePixel = 0,
                    AutoButtonColor = false, BackgroundColor3 = THEME.Accent,
                    Size = UDim2.new(0, 0, 1, 0), Text = "", ZIndex = 3,
                })
                create("UIGradient", { Parent = sliderFill, Rotation = -90, Color = ColorSequence.new{
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 192, 205)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)) } })

                local function fmt(v)
                    return (slider.precise and string.format("%.2f", v) or tostring(v)) .. slider.suffix
                end

                function slider:Set(value, silent)
                    slider.value = math.clamp(value, slider.min, slider.max)
                    if not slider.precise then slider.value = math.floor(slider.value + 0.5) end
                    valueLabel.Text = fmt(slider.value)
                    local percent = (slider.value - slider.min) / math.max(slider.max - slider.min, 1e-9)
                    sliderFill.Size = UDim2.new(percent, 0, 1, 0)
                    if not silent then task.spawn(slider.callback, slider.value) end
                end

                function slider:Get() return slider.value end

                local function updateSlider(input)
                    local percent = (input.Position.X - sliderTrack.AbsolutePosition.X) / sliderTrack.AbsoluteSize.X
                    slider:Set(slider.min + (slider.max - slider.min) * math.clamp(percent, 0, 1))
                end

                local function onInputBegan(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 then
                        slider.dragging = true
                        updateSlider(input)
                    end
                end
                sliderTrack.InputBegan:Connect(onInputBegan)
                sliderFill.InputBegan:Connect(onInputBegan)

                ui:Connect(UserInputService.InputChanged, function(input)
                    if slider.dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
                        updateSlider(input)
                    end
                end)
                ui:Connect(UserInputService.InputEnded, function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 then
                        slider.dragging = false
                    end
                end)

                attachTooltip(sliderTrack, options.tooltip)
                registerFlag(options.flag, "Slider",
                    function() return slider.value end,
                    function(v) slider:Set(tonumber(v) or slider.min, true) end)
                indexElement(sliderFrame, slider.title)

                slider:Set(slider.default, true)
                return slider
            end

            ------------------------------------------------
            -- Dropdown
            ------------------------------------------------
            function section:Dropdown(options)
                options = options or {}
                local dropdown = {
                    title    = options.title or "Dropdown",
                    options  = options.options or {},
                    default  = options.default or (options.options and options.options[1]),
                    callback = options.callback or function() end,
                    open     = false,
                }

                local dropdownFrame = create("Frame", {
                    Name = "Dropdown_" .. dropdown.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 35), ZIndex = 3,
                })

                create("TextLabel", {
                    Name = "Title", Parent = dropdownFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 13, 0, 4),
                    Text = dropdown.title, FontFace = FONT, TextColor3 = THEME.TextOn, ZIndex = 3,
                })

                local dropdownButton = create("TextButton", {
                    Name = "DropdownButton", Parent = dropdownFrame, AutoButtonColor = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(1, -28, 0, 18),
                    Position = UDim2.new(0, 14, 0, 20), BorderColor3 = THEME.ElementBorder,
                    Text = "", ZIndex = 3,
                })

                local valueLabel = create("TextLabel", {
                    Name = "Value", Parent = dropdownButton, BorderSizePixel = 0, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, -10, 1, 0), Position = UDim2.new(0, 4, 0, 0),
                    Text = dropdown.default or "None", FontFace = FONT, TextColor3 = THEME.TextOff, ZIndex = 4,
                })

                local iconLabel = create("TextLabel", {
                    Name = "Icon", Parent = dropdownButton, BorderSizePixel = 0, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
                    Size = UDim2.new(1, -6, 1, 0), Text = "-", FontFace = FONT, TextColor3 = THEME.TextOff, ZIndex = 4,
                })

                -- inline expanding list: opens downward IN FLOW (the section grows and the
                -- column scrolls), so no overlay/z-index/clipping bugs inside CanvasGroups
                local dropdownContent = create("Frame", {
                    Name = "DropdownContent", Parent = dropdownFrame, Visible = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(1, -28, 0, 0),
                    Position = UDim2.new(0, 14, 0, 40), BorderColor3 = THEME.ElementBorder,
                    ClipsDescendants = true, ZIndex = 3,
                })
                create("UIListLayout", { Parent = dropdownContent, SortOrder = Enum.SortOrder.LayoutOrder })

                local function setOpen(open)
                    dropdown.open = open
                    dropdownContent.Visible = open
                    iconLabel.Text = open and "+" or "-"
                    local h = open and (#dropdown.options * 15) or 0
                    dropdownContent.Size = UDim2.new(1, -28, 0, h)
                    dropdownFrame.Size = UDim2.new(1, 0, 0, open and (40 + h + 4) or 35)
                    if open then ui:AnimateIn(dropdownContent) end
                end

                local function refreshOptions(newOptions, selected)
                    for _, child in ipairs(dropdownContent:GetChildren()) do
                        if child:IsA("TextButton") then child:Destroy() end
                    end
                    dropdown.options = newOptions
                    for _, option in ipairs(newOptions) do
                        local optionButton = create("TextButton", {
                            Name = "Option", Parent = dropdownContent, BorderSizePixel = 0,
                            AutoButtonColor = false, BackgroundTransparency = 1,
                            Size = UDim2.new(1, 0, 0, 15), Text = "", ZIndex = 3,
                        })
                        local optionName = create("TextLabel", {
                            Name = "OptionName", Parent = optionButton, TextSize = 12,
                            TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                            Size = UDim2.new(1, -4, 1, 0), Position = UDim2.new(0, 4, 0, 0),
                            Text = option, FontFace = FONT, ZIndex = 4,
                            TextColor3 = option == selected and THEME.TextOn or THEME.TextOff,
                        })
                        optionButton.MouseButton1Click:Connect(function()
                            dropdown:Set(option)
                            setOpen(false)
                        end)
                    end
                    if dropdown.open then setOpen(true) end -- re-fit height to the new list
                end

                function dropdown:Set(value)
                    if not table.find(dropdown.options, value) then return end
                    valueLabel.Text = value
                    for _, child in ipairs(dropdownContent:GetChildren()) do
                        if child:IsA("TextButton") then
                            child.OptionName.TextColor3 = child.OptionName.Text == value and THEME.TextOn or THEME.TextOff
                        end
                    end
                    task.spawn(dropdown.callback, value) -- always fires so configs apply side-effects
                end

                function dropdown:Get() return valueLabel.Text end
                function dropdown:RefreshOptions(newOptions) refreshOptions(newOptions, valueLabel.Text) end

                table.insert(ui.ThemeHooks, function()
                    valueLabel.TextColor3 = THEME.TextOff
                    iconLabel.TextColor3 = THEME.TextOff
                    for _, child in ipairs(dropdownContent:GetChildren()) do
                        if child:IsA("TextButton") then
                            child.OptionName.TextColor3 = child.OptionName.Text == valueLabel.Text and THEME.TextOn or THEME.TextOff
                        end
                    end
                end)

                dropdownButton.MouseButton1Click:Connect(function()
                    setOpen(not dropdown.open)
                end)

                ui:Connect(UserInputService.InputBegan, function(input, processed)
                    if not processed and input.UserInputType == Enum.UserInputType.MouseButton1 then
                        if dropdown.open and not isMouseOverGui(dropdownFrame) then
                            setOpen(false)
                        end
                    end
                end)

                attachTooltip(dropdownButton, options.tooltip)
                registerFlag(options.flag, "Dropdown",
                    function() return valueLabel.Text end,
                    function(v) dropdown:Set(v, true) end)
                indexElement(dropdownFrame, dropdown.title)

                refreshOptions(dropdown.options, dropdown.default)
                return dropdown
            end

            ------------------------------------------------
            -- MultiDropdown
            ------------------------------------------------
            function section:MultiDropdown(options)
                options = options or {}
                local multidropdown = {
                    title    = options.title or "MultiDropdown",
                    options  = options.options or {},
                    default  = options.default or {},
                    callback = options.callback or function() end,
                    open     = false,
                    selected = {},
                }

                local multidropdownFrame = create("Frame", {
                    Name = "MultiDropdown_" .. multidropdown.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 35),
                })

                create("TextLabel", {
                    Name = "Title", Parent = multidropdownFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 13, 0, 4),
                    Text = multidropdown.title, FontFace = FONT, TextColor3 = THEME.TextOn,
                })

                local mdButton = create("TextButton", {
                    Name = "MultiDropdownButton", Parent = multidropdownFrame, AutoButtonColor = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(1, -28, 0, 18),
                    Position = UDim2.new(0, 14, 0, 20), BorderColor3 = THEME.ElementBorder, Text = "",
                })

                local valueLabel = create("TextLabel", {
                    Name = "Value", Parent = mdButton, BorderSizePixel = 0, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, -10, 1, 0), Position = UDim2.new(0, 4, 0, 0),
                    Text = "None", FontFace = FONT, TextColor3 = THEME.TextOff,
                })

                local iconLabel = create("TextLabel", {
                    Name = "Icon", Parent = mdButton, BorderSizePixel = 0, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
                    Size = UDim2.new(1, -6, 1, 0), Text = "-", FontFace = FONT, TextColor3 = THEME.TextOff,
                })

                -- inline expanding list (see Dropdown): grows the section, no overlay bugs
                local mdContent = create("Frame", {
                    Name = "Content", Parent = multidropdownFrame, Visible = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(1, -28, 0, 0),
                    Position = UDim2.new(0, 14, 0, 40), BorderColor3 = THEME.ElementBorder,
                    ClipsDescendants = true, ZIndex = 3,
                })
                create("UIListLayout", { Parent = mdContent, SortOrder = Enum.SortOrder.LayoutOrder })

                local function setOpen(open)
                    multidropdown.open = open
                    mdContent.Visible = open
                    iconLabel.Text = open and "+" or "-"
                    local h = open and (#multidropdown.options * 15) or 0
                    mdContent.Size = UDim2.new(1, -28, 0, h)
                    multidropdownFrame.Size = UDim2.new(1, 0, 0, open and (40 + h + 4) or 35)
                    if open then ui:AnimateIn(mdContent) end
                end

                local function updateDisplay()
                    valueLabel.Text = #multidropdown.selected > 0
                        and table.concat(multidropdown.selected, ", ") or "None"
                end

                local function refreshOptions()
                    for _, child in ipairs(mdContent:GetChildren()) do
                        if child:IsA("TextButton") then child:Destroy() end
                    end
                    for _, option in ipairs(multidropdown.options) do
                        local optionButton = create("TextButton", {
                            Name = "Option", Parent = mdContent, BorderSizePixel = 0,
                            AutoButtonColor = false, BackgroundTransparency = 1,
                            Size = UDim2.new(1, 0, 0, 15), Text = "", ZIndex = 3,
                        })
                        local optionName = create("TextLabel", {
                            Name = "OptionName", Parent = optionButton, TextSize = 12,
                            TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                            Size = UDim2.new(1, -4, 1, 0), Position = UDim2.new(0, 4, 0, 0),
                            Text = option, FontFace = FONT, ZIndex = 4,
                            TextColor3 = table.find(multidropdown.selected, option) and THEME.TextOn or THEME.TextOff,
                        })
                        optionButton.MouseButton1Click:Connect(function()
                            local idx = table.find(multidropdown.selected, option)
                            if idx then
                                table.remove(multidropdown.selected, idx)
                                optionName.TextColor3 = THEME.TextOff
                            else
                                table.insert(multidropdown.selected, option)
                                optionName.TextColor3 = THEME.TextOn
                            end
                            updateDisplay()
                            task.spawn(multidropdown.callback, multidropdown.selected)
                        end)
                    end
                    if multidropdown.open then setOpen(true) end -- re-fit height
                end

                function multidropdown:Set(values)
                    multidropdown.selected = {}
                    for _, value in ipairs(values or {}) do
                        if table.find(multidropdown.options, value) then
                            table.insert(multidropdown.selected, value)
                        end
                    end
                    updateDisplay()
                    refreshOptions()
                    task.spawn(multidropdown.callback, multidropdown.selected) -- always fires
                end

                function multidropdown:Get() return multidropdown.selected end

                -- swap the option list live (e.g. species rescan); selections that no longer
                -- exist are dropped, the rest stay checked
                function multidropdown:RefreshOptions(newOptions)
                    multidropdown.options = newOptions or {}
                    for i = #multidropdown.selected, 1, -1 do
                        if not table.find(multidropdown.options, multidropdown.selected[i]) then
                            table.remove(multidropdown.selected, i)
                        end
                    end
                    updateDisplay()
                    refreshOptions()
                end

                table.insert(ui.ThemeHooks, function()
                    valueLabel.TextColor3 = THEME.TextOff
                    iconLabel.TextColor3 = THEME.TextOff
                    for _, child in ipairs(mdContent:GetChildren()) do
                        if child:IsA("TextButton") then
                            child.OptionName.TextColor3 = table.find(multidropdown.selected, child.OptionName.Text) and THEME.TextOn or THEME.TextOff
                        end
                    end
                end)

                mdButton.MouseButton1Click:Connect(function()
                    setOpen(not multidropdown.open)
                end)

                ui:Connect(UserInputService.InputBegan, function(input, processed)
                    if not processed and input.UserInputType == Enum.UserInputType.MouseButton1 then
                        if multidropdown.open and not isMouseOverGui(multidropdownFrame) then
                            setOpen(false)
                        end
                    end
                end)

                attachTooltip(mdButton, options.tooltip)
                registerFlag(options.flag, "MultiDropdown",
                    function() return multidropdown.selected end,
                    function(v) multidropdown:Set(v, true) end)
                indexElement(multidropdownFrame, multidropdown.title)

                refreshOptions()
                multidropdown:Set(multidropdown.default, true)
                return multidropdown
            end

            ------------------------------------------------
            -- Keybind (standalone)
            ------------------------------------------------
            function section:Keybind(options)
                options = options or {}
                local keybind = {
                    title    = options.title or "Keybind",
                    default  = options.default or Enum.KeyCode.Unknown,
                    bindType = options.bindType or "Toggle",
                    callback = options.callback or function() end,
                    active   = false,
                }

                local keybindFrame = create("Frame", {
                    Name = "Keybind_" .. keybind.title, Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22),
                })

                create("TextLabel", {
                    Name = "Title", Parent = keybindFrame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.new(0, 14, 0, 0),
                    Text = keybind.title, FontFace = FONT, TextColor3 = THEME.TextOn,
                })

                local keybindButton = create("TextButton", {
                    Name = "KeybindButton", Parent = keybindFrame, TextSize = 12,
                    AutoButtonColor = false, TextColor3 = THEME.TextOff, BackgroundTransparency = 1,
                    FontFace = FONT, Size = UDim2.new(0, 60, 0, 18),
                    Position = UDim2.new(1, -74, 0, 3), Text = "[None]",
                })

                local handler = createKeybindHandler(keybindButton, {
                    Default = keybind.default,
                    Mode    = keybind.bindType,
                    Callback = function(enumItem, mode, pressed)
                        keybind.active = pressed
                        ui:RefreshKeybindList()
                        task.spawn(keybind.callback, enumItem, mode, pressed)
                    end,
                })

                function keybind:Set(enumItem) handler.Set(enumItem) end
                function keybind:Get() return handler.Get() end

                table.insert(ui.Keybinds, {
                    Name = keybind.title,
                    Display = handler.Display,
                    Mode = handler.GetMode,
                    IsBound = handler.IsBound,
                    IsActive = function() return keybind.active end,
                })
                handler.Changed = function() ui:RefreshKeybindList() end

                attachTooltip(keybindButton, options.tooltip)
                registerFlag(options.flag, "Keybind",
                    function() local e, m = handler.Get() return enumToTable(e, m) end,
                    function(v) local e = tableToEnum(v) handler.Set(e) if typeof(v) == "table" and v.Mode then handler.SetMode(v.Mode) end end)
                indexElement(keybindFrame, keybind.title)
                ui:RefreshKeybindList()
                return keybind
            end

            ------------------------------------------------
            -- ColorPicker (shared builder)
            ------------------------------------------------
            function section:_buildColorPicker(parent, options, previewPosition)
                options = options or {}
                local colorpicker = {
                    title    = options.title or "ColorPicker",
                    callback = options.callback or function() end,
                    open     = false,
                    color    = options.default or Color3.fromRGB(255, 255, 255),
                }

                local colorPreview = create("TextButton", {
                    Name = "ColorPreview", Parent = parent, AutoButtonColor = false,
                    BackgroundColor3 = colorpicker.color, Size = UDim2.new(0, 10, 0, 10),
                    Position = previewPosition, BorderColor3 = THEME.ElementBorder, Text = "", ZIndex = 15,
                })
                create("UIGradient", { Parent = colorPreview, Rotation = -90, Color = ColorSequence.new{
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 192, 205)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)) } })

                local colorpickerWindow = create("Frame", {
                    Name = "ColorpickerWindow", Parent = parent, Visible = false,
                    BackgroundColor3 = THEME.ElementBg, Size = UDim2.new(0, 150, 0, 133),
                    Position = UDim2.new(1, -150, 0, 16), BorderColor3 = THEME.ElementBorder, ZIndex = 45,
                })

                local satPicker = create("ImageButton", {
                    Name = "Sat", Parent = colorpickerWindow, AutoButtonColor = false,
                    BackgroundColor3 = Color3.fromHSV(0, 1, 1), Size = UDim2.new(0, 123, 0, 123),
                    Position = UDim2.new(0, 5, 0, 5), BorderColor3 = Color3.fromRGB(28, 28, 28),
                    Image = "rbxassetid://13882904626", ZIndex = 46,
                })

                local huePicker = create("ImageButton", {
                    Name = "Hue", Parent = colorpickerWindow, AutoButtonColor = false,
                    BackgroundColor3 = Color3.fromRGB(255, 255, 255), Size = UDim2.new(0, 10, 0, 123),
                    Position = UDim2.new(1, -15, 0, 5), BorderColor3 = Color3.fromRGB(28, 28, 28),
                    Image = "rbxassetid://13882976736", ZIndex = 46,
                })

                local h, s, v = colorpicker.color:ToHSV()

                local function updateColor(newH, newS, newV, silent)
                    h = newH or h
                    s = newS or s
                    v = newV or v
                    local newColor = Color3.fromHSV(h, s, v)
                    colorpicker.color = newColor
                    colorPreview.BackgroundColor3 = newColor
                    satPicker.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
                    if not silent then task.spawn(colorpicker.callback, newColor) end
                end

                local function pickerPos(gui)
                    local pos = Vector2.new(Mouse.X, Mouse.Y)
                    return math.clamp((pos.X - gui.AbsolutePosition.X) / gui.AbsoluteSize.X, 0, 1),
                           math.clamp((pos.Y - gui.AbsolutePosition.Y) / gui.AbsoluteSize.Y, 0, 1)
                end

                local satDragging, hueDragging = false, false

                satPicker.MouseButton1Down:Connect(function()
                    satDragging = true
                    local rx, ry = pickerPos(satPicker)
                    updateColor(nil, rx, 1 - ry)
                end)
                satPicker.MouseButton1Up:Connect(function() satDragging = false end)
                satPicker.MouseLeave:Connect(function() satDragging = false end)
                satPicker.MouseMoved:Connect(function()
                    if satDragging then
                        local rx, ry = pickerPos(satPicker)
                        updateColor(nil, rx, 1 - ry)
                    end
                end)

                huePicker.MouseButton1Down:Connect(function()
                    hueDragging = true
                    local _, ry = pickerPos(huePicker)
                    updateColor(1 - ry, nil, nil)
                end)
                huePicker.MouseButton1Up:Connect(function() hueDragging = false end)
                huePicker.MouseLeave:Connect(function() hueDragging = false end)
                huePicker.MouseMoved:Connect(function()
                    if hueDragging then
                        local _, ry = pickerPos(huePicker)
                        updateColor(1 - ry, nil, nil)
                    end
                end)

                colorPreview.MouseButton1Click:Connect(function()
                    colorpicker.open = not colorpicker.open
                    colorpickerWindow.Visible = colorpicker.open
                    if colorpicker.open then ui:AnimateIn(colorpickerWindow) end
                end)

                ui:Connect(UserInputService.InputBegan, function(input, processed)
                    if not processed and input.UserInputType == Enum.UserInputType.MouseButton1 and colorpicker.open then
                        if not isMouseOverGui(colorpickerWindow) and not isMouseOverGui(colorPreview) then
                            colorpicker.open = false
                            colorpickerWindow.Visible = false
                        end
                    end
                end)

                function colorpicker:Set(color, silent)
                    local nh, ns, nv = color:ToHSV()
                    updateColor(nh, ns, nv, silent)
                end
                function colorpicker:Get() return colorpicker.color end

                attachTooltip(colorPreview, options.tooltip)
                registerFlag(options.flag, "ColorPicker",
                    function() return colorToTable(colorpicker.color) end,
                    function(val) colorpicker:Set(tableToColor(val), true) end)

                updateColor(h, s, v, true)
                return colorpicker
            end

            ------------------------------------------------
            -- ColorPicker (standalone row)
            ------------------------------------------------
            function section:ColorPicker(options)
                options = options or {}
                local frame = create("Frame", {
                    Name = "ColorPicker_" .. (options.title or "ColorPicker"), Parent = sectionContent,
                    BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 15),
                })
                create("TextLabel", {
                    Name = "Title", Parent = frame, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 1, 0), Position = UDim2.new(0, 14, 0, 0),
                    Text = options.title or "ColorPicker", FontFace = FONT, TextColor3 = THEME.TextOn,
                })
                local cp = section:_buildColorPicker(frame, options, UDim2.new(1, -24, 0, 4))
                indexElement(frame, options.title or "ColorPicker")
                return cp
            end

            table.insert(sub.sections, section)
            return section
            end -- sub:Section

            tab.subs[name] = sub
            if not tab.activeSub then
                tab.activeSub = sub
                page.Visible = true
                btn.TextColor3 = THEME.Accent
                underline.Visible = true
            end
            btn.MouseButton1Click:Connect(function() tab:SetSubTab(name) end)
            table.insert(ui.ThemeHooks, function()
                btn.TextColor3 = (tab.activeSub == sub) and THEME.Accent or THEME.TextOff
                underline.BackgroundColor3 = THEME.Accent
            end)
            layoutSubs()
            return sub
        end

        -- bare tab:Section() writes into the active sub-page (auto-creates "Main")
        function tab:Section(name, side)
            local sub = tab.activeSub or tab:SubTab("Main")
            return sub:Section(name, side)
        end

        return tab
    end

    --------------------------------------------------
    -- Autoload config
    --------------------------------------------------
    local autoload = ui:GetAutoload()
    if autoload and autoload ~= "" then
        if ui:LoadConfig(autoload, true) then
            task.defer(function()
                ui:Notify({ Title = "Configs", Text = "Auto-loaded '" .. autoload .. "'", Type = "info", Duration = 3 })
            end)
        end
    end

    -- load notification
    task.defer(function()
        ui:Notify({
            Title = window.title,
            Text = "Loaded successfully! Press [" .. window.toggleKey.Name .. "] to toggle the menu.",
            Type = "success",
            Duration = 5,
        })
    end)

    return window
end

--==================================================

return ui
end)()
assert(type(__PE_UI) == "table", "[PE] embedded PrimalUI failed to initialize")


-- ================= MODULE: PE_Creature =================
local function __mod_PE_Creature()
--!nonstrict
-- PE_Creature: creature ESP (Drawing), target card + 3D preview (GUI parented to gethui, never PlayerGui).
-- Palette and layout follow the game's own BadWaveCreatureLabel panel (read live: bg 6,38,43 / accent 0,146,138 /
-- bar bg 4,24,27 / torpor 138,59,151 / imprint 196,110,214 / taming 185,138,74).
-- Data: model attributes Species, Level, State, Owner, OwnerName, TameName, Torpor, MaxTorpor, HpShare, CreatureId, Female
-- and Client.CreatureHealth.snapshot() for absolute HP. Hitbox is the oriented bounds part.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer
local GENV = getgenv()
if GENV.PE_Creature and type(GENV.PE_Creature.Unload) == "function" then pcall(GENV.PE_Creature.Unload) end

local PAL = {
	Panel = Color3.fromRGB(6, 38, 43),
	Accent = Color3.fromRGB(0, 146, 138),
	AccentHi = Color3.fromRGB(0, 190, 176),
	BarBg = Color3.fromRGB(4, 24, 27),
	Torpor = Color3.fromRGB(138, 59, 151),
	Imprint = Color3.fromRGB(196, 110, 214),
	Taming = Color3.fromRGB(185, 138, 74),
	Female = Color3.fromRGB(60, 200, 232),
	Male = Color3.fromRGB(120, 160, 255),
	Text = Color3.fromRGB(254, 254, 255),
	Dim = Color3.fromRGB(211, 228, 221),
	Black = Color3.fromRGB(0, 0, 0),
}

local CE = { Unloaded = false }
CE.Options = {
	Enabled = true,
	MaxDistance = 800,
	MinLevel = 1,
	MaxEntries = 40,
	ShowWild = true,
	ShowTamed = true,
	ShowDead = false,
	ShowBox = true,
	BoxStyle = "Corner", -- "Corner" | "Bounds"
	ShowName = true,
	ShowLevel = true,
	ShowDistance = true,
	ShowHealthBar = true,
	ShowHealthText = true,
	ShowTorporBar = true,
	ShowOwner = true,
	ShowState = true,
	ShowTracer = false,
	ShowHeadDot = false,
	TextSize = 13,
	WildColor = Color3.fromRGB(255, 165, 80),
	TamedColor = Color3.fromRGB(110, 225, 255),
	KOColor = Color3.fromRGB(255, 225, 90),
	AlphaColor = Color3.fromRGB(255, 45, 45),
	AlphaAlways = true,
	-- card
	CardEnabled = true,
	CardOnlyInFov = true,
	CardFov = 220,
}

-- Set by the host script: return false to hide a creature (species whitelist etc).
CE.Filter = nil
-- Set by the host script: return true if the creature counts as an alpha.
CE.IsAlpha = function(model, key)
	return model:GetAttribute("Alpha") == true or key:find("alpha") ~= nil or key == "dodorex"
end

-- Helpers --------------------------------------------------------------------------------------------------
-- parent a ScreenGui where it survives: hidden container -> CoreGui -> PlayerGui.
-- Some executors lack CoreGui (Plugin capability) and some lack gethui entirely,
-- so the actual assignment is what gets tested, never assumed.
local function parentGui(g)
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h and pcall(function() g.Parent = h end) then return end
	if pcall(function() g.Parent = game:GetService("CoreGui") end) then return end
	g.Parent = LP:WaitForChild("PlayerGui")
end

local function title(s)
	s = tostring(s or "")
	return (s:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b:lower() end))
end

local function clamp01(x) return math.clamp(x, 0, 1) end

local healthSnap, healthAt = {}, 0
local function hpOf(model)
	local now = os.clock()
	if now - healthAt > 0.5 then
		healthAt = now
		pcall(function()
			local snap = require(ReplicatedStorage.BadWave.Client.CreatureHealth).snapshot()
			if type(snap) == "table" then healthSnap = snap end
		end)
	end
	local id = tonumber(model:GetAttribute("CreatureId"))
	local rec = id and healthSnap[id]
	if type(rec) == "table" and type(rec[1]) == "number" and type(rec[2]) == "number" and rec[2] > 0 then
		return rec[1], rec[2], clamp01(rec[1] / rec[2])
	end
	local share = tonumber(model:GetAttribute("HpShare"))
	if share then return nil, nil, clamp01(share) end
	return nil, nil, 1
end

local function readInfo(model)
	local species = tostring(model:GetAttribute("Species") or model.Name)
	local key = species:lower()
	local owner = tostring(model:GetAttribute("Owner") or "w")
	local state = tostring(model:GetAttribute("State") or "")
	local tor = tonumber(model:GetAttribute("Torpor")) or 0
	local maxTor = tonumber(model:GetAttribute("MaxTorpor")) or 0
	local hp, maxHp, hpRatio = hpOf(model)
	return {
		species = species, key = key, name = title(species), level = tonumber(model:GetAttribute("Level")) or 1,
		owner = owner, tamed = owner ~= "w" and owner ~= "", ownerName = tostring(model:GetAttribute("OwnerName") or ""),
		tameName = tostring(model:GetAttribute("TameName") or ""), state = state, dead = state == "Dead", ko = state == "Unconscious",
		torpor = tor, maxTorpor = maxTor, torRatio = maxTor > 0 and clamp01(tor / maxTor) or 0,
		hp = hp, maxHp = maxHp, hpRatio = hpRatio, female = model:GetAttribute("Female") == true,
		alpha = CE.IsAlpha(model, key),
	}
end
CE.ReadInfo = readInfo

-- readInfo does ~12 attribute reads per call; caching it briefly keeps per-frame
-- ESP smooth (positions still update every frame) without re-reading attributes
-- for every creature on every render step.
local infoCache = {} -- model -> { t = clock, info = info }
local function infoFor(model, now)
	local c = infoCache[model]
	if c and now - c.t < 0.2 then return c.info end
	local info = readInfo(model)
	infoCache[model] = { t = now, info = info }
	return info
end

-- World ESP ------------------------------------------------------------------------------------------------
local SIGNS = {
	Vector3.new(-1, -1, -1), Vector3.new(1, -1, -1), Vector3.new(1, 1, -1), Vector3.new(-1, 1, -1),
	Vector3.new(-1, -1, 1), Vector3.new(1, -1, 1), Vector3.new(1, 1, 1), Vector3.new(-1, 1, 1),
}

local allDrawings = {}
local function draw(kind, props)
	local ok, o = pcall(Drawing.new, kind)
	if not ok or not o then return nil end
	for k, v in pairs(props or {}) do pcall(function() o[k] = v end) end
	o.Visible = false
	table.insert(allDrawings, o)
	return o
end

local entries = {}
local creatureList, creatureListAt = {}, 0

local function newEntry()
	local e = {}
	e.boxO = draw("Square", { Thickness = 3, Filled = false, Color = PAL.Black, Transparency = 0.7 })
	e.box = draw("Square", { Thickness = 1.5, Filled = false })
	e.cO, e.c = {}, {}
	for i = 1, 8 do
		e.cO[i] = draw("Line", { Thickness = 3.5, Color = PAL.Black, Transparency = 0.7 })
		e.c[i] = draw("Line", { Thickness = 1.5 })
	end
	e.hpBg = draw("Square", { Filled = true, Color = PAL.BarBg, Transparency = 0.8 })
	e.hpFill = draw("Square", { Filled = true, Transparency = 1 })
	e.torBg = draw("Square", { Filled = true, Color = PAL.BarBg, Transparency = 0.8 })
	e.torFill = draw("Square", { Filled = true, Color = PAL.Torpor, Transparency = 1 })
	e.name = draw("Text", { Center = true, Outline = true, Font = 2 })
	e.sub = draw("Text", { Center = true, Outline = true, Font = 2, Color = PAL.Dim })
	e.hpText = draw("Text", { Center = false, Outline = true, Font = 2 })
	e.tracer = draw("Line", { Thickness = 1 })
	e.head = draw("Circle", { Filled = true, NumSides = 12 })
	return e
end

local function hideEntry(e)
	if not e then return end
	for _, k in ipairs({ "boxO", "box", "hpBg", "hpFill", "torBg", "torFill", "name", "sub", "hpText", "tracer", "head" }) do
		if e[k] then e[k].Visible = false end
	end
	for i = 1, 8 do
		if e.c[i] then e.c[i].Visible = false end
		if e.cO[i] then e.cO[i].Visible = false end
	end
end

local function boundsOf(cam, part)
	local cf, half = part.CFrame, part.Size * 0.5
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	local any = false
	for _, s in ipairs(SIGNS) do
		local v, on = cam:WorldToViewportPoint((cf * CFrame.new(half * s)).Position)
		if v.Z > 0 then
			any = true
			if v.X < minX then minX = v.X end
			if v.Y < minY then minY = v.Y end
			if v.X > maxX then maxX = v.X end
			if v.Y > maxY then maxY = v.Y end
		end
	end
	if not any then return nil end
	return minX, minY, maxX, maxY
end

local function colorFor(i)
	local o = CE.Options
	if i.alpha then return o.AlphaColor end
	if i.ko then return o.KOColor end
	if i.tamed then return o.TamedColor end
	return o.WildColor
end

local function drawCorner(e, x1, y1, x2, y2, col)
	local w, h = x2 - x1, y2 - y1
	local L = math.clamp(math.min(w, h) * 0.28, 6, 18)
	local segs = {
		{ x1, y1, x1 + L, y1 }, { x1, y1, x1, y1 + L }, { x2, y1, x2 - L, y1 }, { x2, y1, x2, y1 + L },
		{ x1, y2, x1 + L, y2 }, { x1, y2, x1, y2 - L }, { x2, y2, x2 - L, y2 }, { x2, y2, x2, y2 - L },
	}
	for i, s in ipairs(segs) do
		local o, l = e.cO[i], e.c[i]
		o.From, o.To, o.Visible = Vector2.new(s[1], s[2]), Vector2.new(s[3], s[4]), true
		l.From, l.To, l.Color, l.Visible = Vector2.new(s[1], s[2]), Vector2.new(s[3], s[4]), col, true
	end
end

local function renderEntry(e, cam, vp, model, part, i, dist)
	local o = CE.Options
	local x1, y1, x2, y2 = boundsOf(cam, part)
	if not x1 then hideEntry(e) return end
	local w, h = x2 - x1, y2 - y1
	if w < 2 or h < 2 or w > vp.X * 3 then hideEntry(e) return end
	local col = colorFor(i)
	local ts = o.TextSize

	if o.ShowBox then
		if o.BoxStyle == "Corner" then
			e.box.Visible, e.boxO.Visible = false, false
			drawCorner(e, x1, y1, x2, y2, col)
		else
			for k = 1, 8 do e.c[k].Visible, e.cO[k].Visible = false, false end
			e.boxO.Position, e.boxO.Size, e.boxO.Visible = Vector2.new(x1, y1), Vector2.new(w, h), true
			e.box.Position, e.box.Size, e.box.Color, e.box.Visible = Vector2.new(x1, y1), Vector2.new(w, h), col, true
		end
	else
		e.box.Visible, e.boxO.Visible = false, false
		for k = 1, 8 do e.c[k].Visible, e.cO[k].Visible = false, false end
	end

	if o.ShowHealthBar and not i.dead then
		local bx = x1 - 6
		e.hpBg.Position, e.hpBg.Size, e.hpBg.Visible = Vector2.new(bx - 1, y1 - 1), Vector2.new(4, h + 2), true
		local fh = math.max(1, h * i.hpRatio)
		e.hpFill.Position, e.hpFill.Size = Vector2.new(bx, y2 - fh), Vector2.new(2, fh)
		e.hpFill.Color = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, i.hpRatio)
		e.hpFill.Visible = true
		if o.ShowHealthText and i.hp then
			e.hpText.Text = tostring(math.floor(i.hp))
			e.hpText.Size = ts - 3
			e.hpText.Position = Vector2.new(bx - 14 - #e.hpText.Text * 3, y2 - fh - 5)
			e.hpText.Color = PAL.Text
			e.hpText.Visible = true
		else
			e.hpText.Visible = false
		end
	else
		e.hpBg.Visible, e.hpFill.Visible, e.hpText.Visible = false, false, false
	end

	if o.ShowTorporBar and i.maxTorpor > 0 then
		local by = y2 + 3
		e.torBg.Position, e.torBg.Size, e.torBg.Visible = Vector2.new(x1 - 1, by - 1), Vector2.new(w + 2, 5), true
		e.torFill.Position, e.torFill.Size = Vector2.new(x1, by), Vector2.new(math.max(1, w * i.torRatio), 3)
		e.torFill.Visible = i.torRatio > 0.005
	else
		e.torBg.Visible, e.torFill.Visible = false, false
	end

	local cx = (x1 + x2) * 0.5
	if o.ShowName then
		local t = (i.alpha and "ALPHA " or "") .. i.name
		if o.ShowLevel then t ..= "  Lv" .. i.level end
		e.name.Text, e.name.Size, e.name.Color = t, ts, col
		e.name.Position, e.name.Visible = Vector2.new(cx, y1 - ts - 5), true
	else
		e.name.Visible = false
	end

	local parts = {}
	if o.ShowDistance then parts[#parts + 1] = math.floor(dist) .. "m" end
	if o.ShowState and (i.ko or i.dead) then parts[#parts + 1] = i.dead and "DEAD" or "KO" end
	if o.ShowOwner and i.tamed then
		parts[#parts + 1] = i.tameName ~= "" and i.tameName or (i.ownerName ~= "" and i.ownerName or i.owner)
	end
	if #parts > 0 then
		e.sub.Text, e.sub.Size = table.concat(parts, "  "), ts - 1
		e.sub.Position = Vector2.new(cx, y2 + ((o.ShowTorporBar and i.maxTorpor > 0) and 9 or 3))
		e.sub.Visible = true
	else
		e.sub.Visible = false
	end

	if o.ShowTracer then
		e.tracer.From, e.tracer.To = Vector2.new(vp.X * 0.5, vp.Y), Vector2.new(cx, y2)
		e.tracer.Color, e.tracer.Visible = col, true
	else
		e.tracer.Visible = false
	end
	if o.ShowHeadDot then
		e.head.Position, e.head.Radius, e.head.Color, e.head.Visible = Vector2.new(cx, y1 + h * 0.18), 3, col, true
	else
		e.head.Visible = false
	end
end

local function step()
	local o = CE.Options
	local cam = workspace.CurrentCamera
	if not cam or not o.Enabled then
		for _, e in pairs(entries) do hideEntry(e) end
		return
	end
	local now = os.clock()
	if now - creatureListAt > 0.4 then
		creatureListAt = now
		local f = workspace:FindFirstChild("BadWaveCreatures")
		creatureList = f and f:GetChildren() or {}
		-- drop info-cache entries for creatures that no longer exist
		local alive = {}
		for _, m in ipairs(creatureList) do alive[m] = true end
		for m in pairs(infoCache) do
			if not alive[m] then infoCache[m] = nil end
		end
	end
	local camPos = cam.CFrame.Position
	local vp = cam.ViewportSize
	local cands = {}
	for _, m in ipairs(creatureList) do
		local part = m.Parent and m:IsA("Model") and m:FindFirstChild("Hitbox")
		if part and part:IsA("BasePart") then
			local d = (part.Position - camPos).Magnitude
			local info = infoFor(m, now)
			local want = (info.tamed and o.ShowTamed or (not info.tamed and o.ShowWild)) and (o.ShowDead or not info.dead)
			if want and info.level >= o.MinLevel and (d <= o.MaxDistance or (info.alpha and o.AlphaAlways)) then
				if not CE.Filter or CE.Filter(m, info) then
					cands[#cands + 1] = { m = m, p = part, i = info, d = d }
				end
			end
		end
	end
	table.sort(cands, function(a, b) return a.d < b.d end)
	local used = {}
	for n = 1, math.min(#cands, o.MaxEntries) do
		local c = cands[n]
		local e = entries[c.m]
		if not e then e = newEntry() entries[c.m] = e end
		used[c.m] = true
		renderEntry(e, cam, vp, c.m, c.p, c.i, c.d)
	end
	for m, e in pairs(entries) do
		if not used[m] then
			hideEntry(e)
			if not m.Parent then
				for _, k in ipairs({ "boxO", "box", "hpBg", "hpFill", "torBg", "torFill", "name", "sub", "hpText", "tracer", "head" }) do
					if e[k] then pcall(function() e[k]:Remove() end) end
				end
				for k = 1, 8 do pcall(function() e.c[k]:Remove() e.cO[k]:Remove() end) end
				entries[m] = nil
			end
		end
	end
end

-- Model cloning for viewports ------------------------------------------------------------------------------
local function artFor(species)
	local art = ReplicatedStorage:FindFirstChild("BadWave") and ReplicatedStorage.BadWave:FindFirstChild("CreatureArt")
	if not art then return nil end
	local want = tostring(species):upper()
	local m = art:FindFirstChild(want)
	if m then return m end
	for _, c in ipairs(art:GetChildren()) do
		if c.Name:upper() == want then return c end
	end
	return nil
end

local function prepClone(src)
	local ok, clone = pcall(function()
		local wasArch = src.Archivable
		src.Archivable = true
		local c = src:Clone()
		src.Archivable = wasArch
		return c
	end)
	if not ok or not clone then return nil end
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") then d.Anchored = true d.CanCollide = false
		elseif d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") or d:IsA("BillboardGui") then d:Destroy() end
	end
	return clone
end

local function mountModel(vpf, cam, model)
	for _, c in ipairs(vpf:GetChildren()) do
		if c:IsA("Model") then c:Destroy() end
	end
	model.Parent = vpf
	local ok, cf, size = pcall(function() return model:GetBoundingBox() end)
	if not ok then return nil end
	return cf, size
end

-- 3D preview (mock ESP over a rotating model) --------------------------------------------------------------
local function project(camCF, fovDeg, w, h, p)
	local r = camCF:PointToObjectSpace(p)
	if r.Z > -0.05 then return nil end
	local t = math.tan(math.rad(fovDeg) * 0.5)
	local nx = (r.X / -r.Z) / (t * (w / h))
	local ny = (r.Y / -r.Z) / t
	return Vector2.new((nx + 1) * 0.5 * w, (1 - ny) * 0.5 * h)
end

function CE.NewPreview(parent, size)
	local P = { mode = "Creature", species = "dodo", conns = {}, spin = 0, playerOptions = nil }
	size = size or UDim2.new(1, -16, 0, 230)
	local root = Instance.new("Frame")
	root.Name = "PE_Preview"
	root.BackgroundColor3 = PAL.Panel
	root.BackgroundTransparency = 0.12
	root.BorderSizePixel = 0
	root.Size = size
	root.ClipsDescendants = true
	root.Parent = parent
	local stroke = Instance.new("UIStroke") stroke.Color = PAL.Accent stroke.Thickness = 1 stroke.Parent = root

	local vpf = Instance.new("ViewportFrame")
	vpf.BackgroundTransparency = 1
	vpf.Size = UDim2.new(1, 0, 1, 0)
	vpf.Ambient = Color3.fromRGB(150, 150, 150)
	vpf.LightColor = Color3.fromRGB(255, 255, 255)
	vpf.Parent = root
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	vpf.CurrentCamera = cam
	cam.Parent = vpf

	local ov = Instance.new("Frame")
	ov.BackgroundTransparency = 1
	ov.Size = UDim2.new(1, 0, 1, 0)
	ov.ZIndex = 5
	ov.Parent = root

	local function mk(class, props)
		local o = Instance.new(class)
		o.BorderSizePixel = 0
		for k, v in pairs(props) do o[k] = v end
		o.Parent = ov
		return o
	end
	local function lbl(sz) return mk("TextLabel", { BackgroundTransparency = 1, TextSize = sz, Font = Enum.Font.GothamMedium, TextColor3 = PAL.Text, ZIndex = 6, Visible = false, TextStrokeTransparency = 0.4 }) end
	local boxFrame = mk("Frame", { BackgroundTransparency = 1, ZIndex = 6, Visible = false })
	local bs = Instance.new("UIStroke") bs.Thickness = 1.5 bs.Parent = boxFrame
	local corners = {}
	for k = 1, 8 do corners[k] = mk("Frame", { ZIndex = 6, Visible = false }) end
	local hpBg = mk("Frame", { BackgroundColor3 = PAL.BarBg, ZIndex = 6, Visible = false })
	local hpFill = mk("Frame", { ZIndex = 7, Visible = false })
	local torBg = mk("Frame", { BackgroundColor3 = PAL.BarBg, ZIndex = 6, Visible = false })
	local torFill = mk("Frame", { BackgroundColor3 = PAL.Torpor, ZIndex = 7, Visible = false })
	local nameL, subL, hpT = lbl(13), lbl(12), lbl(10)
	local headDot = mk("Frame", { ZIndex = 7, Visible = false, Size = UDim2.fromOffset(6, 6) })
	Instance.new("UICorner", headDot).CornerRadius = UDim.new(1, 0)
	local tracer = mk("Frame", { ZIndex = 6, Visible = false, AnchorPoint = Vector2.new(0.5, 0.5) })
	local hint = lbl(11)
	hint.Visible = true hint.Position = UDim2.new(0, 8, 1, -18) hint.Size = UDim2.new(1, -16, 0, 14)
	hint.TextXAlignment = Enum.TextXAlignment.Left hint.TextColor3 = PAL.Dim hint.Text = ""

	local current, curSize, curCF
	local function setModel(model)
		if current then current:Destroy() end
		current = model
		if not model then hint.Text = "model unavailable" return end
		local cf, sz = mountModel(vpf, cam, model)
		curCF, curSize = cf, sz
		hint.Text = P.mode .. ": " .. title(P.species)
	end

	function P:Refresh()
		local model
		if self.mode == "Player" then
			local ch = LP.Character
			model = ch and prepClone(ch)
			if model then
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("Humanoid") then d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
				end
			end
		else
			local src = artFor(self.species)
			if not src then
				local f = workspace:FindFirstChild("BadWaveCreatures")
				if f then
					for _, m in ipairs(f:GetChildren()) do
						if tostring(m:GetAttribute("Species") or ""):lower() == self.species:lower() and m:FindFirstChild("Rig") then src = m.Rig break end
					end
				end
			end
			model = src and prepClone(src)
		end
		setModel(model)
	end

	local function boxCorners(cf, sz)
		local pts = {}
		for _, s in ipairs(SIGNS) do pts[#pts + 1] = (cf * CFrame.new(sz * 0.5 * s)).Position end
		return pts
	end

	local function hideOverlay()
		for _, o in ipairs({ boxFrame, hpBg, hpFill, torBg, torFill, nameL, subL, hpT, headDot, tracer }) do o.Visible = false end
		for k = 1, 8 do corners[k].Visible = false end
	end

	local function frame()
		if not root.Visible or not root.AbsoluteSize or root.AbsoluteSize.X < 10 then return end
		if not current or not curCF then hideOverlay() return end
		P.spin += 0.012
		local radius = math.max(curSize.X, curSize.Y, curSize.Z) * 1.9
		local center = curCF.Position
		local camPos = center + Vector3.new(math.sin(P.spin) * radius, curSize.Y * 0.15, math.cos(P.spin) * radius)
		cam.CFrame = CFrame.lookAt(camPos, center)
		local w, h = root.AbsoluteSize.X, root.AbsoluteSize.Y
		local o = P.mode == "Creature" and CE.Options or (P.playerOptions and P.playerOptions() or nil)
		if not o then hideOverlay() return end

		local minX, minY, maxX, maxY, any = math.huge, math.huge, -math.huge, -math.huge, false
		for _, pt in ipairs(boxCorners(curCF, curSize)) do
			local s = project(cam.CFrame, cam.FieldOfView, w, h, pt)
			if s then
				any = true
				minX, minY, maxX, maxY = math.min(minX, s.X), math.min(minY, s.Y), math.max(maxX, s.X), math.max(maxY, s.Y)
			end
		end
		if not any then hideOverlay() return end
		local bw, bh = maxX - minX, maxY - minY
		local col = P.mode == "Creature" and o.WildColor or (o.Color or PAL.AccentHi)
		local showBox = o.ShowBox
		local corner = o.BoxStyle == "Corner"
		boxFrame.Visible = showBox and not corner
		boxFrame.Position, boxFrame.Size = UDim2.fromOffset(minX, minY), UDim2.fromOffset(bw, bh)
		bs.Color = col
		local L = math.clamp(math.min(bw, bh) * 0.28, 6, 18)
		local segs = {
			{ minX, minY, L, 2 }, { minX, minY, 2, L }, { maxX - L, minY, L, 2 }, { maxX - 2, minY, 2, L },
			{ minX, maxY - 2, L, 2 }, { minX, maxY - L, 2, L }, { maxX - L, maxY - 2, L, 2 }, { maxX - 2, maxY - L, 2, L },
		}
		for k = 1, 8 do
			local c, s = corners[k], segs[k]
			c.Visible = showBox and corner
			c.BackgroundColor3 = col
			c.Position, c.Size = UDim2.fromOffset(s[1], s[2]), UDim2.fromOffset(s[3], s[4])
		end

		local hpRatio = 0.82
		local showHp = o.ShowHealthBar
		hpBg.Visible, hpFill.Visible = showHp, showHp
		hpBg.Position, hpBg.Size = UDim2.fromOffset(minX - 7, minY - 1), UDim2.fromOffset(4, bh + 2)
		hpFill.Position, hpFill.Size = UDim2.fromOffset(minX - 6, maxY - bh * hpRatio), UDim2.fromOffset(2, bh * hpRatio)
		hpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, hpRatio)
		hpT.Visible = showHp and (o.ShowHealthText == true or o.ShowHealthText == nil and false)
		hpT.Text = "820"
		hpT.Position, hpT.Size = UDim2.fromOffset(minX - 40, maxY - bh * hpRatio - 7), UDim2.fromOffset(30, 12)
		hpT.TextXAlignment = Enum.TextXAlignment.Right

		local showTor = o.ShowTorporBar == true
		torBg.Visible, torFill.Visible = showTor, showTor
		torBg.Position, torBg.Size = UDim2.fromOffset(minX - 1, maxY + 3), UDim2.fromOffset(bw + 2, 5)
		torFill.Position, torFill.Size = UDim2.fromOffset(minX, maxY + 4), UDim2.fromOffset(bw * 0.35, 3)

		local nm = P.mode == "Creature" and (title(P.species) .. (o.ShowLevel and "  Lv150" or "")) or (LP.DisplayName)
		nameL.Visible = o.ShowName == true
		nameL.Text, nameL.TextColor3 = nm, col
		nameL.Position, nameL.Size = UDim2.fromOffset(minX - 40, minY - 18), UDim2.fromOffset(bw + 80, 14)
		local parts = {}
		if o.ShowDistance then parts[#parts + 1] = "42m" end
		if P.mode == "Creature" and o.ShowOwner then parts[#parts + 1] = "wild" end
		if P.mode == "Player" and o.ShowTool then parts[#parts + 1] = "Bow" end
		subL.Visible = #parts > 0
		subL.Text = table.concat(parts, "  ")
		subL.TextColor3 = PAL.Dim
		subL.Position, subL.Size = UDim2.fromOffset(minX - 40, maxY + (showTor and 9 or 3)), UDim2.fromOffset(bw + 80, 13)

		headDot.Visible = (o.ShowHeadDot == true)
		headDot.BackgroundColor3 = col
		headDot.Position = UDim2.fromOffset((minX + maxX) * 0.5 - 3, minY + bh * 0.16)

		tracer.Visible = (o.ShowTracer == true)
		if tracer.Visible then
			local fx, fy = w * 0.5, h
			local tx, ty = (minX + maxX) * 0.5, maxY
			local len = math.sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
			tracer.BackgroundColor3 = col
			tracer.Size = UDim2.fromOffset(len, 1)
			tracer.Position = UDim2.fromOffset((fx + tx) * 0.5, (fy + ty) * 0.5)
			tracer.Rotation = math.deg(math.atan2(ty - fy, tx - fx))
		end
	end

	table.insert(P.conns, RunService.RenderStepped:Connect(function()
		local ok = pcall(frame)
		if not ok then hideOverlay() end
	end))

	function P:SetMode(mode) self.mode = mode self:Refresh() end
	function P:SetSpecies(s) self.species = tostring(s):lower() if self.mode == "Creature" then self:Refresh() end end
	function P:Destroy()
		for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
		root:Destroy()
	end
	P.Root = root
	P:Refresh()
	return P
end

-- Target card (game-HUD style) -------------------------------------------------------------------------------
function CE.NewCard()
	local C = { conns = {}, model = nil }
	local gui = Instance.new("ScreenGui")
	gui.Name = "PE_CreatureCard"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	parentGui(gui)
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 74)
	panel.Size = UDim2.fromOffset(330, 150)
	panel.BackgroundColor3 = PAL.Panel
	panel.BackgroundTransparency = 0.28
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	local st = Instance.new("UIStroke") st.Color = PAL.Accent st.Thickness = 1 st.Parent = panel
	local function bracket(x, y, w, h, ax, ay)
		local f = Instance.new("Frame")
		f.BackgroundColor3 = PAL.Accent f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(ax, ay)
		f.Position = UDim2.new(ax, 0, ay, 0)
		f.Size = UDim2.fromOffset(w, h)
		f.Parent = panel
	end
	for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		bracket(0, 0, 14, 2, c[1], c[2])
		bracket(0, 0, 2, 14, c[1], c[2])
	end
	local function txt(sz, x, y, w, color)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = sz
		t.TextColor3 = color or PAL.Text t.TextXAlignment = Enum.TextXAlignment.Left
		t.Position = UDim2.fromOffset(x, y) t.Size = UDim2.fromOffset(w, sz + 3)
		t.TextTruncate = Enum.TextTruncate.AtEnd
		t.Parent = panel
		return t
	end
	local nameL = txt(19, 10, 6, 310)
	local subL = txt(13, 10, 28, 310, PAL.Dim)
	local rule = Instance.new("Frame")
	rule.BackgroundColor3 = PAL.Accent rule.BackgroundTransparency = 0.45 rule.BorderSizePixel = 0
	rule.Position = UDim2.fromOffset(10, 48) rule.Size = UDim2.new(1, -20, 0, 1) rule.Parent = panel
	local portrait = Instance.new("Frame")
	portrait.BackgroundColor3 = PAL.BarBg portrait.BackgroundTransparency = 0.45 portrait.BorderSizePixel = 0
	portrait.Position = UDim2.fromOffset(10, 56) portrait.Size = UDim2.fromOffset(76, 76) portrait.Parent = panel
	local pvp = Instance.new("ViewportFrame")
	pvp.BackgroundTransparency = 1 pvp.Size = UDim2.new(1, 0, 1, 0) pvp.Parent = portrait
	local pcam = Instance.new("Camera") pcam.FieldOfView = 35 pvp.CurrentCamera = pcam pcam.Parent = pvp
	local sexBadge = Instance.new("Frame")
	sexBadge.BorderSizePixel = 0 sexBadge.Size = UDim2.fromOffset(10, 10) sexBadge.Position = UDim2.fromOffset(2, 2)
	sexBadge.ZIndex = 3 sexBadge.Parent = portrait

	local function bar(y, fillColor, label)
		local bg = Instance.new("Frame")
		bg.BackgroundColor3 = PAL.BarBg bg.BackgroundTransparency = 0.25 bg.BorderSizePixel = 0
		bg.Position = UDim2.fromOffset(96, y) bg.Size = UDim2.fromOffset(224, 16) bg.Parent = panel
		local s = Instance.new("UIStroke") s.Color = PAL.Black s.Parent = bg
		local fill = Instance.new("Frame")
		fill.BackgroundColor3 = fillColor fill.BorderSizePixel = 0 fill.Size = UDim2.new(0, 0, 1, 0) fill.Parent = bg
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = 11 t.TextColor3 = PAL.Text
		t.Size = UDim2.new(1, 0, 1, 0) t.Text = label t.ZIndex = 3 t.TextStrokeTransparency = 0.5 t.Parent = bg
		return fill, t
	end
	local hpFill, hpT = bar(56, PAL.AccentHi, "")
	local torFill, torT = bar(76, PAL.Torpor, "")
	local tameFill, tameT = bar(96, PAL.Taming, "")
	local line = txt(12, 96, 116, 224, PAL.Dim)

	local mountedKey
	local function mountPortrait(model)
		local key = model and (tostring(model:GetAttribute("Species")) or model.Name)
		if key == mountedKey then return end
		mountedKey = key
		for _, c in ipairs(pvp:GetChildren()) do if c:IsA("Model") then c:Destroy() end end
		local src = model and (artFor(model:GetAttribute("Species") or model.Name) or model:FindFirstChild("Rig"))
		local clone = src and prepClone(src)
		if not clone then return end
		clone.Parent = pvp
		local ok, cf, sz = pcall(function() return clone:GetBoundingBox() end)
		if ok then
			local r = math.max(sz.X, sz.Y, sz.Z) * 1.8
			pcam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(r * 0.75, sz.Y * 0.2, r * 0.7), cf.Position)
		end
	end

	function C:Set(model)
		self.model = model
		if not model or not model.Parent then panel.Visible = false mountedKey = nil return end
		local i = readInfo(model)
		panel.Visible = CE.Options.CardEnabled
		nameL.Text = (i.alpha and "ALPHA " or "") .. i.name
		local who = i.tamed and (i.tameName ~= "" and i.tameName or "Tamed") or "Wild"
		subL.Text = ("Lv %d  -  %s  -  %s"):format(i.level, who, i.state ~= "" and i.state or "Idle")
		sexBadge.BackgroundColor3 = i.female and PAL.Female or PAL.Male
		hpFill.Size = UDim2.new(i.hpRatio, 0, 1, 0)
		hpT.Text = i.hp and ("Health  %d / %d"):format(i.hp, i.maxHp) or ("Health  %d%%"):format(i.hpRatio * 100)
		torFill.Size = UDim2.new(i.torRatio, 0, 1, 0)
		torT.Text = i.maxTorpor > 0 and ("Torpor  %d / %d"):format(i.torpor, i.maxTorpor) or "Torpor  -"
		local eff = tonumber(model:GetAttribute("TameEffectiveness"))
		tameFill.Parent.Visible = eff ~= nil
		if eff then
			tameFill.Size = UDim2.new(clamp01(eff), 0, 1, 0)
			tameT.Text = ("Taming effectiveness  %d%%"):format(eff * 100)
		end
		local owner = i.ownerName ~= "" and i.ownerName or (i.tamed and i.owner or "")
		line.Text = owner ~= "" and owner or ("Id " .. tostring(model:GetAttribute("CreatureId") or "?"))
		mountPortrait(model)
	end
	function C:Hide() panel.Visible = false end
	function C:Destroy() gui:Destroy() end
	C.Panel = panel -- exposed so the UI library can make it draggable + persist its position
	return C
end

-- Lifecycle ------------------------------------------------------------------------------------------------
function CE:SetOption(k, v)
	if self.Options[k] == nil then return false end
	self.Options[k] = v
	return true
end
function CE:GetOption(k) return self.Options[k] end

function CE:Start()
	if self.conn then return end
	self.conn = RunService.RenderStepped:Connect(function()
		local ok, err = pcall(step)
		if not ok and CE.Debug then warn("[PE_Creature] " .. tostring(err)) end
	end)
end

function CE:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	if self.conn then self.conn:Disconnect() self.conn = nil end
	for _, d in ipairs(allDrawings) do pcall(function() d:Remove() end) end
	table.clear(allDrawings)
	table.clear(entries)
	if self.CardObj then pcall(function() self.CardObj:Destroy() end) end
	if self.PreviewObj then pcall(function() self.PreviewObj:Destroy() end) end
	GENV.PE_Creature = nil
end

CE.Card = CE.NewCard()
CE.CardObj = CE.Card
-- register with the UI library (single-file build): drag anywhere + position persists in configs.
-- __PE_UI is an upvalue in the bundle; plain nil when this file runs standalone.
if __PE_UI and __PE_UI.RegisterHudPanel and CE.Card.Panel then
	pcall(function() __PE_UI:RegisterHudPanel("creature_card", CE.Card.Panel) end)
end
CE:Start()
GENV.PE_Creature = CE
return CE
end
__mod_PE_Creature()


-- ================= MODULE: PE_Features =================
local function __mod_PE_Features()
--!nonstrict
-- PE_Features: dino instant turn, FOV changer, bow instant charge, bow rapid fire (legit cadence + optional raw replay),
-- auto shoot (bow + gun), dead body ESP, and a ProjectileSync verifier that reports what the SERVER actually did.
-- Facts used (read live from this game's modules):
--   Fire remote: [9]=draw (0..1), [10]=shotId uint16, rate limit Burst 6 / 4 per sec. Bow def: fullDraw 1.2s, minDraw 0.3s, reload 0.6s.
--   Server spawn/hit events: Net.serverEvent("ProjectileSync") -> array of { k="s"|"h"|..., u=userId, id, vel, hit="creature"|"world"|"none" }.
--   RideDefs.params(...) returns a fresh table with turnRate / swimTurnRate used by RideMath.step on the client.
-- Everything marked UNVERIFIED needs one in-game run; use PE.Report() afterwards.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GENV = getgenv()
if GENV.PE_Features and type(GENV.PE_Features.Unload) == "function" then pcall(GENV.PE_Features.Unload) end

local LP = Players.LocalPlayer
local PE = { Unloaded = false, conns = {}, drawings = {} }
GENV.PE_Features = PE

PE.Cfg = {
	DinoInstantTurn = false, TurnMult = 40,
	FovChanger = false, Fov = 90,
	BowInstantCharge = false,
	BowRapidFire = false,        -- hold LMB: cycles press/release at the fastest cadence the server's own rules allow
	RapidRaw = false,            -- EXPERIMENTAL: replay extra Fire packets after each legit shot. UNVERIFIED
	RapidRawExtra = 2, RapidRawGap = 0.12,
	AutoShoot = false, AutoShootBow = true, AutoShootGun = true, AutoShootMaxDist = 300,
	ShowBodies = false, BodyMaxDist = 600,
	Debug = true,
}
local CFG = PE.Cfg

-- UI manifest: the host script builds controls from this list (tab, group, kind, label, key, range).
PE.Controls = {
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Bow Instant Charge", key = "BowInstantCharge" },
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Bow Rapid Fire", key = "BowRapidFire" },
	{ tab = "Combat", group = "Weapon Options", kind = "toggle", label = "Rapid Fire raw replay (experimental)", key = "RapidRaw" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot", key = "AutoShoot" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot with bows", key = "AutoShootBow" },
	{ tab = "Combat", group = "Auto Shoot", kind = "toggle", label = "Auto Shoot with guns", key = "AutoShootGun" },
	{ tab = "Combat", group = "Auto Shoot", kind = "slider", label = "Auto Shoot max distance", key = "AutoShootMaxDist", min = 50, max = 600, step = 10 },
	{ tab = "Movement", group = "Dinosaur", kind = "toggle", label = "Dino Instant Turn", key = "DinoInstantTurn" },
	{ tab = "Movement", group = "Dinosaur", kind = "slider", label = "Turn rate multiplier", key = "TurnMult", min = 2, max = 200, step = 1 },
	{ tab = "Visuals", group = "Camera", kind = "toggle", label = "FOV Changer", key = "FovChanger" },
	{ tab = "Visuals", group = "Camera", kind = "slider", label = "Field of view", key = "Fov", min = 40, max = 120, step = 1 },
	{ tab = "Visuals", group = "Player ESP", kind = "toggle", label = "Show dead bodies", key = "ShowBodies" },
	{ tab = "Visuals", group = "Player ESP", kind = "slider", label = "Body ESP distance", key = "BodyMaxDist", min = 50, max = 1500, step = 25 },
}

local function say(...) if CFG.Debug then print("[PE]", ...) end end

-- Held weapon -----------------------------------------------------------------------------------------------
local M = {}
pcall(function()
	local S = ReplicatedStorage.BadWave.Shared
	M.ItemDefs = require(S.ItemDefs)
	M.RideDefs = require(S.RideDefs)
	M.Net = require(S.Net)
	M.InventoryUI = require(ReplicatedStorage.BadWave.Client.InventoryUI)
end)

local function heldRanged()
	if not (M.InventoryUI and M.ItemDefs) then return nil end
	local ok, r = pcall(function()
		local snap = M.InventoryUI.snapshot()
		if not snap or not snap.c then return nil end
		for _, e in snap.c.hotbar do
			if e.s == snap.active then
				local d = M.ItemDefs.get(e.i)
				return d and d.ranged or nil
			end
		end
		return nil
	end)
	return ok and r or nil
end
local function isBow(r) return r ~= nil and r.fullDraw ~= nil end

-- Server verifier ---------------------------------------------------------------------------------------------
local S = { sent = 0, spawned = 0, lastSpeed = 0, speeds = {}, hits = { creature = 0, world = 0, none = 0, other = 0 }, rawSent = 0, track = {} }
PE.Stats = S

local function onSync(batch)
	if type(batch) ~= "table" then return end
	for _, j in pairs(batch) do
		if type(j) == "table" then
			if j.k == "s" and j.u == LP.UserId then
				S.spawned += 1
				if typeof(j.vel) == "Vector3" then
					S.lastSpeed = j.vel.Magnitude
					table.insert(S.speeds, S.lastSpeed)
					if #S.speeds > 12 then table.remove(S.speeds, 1) end
				end
				if j.id then S.track[j.id] = true end
				say(("server spawned your shot id=%s speed=%.1f"):format(tostring(j.id), S.lastSpeed))
			elseif j.hit and j.id and S.track[j.id] then
				S.track[j.id] = nil
				local k = S.hits[j.hit] ~= nil and j.hit or "other"
				S.hits[k] += 1
				say("shot result: " .. tostring(j.hit))
			end
		end
	end
end
pcall(function()
	table.insert(PE.conns, M.Net.serverEvent("ProjectileSync").OnClientEvent:Connect(onSync))
end)

function PE.Report()
	local avg = 0
	for _, v in ipairs(S.speeds) do avg += v end
	if #S.speeds > 0 then avg /= #S.speeds end
	return ("sent %d | server spawned %d | avg spawn speed %.1f | hits: creature %d, world %d, none %d | raw replays sent %d"):format(
		S.sent, S.spawned, avg, S.hits.creature, S.hits.world, S.hits.none, S.rawSent)
end

-- Fire hook (instant charge, packet counting, raw replay) -----------------------------------------------------
local rawBusy = false
local function fireHook(remote, ...)
	if remote.Name ~= "Fire" then return nil end
	local p = remote.Parent
	if not p or p.Name ~= "Remotes" then return nil end
	local a = table.pack(...)
	S.sent += 1
	local changed = false
	if CFG.BowInstantCharge and type(a[9]) == "number" and a[9] < 1 then
		a[9] = 1
		changed = true
	end
	if CFG.RapidRaw and not rawBusy and type(a[10]) == "number" then
		local copy = table.clone(a)
		task.spawn(function()
			rawBusy = true
			for k = 1, CFG.RapidRawExtra do
				task.wait(CFG.RapidRawGap)
				copy[10] = (a[10] + k) % 65536
				if type(copy[11]) == "number" then copy[11] = workspace:GetServerTimeNow() end
				S.rawSent += 1
				pcall(function() remote:FireServer(table.unpack(copy, 1, copy.n)) end)
			end
			rawBusy = false
		end)
	end
	return changed and a or nil
end

if not GENV.__PE_HOOKED then
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local fn = GENV.__PE_FIRE
		if fn and method == "FireServer" and not checkcaller() then
			local ok, packed = pcall(fn, self, ...)
			setnamecallmethod(method)
			if ok and packed then return old(self, table.unpack(packed, 1, packed.n)) end
		end
		setnamecallmethod(method)
		return old(self, ...)
	end))
	GENV.__PE_HOOKED = true
end
GENV.__PE_FIRE = fireHook

-- Dino instant turn -------------------------------------------------------------------------------------------
PE.turnHooked = false
pcall(function()
	if M.RideDefs and not GENV.__PE_TURNHOOK then
		local orig
		orig = hookfunction(M.RideDefs.params, function(...)
			local p = orig(...)
			local cfg = GENV.PE_Features and GENV.PE_Features.Cfg
			if cfg and cfg.DinoInstantTurn and type(p) == "table" then
				if type(p.turnRate) == "number" then
					GENV.PE_Features.Stats.turnBase = GENV.PE_Features.Stats.turnBase or p.turnRate
					p.turnRate = p.turnRate * cfg.TurnMult
				end
				if type(p.swimTurnRate) == "number" then p.swimTurnRate = p.swimTurnRate * cfg.TurnMult end
			end
			return p
		end)
		GENV.__PE_TURNHOOK = true
		PE.turnHooked = true
	end
end)

-- FOV changer ---------------------------------------------------------------------------------------------------
pcall(function()
	RunService:UnbindFromRenderStep("PE_Fov")
end)
RunService:BindToRenderStep("PE_Fov", Enum.RenderPriority.Camera.Value + 5, function()
	if not CFG.FovChanger then return end
	local cam = workspace.CurrentCamera
	if cam and cam.FieldOfView > 45 then cam.FieldOfView = CFG.Fov end -- below ~45 the game is scoped/zoomed; leave it
end)

-- Auto shoot / rapid fire ---------------------------------------------------------------------------------------
local function psaTarget()
	local psa = GENV.PSA
	local t = psa and psa.state and psa.state.target
	if t and t.part and t.part.Parent then return t end
	return nil
end

local function ownTarget()
	local cam = workspace.CurrentCamera
	local f = workspace:FindFirstChild("BadWaveCreatures")
	if not cam or not f then return nil end
	local centre = cam.ViewportSize / 2
	local best, bestPx
	for _, m in ipairs(f:GetChildren()) do
		local hb = m:IsA("Model") and m:FindFirstChild("Hitbox")
		local o = m:GetAttribute("Owner")
		if hb and (o == nil or o == "w") and m:GetAttribute("State") ~= "Dead" then
			local d = (hb.Position - cam.CFrame.Position).Magnitude
			if d <= CFG.AutoShootMaxDist then
				local sp, on = cam:WorldToViewportPoint(hb.Position)
				if on and sp.Z > 0 then
					local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
					if px < 160 and (not bestPx or px < bestPx) then best, bestPx = { part = hb, model = m }, px end
				end
			end
		end
	end
	return best
end

local shooting = false
local lastRelease = 0
local function menusOpen()
	if UserInputService:GetFocusedTextBox() then return true end
	local pg = LP:FindFirstChild("PlayerGui")
	for _, n in ipairs({ "BadWaveInventory", "BadWaveMenu" }) do
		local g = pg and pg:FindFirstChild(n)
		if g and g.Enabled then return true end
	end
	return false
end

local function shootLoop()
	while not PE.Unloaded do
		task.wait(0.03)
		local wantAuto = CFG.AutoShoot
		local wantRapid = CFG.BowRapidFire and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
		if (wantAuto or wantRapid) and not shooting and isrbxactive() and not menusOpen() then
			local r = heldRanged()
			local char = LP.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if r and hum and hum.Health > 0 then
				local tgt = wantAuto and (psaTarget() or ownTarget()) or true
				local bow = isBow(r)
				if tgt and (not wantAuto or ((bow and CFG.AutoShootBow) or (not bow and CFG.AutoShootGun))) then
					shooting = true
					if bow then
						local reload = (r.reload or 0.6) + 0.06
						if os.clock() - lastRelease >= reload then
							local hold = CFG.BowInstantCharge and ((r.minDraw or 0.3) + 0.08) or (r.fullDraw + 0.05)
							mouse1press()
							local t0 = os.clock()
							while os.clock() - t0 < hold and not PE.Unloaded do task.wait(0.02) end
							mouse1release()
							lastRelease = os.clock()
						end
					else
						mouse1press()
						local t0 = os.clock()
						while os.clock() - t0 < 0.25 and not PE.Unloaded and (CFG.AutoShoot and (psaTarget() or ownTarget())) do task.wait(0.03) end
						mouse1release()
					end
					shooting = false
				end
			end
		end
	end
end
task.spawn(shootLoop)

-- Dead body ESP -------------------------------------------------------------------------------------------------
local function draw(kind, props)
	local ok, o = pcall(Drawing.new, kind)
	if not ok or not o then return nil end
	for k, v in pairs(props or {}) do pcall(function() o[k] = v end) end
	o.Visible = false
	table.insert(PE.drawings, o)
	return o
end
local bodyPool = {}
local function bodyLabel(i)
	if not bodyPool[i] then bodyPool[i] = draw("Text", { Size = 13, Center = true, Outline = true, Font = 2, Color = Color3.fromRGB(210, 210, 215) }) end
	return bodyPool[i]
end

local function bodyList()
	local list = {}
	local sl = workspace:FindFirstChild("BadWaveSleepers")
	if sl then
		for _, m in ipairs(sl:GetChildren()) do list[#list + 1] = { inst = m, name = "Sleeper " .. m.Name:gsub("Sleeper_", "") } end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr ~= LP and plr.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health <= 0 then list[#list + 1] = { inst = ch, name = plr.DisplayName .. " (dead)" } end
	end
	local cont = workspace:FindFirstChild("BadWaveContainers")
	if cont then
		for _, c in ipairs(cont:GetChildren()) do
			local title = tostring(c:GetAttribute("Title") or "")
			local low = title:lower()
			if low:find("body") or low:find("corpse") or low:find("remains") or c:GetAttribute("Corpse") ~= nil or c:GetAttribute("DeathBag") ~= nil then
				list[#list + 1] = { inst = c, name = title ~= "" and title or "Body" }
			end
		end
	end
	return list
end

local bodiesAt, bodies = 0, {}
table.insert(PE.conns, RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	local used = 0
	if CFG.ShowBodies and cam then
		local now = os.clock()
		if now - bodiesAt > 0.5 then bodiesAt = now bodies = bodyList() end
		for _, b in ipairs(bodies) do
			if b.inst.Parent then
				local pos = b.inst:IsA("Model") and b.inst:GetPivot().Position or (b.inst:IsA("BasePart") and b.inst.Position)
				if pos then
					local d = (pos - cam.CFrame.Position).Magnitude
					local sp, on = cam:WorldToViewportPoint(pos)
					if on and sp.Z > 0 and d <= CFG.BodyMaxDist then
						used += 1
						local t = bodyLabel(used)
						t.Text = ("%s  %dm"):format(b.name, d)
						t.Position = Vector2.new(sp.X, sp.Y)
						t.Visible = true
					end
				end
			end
		end
	end
	for i = used + 1, #bodyPool do bodyPool[i].Visible = false end
end))

-- Lifecycle -------------------------------------------------------------------------------------------------------
function PE:Set(key, value)
	if CFG[key] == nil then return false end
	CFG[key] = value
	return true
end

function PE:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
	for _, d in ipairs(self.drawings) do pcall(function() d:Remove() end) end
	pcall(function() RunService:UnbindFromRenderStep("PE_Fov") end)
	if GENV.__PE_FIRE == fireHook then GENV.__PE_FIRE = nil end
	GENV.PE_Features = nil
end

print("[PE] features loaded. dino turn hook installed: " .. tostring(PE.turnHooked or GENV.__PE_TURNHOOK == true))
return PE
end
__mod_PE_Features()


-- ================= MODULE: PE_Players =================
local function __mod_PE_Players()
--!nonstrict
-- PE_Players: gear card + nearby-player list for OTHER players (never the local player), in the game's own HUD style.
-- What the server replicates about other players (read live this session):
--   character:FindFirstChild("BW_HeldTool"):GetAttribute("Item")   held item  ("item.stone_hatchet")
--   character:GetAttribute("ShieldItem")                           shield     ("item.wooden_shield")
--   character:FindFirstChild("BW_Armor")                           worn armor pieces (folder children)
--   character attrs Act (swing/eat/chop/mine/throw/place/gather/drink), AimPitch, Sprinting, Blocking
--   player attrs BW_TribeName, BW_TribeId, BW_Alpha
-- Other players' backpack contents are NOT replicated to clients, so there is nothing to read for a full inventory viewer.
-- Also publishes two hooks used by the patched new_ESP: getgenv().PE_ToolNameFor(character) and PE_TeamNameFor(player).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local GENV = getgenv()
if GENV.PE_Players and type(GENV.PE_Players.Unload) == "function" then pcall(GENV.PE_Players.Unload) end

local LP = Players.LocalPlayer
local PP = { conns = {}, Unloaded = false }
GENV.PE_Players = PP

PP.Options = {
	CardEnabled = true, CardPickRadius = 260, CardMaxDist = 500,
	ListEnabled = true, ListCount = 6, ListMaxDist = 600,
	ShowHeld = true, ShowShield = true, ShowArmor = true, ShowAction = true, ShowTribe = true,
}
local O = PP.Options

local PAL = {
	Panel = Color3.fromRGB(6, 38, 43), Accent = Color3.fromRGB(0, 146, 138), AccentHi = Color3.fromRGB(0, 190, 176),
	BarBg = Color3.fromRGB(4, 24, 27), Text = Color3.fromRGB(254, 254, 255), Dim = Color3.fromRGB(211, 228, 221),
	Warn = Color3.fromRGB(255, 120, 90), Black = Color3.fromRGB(0, 0, 0),
}

-- parent a ScreenGui where it survives: hidden container -> CoreGui -> PlayerGui.
-- Some executors lack CoreGui (Plugin capability) and some lack gethui entirely,
-- so the actual assignment is what gets tested, never assumed.
local function parentGui(g)
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h and pcall(function() g.Parent = h end) then return end
	if pcall(function() g.Parent = game:GetService("CoreGui") end) then return end
	g.Parent = LP:WaitForChild("PlayerGui")
end

local function pretty(item)
	local s = tostring(item or "")
	s = s:gsub("^item%.", ""):gsub("_", " ")
	return (s:gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b:lower() end))
end

-- Data --------------------------------------------------------------------------------------------------------
local function armorOf(char)
	local out = {}
	local f = char:FindFirstChild("BW_Armor")
	if f then
		for _, c in ipairs(f:GetChildren()) do
			local it = c:GetAttribute("Item")
			out[#out + 1] = pretty(it or c.Name)
		end
	end
	return out
end

local function heldOf(char)
	local tool = char:FindFirstChild("BW_HeldTool")
	if not tool then return nil end
	return tool:GetAttribute("Item") or tool.Name
end

local function readPlayer(plr)
	local char = plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and hum and root) then return nil end
	local cam = workspace.CurrentCamera
	local held = heldOf(char)
	local shield = char:GetAttribute("ShieldItem")
	local tribe = tostring(plr:GetAttribute("BW_TribeName") or "")
	return {
		plr = plr, char = char, root = root, name = plr.DisplayName ~= "" and plr.DisplayName or plr.Name,
		tribe = tribe, tribeId = plr:GetAttribute("BW_TribeId"), alpha = plr:GetAttribute("BW_Alpha") == true,
		held = held and pretty(held) or nil, shield = shield and pretty(shield) or nil, armor = armorOf(char),
		act = tostring(char:GetAttribute("Act") or ""), blocking = char:GetAttribute("Blocking") == true,
		hp = hum.Health, maxHp = math.max(hum.MaxHealth, 1), alive = hum.Health > 0,
		dist = cam and (root.Position - cam.CFrame.Position).Magnitude or 0,
	}
end
PP.Read = readPlayer

-- Hooks consumed by the patched new_ESP --------------------------------------------------------------------------
GENV.PE_ToolNameFor = function(char)
	local held = heldOf(char)
	local shield = char:GetAttribute("ShieldItem")
	local parts = {}
	if held then parts[#parts + 1] = pretty(held) end
	if shield then parts[#parts + 1] = pretty(shield) end
	return table.concat(parts, " + ")
end
GENV.PE_TeamNameFor = function(plr)
	local t = tostring(plr:GetAttribute("BW_TribeName") or "")
	return t ~= "" and t or "NO TRIBE"
end

-- Shared viewport helper --------------------------------------------------------------------------------------------
local function clonePose(char)
	local ok, c = pcall(function()
		local was = char.Archivable
		char.Archivable = true
		local clone = char:Clone()
		char.Archivable = was
		return clone
	end)
	if not ok or not c then return nil end
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("BasePart") then d.Anchored = true d.CanCollide = false
		elseif d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") or d:IsA("AudioEmitter") or d:IsA("Tool") then d:Destroy() end
		if d:IsA("Humanoid") then d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	end
	return c
end

-- Gear card -----------------------------------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "PE_PlayerGear"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 19
	parentGui(gui)

local function label(parent, size, x, y, w, color)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1 t.Font = Enum.Font.GothamMedium t.TextSize = size
	t.TextColor3 = color or PAL.Text t.TextXAlignment = Enum.TextXAlignment.Left
	t.Position = UDim2.fromOffset(x, y) t.Size = UDim2.fromOffset(w, size + 3)
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Parent = parent
	return t
end

local function panelFrame(size, anchor, pos)
	local p = Instance.new("Frame")
	p.AnchorPoint = anchor p.Position = pos p.Size = size
	p.BackgroundColor3 = PAL.Panel p.BackgroundTransparency = 0.28 p.BorderSizePixel = 0
	p.Visible = false p.Parent = gui
	local st = Instance.new("UIStroke") st.Color = PAL.Accent st.Thickness = 1 st.Parent = p
	for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		for _, dims in ipairs({ { 14, 2 }, { 2, 14 } }) do
			local f = Instance.new("Frame")
			f.BackgroundColor3 = PAL.Accent f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(c[1], c[2]) f.Position = UDim2.new(c[1], 0, c[2], 0)
			f.Size = UDim2.fromOffset(dims[1], dims[2]) f.Parent = p
		end
	end
	return p
end

local card = panelFrame(UDim2.fromOffset(310, 166), Vector2.new(1, 0.5), UDim2.new(1, -16, 0.5, -40))
local cName = label(card, 19, 10, 6, 290)
local cSub = label(card, 13, 10, 28, 290, PAL.Dim)
local cRule = Instance.new("Frame")
cRule.BackgroundColor3 = PAL.Accent cRule.BackgroundTransparency = 0.45 cRule.BorderSizePixel = 0
cRule.Position = UDim2.fromOffset(10, 48) cRule.Size = UDim2.new(1, -20, 0, 1) cRule.Parent = card
local portrait = Instance.new("Frame")
portrait.BackgroundColor3 = PAL.BarBg portrait.BackgroundTransparency = 0.45 portrait.BorderSizePixel = 0
portrait.Position = UDim2.fromOffset(10, 56) portrait.Size = UDim2.fromOffset(84, 98) portrait.Parent = card
local pvp = Instance.new("ViewportFrame")
pvp.BackgroundTransparency = 1 pvp.Size = UDim2.new(1, 0, 1, 0) pvp.Parent = portrait
local pcam = Instance.new("Camera") pcam.FieldOfView = 30 pvp.CurrentCamera = pcam pcam.Parent = pvp

local hpBg = Instance.new("Frame")
hpBg.BackgroundColor3 = PAL.BarBg hpBg.BackgroundTransparency = 0.25 hpBg.BorderSizePixel = 0
hpBg.Position = UDim2.fromOffset(104, 56) hpBg.Size = UDim2.fromOffset(196, 16) hpBg.Parent = card
local hpStroke = Instance.new("UIStroke") hpStroke.Color = PAL.Black hpStroke.Parent = hpBg
local hpFill = Instance.new("Frame") hpFill.BackgroundColor3 = PAL.AccentHi hpFill.BorderSizePixel = 0 hpFill.Size = UDim2.new(1, 0, 1, 0) hpFill.Parent = hpBg
local hpText = label(hpBg, 11, 0, 0, 196)
hpText.Size = UDim2.new(1, 0, 1, 0) hpText.TextXAlignment = Enum.TextXAlignment.Center hpText.ZIndex = 3

local lHeld = label(card, 12, 104, 78, 196)
local lShield = label(card, 12, 104, 95, 196)
local lArmor = label(card, 12, 104, 112, 196)
local lAct = label(card, 12, 104, 129, 196, PAL.Dim)
lArmor.TextWrapped = true

local mounted
local function mountPortrait(info)
	if mounted == info.plr then return end
	mounted = info.plr
	for _, c in ipairs(pvp:GetChildren()) do if c:IsA("Model") then c:Destroy() end end
	local clone = clonePose(info.char)
	if not clone then return end
	clone.Parent = pvp
	local ok, cf, sz = pcall(function() return clone:GetBoundingBox() end)
	if ok then
		local r = math.max(sz.Y * 1.9, 6)
		pcam.CFrame = CFrame.lookAt(cf.Position + cf.LookVector * r + Vector3.new(0, sz.Y * 0.05, 0), cf.Position)
	end
end

local function setCard(info)
	if not info then card.Visible = false mounted = nil return end
	card.Visible = true
	cName.Text = (info.alpha and "ALPHA  " or "") .. info.name
	local sub = {}
	if O.ShowTribe then sub[#sub + 1] = info.tribe ~= "" and info.tribe or "no tribe" end
	sub[#sub + 1] = math.floor(info.dist) .. "m"
	cSub.Text = table.concat(sub, "  -  ")
	local r = math.clamp(info.hp / info.maxHp, 0, 1)
	hpFill.Size = UDim2.new(r, 0, 1, 0)
	hpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, r)
	hpText.Text = ("Health  %d / %d"):format(info.hp, info.maxHp)
	lHeld.Visible, lShield.Visible, lArmor.Visible, lAct.Visible = O.ShowHeld, O.ShowShield, O.ShowArmor, O.ShowAction
	lHeld.Text = "Holding   " .. (info.held or "nothing")
	lShield.Text = "Shield   " .. (info.shield or "none") .. (info.blocking and "  (blocking)" or "")
	lArmor.Text = "Armor   " .. (#info.armor > 0 and table.concat(info.armor, ", ") or "none visible")
	lAct.Text = info.act ~= "" and ("Action   " .. info.act) or "Action   idle"
	mountPortrait(info)
end

-- Nearby list ---------------------------------------------------------------------------------------------------------
local list = panelFrame(UDim2.fromOffset(250, 30), Vector2.new(0, 0), UDim2.new(0, 14, 0, 150))
local listTitle = label(list, 12, 10, 6, 230, PAL.AccentHi)
listTitle.Text = "NEARBY PLAYERS"
local rows = {}
for i = 1, 10 do
	local y = 26 + (i - 1) * 34
	local r = {
		name = label(list, 12, 10, y, 150),
		item = label(list, 11, 10, y + 15, 230, PAL.Dim),
		bg = Instance.new("Frame"),
	}
	r.bg.BackgroundColor3 = PAL.BarBg r.bg.BorderSizePixel = 0 r.bg.Position = UDim2.fromOffset(170, y + 3) r.bg.Size = UDim2.fromOffset(70, 8) r.bg.Parent = list
	r.fill = Instance.new("Frame") r.fill.BorderSizePixel = 0 r.fill.BackgroundColor3 = PAL.AccentHi r.fill.Size = UDim2.new(1, 0, 1, 0) r.fill.Parent = r.bg
	rows[i] = r
end

local function setList(infos)
	local n = math.min(#infos, O.ListCount, #rows)
	if n == 0 then list.Visible = false return end
	list.Visible = true
	list.Size = UDim2.fromOffset(250, 30 + n * 34)
	for i, r in ipairs(rows) do
		local v = i <= n
		r.name.Visible, r.item.Visible, r.bg.Visible = v, v, v
		if v then
			local info = infos[i]
			r.name.Text = ("%s  %dm"):format(info.name, info.dist)
			local bits = {}
			bits[#bits + 1] = info.held or "empty hands"
			if info.shield then bits[#bits + 1] = info.shield end
			if #info.armor > 0 then bits[#bits + 1] = #info.armor .. " armor" end
			if info.tribe ~= "" then bits[#bits + 1] = info.tribe end
			r.item.Text = table.concat(bits, "  |  ")
			local ratio = math.clamp(info.hp / info.maxHp, 0, 1)
			r.fill.Size = UDim2.new(ratio, 0, 1, 0)
			r.fill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(PAL.AccentHi, ratio)
		end
	end
end

-- Driver ----------------------------------------------------------------------------------------------------------------
local last = 0
table.insert(PP.conns, RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if now - last < 0.1 then return end
	last = now
	local cam = workspace.CurrentCamera
	if not cam or not LP.Character then card.Visible = false list.Visible = false return end
	local infos = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			local info = readPlayer(plr)
			if info and info.alive then infos[#infos + 1] = info end
		end
	end
	-- card target: PSA lock when it is a player, otherwise whoever is closest to the crosshair
	local pick
	if O.CardEnabled then
		local psa = GENV.PSA
		local t = psa and psa.state and psa.state.target
		if t and t.kind == "player" then
			for _, i in ipairs(infos) do if i.char == t.model then pick = i break end end
		end
		if not pick then
			local centre = cam.ViewportSize / 2
			local bestPx
			for _, i in ipairs(infos) do
				if i.dist <= O.CardMaxDist then
					local sp, on = cam:WorldToViewportPoint(i.root.Position)
					if on and sp.Z > 0 then
						local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
						if px < O.CardPickRadius and (not bestPx or px < bestPx) then bestPx, pick = px, i end
					end
				end
			end
		end
	end
	setCard(pick)
	if O.ListEnabled then
		local near = {}
		for _, i in ipairs(infos) do if i.dist <= O.ListMaxDist then near[#near + 1] = i end end
		table.sort(near, function(a, b) return a.dist < b.dist end)
		setList(near)
	else
		list.Visible = false
	end
end))

function PP:Set(k, v)
	if O[k] == nil then return false end
	O[k] = v
	return true
end

-- register HUD panels with the UI library (single-file build): drag anywhere + positions persist in configs.
-- __PE_UI is an upvalue in the bundle; plain nil when this file runs standalone.
if __PE_UI and __PE_UI.RegisterHudPanel then
	pcall(function() __PE_UI:RegisterHudPanel("player_card", card) end)
	pcall(function() __PE_UI:RegisterHudPanel("nearby_list", list) end)
end

function PP:Unload()
	if self.Unloaded then return end
	self.Unloaded = true
	for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	GENV.PE_ToolNameFor, GENV.PE_TeamNameFor = nil, nil
	GENV.PE_Players = nil
end

print("[PE_Players] loaded (other players only)")
return PP
end
__mod_PE_Players()


-- ================= MODULE: PE_Hub =================
local function __mod_PE_Hub()
--!nonstrict
-- PE_Hub (single-file native build): window + Rayfield-compatible shim over the EMBEDDED PrimalUI.
-- Differences from the standalone hub:
--   * no workspace file loading / runtime source patching — the library is embedded and pre-patched
--   * no HttpGet hook — the progression chunk calls the shim directly (see build.py)
--   * dividers become real titled section cards (columns auto-balance), so groups stay together
--   * PE_Players (gear card / nearby list) wired into a Players tab
--   * Menu Key keybind actually rebinds the window toggle key
-- Expects __PE_UI (the embedded library table) as an upvalue; only run inside PrimalEvolved.lua.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GENV = getgenv()
if GENV.PE_Hub and type(GENV.PE_Hub.Unload) == "function" then pcall(GENV.PE_Hub.Unload) end

local ui = __PE_UI
assert(type(ui) == "table", "[PE_Hub] embedded PrimalUI missing (__PE_UI); run the combined PrimalEvolved.lua")

local LP = Players.LocalPlayer
local Hub = { values = {}, controls = {}, tabs = {}, conns = {}, useNewCreatureEsp = true }
GENV.PE_Hub = Hub

local function say(...) print("[PE_Hub]", ...) end

-- 1. Window / tab registry ------------------------------------------------------------------------------------
local window

local MIRROR_CE = {
	["Creature Level"] = "ShowLevel", ["Creature Torpor"] = "ShowTorporBar", ["Creature Owner"] = "ShowOwner",
	["Creature State"] = "ShowState", ["Creature Distance"] = "ShowDistance", ["Creature Box"] = "ShowBox",
	["Creature Tracer"] = "ShowTracer", ["Creature Range"] = "MaxDistance", ["Min Creature Level"] = "MinLevel",
	["Alpha / Dodorex Always"] = "AlphaAlways",
}
local MIRROR_PE = { ["Bow Instant Charge"] = "BowInstantCharge" }

local function mirror(name, v)
	Hub.values[name] = v
	local ce = GENV.PE_Creature
	if ce and MIRROR_CE[name] then ce.Options[MIRROR_CE[name]] = v end
	local pe = GENV.PE_Features
	if pe and MIRROR_PE[name] then pe.Cfg[MIRROR_PE[name]] = v end
end

local function register(name, ctl)
	Hub.controls[name] = ctl
	if name == "Creatures" and Hub.useNewCreatureEsp then
		task.defer(function() pcall(ctl.set, false) end) -- the old creature drawing is replaced by PE_Creature
	end
end

local function safe(fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then warn("[PE_Hub] callback error: " .. tostring(err)) end
end

-- 2. Rayfield-style tab API -> PrimalUI ----------------------------------------------------------------------
-- Every Rayfield tab maps to one PrimalUI tab. CreateDivider starts a NEW titled section card,
-- placed in whichever column is shorter, so a group header never splits away from its controls.
local TabAPI = {}
TabAPI.__index = TabAPI

function TabAPI:_newSection(title)
	local side = (self.rows[1] <= self.rows[2]) and "left" or "right"
	local idx = (side == "left") and 1 or 2
	self.cur = self.pt:Section(title, side)
	self.curIdx = idx
	self.rows[idx] += 2 -- the card header itself costs vertical space
end

function TabAPI:_col()
	if not self.cur then self:_newSection("Main") end
	return self.cur
end
function TabAPI:_row() self.rows[self.curIdx] += 1 end

function TabAPI:CreateDivider(o)
	local text = tostring(o and (o.text or o.name) or "")
	if text ~= "" then self:_newSection(text) end
end

function TabAPI:CreateToggle(o)
	local name = o.name
	local el = self:_col():Toggle({
		title = name, default = o.value == true, notify = false,
		callback = function(v) mirror(name, v) safe(o.callback, v) end,
	})
	self:_row()
	mirror(name, o.value == true)
	register(name, { set = function(v) el:Set(v) end, get = function() return el:Get() end })
	return { Set = function(_, v) el:Set(v) end }
end

function TabAPI:CreateSlider(o)
	local name = o.name
	local lo, hi = o.range and o.range[1] or 0, o.range and o.range[2] or 100
	local inc = o.increment or 1
	local el = self:_col():Slider({
		title = name, min = lo, max = hi, default = o.value or lo, suffix = o.suffix or "", precise = inc < 1,
		callback = function(v)
			v = math.floor(v / inc + 0.5) * inc
			mirror(name, v)
			safe(o.callback, v)
		end,
	})
	self:_row()
	mirror(name, o.value or lo)
	register(name, { set = function(v) el:Set(v) end, get = function() return el.value end })
	return { Set = function(_, v) el:Set(v) end }
end

function TabAPI:CreateDropdown(o)
	local name = o.name
	local el
	if o.multi then
		el = self:_col():MultiDropdown({
			title = name, options = o.options or {}, default = type(o.value) == "table" and o.value or {},
			callback = function(sel) mirror(name, sel) safe(o.callback, sel) end,
		})
	else
		el = self:_col():Dropdown({
			title = name, options = o.options or {}, default = o.value,
			callback = function(v) mirror(name, v) safe(o.callback, v) end,
		})
	end
	self:_row()
	mirror(name, o.value)
	register(name, { set = function(v) if el.Set then el:Set(v) end end })
	return {
		Refresh = function(_, list) if el.RefreshOptions then pcall(el.RefreshOptions, el, list) end end,
		Set = function(_, v) if el.Set then el:Set(v) end end,
	}
end

function TabAPI:CreateButton(o)
	self:_col():Button({ title = o.name, callback = o.callback })
	self:_row()
	return {}
end

function TabAPI:CreateKeybind(o)
	local def = typeof(o.value) == "EnumItem" and o.value or Enum.KeyCode.Unknown
	self:_col():Keybind({ title = o.name, default = def, callback = function(...) safe(o.callback, ...) end })
	self:_row()
	return {}
end

function TabAPI:CreateText(o)
	self:_col():Label({ text = (o.name and (o.name .. ": ") or "") .. tostring(o.text or ""), height = 34 })
	self:_row()
	return {}
end

function TabAPI:CreateCustom(height)
	local f = self:_col():Custom(height)
	self:_row()
	return f
end

-- Tab consolidation: Rayfield tab name -> { top-level tab, sub-page }.
-- 6 top tabs instead of 9 overflowing ones; related suites share a tab as switchable sub-pages.
local GROUP = {
	["ESP & Radar"]     = { top = "ESP", sub = "ESP & Radar" },
	["Creatures"]       = { top = "ESP", sub = "Creatures" },
	["Players"]         = { top = "ESP", sub = "Players" },
	["Combat"]          = { top = "Combat", sub = "Combat" },
	["Player Exploits"] = { top = "Combat", sub = "Exploits" },
	["Extra Modules"]   = { top = "Combat", sub = "Exploits" }, -- user: extra modules live under player exploits
}

local topTabs = {} -- top name -> real library tab (never spawn duplicate tab buttons)

local function getTab(name)
	local t = Hub.tabs[name]
	if t then return t end
	local g = GROUP[name]
	local top = g and g.top or name
	local pt = topTabs[top]
	if not pt then
		pt = window:Tab(top)
		topTabs[top] = pt
	end
	local st = pt:SubTab(g and g.sub or "Main")
	t = setmetatable({ pt = st, rows = { 0, 0 }, cur = nil, curIdx = 1 }, TabAPI)
	Hub.tabs[name] = t
	return t
end

-- 3. Rayfield shim (native — the progression chunk receives this table directly) -----------------------------
local Shim = {}
local WinAPI = {}
WinAPI.__index = WinAPI
function WinAPI:CreateTab(o) return getTab(o.name) end
function WinAPI:Notify(o)
	if ui then pcall(ui.Notify, ui, { Title = o.title, Text = tostring(o.content or ""), Duration = 4 }) end
end
function WinAPI:Unload() end -- the hub owns the window; Hub.Unload() tears everything down

local progressionSeen = false
local buildWindow, attachModules
function Shim:CreateWindow()
	if progressionSeen then
		-- the progression script was re-run: start from a clean window so tabs are not duplicated
		buildWindow()
		attachModules()
	end
	progressionSeen = true
	return setmetatable({}, WinAPI)
end
GENV.__PE_RAYFIELD = Shim

-- 4. Module controls ------------------------------------------------------------------------------------------
local TAB_MAP = { Combat = "Combat", Movement = "Movement & QoL", Visuals = "ESP & Radar" }

local function attachFeatures()
	local PE = GENV.PE_Features
	if not PE then say("PE_Features not running; run it before the hub to get its controls") return end
	local seenGroup = {}
	for _, c in ipairs(PE.Controls) do
		if c.key ~= "BowInstantCharge" then
			local tab = getTab(TAB_MAP[c.tab] or c.tab)
			local gk = (TAB_MAP[c.tab] or c.tab) .. "/" .. c.group
			if not seenGroup[gk] then seenGroup[gk] = true tab:CreateDivider({ text = c.group }) end
			if c.kind == "toggle" then
				tab:CreateToggle({ name = c.label, value = PE.Cfg[c.key] == true, callback = function(v) PE:Set(c.key, v) end })
			elseif c.kind == "slider" then
				tab:CreateSlider({ name = c.label, range = { c.min, c.max }, increment = c.step or 1, value = PE.Cfg[c.key], callback = function(v) PE:Set(c.key, v) end })
			end
		end
	end
end

local function speciesNames()
	local out = {}
	pcall(function()
		for _, m in ipairs(ReplicatedStorage.BadWave.CreatureArt:GetChildren()) do out[#out + 1] = m.Name:lower() end
	end)
	table.sort(out)
	if #out == 0 then out = { "dodo" } end
	return out
end

local function attachCreatures()
	local CE = GENV.PE_Creature
	if not CE then say("PE_Creature not running; run it before the hub") return end
	CE.Filter = function(_, info)
		local only = Hub.values["Only Checked Species"]
		local sel = Hub.values["ESP Creature Species"]
		if only and type(sel) == "table" and #sel > 0 then
			for _, s in ipairs(sel) do if tostring(s):lower() == info.key then return true end end
			return false
		end
		return true
	end
	local o = CE.Options
	local tab = getTab("Creatures")
	tab:CreateDivider({ text = "Creature ESP" })
	tab:CreateToggle({ name = "New Creature ESP", value = o.Enabled, callback = function(v)
		o.Enabled = v
		Hub.useNewCreatureEsp = v
		local old = Hub.controls["Creatures"]
		if old then pcall(old.set, not v) end
	end })
	tab:CreateToggle({ name = "Show Wild", value = o.ShowWild, callback = function(v) o.ShowWild = v end })
	tab:CreateToggle({ name = "Show Tamed", value = o.ShowTamed, callback = function(v) o.ShowTamed = v end })
	tab:CreateToggle({ name = "Show Dead Creatures", value = o.ShowDead, callback = function(v) o.ShowDead = v end })
	tab:CreateDropdown({ name = "Box Style", options = { "Corner", "Bounds" }, value = o.BoxStyle, callback = function(v) o.BoxStyle = v end })
	tab:CreateToggle({ name = "Creature Name", value = o.ShowName, callback = function(v) o.ShowName = v end })
	tab:CreateToggle({ name = "Health Bar", value = o.ShowHealthBar, callback = function(v) o.ShowHealthBar = v end })
	tab:CreateToggle({ name = "Health Number", value = o.ShowHealthText, callback = function(v) o.ShowHealthText = v end })
	tab:CreateToggle({ name = "Head Dot", value = o.ShowHeadDot, callback = function(v) o.ShowHeadDot = v end })
	tab:CreateSlider({ name = "Max Drawn Creatures", range = { 10, 80 }, increment = 5, value = o.MaxEntries, callback = function(v) o.MaxEntries = v end })
	tab:CreateSlider({ name = "ESP Text Size", range = { 10, 20 }, increment = 1, value = o.TextSize, callback = function(v) o.TextSize = v end })

	tab:CreateDivider({ text = "Target Card" })
	tab:CreateToggle({ name = "Creature Card (game HUD style)", value = o.CardEnabled, callback = function(v)
		o.CardEnabled = v
		if not v and CE.Card then CE.Card:Hide() end
	end })
	tab:CreateSlider({ name = "Card Pick Radius", range = { 60, 500 }, increment = 10, value = o.CardFov, suffix = "px", callback = function(v) o.CardFov = v end })

	tab:CreateDivider({ text = "3D Preview" })
	local holder = tab:CreateCustom(236)
	local pv = CE.NewPreview(holder, UDim2.new(1, -28, 1, -6))
	pv.Root.Position = UDim2.fromOffset(14, 3)
	CE.PreviewObj = pv
	pv.playerOptions = function()
		local v = Hub.values
		return {
			ShowBox = v["Player Box"] ~= false, BoxStyle = "Corner", ShowName = v["Player Name"] ~= false,
			ShowDistance = v["Player Distance"] ~= false, ShowHealthBar = v["Player HP"] ~= false,
			ShowTracer = v["Player Tracer"] == true, ShowTool = v["Player Weapon"] == true, ShowHeadDot = false,
			Color = Color3.fromRGB(255, 95, 95),
		}
	end
	tab:CreateDropdown({ name = "Preview Target", options = { "Creature", "Player" }, value = "Creature", callback = function(v) pv:SetMode(v) end })
	tab:CreateDropdown({ name = "Preview Species", options = speciesNames(), value = "dodo", callback = function(v) pv:SetSpecies(v) end })
	tab:CreateButton({ name = "Refresh Preview Model", callback = function() pv:Refresh() end })
end

local function attachPlayers()
	local PP = GENV.PE_Players
	if not PP then say("PE_Players not running; skipping player widgets tab") return end
	local o = PP.Options
	local tab = getTab("Players")
	tab:CreateDivider({ text = "Gear Card" })
	tab:CreateToggle({ name = "Gear Card", value = o.CardEnabled, callback = function(v) o.CardEnabled = v end })
	tab:CreateSlider({ name = "Card Pick Radius", range = { 60, 500 }, increment = 10, value = o.CardPickRadius, suffix = "px", callback = function(v) o.CardPickRadius = v end })
	tab:CreateSlider({ name = "Card Max Distance", range = { 100, 1500 }, increment = 25, value = o.CardMaxDist, suffix = "m", callback = function(v) o.CardMaxDist = v end })
	tab:CreateDivider({ text = "Nearby List" })
	tab:CreateToggle({ name = "Nearby Player List", value = o.ListEnabled, callback = function(v) o.ListEnabled = v end })
	tab:CreateSlider({ name = "List Rows", range = { 1, 10 }, increment = 1, value = o.ListCount, callback = function(v) o.ListCount = v end })
	tab:CreateSlider({ name = "List Max Distance", range = { 100, 2000 }, increment = 50, value = o.ListMaxDist, suffix = "m", callback = function(v) o.ListMaxDist = v end })
	tab:CreateDivider({ text = "Card Contents" })
	tab:CreateToggle({ name = "Show Held Item", value = o.ShowHeld, callback = function(v) o.ShowHeld = v end })
	tab:CreateToggle({ name = "Show Shield", value = o.ShowShield, callback = function(v) o.ShowShield = v end })
	tab:CreateToggle({ name = "Show Armor", value = o.ShowArmor, callback = function(v) o.ShowArmor = v end })
	tab:CreateToggle({ name = "Show Action", value = o.ShowAction, callback = function(v) o.ShowAction = v end })
	tab:CreateToggle({ name = "Show Tribe", value = o.ShowTribe, callback = function(v) o.ShowTribe = v end })
end

local function attachSettings()
	local tab = getTab("Settings")
	tab:CreateDivider({ text = "Hub" })
	tab:CreateKeybind({ name = "Menu Key", value = Enum.KeyCode.RightShift, callback = function(key)
		if typeof(key) == "EnumItem" and window then pcall(function() window:SetToggleKey(key) end) end
	end })
	if ui and ui.ListThemes then
		local themes = ui:ListThemes()
		if type(themes) == "table" and #themes > 0 then
			tab:CreateDropdown({ name = "Theme", options = themes, value = themes[1], callback = function(v) pcall(ui.SetTheme, ui, v) end })
		end
	end
	if ui and ui.ListFonts then
		local fonts = ui:ListFonts()
		if type(fonts) == "table" and #fonts > 0 then
			tab:CreateDropdown({ name = "UI Font", options = fonts, value = fonts[1], callback = function(v) pcall(ui.SetFont, ui, v) end })
		end
	end
	tab:CreateDivider({ text = "HUD Overlays" })
	tab:CreateButton({ name = "Reset HUD Positions", callback = function()
		if ui then pcall(function() ui:ResetHudPositions() end) end
		say("HUD overlay positions reset to defaults")
	end })
	tab:CreateButton({ name = "Print Shot Report (bow / server check)", callback = function()
		local PE = GENV.PE_Features
		print("[PE] " .. (PE and PE.Report() or "PE_Features not running"))
	end })
	tab:CreateButton({ name = "Unload Hub + Modules", callback = function() Hub.Unload() end })
end

function attachModules()
	pcall(attachFeatures)
	pcall(attachCreatures)
	pcall(attachPlayers)
	task.delay(2.5, function() if not Hub.unloaded then pcall(attachSettings) end end)
end

function buildWindow()
	if ui then pcall(function() ui:Unload() end) end
	table.clear(Hub.tabs)
	table.clear(topTabs)
	table.clear(Hub.controls)
	table.clear(Hub.values)
	window = ui:Window({ title = "PRIMAL EVOLVED", toggleKey = Enum.KeyCode.RightShift })
	return true
end

-- 5. Creature card driver --------------------------------------------------------------------------------------
local lastCard = 0
table.insert(Hub.conns, RunService.RenderStepped:Connect(function()
	local CE = GENV.PE_Creature
	if not CE or not CE.Options.CardEnabled or not CE.Card then return end
	local now = os.clock()
	if now - lastCard < 0.1 then return end
	lastCard = now
	local pick
	local psa = GENV.PSA
	local t = psa and psa.state and psa.state.target
	if t and t.model and t.model.Parent and t.model:GetAttribute("Species") then pick = t.model end
	if not pick then
		local cam = workspace.CurrentCamera
		local f = workspace:FindFirstChild("BadWaveCreatures")
		if cam and f then
			local centre = cam.ViewportSize / 2
			local best
			for _, m in ipairs(f:GetChildren()) do
				local hb = m:IsA("Model") and m:FindFirstChild("Hitbox")
				if hb then
					local sp, on = cam:WorldToViewportPoint(hb.Position)
					if on and sp.Z > 0 and sp.Z < 400 then
						local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
						if px < CE.Options.CardFov and (not best or px < best) then best, pick = px, m end
					end
				end
			end
		end
	end
	if pick then CE.Card:Set(pick) else CE.Card:Hide() end
end))

-- Lifecycle -----------------------------------------------------------------------------------------------------
function Hub.Unload()
	if Hub.unloaded then return end
	Hub.unloaded = true
	for _, c in ipairs(Hub.conns) do pcall(function() c:Disconnect() end) end
	GENV.__PE_RAYFIELD = nil
	if ui then pcall(function() ui:Unload() end) end
	for _, k in ipairs({ "PE_Creature", "PE_Features", "PE_Players" }) do
		local m = GENV[k]
		if m and type(m.Unload) == "function" then pcall(m.Unload, m) end
	end
	local suite = GENV.BadWaveSuite
	if suite and type(suite.unload) == "function" then pcall(suite.unload) end
	local psa = GENV.PSA
	if psa and type(psa.unload) == "function" then pcall(psa.unload) end -- aim engine: scan loop, hotkeys, redirect
	GENV.PE_Hub = nil
end

if buildWindow() then
	attachModules()
	say("ready. Progression suite loads next in this file; its tabs appear in this window. Menu key: RightShift.")
end
return Hub
end
__mod_PE_Hub()


-- ================= MODULE: Progression =================
local function __mod_Progression()
-- PRIMAL EVOLVED // UNIFIED SUITE
-- aim engine: PSA v3 (ProjectileMath solver) | features: BadWave Suite
--!nonstrict
-- PSA v3: pSilent aim, Bad Wave framework (universe 10775092853).
-- Evidence from this session: with the camera fields synced, the server spawned arrows along our direction and one of
-- four shots registered "hit creature" (ProjectileSync). The misses were flight-path error, so v3 solves the arrow path
-- with the game's own ProjectileMath.position (gravity, drag, fall delay) instead of a straight line.
--   Fire    (bow)  : [1]slot [2]ammoIdx [3-5]origin [6-8]dir [9]draw [10]shotId [11]ts [12-14]camPos [15-17]camLook [18]dist
--   FireGun (gun)  : [1]slot [2-4]origin [5-7]dir [8]ads [9]shotId [10]ts [11-13]camPos [14-16]camLook [17]dist

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local GENV = getgenv()
if GENV.PSA and type(GENV.PSA.unload) == "function" then pcall(GENV.PSA.unload) end

do
	local bw = ReplicatedStorage:FindFirstChild("BadWave")
	local rem = bw and bw:FindFirstChild("Remotes")
	if not (rem and rem:FindFirstChild("Fire") and rem:FindFirstChild("FireGun")) then
		warn("[PSA] Fire/FireGun remotes not found; not loading")
		return
	end
end

local LP = Players.LocalPlayer

local CFG = {
	Enabled = true,
	Targets = "Both",           -- "Creatures" | "Players" | "Both"   (; cycles)
	HeadAim = true,             -- aim at the derived head point instead of hitbox centre
	HeadAimUp = 0.15,           -- extra height as a fraction of hitbox height
	AimTamed = false,           -- tames have Owner like "t:359"; wild creatures are "w"
	Priority = "Crosshair",     -- "Crosshair" | "Distance"
	AimHeight = "Center",       -- "Low" | "Center" | "Upper" (creature hitbox height fraction; ' cycles). Head not calibrated
	PlayerBone = "Head",        -- "Head" | "Torso"
	FOVPixels = 220,            -- base radius (, and . adjust)
	DistFov = true,             -- circle grows when the target is close, shrinks when far
	DistFovRef = 80, DistFovMin = 0.5, DistFovMax = 2.0,
	Sticky = true,              -- keep the current lock unless another target is clearly closer to the crosshair
	StickyPx = 60,
	MaxDistance = 500,
	MinDistance = 3,
	VisibleOnly = false,
	MaxRedirectDeg = 35,
	Lead = true,
	MaxTargetSpeed = 60,        -- studs/s; faster estimates are treated as noise
	LatencyScale = 1.0,         -- multiplies the measured Data Ping (round trip) added to the lead time
	LatencyExtraMs = 0,
	MaxFlightTime = 4,
	BowFullDraw = false,        -- send draw = 1 on every bow shot (/ toggles). Server acceptance UNVERIFIED
	SyncCam = true,             -- rewrite the packet camera look/dist so they agree with the new direction
	GunSpeed = nil,             -- studs/s for FireGun; nil = hitscan (only latency lead). UNKNOWN
	ShowFOV = true, ShowSnapline = true, ShowPredicted = true,
	CustomCrosshair = true,      -- drawn crosshair in the logo purple
	CrosshairFollowMouse = true, -- crosshair + FOV anchor track the cursor (centre when locked)
	CrosshairSize = 9,           -- line length, px
	CrosshairGap = 5,            -- gap from the aim point, px
	FlashSeconds = 0.4,
	Debug = true,
	-- Head calibration (shared with the feature layer so aim, snapline and ESP all land on one point)
	HeadAxisSign = 1,
	-- Backtrack: players only. The server re-winds hitboxes, so shoot the position it still believes.
	BacktrackPlayers = true,
	BacktrackMs = 120,
	-- Silent-aim ignore sets. Keys are state names; true = skip that state.
	IgnorePlayerStates = {},   -- Dead / Unconscious / Sleeping / Alive
	IgnoreCreatureStates = {}, -- Dead / Unconscious / Tamed / Wild
	-- Manipulation: how far the spawn point may be nudged from the player chasing line-of-sight.
	ManipMaxOffset = 10,
}

local STATE = { target = nil, redirected = 0, passed = 0, manip = 0, last = nil, flashUntil = 0, log = {}, conns = {}, drawings = {}, unloaded = false, preview = nil }

-- Streamed-out characters have no body parts, so a local invisible proxy part carries the pivot
-- point. CanQuery=false keeps it out of the visibility raycast; it never replicates.
local playerProxies = setmetatable({}, { __mode = "k" })
local function playerProxy(ch)
	local pr = playerProxies[ch]
	if pr and pr.Parent then return pr end
	local ok, part = pcall(function()
		local p = Instance.new("Part")
		p.Name = "PSA_Point"
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = true, false, false, false, true
		p.Transparency = 1
		p.Size = Vector3.new(0.4, 0.4, 0.4)
		p.Parent = workspace.CurrentCamera or workspace
		return p
	end)
	if ok and part then playerProxies[ch] = part return part end
	return nil
end

local M = {}
pcall(function()
	local Shared = ReplicatedStorage.BadWave.Shared
	M.AimMath = require(Shared.AimMath)
	M.RangedDefs = require(Shared.RangedDefs)
	M.PM = require(Shared.ProjectileMath)
	M.ItemDefs = require(Shared.ItemDefs)
	M.InventoryUI = require(ReplicatedStorage.BadWave.Client.InventoryUI)
end)

local function finite3(x, y, z)
	return type(x) == "number" and type(y) == "number" and type(z) == "number"
		and x == x and y == y and z == z and math.abs(x) < 1e7 and math.abs(y) < 1e7 and math.abs(z) < 1e7
end

local function draw(kind)
	if typeof(Drawing) ~= "table" or type(Drawing.new) ~= "function" then return nil end
	local ok, o = pcall(Drawing.new, kind)
	if ok and o then table.insert(STATE.drawings, o) return o end
	return nil
end

local fovCircle = draw("Circle")
if fovCircle then fovCircle.Thickness = 1 fovCircle.Filled = false fovCircle.Transparency = 0.6 fovCircle.Visible = false end
local targetDot = draw("Circle")
if targetDot then targetDot.Thickness = 2 targetDot.Filled = false targetDot.Radius = 8 targetDot.Visible = false end
local predDot = draw("Circle")
if predDot then predDot.Thickness = 2 predDot.Filled = true predDot.Radius = 4 predDot.Color = Color3.fromRGB(80, 200, 255) predDot.Visible = false end
local snapLine = draw("Line")
if snapLine then snapLine.Transparency = 1 snapLine.Visible = false end
local statusText = draw("Text")
if statusText then statusText.Size = 14 statusText.Center = true statusText.Outline = true statusText.Visible = false end

local YELLOW, RED, GREEN, WHITE = Color3.fromRGB(255, 200, 60), Color3.fromRGB(255, 90, 90), Color3.fromRGB(80, 255, 120), Color3.fromRGB(255, 255, 255)
local PURPLE = Color3.fromRGB(168, 85, 247) -- logo purple: crosshair + FOV ring
local PURPLE_DARK = Color3.fromRGB(26, 10, 40) -- crosshair underlay for contrast

-- Aim anchor: follows the mouse cursor (PlayerMouse is viewport-space, so it stays
-- aligned with the ESP / snapline / FOV drawing space). With a locked cursor
-- (shift-lock / first person) the mouse IS the screen centre, so nothing changes there.
local playerMouse = LP:GetMouse()
local function aimPoint(vp)
	if CFG.CrosshairFollowMouse then
		return Vector2.new(playerMouse.X, playerMouse.Y)
	end
	return Vector2.new(vp.X / 2, vp.Y / 2)
end

-- Custom crosshair (logo purple, dark underlay so it reads on bright terrain)
local xhUnder, xhCore = {}, {}
for i = 1, 4 do
	local u = draw("Line")
	if u then u.Thickness = 4 u.Color = PURPLE_DARK u.Visible = false end
	xhUnder[i] = u
	local c = draw("Line")
	if c then c.Thickness = 2 c.Color = PURPLE c.Visible = false end
	xhCore[i] = c
end
local xhDotU = draw("Circle")
if xhDotU then xhDotU.Filled = true xhDotU.Radius = 3 xhDotU.Color = PURPLE_DARK xhDotU.Visible = false end
local xhDot = draw("Circle")
if xhDot then xhDot.Filled = true xhDot.Radius = 1.5 xhDot.Color = PURPLE xhDot.Visible = false end
local xhRing = draw("Circle")
if xhRing then xhRing.Filled = false xhRing.Thickness = 1 xhRing.Radius = 13 xhRing.Color = PURPLE xhRing.Transparency = 0.75 xhRing.Visible = false end

-- Target tracking ---------------------------------------------------------------------------------------------
local creatureCache, creatureCacheAt = {}, 0
local velocity = setmetatable({}, { __mode = "k" })

local function isWild(m)
	local o = m:GetAttribute("Owner")
	return o == nil or o == "w" or o == ""
end

local function trackVelocity(model, pos, now)
	local rec = velocity[model]
	if not rec then velocity[model] = { pos = pos, t = now, v = Vector3.zero } return end
	local dt = now - rec.t
	if dt >= 0.05 and dt < 0.6 then
		local v = (pos - rec.pos) / dt
		if v.Magnitude > CFG.MaxTargetSpeed then v = rec.v end
		rec.v = rec.v:Lerp(v, 0.5)
		rec.pos, rec.t = pos, now
	elseif dt >= 0.6 then
		rec.pos, rec.t, rec.v = pos, now, Vector3.zero
	end
end

-- Position history for player backtrack. The server rewinds hitboxes to compensate for latency; if
-- we shoot the client's current head while the server tests the shot against a ~120ms-old hitbox, a
-- strafing player is missed by a body width. Keeping a short ring and aiming at now - BacktrackMs
-- puts the shot back where the server's hitbox actually is.
local history = setmetatable({}, { __mode = "k" })
local function recordHistory(model, pos, now)
	local h = history[model]
	if not h then
		h = {}
		history[model] = h
	end
	h[#h + 1] = { t = now, p = pos }
	while #h > 2 and now - h[1].t > 0.6 do
		table.remove(h, 1)
	end
end
local function historyAt(model, now)
	local h = history[model]
	if not h or #h == 0 then return nil end
	local want = now - (CFG.BacktrackMs or 120) / 1000
	for i = #h, 1, -1 do
		if h[i].t <= want then return h[i].p end
	end
	return h[1].p
end

-- Creature "head": horizontal long axis only, pushed to the forward end and biased up. The old
-- version let a tall box put the head straight above the model, which is why side shots drifted.
local function creatureHead(part)
	local size = part.Size
	local cf = part.CFrame
	local horiz = if size.X > size.Z then cf.RightVector else cf.LookVector
	local half = math.max(size.X, size.Z) * 0.5
	local sign = CFG.HeadAxisSign or 1
	local base = part.Position + horiz * (half * 0.92 * sign)
	return base + cf.UpVector * (size.Y * math.max(CFG.HeadAimUp or 0.15, 0.2) + 0.1)
end

local function aimPosition(tgt)
	if tgt.btPos then return tgt.btPos end
	local part = tgt.part
	if tgt.kind == "player" then
		local head = part.Parent and part.Parent:FindFirstChild("Head")
		if head and head:IsA("BasePart") then return head.Position end
		return part.Position
	end
	if tgt.kind == "creature" then
		local model = tgt.model
		local head = model and model:FindFirstChild("Head")
		if head and head:IsA("BasePart") then return head.Position end
		if CFG.HeadAim then return creatureHead(part) end
		local f = CFG.AimHeight == "Upper" and 0.25 or CFG.AimHeight == "Low" and -0.25 or 0
		if f ~= 0 then return part.Position + Vector3.new(0, part.Size.Y * f, 0) end
	end
	return part.Position
end

-- State predicates for the silent-aim ignore dropdowns -------------------------------------------
local function playerStateName(plr, ch, hum)
	if plr:GetAttribute("Dead") == true or (ch and ch:GetAttribute("Dead") == true) then return "Dead" end
	if hum and hum.Health <= 0 then return "Dead" end
	if (ch and ch:GetAttribute("State") == "Unconscious") or (hum and hum:GetState() == Enum.HumanoidStateType.PlatformStanding) then
		return "Unconscious"
	end
	if plr:GetAttribute("Sleeping") == true or plr:GetAttribute("Sleeper") == true then return "Sleeping" end
	return "Alive"
end
local function creatureStateName(cr)
	local st = cr:GetAttribute("State")
	if st == "Dead" then return "Dead" end
	if st == "Unconscious" then return "Unconscious" end
	local o = cr:GetAttribute("Owner")
	if o == nil or o == "w" or o == "" then return "Wild" end
	return "Tamed"
end
local function playerIgnored(plr, ch, hum)
	local s = CFG.IgnorePlayerStates
	return type(s) == "table" and s[playerStateName(plr, ch, hum)] == true
end
local function creatureIgnored(cr)
	local s = CFG.IgnoreCreatureStates
	return type(s) == "table" and s[creatureStateName(cr)] == true
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
local function visible(camPos, point, model)
	local filter = { model }
	if LP.Character then table.insert(filter, LP.Character) end
	rayParams.FilterDescendantsInstances = filter
	return workspace:Raycast(camPos, point - camPos, rayParams) == nil
end

local function latencySeconds()
	local ms = 80
	pcall(function() ms = Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	return (ms * CFG.LatencyScale + CFG.LatencyExtraMs) / 1000
end

-- Aim solver --------------------------------------------------------------------------------------------------
local function heldRanged(slot)
	if not (M.InventoryUI and M.ItemDefs) then return nil end
	local ok, r = pcall(function()
		local snap = M.InventoryUI.snapshot()
		if not snap or not snap.c then return nil end
		local want = slot or snap.active
		for _, entry in snap.c.hotbar do
			if entry.s == want then
				local d = M.ItemDefs.get(entry.i)
				return d and d.ranged or nil
			end
		end
		return nil
	end)
	return ok and r or nil
end

-- Finds the launch direction whose simulated path (the game's own ProjectileMath.position) meets the moving target.
local function solveArrow(origin, tpos, tvel, speed, r, lat)
	local PM, RD = M.PM, M.RangedDefs
	local g, drag, fall = RD.gravityFor(r), RD.drag(), RD.fallDelayFor(r)
	local zero = Vector3.zero
	local function parts(T)
		local b = PM.position(origin, zero, g, drag, T, fall)
		local a = (PM.position(origin, Vector3.xAxis, g, drag, T, fall) - b).X
		return a, b
	end
	local function at(T) return tpos + tvel * (T + lat) end
	local function f(T)
		local a, b = parts(T)
		return (at(T) - b).Magnitude - a * speed
	end
	local step = 0.03
	local prevT, prevF = step, f(step)
	local T = nil
	local t = step * 2
	while t <= CFG.MaxFlightTime do
		local cur = f(t)
		if prevF > 0 and cur <= 0 then
			local lo, hi = prevT, t
			for _ = 1, 24 do
				local mid = (lo + hi) / 2
				if f(mid) > 0 then lo = mid else hi = mid end
			end
			T = (lo + hi) / 2
			break
		end
		prevT, prevF = t, cur
		t += step
	end
	if not T then return nil end
	local a, b = parts(T)
	local need = (at(T) - b) / (a * speed)
	if need.Magnitude < 0.5 then return nil end
	return need.Unit, at(T), T
end

-- returns dir, point, flightTime, speed, reason
local function computeAim(origin, tgt, r, drawArg, isBow)
	local pos = aimPosition(tgt)
	local rec = velocity[tgt.model]
	local vel = (CFG.Lead and rec) and rec.v or Vector3.zero
	local lat = CFG.Lead and latencySeconds() or 0
	-- If the player point is already rewound, the remaining lead is flight time only: subtracting
	-- the backtrack window avoids aiming a full latency in front of a point that is already behind.
	if tgt.btPos then
		lat = math.max(lat - (CFG.BacktrackMs or 120) / 1000, 0)
	end
	if isBow and r and M.PM and M.RangedDefs then
		local dArg = CFG.BowFullDraw and 1 or drawArg
		if type(dArg) ~= "number" then dArg = 1 end
		local speed = M.PM.launchSpeed(dArg, r.speedMin, r.speedMax)
		local ok, dir, point, T = pcall(solveArrow, origin, pos, vel, speed, r, lat)
		if not ok then return nil, nil, nil, speed, "solver error: " .. tostring(dir) end
		if not dir then return nil, nil, nil, speed, "out of range" end
		return dir, point, T, speed, nil
	end
	local speed = CFG.GunSpeed
	if speed and speed > 1 then
		local t = (pos - origin).Magnitude / speed
		for _ = 1, 2 do t = ((pos + vel * (t + lat)) - origin).Magnitude / speed end
		local point = pos + vel * (t + lat)
		return (point - origin).Unit, point, t, speed, nil
	end
	local point = pos + vel * lat
	local d = point - origin
	if d.Magnitude < 0.5 then return nil, nil, nil, nil, "too close" end
	return d.Unit, point, 0, nil, nil
end

-- Scan ----------------------------------------------------------------------------------------------------------
local function setVisible(on)
	for _, d in ipairs({ fovCircle, targetDot, predDot, snapLine, statusText }) do if d then d.Visible = on end end
end

-- Nearest point to the player, along the aim line, from which the target is actually visible.
-- The old code teleported the origin onto the target, which the server rejects (origin far from the
-- player), so the shot never damaged anything and never consumed ammo. This keeps the origin near
-- the player and only nudges it sideways/up until a wall stops blocking: server-legal, and it routes
-- the projectile around cover instead of through it.
local manipParams = RaycastParams.new()
manipParams.FilterType = Enum.RaycastFilterType.Exclude
manipParams.IgnoreWater = true
local function findSpawnLOS(from, aimPt, tgt)
	local base = aimPt - from
	if base.Magnitude < 0.01 then return nil end
	local fwd = base.Unit
	local right = fwd:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then right = Vector3.xAxis else right = right.Unit end
	local upv = right:Cross(fwd).Unit
	local filt = {}
	if tgt and tgt.model then filt[#filt + 1] = tgt.model end
	if LP.Character then filt[#filt + 1] = LP.Character end
	manipParams.FilterDescendantsInstances = filt
	local maxOff = math.clamp(CFG.ManipMaxOffset or 10, 1, 40)
	local best, bestScore
	for f = 1, maxOff do
		for _, lat in ipairs({ 0, 1, -1, 2, -2 }) do
			for _, vert in ipairs({ 0.5, 1.5, -0.5 }) do
				local cand = from + fwd * f + right * lat + upv * vert
				if not workspace:Raycast(from, cand - from, manipParams) then
					if not workspace:Raycast(cand, aimPt - cand, manipParams) then
						local score = f + math.abs(lat) * 0.6 + math.abs(vert) * 0.3
						if not bestScore or score < bestScore then bestScore = score best = cand end
					end
				end
			end
		end
		if best then break end
	end
	return best
end

local function scan()
	local cam = workspace.CurrentCamera
	if not cam or not LP.Character then STATE.target = nil setVisible(false) return end
	local now = os.clock()
	local minScanGap = if getgenv().PSA_PERF then 0.1 else 1 / 45 -- ~45 scans/s cap; redirects read the cached target
	if now - (STATE.lastScan or 0) < minScanGap then
		return
	end
	STATE.lastScan = now
	local vp = cam.ViewportSize
	local centre = aimPoint(vp) -- crosshair anchor: mouse cursor (or screen centre when locked)
	local camPos = cam.CFrame.Position
	local prev = STATE.target and STATE.target.model
	local best, bestScore, prevEntry = nil, math.huge, nil

	local function consider(model, part, kind)
		trackVelocity(model, part.Position, now)
		local tmp = { model = model, part = part, kind = kind }
		local pos = aimPosition(tmp)
		recordHistory(model, pos, now)
		local dist = (pos - camPos).Magnitude
		if dist > CFG.MaxDistance or dist < CFG.MinDistance then return end
		local sp, onScreen = cam:WorldToViewportPoint(pos)
		if not onScreen or sp.Z <= 0 then return end
		local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
		local allowed = CFG.FOVPixels
		if CFG.DistFov then allowed = allowed * math.clamp(CFG.DistFovRef / math.max(dist, 1), CFG.DistFovMin, CFG.DistFovMax) end
		if model == prev and CFG.Sticky then allowed = allowed * 1.25 end
		if px > allowed then return end
		if CFG.VisibleOnly and not visible(camPos, pos, model) then return end
		local entry = { model = model, part = part, kind = kind, t = now, screen = Vector2.new(sp.X, sp.Y), dist = dist, px = px }
		if kind == "player" and CFG.BacktrackPlayers then
			entry.btPos = historyAt(model, now) or pos
		end
		if model == prev then prevEntry = entry end
		local score = CFG.Priority == "Distance" and dist or px
		if score < bestScore then bestScore, best = score, entry end
	end

	if CFG.Targets == "Creatures" or CFG.Targets == "Both" then
		if now - creatureCacheAt > 0.5 then
			creatureCacheAt = now
			local f = workspace:FindFirstChild("BadWaveCreatures")
			creatureCache = f and f:GetChildren() or {}
		end
		for _, m in ipairs(creatureCache) do
			if m.Parent and m:IsA("Model") and m:GetAttribute("State") ~= "Dead" and not creatureIgnored(m) and (CFG.AimTamed or isWild(m)) then
				local p = m:FindFirstChild("Hitbox")
				if p and p:IsA("BasePart") then consider(m, p, "creature") end
			end
		end
	end
	if CFG.Targets == "Players" or CFG.Targets == "Both" then
		for _, plr in ipairs(Players:GetPlayers()) do
			local ch = plr ~= LP and plr.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and not playerIgnored(plr, ch, hum) then
				local p = (CFG.PlayerBone == "Torso" and ch:FindFirstChild("HumanoidRootPart")) or ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart")
				if p and p:IsA("BasePart") then
					consider(ch, p, "player")
				else
					-- characters outside the streamed radius carry no body parts; aim at the
					-- replicated model pivot through a local proxy part instead
					local proxy = playerProxy(ch)
					local ok, pivot = pcall(function() return ch:GetPivot().Position end)
					if proxy and ok and pivot then
						proxy.CFrame = CFrame.new(pivot + Vector3.new(0, 1.7, 0))
						consider(ch, proxy, "player")
					end
				end
			end
		end
	end

	if CFG.Sticky and prevEntry and best and best.model ~= prevEntry.model then
		local diff = (CFG.Priority == "Distance") and (prevEntry.dist - best.dist) or (prevEntry.px - best.px)
		local need = (CFG.Priority == "Distance") and 15 or CFG.StickyPx
		if diff < need then best = prevEntry end
	end
	STATE.target = best

	-- predicted impact marker for the locked target (uses the held bow when there is one)
	STATE.preview = nil
	if best and CFG.ShowPredicted then
		local r = heldRanged(nil)
		local dir, point, T = computeAim(camPos, best, r, 1, r ~= nil and M.PM ~= nil)
		if point then
			local psp, pon = cam:WorldToViewportPoint(point)
			if pon and psp.Z > 0 then STATE.preview = { screen = Vector2.new(psp.X, psp.Y), T = T, lead = (point - aimPosition(best)).Magnitude } end
		end
	end

	local on = CFG.Enabled
	local flashing = now < STATE.flashUntil
	if fovCircle then
		fovCircle.Visible = on and CFG.ShowFOV
		fovCircle.Position = centre
		fovCircle.Radius = CFG.FOVPixels
		fovCircle.Color = PURPLE
	end
	if targetDot then
		targetDot.Visible = on and best ~= nil
		if best then targetDot.Position = best.screen targetDot.Color = flashing and GREEN or RED end
	end
	if snapLine then
		snapLine.Visible = on and CFG.ShowSnapline and best ~= nil
		if best then
			-- Green = clear line to the target, yellow = blocked but manipulation can route around it,
			-- red = blocked with no manipulation. Visibility is tested to the actual part, not the
			-- backtracked point, so the colour reflects the current frame.
			-- LOS colour is cached for 0.15s: findSpawnLOS runs up to ~150 raycasts and was being called every frame.
			local sc = STATE.snapCache
			if not sc or sc.model ~= best.model or now - sc.t > 0.15 then
				local c2 = RED
				if visible(camPos, best.part.Position, best.model) then c2 = GREEN
				elseif CFG.Manip and findSpawnLOS and findSpawnLOS(camPos, aimPosition(best), best) then c2 = YELLOW end
				sc = { model = best.model, t = now, col = c2 }
				STATE.snapCache = sc
			end
			local col = flashing and GREEN or sc.col
			snapLine.From, snapLine.To = centre, best.screen
			snapLine.Color = col
			snapLine.Thickness = flashing and 3.5 or 1.5
		end
	end
	if predDot then
		predDot.Visible = on and STATE.preview ~= nil
		if STATE.preview then predDot.Position = STATE.preview.screen end
	end
	if statusText then
		statusText.Visible = on and (best ~= nil or flashing)
		statusText.Position = Vector2.new(centre.X, centre.Y + CFG.FOVPixels + 12)
		statusText.Color = flashing and GREEN or WHITE
		if flashing and STATE.last then
			statusText.Text = ("REDIRECTED %s  %dm  lead %.1f studs  %.2fs flight"):format(STATE.last.target, STATE.last.dist, STATE.last.lead, STATE.last.T or 0)
		elseif best then
			local p = STATE.preview
			statusText.Text = ("LOCK %s  %dm%s"):format(best.model.Name, best.dist, p and ("  lead %.1f  %.2fs"):format(p.lead, p.T or 0) or "")
		end
	end
end

-- Redirect ----------------------------------------------------------------------------------------------------
local function fmt(t)
	local o = {}
	for i = 1, t.n do local v = t[i] o[i] = type(v) == "number" and string.format("%.3f", v) or tostring(v) end
	return table.concat(o, ",")
end

local function redirect(remote, ...)
	local name = remote.Name
	local isBow = name == "Fire"
	local isGun = name == "FireGun"
	local isThrow = name == "Throw"
	if not (isBow or isGun or isThrow) then return nil end
	local parent = remote.Parent
	if not parent or parent.Name ~= "Remotes" or not parent.Parent or parent.Parent.Name ~= "BadWave" then return nil end
	if not CFG.Enabled or STATE.unloaded then return nil end
	if isThrow and not CFG.BolaAim then return nil end
	local tgt = STATE.target
	if not tgt or not tgt.part.Parent or os.clock() - tgt.t > 0.25 then
		STATE.passed += 1
		if CFG.Debug then print("[PSA] shot passed: no target in FOV") end
		return nil
	end

	local before = table.pack(...)
	local a = table.pack(...)
	-- Wire layouts, read off the server validators in Shared.Net:
	--   Fire     slot, ammo, origin3, dir3, draw,   shotId, ts, cam3, look3, dist
	--   FireGun  slot,       origin3, dir3, ads,    shotId, ts, cam3, look3, dist
	--   Throw    slot, ammo, origin3, dir3,         shotId, ts, cam3, look3, dist, power
	-- Fire and Throw share the origin/dir offset (an ammo byte sits at 2); only FireGun drops it.
	local hasAmmo = isBow or isThrow
	local oi = hasAmmo and 3 or 2
	local di = hasAmmo and 6 or 5
	local ci = isBow and 12 or 11
	local drawi = isBow and 9 or nil
	local adsi = isGun and 8 or nil
	if not finite3(a[oi], a[oi + 1], a[oi + 2]) or not finite3(a[di], a[di + 1], a[di + 2]) then return nil end
	local origin = Vector3.new(a[oi], a[oi + 1], a[oi + 2])
	local orig = Vector3.new(a[di], a[di + 1], a[di + 2])

	local r = isBow and heldRanged(a[1]) or nil
	local dir, point, T, speed, why = computeAim(origin, tgt, r, isBow and (a[drawi] or 1) or 1, isBow)
	if not dir then
		STATE.passed += 1
		if CFG.Debug then print("[PSA] shot passed: " .. tostring(why)) end
		return nil
	end

	local deg = -1
	if orig.Magnitude > 0.5 then
		deg = math.deg(math.acos(math.clamp(orig.Unit:Dot(dir), -1, 1)))
		if deg > CFG.MaxRedirectDeg then
			STATE.passed += 1
			if CFG.Debug then print(("[PSA] shot passed: %.1f deg > MaxRedirectDeg"):format(deg)) end
			return nil
		end
	end

	a[di], a[di + 1], a[di + 2] = dir.X, dir.Y, dir.Z
	if drawi and CFG.BowFullDraw then a[drawi] = 1 end
	if adsi then a[adsi] = true end

	-- Projectile manipulation: spawn on the target instead of at the muzzle. The direction is
	-- untouched and stays unit length, so the packet still passes the server's |dir| test; only
	-- the origin moves, and camPos/camLook/dist are rewritten below to agree with it.
	-- NOTE: this runs before the PSA_CFG alias exists in file order, so it must read the engine CFG.
	local manipOn = CFG.Manip
		and ((isBow and CFG.ManipBow) or (isGun and CFG.ManipFireGun) or (isThrow and CFG.ManipThrow))
	if manipOn then
		local aimPt = aimPosition(tgt)
		local spawn = findSpawnLOS(origin, aimPt, tgt)
		if spawn then
			-- Re-solve from the new origin so direction, lead and flight time all agree with where
			-- the projectile now starts, then write the spawn into the packet.
			local d2, p2, T2, sp2 = computeAim(spawn, tgt, r, isBow and (a[drawi] or 1) or 1, isBow)
			if d2 then
				dir, point, T, speed = d2, p2, T2, sp2
				a[di], a[di + 1], a[di + 2] = dir.X, dir.Y, dir.Z
				a[oi], a[oi + 1], a[oi + 2] = spawn.X, spawn.Y, spawn.Z
				STATE.manip += 1
			end
		end
	end

	if CFG.SyncCam and finite3(a[ci], a[ci + 1], a[ci + 2]) then
		local camPos = Vector3.new(a[ci], a[ci + 1], a[ci + 2])
		local hit = point
		local look = hit - camPos
		if look.Magnitude > 0.5 then
			look = look.Unit
			a[ci + 3], a[ci + 4], a[ci + 5] = look.X, look.Y, look.Z
			a[ci + 6] = math.clamp((hit - camPos):Dot(look), 0, 10000)
		end
	end

	local lead = (point - aimPosition(tgt)).Magnitude
	STATE.last = { remote = name, deg = deg, kind = tgt.kind, target = tgt.model.Name, speed = speed, T = T, lead = lead, dist = (aimPosition(tgt) - origin).Magnitude, manip = manipOn }
	STATE.flashUntil = os.clock() + CFG.FlashSeconds
	STATE.redirected += 1
	if GENV.__PSA_AFTER then pcall(GENV.__PSA_AFTER, name, origin, point, tgt) end
	table.insert(STATE.log, { remote = name, before = fmt(before), after = fmt(a) })
	if #STATE.log > 20 then table.remove(STATE.log, 1) end
	if CFG.Debug then
		print(("[PSA] %s -> %s %dm | turn %.1f deg | lead %.1f studs | flight %.2fs | speed %s%s"):format(
			name, tgt.model.Name, STATE.last.dist, deg, lead, T or 0, tostring(speed), manipOn and " | spawn@head" or ""))
	end
	return a
end

GENV.__PSA_REDIRECT = redirect
if not GENV.__PSA_HOOKED then
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local fn = GENV.__PSA_REDIRECT
		if fn and method == "FireServer" and not checkcaller() then
			local ok, packed = pcall(fn, self, ...)
			setnamecallmethod(method)
			if ok and packed then return old(self, table.unpack(packed, 1, packed.n)) end
		end
		setnamecallmethod(method)
		return old(self, ...)
	end))
	GENV.__PSA_HOOK_OLD = old GENV.__PSA_HOOKED = true
end

-- Lifecycle / hotkeys -------------------------------------------------------------------------------------------
local function unload()
	STATE.unloaded = true
	if GENV.__PSA_REDIRECT == redirect then GENV.__PSA_REDIRECT = nil end
	for _, c in ipairs(STATE.conns) do pcall(function() c:Disconnect() end) end
	for _, d in ipairs(STATE.drawings) do pcall(function() d:Remove() end) end
	table.clear(STATE.conns) table.clear(STATE.drawings)
	for ch, pr in pairs(playerProxies) do pcall(function() pr:Destroy() end) playerProxies[ch] = nil end
	if GENV.__PSA_HOOK_OLD and type(hookmetamethod) == "function" then pcall(function() hookmetamethod(game, "__namecall", GENV.__PSA_HOOK_OLD) end) GENV.__PSA_HOOK_OLD = nil GENV.__PSA_HOOKED = nil end
	GENV.PSA = nil
end

local function cycle(key, list)
	local i = table.find(list, CFG[key]) or 0
	CFG[key] = list[(i % #list) + 1]
	print("[PSA] " .. key .. " = " .. tostring(CFG[key]))
end

table.insert(STATE.conns, RunService.RenderStepped:Connect(function()
	if STATE.unloaded then return end
	local ok, err = xpcall(scan, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
	if not ok then
		STATE.target = nil
		if CFG.Debug then warn("[PSA] scan: " .. tostring(err)) end
	end
end))

-- Custom crosshair: every render frame (cheap — fixed pool of drawings), always
-- anchored at the aim point so it doubles as a "this is where shots go" indicator.
table.insert(STATE.conns, RunService.RenderStepped:Connect(function()
	if STATE.unloaded then return end
	local on = CFG.CustomCrosshair
	local cam = workspace.CurrentCamera
	if not cam then on = false end
	local p = cam and aimPoint(cam.ViewportSize) or Vector2.new()
	local gap, len = CFG.CrosshairGap, CFG.CrosshairSize
	for i = 1, 4 do
		local u, c = xhUnder[i], xhCore[i]
		if u and c then
			local a, b
			if i == 1 then a, b = Vector2.new(p.X, p.Y - gap), Vector2.new(p.X, p.Y - gap - len)
			elseif i == 2 then a, b = Vector2.new(p.X, p.Y + gap), Vector2.new(p.X, p.Y + gap + len)
			elseif i == 3 then a, b = Vector2.new(p.X - gap, p.Y), Vector2.new(p.X - gap - len, p.Y)
			else a, b = Vector2.new(p.X + gap, p.Y), Vector2.new(p.X + gap + len, p.Y) end
			u.From, u.To, u.Visible = a, b, on
			c.From, c.To, c.Visible = a, b, on
		end
	end
	if xhDotU then xhDotU.Position = p xhDotU.Visible = on end
	if xhDot then xhDot.Position = p xhDot.Visible = on end
	if xhRing then xhRing.Position = p xhRing.Visible = on end
end))

table.insert(STATE.conns, UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.K then
		CFG.Enabled = not CFG.Enabled
		if not CFG.Enabled then STATE.target = nil setVisible(false) end
		print("[PSA] " .. (CFG.Enabled and "on" or "off"))
	elseif k == Enum.KeyCode.Delete then
		unload()
		print("[PSA] unloaded (hook stays as passthrough until rejoin)")
	elseif k == Enum.KeyCode.Comma then
		CFG.FOVPixels = math.max(40, CFG.FOVPixels - 20) print("[PSA] FOVPixels = " .. CFG.FOVPixels)
	elseif k == Enum.KeyCode.Period then
		CFG.FOVPixels = math.min(900, CFG.FOVPixels + 20) print("[PSA] FOVPixels = " .. CFG.FOVPixels)
	elseif k == Enum.KeyCode.Semicolon then
		cycle("Targets", { "Creatures", "Players", "Both" })
	elseif k == Enum.KeyCode.Quote then
		cycle("AimHeight", { "Low", "Center", "Upper" })
	elseif k == Enum.KeyCode.Slash then
		CFG.BowFullDraw = not CFG.BowFullDraw print("[PSA] BowFullDraw = " .. tostring(CFG.BowFullDraw))
	end
end))

GENV.PSA = { cfg = CFG, state = STATE, unload = unload }
print("[PSA] v3 loaded. K on/off, Delete unload, , . FOV, ; targets, ' aim height, / bow full draw. Targets=" .. CFG.Targets)


-- ================= FEATURE LAYER =================

--!strict
-- Bad Wave Complete Suite (Rayfield Gen2 + Drawing ESP + Silent Aim + Farm + Movement + Raid)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")

local LP = Players.LocalPlayer
local function remote(name: string): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("BadWave")
	local rem = folder and folder:FindFirstChild("Remotes")
	local r = rem and rem:FindFirstChild(name)
	return r and (r :: RemoteEvent) or nil
end
local RemoteHarvest = remote("Harvest")
local RemoteStrike = remote("Strike")
local RemotePickUpAll = remote("PickUpAllNearby")
local RemoteEggAction = remote("EggAction")
local RemoteSetSprint = remote("SetSprint")
local RemoteDrink = remote("Drink")
local RemoteDetonate = remote("Detonate")
local RemoteFireGun = remote("FireGun")
local RemoteFire = remote("Fire")
local RemoteTameAction = remote("TameAction")
local RemotePickUpItem = remote("PickUpItem")
local RemoteTransferAll = remote("TransferAll")
local RemoteRepairItem = remote("RepairItem")
local RemoteMoveItem = remote("MoveItem")
local RemoteContainerAction = remote("ContainerAction")
local Bus = ReplicatedStorage:FindFirstChild("Remotes")
Bus = Bus and Bus:FindFirstChild("RemoteEvent") or nil

local LR_STATE: any = rawget(getfenv(0) :: { [string]: any }, "STATE")

type EspSlot = {
	text: any,
	box: any,
	tracer: any,
}

type CachedEntity = {
	pos: Vector3,
	inst: Instance,
	label: string,
	color: Color3,
	dist: number,
	isBoxed: boolean,
	kind: string,
	wantBox: boolean,
	wantTracer: boolean,
}

type StructEntry = {
	pos: Vector3,
	label: string,
	color: Color3,
	dist: number,
}

type AimTarget = {
	model: Model,
	part: BasePart,
	point: Vector3?,
	vel: Vector3?,
	label: string,
	screen: Vector2,
}

local PICK_TYPES: { [string]: boolean } = {
	Bush = true,
	SmallStone = true,
	PearlBed = true,
	RareFlower = true,
	RareMushroom = true,
	FiberPlant = true,
	SapBurl = true,
	BeeHive = true,
	BlackPearlClam = true,
	CactusSmall = true,
	SilkFlower = true,
}

local ORIG_LIGHTING = {
	Brightness = Lighting.Brightness,
	ClockTime = Lighting.ClockTime,
	FogStart = Lighting.FogStart,
	FogEnd = Lighting.FogEnd,
	FogColor = Lighting.FogColor,
	GlobalShadows = Lighting.GlobalShadows,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	AtmDensity = nil :: number?,
}
do
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm then
		ORIG_LIGHTING.AtmDensity = atm.Density
	end
end

local ORIG_HUM = {
	WalkSpeed = 12,
	JumpPower = 50,
}
do
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		ORIG_HUM.WalkSpeed = h.WalkSpeed
		ORIG_HUM.JumpPower = h.JumpPower
	end
end

local PSA_CFG = CFG -- master FOV and bow draw live in the PSA engine; every overlay reads this table
PSA_CFG.BowFullDraw = true -- PSA owns the namecall hook, so the draw must be set here

-- Long range: MaxDistance gates the *target*, not the weapon's own capsule range, so a bow that
-- the server only simulates for 400 studs still locks at 4k. MaxFlightTime has to clear the
-- drop solve or computeAim refuses the shot before it is ever built.
PSA_CFG.MaxDistance = 4000
PSA_CFG.MaxFlightTime = 6

-- Projectile manipulation. The packet origin is client-supplied and only cross-checked against
-- the camPos/camLook/dist triple that travels in the same packet. The spawn is found by walking the
-- aim line and testing line-of-sight to the target: the first point near the player that can see
-- the target wins, so the projectile routes around cover without teleporting onto the target (which
-- the server rejects, leaving the shot with no damage and no ammo spend).
PSA_CFG.Manip = true
PSA_CFG.ManipMaxOffset = 10
PSA_CFG.ManipBow = true
PSA_CFG.ManipFireGun = true
PSA_CFG.ManipThrow = true -- bola / grenade
PSA_CFG.BolaAim = true

local CFG = {
	-- ESP
	EspEnabled = true,
	PerformanceMode = false, -- skip all drawing projection; keeps aim + farm logic
	EspMaxDist = 800,
	EspRefresh = 0.5,
	EspPlayers = true,
	EspCreatures = true,
	-- player ESP (separate)
	PlayerShowName = true,
	PlayerShowHealth = true,
	PlayerShowDistance = true,
	PlayerShowBox = true,
	PlayerShowTracer = false,
	PlayerMaxDist = 6000, -- streamed-out characters have no parts; pivot ESP still tracks them
	PlayerColor = Color3.fromRGB(90, 210, 255),
	PlayerTeamCheck = false,
	PlayerShowWeapon = true,
	-- NPC / creature ESP (separate)
	CreatureShowLevel = true,
	CreatureShowTorpor = true,
	CreatureShowOwner = true,
	CreatureShowState = true,
	CreatureShowDistance = true,
	CreatureShowBox = true,
	CreatureShowTracer = false,
	CreatureMaxDist = 800,
	CreatureColor = Color3.fromRGB(255, 165, 80),
	CreatureKOColor = Color3.fromRGB(255, 225, 90),
	CreatureOwnedColor = Color3.fromRGB(110, 225, 255),
	EspMinCreatureLvl = 1,
	EspSleepers = true,
	EspDropsEggs = true,
	EspDamsContainers = true,
	EspNodes = false,
	EspBoxes = true,
	EspTracers = false,
	EspInfo = true,

	-- Creature filter: empty table means everything. Populate it and it becomes a whitelist.
	CreatureList = {},
	CreatureOnlyListed = false,
	CreatureListAuto = true, -- seed the list from species the scanner actually sees
	AlphaAlways = true,      -- alpha / dodorex ignore every filter and distance cap
	AlphaColor = Color3.fromRGB(255, 45, 45),
	EspNotes = true,
	NoteColor = Color3.fromRGB(255, 235, 120),
	-- Radar / map render
	RadarEnabled = true,
	RadarSize = 190,
	RadarZoom = 900,
	RadarPlayers = true,
	RadarCreatures = true,
	RadarAlpha = 0.32,
	-- Aim feedback
	Hitmarkers = true,
	HitmarkerSound = true,
	HitmarkerLife = 0.28,
	HitmarkerColor = Color3.fromRGB(120, 255, 120),
	AimIndicators = true,
	ChaseIndicators = true,
	IndicatorDist = 300,
	-- Creature card
	CreatureHudFov = true, -- card only while the creature sits inside the aim FOV
	-- Player panel
	PlayerInfoPanel = true,
	StaffTags = true,
	StaffNames = {}, -- lowercase username -> tag, e.g. ["sonicfax32"] = "ADMIN"
	-- Movement / safety
	Freecam = false,
	FreecamSpeed = 70,
	FreecamBoost = 3,
	NoSandBlind = true,
	NoVenom = true,
	AntiKnockback = true,
	KnockbackLimit = 55,
	BolaTracers = true,

	-- Combat
	SilentAim = true,
	PredictAim = true,       -- lead moving targets using the packet origin
	PredictFactor = 0.9,
	ProjectileSpeed = 180,
	AimTargetMode = "Both", -- "Players" | "Creatures" | "Both"
	AimBone = "Head", -- "Head" | "HumanoidRootPart" | "Hitbox"
	HeadAxisSign = -1, -- creature hitbox front is along local -Z; flip to 1 if head sits on the other end
	AimVisibleOnly = false,
	AimFOV = 500,
	AimMaxDist = 1200,
	ShowFOV = true,
	ShowSnapline = true,
	SnaplineRadius = 120, -- px from crosshair; snapline ignores targets farther out
	SnaplineMaxRange = 250, -- studs; no line beyond this
	BulletTracers = true,
	ArrowTracers = false, -- green arrow lines were too loud; off by default
	TracerLife = 0.09,
	-- kill suite
	InstaHead = true,        -- always resolve the Head part, never the torso
	Hitscan = true,          -- instant hit claim on the same shot id
	MagicBullet = true,
	BulletManip = true,
	InstantHit = true,
	NoSpread = true,         -- force draw=1 and ads on shotguns/guns
	KillAura = false, -- toggle on when wanted; off by default to keep the VM light
	AuraGap = 0.25,
	AuraWeapon = "Auto",     -- "Gun" | "Bow" | "Auto"
	AuraRange = 250,
	-- Bow / gun mods
	BowRapidFire = false,     -- off: only instant full charge is requested
	EokaInstant = false,      -- off: bow-only mod set
	RangeMult = 1,            -- kept at 1: scaling aim breaks the server hit trace
	CreatureStats = true,     -- show live HP bar data in creature ESP
	CreatureHud = true,       -- detailed target card: HP, TOR, owner, following, status
	AutoTame = false,         -- tranq -> knockout -> claim -> feed
	AutoDepositFood = true,   -- put the best food straight into the tame container
	TameRange = 400,
	TameGap = 0.16,
	MeleeAura = false,
	MeleeTargetMode = "Creatures", -- "Creatures" | "Players" | "Both"
	MeleeRange = 16,

	-- Farm & Loot
	AutoHarvest = false,
	HarvestGap = 0.09,
	PickupGap = 0.11,
	HarvestMode = "All", -- "All" | "Pickables Only" | "Trees & Rocks" | "Rare Ores"
	HarvestRange = 18,
	AutoPickup = false,

	-- Movement & QoL
	SpeedEnabled = false,
	WalkSpeed = 24,
	-- adaptive speed: scales with level, burden and posture, ramped to dodge snapbacks
	AutoSpeed = true,
	SpeedBoost = 1.35,
	SpeedLevelGain = 0.02,
	SpeedWeightRef = 120,
	SpeedWeightDrag = 0.45,
	SpeedCrouchMult = 0.62,
	SpeedRunMult = 1.5,
	SpeedRamp = 90,
	AntiSnapback = true,  -- ignore the server's MoveAsk pullback pivot
	JumpEnabled = false,
	JumpPower = 75,
	InfJump = false,
	AutoSprint = false,
	FullBright = true,
	NoFog = true,
	AutoDrink = false,

	-- Raid & Base
	StructEsp = false,
	StructMaxDist = 350,
	StructHideMine = true,
	StructTier = "All", -- "All" | "Thatch/Wood" | "Stone+" | "Metal/Tek"

	-- Chams (Highlight instance per player / creature) ---------------------------
	ChamsPlayers = false,
	ChamsCreatures = false,
	ChamsPlayerColor = Color3.fromRGB(255, 90, 90),
	ChamsCreatureColor = Color3.fromRGB(120, 255, 160),
	ChamsFill = 0.65,

	-- Survival guards -----------------------------------------------------------
	NoFallDamage = true,
	AntiBlinded = true,   -- sand / spit / venom blind overlays
	AntiSlow = true,      -- strip server slow debuffs (sudden WalkSpeed drops)

	-- World ESP -----------------------------------------------------------------
	EspCaveCrates = true,
	EspCaveEntrances = true,
	EspCaveCrateDist = 800,
	EspCaveDist = 2000,
	InvViewer = false,
	ArmorViewer = false,

	-- Tracers -------------------------------------------------------------------
	TracerStyle = "Line", -- "Line" | "Beam" | "Lightning"
	TriggerBowCharge = 1.2, -- seconds to hold for a full bow draw in the charging triggerbot
}

local STATS = {
	redirectedShots = 0,
	meleeHits = 0,
	harvests = 0,
	tameShots = 0,
	knockouts = 0,
	claims = 0,
	feeds = 0,
	deposits = 0,
	pickups = 0,
	blockedPulls = 0,
	tameTargetId = 0,
	tameTargetState = "",
	creatureHealth = {},
	goodSpeed = 16,
}

-- live creature HP from the game's own CreatureHealthSync stream
local RemoteHealthSync = remote("CreatureHealthSync")
local healthConn: RBXScriptConnection? = nil
if RemoteHealthSync then
	healthConn = RemoteHealthSync.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		for id, v in pairs(payload) do
			local n = tonumber(id)
			if n and type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
				STATS.creatureHealth[n] = { v[1], v[2] }
			end
		end
	end)
end

local unloaded = false
local windowRef: any = nil
local syncSpeciesDropdown: (() -> ())? = nil -- assigned once the Rayfield dropdown exists
local currentTarget: AimTarget? = nil
local overrideTarget: AimTarget? = nil -- temporary aim for our own automated packets
local lastAimScan = 0
local espFrame = 0

local function isAlive(): boolean
	if unloaded then
		return false
	end
	-- stale STATE from a previous DataModel used to blank every ESP drawing
	local ch = LP.Character
	return ch ~= nil and ch.Parent ~= nil
end

local function notify(title: string, content: string)
	if windowRef then
		pcall(function()
			windowRef:Notify({ title = title, content = content })
		end)
	end
end

-- every suite connection is tracked so unload() actually disconnects them; before this,
-- the render/heartbeat loops stayed live forever after "Unload Suite"
local suiteConns: { RBXScriptConnection } = {}
local function connectSignal(sig: RBXScriptSignal, fn: (...any) -> ()): RBXScriptConnection?
	local c: RBXScriptConnection?
	if type(LR_STATE) == "table" and type(LR_STATE.connect) == "function" then
		c = LR_STATE.connect(sig, fn)
	else
		c = sig:Connect(fn)
	end
	if c then
		table.insert(suiteConns, c)
	end
	return c
end

-- Pooled Drawing objects (viewport-aligned, no NumSides on Circles per Real spec)
local allDrawings: { any } = {}
local function makeDrawing(kind: string): any
	if typeof(Drawing) ~= "table" or type((Drawing :: any).new) ~= "function" then
		return nil
	end
	local ok, obj = pcall((Drawing :: any).new, kind)
	if ok and obj then
		table.insert(allDrawings, obj)
		return obj
	end
	return nil
end

local fovCircle = makeDrawing("Circle")
if fovCircle then
	fovCircle.Thickness = 1
	fovCircle.Filled = false
	fovCircle.Color = Color3.fromRGB(168, 85, 247) -- logo purple, matches the PSA crosshair
	fovCircle.Transparency = 0.6
	fovCircle.Visible = false
end

local snapLine = makeDrawing("Line")
if snapLine then
	snapLine.Thickness = 1.5
	snapLine.Color = Color3.fromRGB(255, 95, 95)
	snapLine.Visible = false
end

local targetRing = makeDrawing("Circle")
if targetRing then
	targetRing.Thickness = 2
	targetRing.Filled = false
	targetRing.Radius = 10
	targetRing.Color = Color3.fromRGB(255, 95, 95)
	targetRing.Visible = false
end

-- Pooled tracers for our own shots. Kinds stay apart because an arrow, a bullet and a bola leave
-- different marks and each carries its own toggle. One extra table (TR) holds the beam pool and
-- sizes so the main chunk does not spend a dozen register slots on tracers alone.
local tracerColors = {
	bullet = Color3.fromRGB(255, 220, 110),
	arrow = Color3.fromRGB(150, 235, 255),
	bola = Color3.fromRGB(190, 140, 255),
}
local tracerLife = { bullet = 0.07, arrow = 0.14, bola = 0.22 }
local TR = { n = 160, max = 24, bp = 16, beams = {}, folder = nil, active = {} }
local tracerPool: { any } = {}
for i = 1, TR.n do
	local l = makeDrawing("Line")
	if l then
		l.Thickness = 1.6
		l.Visible = false
		l.ZIndex = 9
	end
	tracerPool[i] = l
end
local tracerActive = TR.active

-- Beam pool: each slot is two invisible anchored parts carrying attachments and one Beam between
-- them. Parts must live in workspace (parts parented to Camera do not render).
local function beamFolder()
	if TR.folder and TR.folder.Parent then return TR.folder end
	local ok, f = pcall(function()
		local folder = Instance.new("Folder")
		folder.Name = "PRIMAL_TraceViz"
		folder.Parent = workspace
		return folder
	end)
	TR.folder = (ok and f) or nil
	return TR.folder
end
do
	local folder = beamFolder()
	if folder then
		for i = 1, TR.bp do
			pcall(function()
				local function mk()
					local p = Instance.new("Part")
					p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
					p.Transparency = 1
					p.Size = Vector3.new(0.05, 0.05, 0.05)
					p.Parent = folder
					local a = Instance.new("Attachment")
					a.Parent = p
					return p, a
				end
				local p0, a0 = mk()
				local p1, a1 = mk()
				local beam = Instance.new("Beam")
				beam.Attachment0, beam.Attachment1 = a0, a1
				beam.FaceCamera = true
				beam.Width0, beam.Width1 = 0.18, 0.18
				beam.LightEmission = 1
				beam.Enabled = false
				beam.Parent = p0
				TR.beams[i] = { p0 = p0, p1 = p1, beam = beam }
			end)
		end
	end
end

local function tracerEnabled(kind: string): boolean
	if kind == "bullet" then return CFG.BulletTracers end
	if kind == "arrow" then return CFG.ArrowTracers end
	return CFG.BolaTracers
end

local function spawnTracer(from: Vector3, to: Vector3, kind: string)
	if not tracerEnabled(kind) then return end
	table.insert(tracerActive, { from = from, to = to, born = os.clock(), kind = kind })
	while #tracerActive > TR.max do
		table.remove(tracerActive, 1)
	end
end

-- PSA owns the only namecall hook; it pings this after a successful redirect so tracers and
-- shot stats stay in sync with the engine that actually rewrote the packet.
GENV.__PSA_AFTER = function(remoteName, origin, point, tgt)
	STATS.redirectedShots += 1
	local kind = (remoteName == "FireGun" and "bullet") or (remoteName == "Throw" and "bola") or "arrow"
	-- Drawn muzzle -> impact, not manipulated spawn -> impact, so the line matches what the eye
	-- expects while the packet itself still leaves from the head.
	if origin and point then spawnTracer(origin, point, kind) end
	if tgt and GENV.__HIT_PENDING then pcall(GENV.__HIT_PENDING, tgt, kind) end
end

local ESP_POOL_SIZE = 80
local espPool: { EspSlot } = {}
for i = 1, ESP_POOL_SIZE do
	local t = makeDrawing("Text")
	if t then
		t.Size = 13
		t.Font = Drawing.Fonts.Monospace
		t.Center = true
		t.Outline = true
		t.Transparency = 1
		t.ZIndex = 5
		t.Visible = false
	end
	local b = makeDrawing("Square")
	if b then
		b.Thickness = 1.2
		b.Filled = false
		b.Transparency = 1
		b.ZIndex = 4
		b.Visible = false
	end
	local tr = makeDrawing("Line")
	if tr then
		tr.Thickness = 1
		tr.Visible = false
	end
	espPool[i] = { text = t, box = b, tracer = tr }
end

local STRUCT_POOL_SIZE = 15
local structPool: { any } = {}
for i = 1, STRUCT_POOL_SIZE do
	local t = makeDrawing("Text")
	if t then
		t.Size = 12
		t.Center = true
		t.Outline = true
		t.Color = Color3.fromRGB(255, 190, 90)
		t.Visible = false
	end
	structPool[i] = t
end

-- Target creature HUD card (Drawing API, outside PlayerGui so GuiSentinel cannot flag it)
local hudBg = makeDrawing("Square")
local hudBorder = makeDrawing("Square")
local hudLines: { any } = {}
for i = 1, 7 do
	local t = makeDrawing("Text")
	if t then
		t.Size = 13
		t.Font = Drawing.Fonts.UI
		t.Center = true
		t.Outline = true
		t.Color = Color3.fromRGB(225, 235, 235)
		t.ZIndex = 12
		t.Visible = false
	end
	hudLines[i] = t
end
if hudBg then
	hudBg.Filled = true
	hudBg.Transparency = 0.15
	hudBg.Color = Color3.fromRGB(9, 32, 34)
	hudBg.ZIndex = 11
	hudBg.Visible = false
end
if hudBorder then
	hudBorder.Filled = false
	hudBorder.Thickness = 1.5
	hudBorder.Transparency = 0
	hudBorder.Color = Color3.fromRGB(90, 215, 200)
	hudBorder.ZIndex = 12
	hudBorder.Visible = false
end

local function hideAllDrawings()
	if fovCircle then
		fovCircle.Visible = false
	end
	if snapLine then
		snapLine.Visible = false
	end
	if targetRing then
		targetRing.Visible = false
	end
	for _, slot in ipairs(espPool) do
		if slot.text then
			slot.text.Visible = false
		end
		if slot.box then
			slot.box.Visible = false
		end
		if slot.tracer then
			slot.tracer.Visible = false
		end
	end
	for _, st in ipairs(structPool) do
		if st then
			st.Visible = false
		end
	end
	if hudBg then
		hudBg.Visible = false
	end
	if hudBorder then
		hudBorder.Visible = false
	end
	for _, t in ipairs(hudLines) do
		if t then
			t.Visible = false
		end
	end
	for _, l in ipairs(tracerPool) do
		if l then
			l.Visible = false
		end
	end
	for _, b in pairs(TR.beams) do
		if b and b.beam then b.beam.Enabled = false end
	end
end

-- Helpers
local function getRoot(): BasePart?
	local ch = LP.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function getPos(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local pp = inst.PrimaryPart or inst:FindFirstChild("HumanoidRootPart") or inst:FindFirstChild("Hitbox") or inst:FindFirstChildWhichIsA("BasePart")
		if pp and pp:IsA("BasePart") then
			return pp.Position
		end
		local ok, cf = pcall(inst.GetPivot, inst)
		if ok then
			return cf.Position
		end
	end
	return nil
end

local function getAimPart(model: Model): BasePart?
	local bone = CFG.InstaHead and "Head" or CFG.AimBone
	local preferred = model:FindFirstChild(bone)
	if preferred and preferred:IsA("BasePart") then
		return preferred
	end
	for _, name in ipairs({ "Head", "Hitbox", "HumanoidRootPart" }) do
		local p = model:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			return p
		end
	end
	return model:FindFirstChildWhichIsA("BasePart")
end

-- Wild creature rigs only expose a Hitbox, so the head is derived from the long axis of it
local function aimPointOf(model: Model): Vector3?
	local bone = model:FindFirstChild("Head")
	if bone and bone:IsA("BasePart") then
		return bone.Position
	end
	local hb = model:FindFirstChild("Hitbox")
	if not hb or not hb:IsA("BasePart") then
		return getPos(model)
	end
	local size = hb.Size :: Vector3
	local cf = hb.CFrame
	local up = cf.UpVector
	local offset: Vector3
	if size.Z >= size.X and size.Z >= size.Y then
		offset = -cf.LookVector * (size.Z * 0.5 * CFG.HeadAxisSign)
	elseif size.X >= size.Y then
		offset = cf.RightVector * (size.X * 0.5 * CFG.HeadAxisSign)
	else
		offset = up * (size.Y * 0.5 * CFG.HeadAxisSign)
	end
	return hb.Position + offset + up * (size.Y * 0.25)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function hasLineOfSight(origin: Vector3, targetPart: BasePart, targetModel: Model, point: Vector3?): boolean
	local cam = workspace.CurrentCamera
	local filt: { Instance } = {}
	if LP.Character then
		table.insert(filt, LP.Character)
	end
	if cam then
		table.insert(filt, cam)
	end
	rayParams.FilterDescendantsInstances = filt
	local hit = workspace:Raycast(origin, (point or targetPart.Position) - origin, rayParams)
	if not hit then
		return true
	end
	return hit.Instance:IsDescendantOf(targetModel)
end

-- Cached world targets (refreshed on timer, projected on RenderStepped)
local cachedEntities: { CachedEntity } = {}
local cachedStructs: { StructEntry } = {}
local lastHealthPull = 0

-- Alpha / Dodorex detection --------------------------------------------------
-- The server flags these as ordinary creatures with a species prefix or a tier attribute, so the
-- check reads both: the species key for a word, and the model for a boolean/string flag.
local ALPHA_WORDS = { "alpha", "dodorex", "dodo rex", "dodor", "brutal", "primal", "apex" }
local function isAlphaSpecies(key: string, model: Instance?): boolean
	local k = tostring(key or ""):lower()
	for _, w in ipairs(ALPHA_WORDS) do
		if string.find(k, w, 1, true) then return true end
	end
	if model then
		for _, a in ipairs({ "Alpha", "IsAlpha", "Apex", "Elite" }) do
			if model:GetAttribute(a) == true then return true end
		end
		local tier = model:GetAttribute("Tier") or model:GetAttribute("Rank")
		if type(tier) == "string" and string.find(tier:lower(), "alpha", 1, true) then return true end
	end
	return false
end

-- Species the scanner has met but the UI has not built a toggle for yet.
local pendingSpecies: { [string]: boolean } = {}

-- Held item -------------------------------------------------------------------
-- Remote characters only ever carry a proxy Tool named BW_HeldTool, so the real weapon has to
-- come from an attribute or the proxy's own item field. Never fall back to the proxy's name.
local HELD_ATTRS = { "HeldItem", "Held", "Weapon", "EquippedItem", "ActiveItem", "Item" }
local function firstStringAttr(inst: Instance?): string?
	if not inst then return nil end
	for _, n in ipairs(HELD_ATTRS) do
		local v = inst:GetAttribute(n)
		if type(v) == "string" and v ~= "" then return v end
	end
	return nil
end

local function prettyItem(id: string): string
	local s = tostring(id):gsub("^item[%._]", ""):gsub("^res[%._]", ""):gsub("_", " ")
	return (s:gsub("^%l", string.upper))
end

local function heldItemOf(plr: Player): string?
	local raw = firstStringAttr(plr) or firstStringAttr(plr.Character)
	if raw then return prettyItem(raw) end
	local ch = plr.Character
	if not ch then return nil end
	for _, c in ipairs(ch:GetChildren()) do
		if c:IsA("Tool") then
			if c.Name ~= "BW_HeldTool" then return prettyItem(c.Name) end
			local inner = firstStringAttr(c)
			if not inner then
				local sv = c:FindFirstChild("Item") or c:FindFirstChild("ItemId")
				if sv and sv:IsA("StringValue") and sv.Value ~= "" then inner = sv.Value end
			end
			if inner then return prettyItem(inner) end
		elseif c:IsA("StringValue") and (c.Name == "HeldItem" or c.Name == "Weapon" or c.Name == "Equipped") then
			if c.Value ~= "" then return prettyItem(c.Value) end
		end
	end
	return nil
end

-- Staff detection ------------------------------------------------------------
local STAFF_ATTRS = { "Staff", "IsStaff", "Admin", "IsAdmin", "Mod", "IsMod", "Moderator", "Rank", "Role", "BW_Rank", "BW_Admin" }
local function staffTagOf(plr: Player): string?
	local function scan(inst: Instance?): string?
		if not inst then return nil end
		for _, n in ipairs(STAFF_ATTRS) do
			local v = inst:GetAttribute(n)
			if v == true then return n:upper() end
			if type(v) == "string" and v ~= "" then
				local lv = v:lower()
				if string.find(lv, "admin", 1, true) then return "ADMIN" end
				if string.find(lv, "mod", 1, true) then return "MOD" end
				if string.find(lv, "staff", 1, true) then return "STAFF" end
			end
		end
		return nil
	end
	local tag = scan(plr) or scan(plr.Character)
	if tag then return tag end
	return CFG.StaffNames[plr.Name:lower()] or CFG.StaffNames[plr.DisplayName:lower()]
end

local function refreshEspCache()
	local root = getRoot()
	if not root then
		table.clear(cachedEntities)
		table.clear(cachedStructs)
		return
	end
	local myPos = root.Position
	local maxDist = CFG.EspMaxDist
	local nextList: { CachedEntity } = {}

	-- pull the game's own live HP table so ESP works even if the sync fired before we loaded
	if CFG.CreatureStats and os.clock() - lastHealthPull >= 1 then
		lastHealthPull = os.clock()
		pcall(function()
			local snap = require(ReplicatedStorage.BadWave.Client.CreatureHealth).snapshot()
			for id, hp in pairs(snap) do
				if type(hp) == "table" and type(hp[1]) == "number" and type(hp[2]) == "number" then
					STATS.creatureHealth[tonumber(id) or 0] = hp
				end
			end
		end)
	end

	if CFG.EspEnabled then
		if CFG.EspPlayers then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then
					local p = getPos(plr.Character)
					if p then
						local d = (p - myPos).Magnitude
						if d <= CFG.PlayerMaxDist then
							local h = plr.Character:FindFirstChildOfClass("Humanoid")
							if not h or h.Health > 0 then
								if not CFG.PlayerTeamCheck or plr.Team ~= LP.Team then
									local label = ""
									local staff = CFG.StaffTags and staffTagOf(plr) or nil
									if staff then label ..= "[" .. staff .. "] " end
									if CFG.PlayerShowName then label ..= plr.DisplayName end
									if CFG.PlayerShowHealth and h then
										label ..= string.format(" [%d/%d]", math.floor(h.Health), math.floor(h.MaxHealth))
									end
									if CFG.PlayerShowDistance then
										label ..= string.format(" [%dm]", math.floor(d))
									end
									if CFG.PlayerShowWeapon then
										local held = heldItemOf(plr)
										if held then label ..= " [" .. held .. "]" end
									end
									local pcol = CFG.PlayerColor
									if staff then pcol = Color3.fromRGB(255, 140, 60) end
									table.insert(nextList, {
										pos = p,
										inst = plr.Character :: Instance,
										label = label,
										color = pcol,
										dist = d,
										isBoxed = true,
										kind = "player",
										wantBox = CFG.PlayerShowBox,
										wantTracer = CFG.PlayerShowTracer,
									})
								end
							end
						end
					end
				end
			end
		end

		if CFG.EspCreatures then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, cr in ipairs(folder:GetChildren()) do
					local spKey = tostring(cr:GetAttribute("Species") or cr.Name):lower()
					local alpha = isAlphaSpecies(spKey, cr)
					local alphaAlways = alpha and CFG.AlphaAlways
					-- auto-register every species the scanner meets so the UI can offer a toggle
					if CFG.CreatureListAuto and CFG.CreatureList[spKey] == nil then
						CFG.CreatureList[spKey] = true
						pendingSpecies[spKey] = true
					end
					local listed = if CFG.CreatureOnlyListed then CFG.CreatureList[spKey] == true else CFG.CreatureList[spKey] ~= false
					local lvl = tonumber(cr:GetAttribute("Level")) or 1
					if (listed or alphaAlways) and (lvl >= CFG.EspMinCreatureLvl or alphaAlways) then
						local p = aimPointOf(cr) or getPos(cr)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.CreatureMaxDist or alphaAlways then
								local sp = tostring(cr:GetAttribute("Species") or cr.Name)
								local state = tostring(cr:GetAttribute("State") or "")
								local owner = tostring(cr:GetAttribute("Owner") or "w")
								local col = CFG.CreatureColor
								if alpha then col = CFG.AlphaColor
								elseif state == "Unconscious" then col = CFG.CreatureKOColor
								elseif owner ~= "w" and CFG.CreatureShowOwner then col = CFG.CreatureOwnedColor end
								local label = ""
								if alpha then label ..= "[ALPHA] " end
								if CFG.CreatureShowLevel then label ..= string.format("%s Lv%d", sp, lvl) else label ..= sp end
								if CFG.CreatureShowState and state == "Unconscious" then label ..= " [KO]" end
								if CFG.CreatureShowState and state == "Dead" then label ..= " [Dead]" end
								if CFG.CreatureStats then
									local cid = tonumber(cr:GetAttribute("CreatureId"))
									local hp = cid and STATS.creatureHealth[cid] or nil
									if hp then label ..= string.format(" HP %d/%d", math.floor(hp[1]), math.floor(hp[2])) end
									local tame = tonumber(cr:GetAttribute("TameId"))
									if tame and CFG.CreatureShowOwner then label ..= " T" .. tame end
									local torpor = tonumber(cr:GetAttribute("Torpor") or 0) or 0
									local maxTorpor = tonumber(cr:GetAttribute("MaxTorpor") or 0) or 0
									if CFG.CreatureShowTorpor and maxTorpor > 0 then
										label ..= string.format(" TOR %d/%d", math.floor(torpor), math.floor(maxTorpor))
									end
								end
								if CFG.CreatureShowDistance then label ..= string.format(" [%dm]", math.floor(d)) end
								table.insert(nextList, {
									pos = p,
									inst = cr,
									label = label,
									color = col,
									dist = d,
									isBoxed = true,
									kind = "creature",
									wantBox = CFG.CreatureShowBox,
									wantTracer = CFG.CreatureShowTracer,
								})
							end
						end
					end
				end
			end
		end

		-- A species the scanner had not seen before triggers a rebuild of the species whitelist so
		-- the operator never has to reload the script to filter a dino they just walked into.
		if next(pendingSpecies) ~= nil and syncSpeciesDropdown then
			table.clear(pendingSpecies)
			pcall(syncSpeciesDropdown)
		end

		if CFG.EspSleepers then
			local folder = workspace:FindFirstChild("BadWaveSleepers")
			if folder then
				for _, sl in ipairs(folder:GetChildren()) do
					local p = getPos(sl)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							table.insert(nextList, {
								pos = p,
								inst = sl,
								label = "Sleeper: " .. sl.Name,
								color = Color3.fromRGB(190, 130, 255),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
		end

		if CFG.EspDropsEggs then
			for _, fname in ipairs({ "SupplyDrops", "BadWaveEggs" }) do
				local folder = workspace:FindFirstChild(fname)
				if folder then
					for _, obj in ipairs(folder:GetChildren()) do
						local p = getPos(obj)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								local title = tostring(obj:GetAttribute("Title") or obj.Name)
								table.insert(nextList, {
									pos = p,
									inst = obj,
									label = title,
									color = if fname == "SupplyDrops" then Color3.fromRGB(255, 240, 100) else Color3.fromRGB(120, 255, 160),
									dist = d,
									isBoxed = false,
								})
							end
						end
					end
				end
			end
		end

		if CFG.EspDamsContainers then
			local dams = workspace:FindFirstChild("BadWaveBeaverDams")
			if dams then
				for _, dm in ipairs(dams:GetChildren()) do
					local p = getPos(dm)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							table.insert(nextList, {
								pos = p,
								inst = dm,
								label = "Beaver Dam",
								color = Color3.fromRGB(185, 145, 95),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
			local conts = workspace:FindFirstChild("BadWaveContainers")
			if conts then
				for _, ct in ipairs(conts:GetChildren()) do
					local p = getPos(ct)
					if p then
						local d = (p - myPos).Magnitude
						if d <= maxDist then
							local title = tostring(ct:GetAttribute("Title") or ct.Name)
							table.insert(nextList, {
								pos = p,
								inst = ct,
								label = title,
								color = Color3.fromRGB(140, 200, 255),
								dist = d,
								isBoxed = false,
							})
						end
					end
				end
			end
		end

		if CFG.EspNodes then
			local rn = workspace:FindFirstChild("ResourceNodes")
			if rn then
				for _, desc in ipairs(rn:GetDescendants()) do
					if desc:IsA("Model") and desc:GetAttribute("NodeId") and desc:GetAttribute("Alive") ~= false then
						local p = getPos(desc)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								local nt = tostring(desc:GetAttribute("NodeType") or desc.Name)
								table.insert(nextList, {
									pos = p,
									inst = desc :: Instance,
									label = nt,
									color = Color3.fromRGB(130, 245, 130),
									dist = d,
									isBoxed = false,
								})
							end
						end
					end
				end
			end
		end

		if CFG.EspNotes then
			local noteFolder = workspace:FindFirstChild("BadWaveNotes")
				or workspace:FindFirstChild("ExplorerNotes")
				or workspace:FindFirstChild("BW_Notes")
				or workspace:FindFirstChild("Notes")
			if noteFolder then
				for _, n in ipairs(noteFolder:GetChildren()) do
					if n:IsA("BasePart") or n:IsA("Model") then
						local p = getPos(n)
						if p then
							local d = (p - myPos).Magnitude
							if d <= maxDist then
								table.insert(nextList, {
									pos = p,
									inst = n,
									label = "Note",
									color = CFG.NoteColor,
									dist = d,
									isBoxed = false,
									kind = "note",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		-- Cave storage boxes. BadWaveContainers holds every placeable (campfires, torches), so only
		-- the storage-named children are crates; the stack-out UI does not reveal contents, but the
		-- label tells the operator which cave's supply cache is nearby.
		if CFG.EspCaveCrates then
			local conts = workspace:FindFirstChild("BadWaveContainers")
			if conts then
				for _, ct in ipairs(conts:GetChildren()) do
					local n = string.lower(ct.Name)
					if string.find(n, "storage", 1, true) or string.find(n, "crate", 1, true)
						or string.find(n, "chest", 1, true) or string.find(n, "box", 1, true) then
						local p = getPos(ct)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.EspCaveCrateDist then
								table.insert(nextList, {
									pos = p,
									inst = ct,
									label = "Crate: " .. prettyItem(ct.Name),
									color = Color3.fromRGB(255, 205, 90),
									dist = d,
									isBoxed = false,
									kind = "crate",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		-- Cave regions. Every BadWaveCaves child is one named cave model; its pivot is close
		-- enough to the mouth that the label marks the entrance from outside.
		if CFG.EspCaveEntrances then
			local caves = workspace:FindFirstChild("BadWaveCaves")
			if caves then
				for _, cv in ipairs(caves:GetChildren()) do
					if cv:IsA("Model") then
						local p = getPos(cv)
						if p then
							local d = (p - myPos).Magnitude
							if d <= CFG.EspCaveDist then
								table.insert(nextList, {
									pos = p,
									inst = cv,
									label = "Cave: " .. cv.Name,
									color = Color3.fromRGB(110, 220, 255),
									dist = d,
									isBoxed = false,
									kind = "cave",
									wantBox = false,
									wantTracer = false,
								})
							end
						end
					end
				end
			end
		end

		table.sort(nextList, function(a, b)
			return a.dist < b.dist
		end)
	end
	cachedEntities = nextList

	local nextStructs: { StructEntry } = {}
	if CFG.StructEsp then
		local stRoot = workspace:FindFirstChild("BadWaveStructures")
		if stRoot then
			local myKey = "p:" .. tostring(LP.UserId)
			for _, region in ipairs(stRoot:GetChildren()) do
				for _, st in ipairs(region:GetChildren()) do
					if st:GetAttribute("Uid") then
						local owner = tostring(st:GetAttribute("Owner") or "")
						if not (CFG.StructHideMine and owner == myKey) then
							local tier = tostring(st:GetAttribute("Tier") or "")
							local tierLow = string.lower(tier)
							local passTier = CFG.StructTier == "All"
								or (CFG.StructTier == "Thatch/Wood" and (tierLow == "thatch" or tierLow == "wood"))
								or (CFG.StructTier == "Stone+" and (tierLow == "stone" or tierLow == "metal" or tierLow == "tek"))
								or (CFG.StructTier == "Metal/Tek" and (tierLow == "metal" or tierLow == "tek"))
							if passTier then
								local p = getPos(st)
								if p then
									local d = (p - myPos).Magnitude
									if d <= CFG.StructMaxDist then
										local title = tostring(st:GetAttribute("Title") or st.Name)
										local hp = tonumber(st:GetAttribute("Health")) or 0
										local maxHp = tonumber(st:GetAttribute("MaxHealth")) or 0
										local oName = tostring(st:GetAttribute("OwnerName") or owner)
										table.insert(nextStructs, {
											pos = p,
											label = string.format("%s [%d/%d] (%s)", title, math.floor(hp), math.floor(maxHp), oName),
											color = Color3.fromRGB(255, 195, 95),
											dist = d,
										})
									end
								end
							end
						end
					end
				end
			end
			table.sort(nextStructs, function(a, b)
				return a.dist < b.dist
			end)
		end
	end
	cachedStructs = nextStructs
end

-- CFrame-driven creatures report zero AssemblyLinearVelocity, so track their real motion.
local trackedVel: { [Model]: { pos: Vector3, t: number, vel: Vector3 } } = setmetatable({}, { __mode = "k" })
local function trackVelocity(model: Model, point: Vector3): Vector3
	local now = os.clock()
	local e = trackedVel[model]
	if not e then
		trackedVel[model] = { pos = point, t = now, vel = Vector3.zero }
		return Vector3.zero
	end
	local dt = now - e.t
	if dt > 0.005 and dt < 1 then
		local instant = (point - e.pos) / dt
		if instant.Magnitude < 200 then
			e.vel = e.vel:Lerp(instant, 0.55)
		end
	end
	e.pos = point
	e.t = now
	return e.vel
end

-- Silent Aim Target Finder
local function findAimTarget(): AimTarget?
	local cam = workspace.CurrentCamera
	local root = getRoot()
	if not cam or not root then
		return nil
	end
	local vp = cam.ViewportSize
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local bestScore = math.huge
	local best: AimTarget? = nil

	local function considerModel(model: Model, label: string)
		local part = getAimPart(model)
		if not part then
			return
		end
		local point = aimPointOf(model) or part.Position
		local dist = (point - cam.CFrame.Position).Magnitude
		if dist > CFG.AimMaxDist then
			return
		end
		local sp, onScreen = cam:WorldToViewportPoint(point)
		if not onScreen or sp.Z <= 0 then
			return
		end
		local sc = Vector2.new(sp.X, sp.Y)
		local fovDist = (sc - center).Magnitude
		if fovDist > bestScore then
			return
		end
		if CFG.AimVisibleOnly and not hasLineOfSight(cam.CFrame.Position, part, model, point) then
			return
		end
		local score = fovDist + dist * 0.01 -- crosshair distance first, nearest 3D breaks ties
		if score < bestScore then
			bestScore = score
			best = { model = model, part = part, point = point, vel = trackVelocity(model, point), label = label, screen = sc }
		end
	end

	if CFG.AimTargetMode == "Players" or CFG.AimTargetMode == "Both" then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LP and plr.Character then
				local h = plr.Character:FindFirstChildOfClass("Humanoid")
				if not h or h.Health > 0 then
					considerModel(plr.Character, plr.DisplayName)
				end
			end
		end
	end

	if CFG.AimTargetMode == "Creatures" or CFG.AimTargetMode == "Both" then
		local folder = workspace:FindFirstChild("BadWaveCreatures")
		if folder then
			for _, cr in ipairs(folder:GetChildren()) do
				if cr:IsA("Model") and cr:GetAttribute("State") ~= "Dead" then
					local sp = tostring(cr:GetAttribute("Species") or cr.Name)
					considerModel(cr, sp)
				end
			end
		end
	end

	return best
end

-- One namecall hook, installed only while Silent Aim is on. It early-exits on every
-- non-FireServer call so the cost stays on the shot path, not the whole game.
local lastTracerAt = 0
local aimHookOld: any = nil
local aimHookInstalled = false
local disabledAskCons: { any } = {}
local askConn: RBXScriptConnection? = nil

local function handleFire(self: Instance, ...: any): ...any
	local rname = self and self.Name or ""
	local args = table.pack(...)
	local changed = false
	local aimChanged = false

	-- bow draw is applied by PSA_CFG.BowFullDraw inside PSA's own redirect
	if rname == "FireGun" and (CFG.NoSpread or CFG.EokaInstant) then
		if type(args[8]) == "boolean" then
			args[8] = true
			changed = true
		elseif args[8] == nil then
			args[8] = true
			args.n = math.max(args.n, 8)
			changed = true
		end
	end

	if CFG.SilentAim then
		local tgt = overrideTarget or currentTarget or findAimTarget()
		if tgt and tgt.part and tgt.part.Parent then
			local origin: Vector3? = nil
			if rname == "Fire" and type(args[3]) == "number" and type(args[4]) == "number" and type(args[5]) == "number" then
				origin = Vector3.new(args[3], args[4], args[5])
			elseif rname == "FireGun" and type(args[2]) == "number" and type(args[3]) == "number" and type(args[4]) == "number" then
				origin = Vector3.new(args[2], args[3], args[4])
			end
			origin = origin or (getRoot() and getRoot().Position) or tgt.part.Position
			local aimPos = tgt.point or tgt.part.Position
			if CFG.PredictAim then
				local vel = tgt.vel
				if not vel or vel.Magnitude < 0.01 then
					local okv, phys = pcall(function()
						return tgt.part.AssemblyLinearVelocity or tgt.part.Velocity
					end)
					if okv and typeof(phys) == "Vector3" then
						vel = phys
					end
				end
				if vel and vel.Magnitude > 0.01 then
					local flight = math.clamp((aimPos - origin).Magnitude / CFG.ProjectileSpeed, 0, 1)
					aimPos += vel * flight * CFG.PredictFactor
				end
			end
			local delta = aimPos - origin
			if delta.Magnitude > 0.05 then
				local dir = delta.Unit
				if rname == "Strike" then
					if type(args[3]) == "number" and type(args[4]) == "number" and type(args[5]) == "number" then
						args[3], args[4], args[5] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				elseif rname == "Fire" then
					if type(args[6]) == "number" and type(args[7]) == "number" and type(args[8]) == "number" then
						args[6], args[7], args[8] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				elseif rname == "FireGun" then
					if type(args[5]) == "number" and type(args[6]) == "number" and type(args[7]) == "number" then
						args[5], args[6], args[7] = dir.X, dir.Y, dir.Z
						aimChanged = true
					end
				else
					for i = 1, args.n do
						local v = args[i]
						if typeof(v) == "Vector3" and v.Magnitude > 0.02 then
							args[i] = dir * v.Magnitude
							aimChanged = true
						elseif typeof(v) == "CFrame" then
							args[i] = CFrame.new(v.Position, v.Position + dir)
							aimChanged = true
						end
					end
				end
				if aimChanged and (rname == "Fire" or rname == "FireGun") then
					local now = os.clock()
					if now - lastTracerAt >= 0.06 then
						lastTracerAt = now
						spawnTracer(origin, aimPos, (rname == "FireGun" and "bullet") or "arrow")
					end
				end
			end
		end
	end

	if aimChanged then
		STATS.redirectedShots += 1
	end
	return table.unpack(args, 1, args.n)
end

local function installAimHook()
	-- The operator's PSA engine is the single source of truth for silent aim. This script never
	-- installs a competing __namecall hook: two redirects on the same shot overwrite each other
	-- and the winner is whichever ran last, which is exactly how player shots died.
	return
end

local function uninstallAimHook()
	if aimHookInstalled and aimHookOld and type(hookmetamethod) == "function" then
		pcall(function() hookmetamethod(game, "__namecall", aimHookOld) end)
		aimHookOld = nil
		aimHookInstalled = false
	end
end

local function installHooks()
	if CFG.SilentAim then
		installAimHook()
	end
	-- snapbacks: answer MoveAsk ourselves instead of hooking every PivotTo
	if CFG.AntiSnapback and type(getconnections) == "function" then
		local moveAsk = remote("MoveAsk")
		local moveAck = remote("MoveAck")
		if moveAsk and moveAck then
			for _, con in ipairs(getconnections(moveAsk.OnClientEvent)) do
				pcall(function()
					con:Disable()
					disabledAskCons[#disabledAskCons + 1] = con
				end)
			end
			askConn = moveAsk.OnClientEvent:Connect(function(a: any)
				if type(a) == "table" and type(a.id) == "number" then
					STATS.blockedPulls += 1
					pcall(function() moveAck:FireServer(a.id) end)
				end
			end)
		end
	end
end
-- Lighting & Movement application
local function applyLighting()
	-- the game's day/night script rewrites these every frame, so this is also called on a timer
	if CFG.FullBright then
		Lighting.Brightness = 2
		Lighting.ClockTime = 14 -- written once before the guard; never churned per frame
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(190, 190, 190)
		Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
	end
	if CFG.FullBright or CFG.NoFog then
		Lighting.FogStart = 0
		Lighting.FogEnd = 1000000
		Lighting.FogColor = Color3.fromRGB(255, 255, 255)
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		if atm then
			atm.Density = 0
			if CFG.FullBright then
				atm.Color = Color3.fromRGB(255, 255, 255)
			end
		end
	else
		Lighting.Brightness = ORIG_LIGHTING.Brightness
		Lighting.ClockTime = ORIG_LIGHTING.ClockTime
		Lighting.FogStart = ORIG_LIGHTING.FogStart
		Lighting.FogEnd = ORIG_LIGHTING.FogEnd
		Lighting.FogColor = ORIG_LIGHTING.FogColor
		Lighting.GlobalShadows = ORIG_LIGHTING.GlobalShadows
		Lighting.Ambient = ORIG_LIGHTING.Ambient
		Lighting.OutdoorAmbient = ORIG_LIGHTING.OutdoorAmbient
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		if atm and ORIG_LIGHTING.AtmDensity then
			atm.Density = ORIG_LIGHTING.AtmDensity :: number
		end
	end
end

-- Anti-stutter: never fight the game's lighting each frame. One correction every 5 s
-- is invisible, and shadows are left alone entirely after the initial set.
local lastLightWrite = 0
local function pinLighting()
	if unloaded then
		return
	end
	local now = os.clock()
	if (CFG.FullBright or CFG.NoFog) and Lighting.FogEnd < 900000 then
		Lighting.FogEnd = 1000000
	end
	if CFG.FullBright then
		if Lighting.Brightness < 1.5 then
			Lighting.Brightness = 2
		end
		-- ClockTime is a scalar sun angle: one write per frame holds noon steady and
		-- does not recompile shadows the way toggling GlobalShadows did.
		if Lighting.ClockTime ~= 14 then
			Lighting.ClockTime = 14
		end
	end
end

-- Lighting is applied ONCE (on load and on toggle). No loop: looping ClockTime/Brightness
-- was the flicker/glitch source. Toggle FullBright / No Fog in the UI to re-apply.
pcall(applyLighting)
local function restorePlayerState()
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		h.WalkSpeed = ORIG_HUM.WalkSpeed
		h.JumpPower = ORIG_HUM.JumpPower
	end
	CFG.FullBright = false
	applyLighting()
end

-- ============================ New overlay systems ============================
-- Everything below is pooled and throttled. Nothing here runs per-frame except the freecam
-- transform and the tracer fade, and all of it is skipped outright in Performance Mode.
-- Wrapped in a do-block so its ~60 locals release their register slots at the end: the main
-- chunk's 200-local ceiling is real and the systems below would otherwise starve later code.
do
local UIS = game:GetService("UserInputService")

local function makeText(size: number, zindex: number): any
	local t = makeDrawing("Text")
	if t then
		t.Size = size
		t.Font = Drawing.Fonts.Monospace
		t.Center = true
		t.Outline = true
		t.ZIndex = zindex
		t.Visible = false
	end
	return t
end

-- Hitmarker -------------------------------------------------------------------
local HM_SEG = 4
local hmPool: { any } = {}
for i = 1, HM_SEG do
	local l = makeDrawing("Line")
	if l then
		l.Thickness = 2
		l.ZIndex = 30
		l.Visible = false
	end
	hmPool[i] = l
end
local hmUntil, hmAt = 0, 0

local function fireHitmarker()
	if not CFG.Hitmarkers then return end
	hmUntil = os.clock() + (CFG.HitmarkerLife or 0.28)
	hmAt = os.clock()
	if CFG.HitmarkerSound then
		local lib = getgenv().sound
		if type(lib) ~= "table" then
			local ok, g = pcall(getfenv)
			lib = ok and rawget(g, "sound") or nil
		end
		if type(lib) == "table" and type(lib.play) == "function" then
			pcall(lib.play, "rbxassetid://876939830") -- single click; silent if executor lacks it
		end
	end
end

-- A redirect is a requested hit; the CombatEvent listener below confirms it. Marker fires on the
-- request so the feedback lands with the shot rather than a round trip later.
GENV.__HIT_PENDING = function(_tgt, _kind)
	fireHitmarker()
end

do
	local RS = game:GetService("ReplicatedStorage")
	local ce = RS:FindFirstChild("BadWave")
	ce = ce and ce:FindFirstChild("Remotes")
	ce = ce and ce:FindFirstChild("CombatEvent")
	if ce and ce:IsA("RemoteEvent") then
		connectSignal(ce.OnClientEvent, function(...)
			if not CFG.Hitmarkers then return end
			for i = 1, select("#", ...) do
				local v = select(i, ...)
				if typeof(v) == "Instance" then return fireHitmarker() end
				if type(v) == "number" and v > 0 then return fireHitmarker() end
			end
		end)
	end
end

-- Radar -----------------------------------------------------------------------
local RADAR_DOTS = 48
local RADAR_LABELS = 16
local radarBg = makeDrawing("Square")
if radarBg then
	radarBg.Filled = true
	radarBg.Color = Color3.fromRGB(8, 10, 12)
	radarBg.Transparency = 0.45
	radarBg.Thickness = 1
	radarBg.ZIndex = 2
	radarBg.Visible = false
end
local radarBorder = makeDrawing("Square")
if radarBorder then
	radarBorder.Filled = false
	radarBorder.Color = Color3.fromRGB(90, 200, 255)
	radarBorder.Transparency = 0.25
	radarBorder.Thickness = 1.5
	radarBorder.ZIndex = 3
	radarBorder.Visible = false
end
local radarDots: { any } = {}
for i = 1, RADAR_DOTS do
	local c = makeDrawing("Circle")
	if c then
		c.Filled = true
		c.Thickness = 1
		c.Radius = 2
		c.ZIndex = 4
		c.Visible = false
	end
	radarDots[i] = c
end
local radarLabels: { any } = {}
for i = 1, RADAR_LABELS do
	radarLabels[i] = makeText(11, 5)
end

-- aim / chase alert stack
local alertTexts: { any } = {}
for i = 1, 5 do
	alertTexts[i] = makeText(12, 31)
end

-- player info card
local infoTitle = makeText(13, 31)
local infoLines: { any } = {}
for i = 1, 8 do
	infoLines[i] = makeText(11, 31)
end

-- inventory / armor viewer (read-only). Data comes from the game's own InventoryUI.snapshot()
-- for items and from the character's BW_Armor folder for worn pieces. One table so the main chunk
-- spends a single register instead of five.
local INV = {
	title = makeText(13, 31),
	lines = {} :: { any },
	cacheAt = 0,
	snap = nil :: any,
	armor = {} :: { string },
}
for i = 1, 14 do
	INV.lines[i] = makeText(11, 31)
end

-- Freecam ---------------------------------------------------------------------
local freeCF: CFrame? = nil
local lastFreeCam = false
local function restoreFreecam()
	local cam = workspace.CurrentCamera
	if cam and cam.CameraType == Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Custom
	end
	freeCF = nil
end

local function stepFreecam(dt: number)
	local cam = workspace.CurrentCamera
	if not cam then return end
	if not CFG.Freecam then
		if lastFreeCam then restoreFreecam() lastFreeCam = false end
		return
	end
	lastFreeCam = true
	if not freeCF then freeCF = cam.CFrame end
	if cam.CameraType ~= Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Scriptable
	end
	local rot = freeCF.Rotation
	local mv = Vector3.zero
	if UIS:IsKeyDown(Enum.KeyCode.W) then mv += rot.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.S) then mv -= rot.LookVector end
	if UIS:IsKeyDown(Enum.KeyCode.D) then mv += rot.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.A) then mv -= rot.RightVector end
	if UIS:IsKeyDown(Enum.KeyCode.E) then mv += Vector3.yAxis end
	if UIS:IsKeyDown(Enum.KeyCode.Q) then mv -= Vector3.yAxis end
	local speed = CFG.FreecamSpeed
	if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then speed *= (CFG.FreecamBoost or 3) end
	local pos = freeCF.Position + mv * speed * dt
	-- mouse look: raw delta keeps it smooth without fighting the locked cursor
	local md = UIS:GetMouseDelta()
	local yaw = CFrame.fromAxisAngle(Vector3.yAxis, -md.X * 0.0022)
	local pitch = CFrame.fromAxisAngle(rot.RightVector, -md.Y * 0.0022)
	freeCF = CFrame.new(pos) * yaw * pitch * rot
	cam.CFrame = freeCF
end

-- Anti knockback ---------------------------------------------------------------
local kbPrevVel = Vector3.zero
local function stepKnockback(dt: number)
	local root = getRoot()
	if not root then
		kbPrevVel = Vector3.zero
		return
	end
	local v = root.AssemblyLinearVelocity
	if CFG.AntiKnockback and dt > 0 then
		local hv = Vector3.new(v.X, 0, v.Z)
		local prevH = Vector3.new(kbPrevVel.X, 0, kbPrevVel.Z)
		-- A single-frame horizontal jump well above what movement can produce is an impulse, not
		-- locomotion. Restore the pre-impulse horizontal velocity and keep gravity untouched.
		if hv.Magnitude > CFG.KnockbackLimit and (hv - prevH).Magnitude > CFG.KnockbackLimit * 0.8 then
			root.AssemblyLinearVelocity = Vector3.new(prevH.X, math.min(v.Y, math.max(kbPrevVel.Y, -60)), prevH.Z)
			v = root.AssemblyLinearVelocity
		end
	end
	kbPrevVel = v
end

-- Screen guards: sand blind / venom overlays ----------------------------------
local guardAt = 0
local function guardScreen(now: number)
	if now - guardAt < 0.25 then return end
	guardAt = now
	local blindOn, venomOn = CFG.AntiBlinded, CFG.AntiBlinded
	if not blindOn and not venomOn then return end

	-- Only touch effects the game actually named after a blind/venom state. Nuking every
	-- ColorCorrection in Lighting would flatten the game's own colour grade permanently.
	for _, e in ipairs(Lighting:GetChildren()) do
		local n = e.Name:lower()
		local isBlind = blindOn and (string.find(n, "blind", 1, true) or string.find(n, "sand", 1, true))
		local isVenom = venomOn and (string.find(n, "venom", 1, true) or string.find(n, "toxic", 1, true)
			or string.find(n, "spit", 1, true) or string.find(n, "poison", 1, true))
		if isBlind or isVenom then
			if e:IsA("BlurEffect") then
				e.Enabled = false
			elseif e:IsA("ColorCorrectionEffect") then
				e.Enabled = false
			elseif e:IsA("SunRaysEffect") then
				e.Enabled = false
			end
		end
	end

	local pg = LP:FindFirstChildOfClass("PlayerGui")
	if not pg then return end
	for _, gui in ipairs(pg:GetChildren()) do
		if gui:IsA("ScreenGui") then
			for _, f in ipairs(gui:GetChildren()) do
				if (f:IsA("Frame") or f:IsA("ImageLabel")) and f.Visible then
					local n = f.Name:lower()
					local bad = (blindOn and (string.find(n, "blind", 1, true) or string.find(n, "sand", 1, true)))
						or (venomOn and (string.find(n, "venom", 1, true) or string.find(n, "toxic", 1, true)
							or string.find(n, "spit", 1, true) or string.find(n, "poison", 1, true)))
					if bad then f.Visible = false end
				end
			end
		end
	end
end

-- Radar / alerts / info render ------------------------------------------------
local radarAt = 0
local overlaySlowAt = 0
local function renderOverlays(cam: Camera, vp: Vector2)
	local now = os.clock()
	if CFG.PerformanceMode then
		if radarBg then radarBg.Visible = false end
		if radarBorder then radarBorder.Visible = false end
		for _, d in ipairs(radarDots) do if d then d.Visible = false end end
		for _, t in ipairs(radarLabels) do if t then t.Visible = false end end
		for _, t in ipairs(alertTexts) do if t then t.Visible = false end end
		if infoTitle then infoTitle.Visible = false end
		for _, t in ipairs(infoLines) do if t then t.Visible = false end end
		if INV.title then INV.title.Visible = false end
		for _, t in ipairs(INV.lines) do if t then t.Visible = false end end
		for _, l in ipairs(hmPool) do if l then l.Visible = false end end
		return
	end

	-- hitmarker
	local hmOn = now < hmUntil
	for i, l in ipairs(hmPool) do
		if l then
			if hmOn then
				local age = (now - hmAt) / math.max(CFG.HitmarkerLife or 0.28, 0.05)
				local cx, cy = vp.X * 0.5, vp.Y * 0.5
				local gap = 4 + age * 6
				local len = 6 + age * 4
				local dx = (i == 1 or i == 2) and -1 or 1
				local dy = (i == 1 or i == 3) and -1 or 1
				l.From = Vector2.new(cx + dx * gap, cy + dy * gap)
				l.To = Vector2.new(cx + dx * (gap + len), cy + dy * (gap + len))
				l.Color = CFG.HitmarkerColor
				l.Transparency = math.clamp(age, 0, 1)
				l.Visible = true
			else
				l.Visible = false
			end
		end
	end

	-- Alerts, radar and the info card are cheap but not free, so they tick at ~12 Hz. The
	-- hitmarker above stays per-frame so it animates smoothly.
	if now - overlaySlowAt < 0.08 then
		return
	end
	overlaySlowAt = now

	local root = getRoot()
	local myPos = root and root.Position or Vector3.zero

	-- radar
	local showRadar = CFG.RadarEnabled and CFG.EspEnabled
	if radarBg then radarBg.Visible = showRadar end
	if radarBorder then radarBorder.Visible = showRadar end
	if showRadar and now - radarAt > 0.1 then
		radarAt = now
		local size = CFG.RadarSize
		local ox = vp.X - size - 18
		local oy = vp.Y - size - 18
		radarBg.Position = Vector2.new(ox, oy)
		radarBg.Size = Vector2.new(size, size)
		radarBorder.Position = Vector2.new(ox, oy)
		radarBorder.Size = Vector2.new(size, size)

		local half = size * 0.5
		local cx, cy = ox + half, oy + half
		local zoom = math.max(CFG.RadarZoom, 50)
		local dots, labels = 0, 0
		for _, ent in ipairs(cachedEntities) do
			local isPlayer = ent.kind == "player"
			if (isPlayer and CFG.RadarPlayers) or (ent.kind == "creature" and CFG.RadarCreatures) then
				local rx = (ent.pos.X - myPos.X) / zoom * half
				local ry = -(ent.pos.Z - myPos.Z) / zoom * half
				if math.abs(rx) <= half and math.abs(ry) <= half and dots < RADAR_DOTS then
					dots += 1
					local d = radarDots[dots]
					if d then
						d.Position = Vector2.new(cx + rx, cy + ry)
						d.Radius = isPlayer and 3 or 2
						d.Color = ent.color
						d.Transparency = CFG.RadarAlpha
						d.Visible = true
					end
				end
			end
		end
		for i = dots + 1, RADAR_DOTS do
			if radarDots[i] then radarDots[i].Visible = false end
		end
		-- labels: players are name + distance, creatures distance only, exactly as specified
		for _, ent in ipairs(cachedEntities) do
			if labels >= RADAR_LABELS then break end
			local isPlayer = ent.kind == "player"
			if (isPlayer and CFG.RadarPlayers) or (ent.kind == "creature" and CFG.RadarCreatures) then
				local rx = (ent.pos.X - myPos.X) / zoom * half
				local ry = -(ent.pos.Z - myPos.Z) / zoom * half
				if math.abs(rx) <= half - 8 and math.abs(ry) <= half - 8 then
					labels += 1
					local t = radarLabels[labels]
					if t then
						if isPlayer then
							t.Text = string.format("%s %dm", tostring(ent.inst and ent.inst.Name or "?"), math.floor(ent.dist))
						else
							t.Text = string.format("%dm", math.floor(ent.dist))
						end
						t.Position = Vector2.new(cx + rx, cy + ry - 11)
						t.Color = ent.color
						t.Visible = true
					end
				end
			end
		end
		for i = labels + 1, RADAR_LABELS do
			if radarLabels[i] then radarLabels[i].Visible = false end
		end
	end

	-- aim / chase alerts
	local shown = 0
	if CFG.AimIndicators then
		for _, plr in ipairs(Players:GetPlayers()) do
			if shown >= 5 then break end
			if plr ~= LP and plr.Character then
				local hrp = plr.Character:FindFirstChild("HumanoidRootPart")
				if hrp then
					local toMe = myPos - hrp.Position
					local d = toMe.Magnitude
					if d > 1 and d <= CFG.IndicatorDist and toMe.Unit:Dot(hrp.CFrame.LookVector) > 0.965 then
						shown += 1
						local t = alertTexts[shown]
						if t then
							t.Text = string.format("\u{25B6} %s is aiming at you  %dm", plr.DisplayName, math.floor(d))
							t.Position = Vector2.new(vp.X * 0.5, 24 + shown * 16)
							t.Color = Color3.fromRGB(255, 80, 80)
							t.Visible = true
						end
					end
				end
			end
		end
	end
	if CFG.ChaseIndicators then
		for _, ent in ipairs(cachedEntities) do
			if shown >= 5 then break end
			if ent.kind == "creature" and ent.inst and ent.inst:IsA("Model") then
				local st = tostring(ent.inst:GetAttribute("State") or ""):lower()
				if (string.find(st, "chase", 1, true) or string.find(st, "aggro", 1, true) or string.find(st, "attack", 1, true))
					and ent.dist <= CFG.IndicatorDist then
					shown += 1
					local t = alertTexts[shown]
					if t then
						t.Text = string.format("\u{25B6} %s is hunting you  %dm", ent.inst.Name, math.floor(ent.dist))
						t.Position = Vector2.new(vp.X * 0.5, 24 + shown * 16)
						t.Color = Color3.fromRGB(255, 190, 80)
						t.Visible = true
					end
				end
			end
		end
	end
	for i = shown + 1, #alertTexts do
		if alertTexts[i] then alertTexts[i].Visible = false end
	end

	-- player info card
	local infoOn = CFG.PlayerInfoPanel and CFG.EspPlayers
	if infoTitle then infoTitle.Visible = infoOn end
	local li = 0
	if infoOn then
		infoTitle.Text = "PLAYERS"
		infoTitle.Position = Vector2.new(96, 120)
		infoTitle.Color = Color3.fromRGB(150, 220, 255)
		for _, ent in ipairs(cachedEntities) do
			if li >= #infoLines then break end
			if ent.kind == "player" then
				li += 1
				local plr = Players:FindFirstChild(tostring(ent.inst and ent.inst.Name or ""))
				local h = plr and plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
				local tag = plr and CFG.StaffTags and staffTagOf(plr) or nil
				local held = plr and heldItemOf(plr) or nil
				local t = infoLines[li]
				if t then
					local hpTxt = h and string.format(" %d/%d", math.floor(h.Health), math.floor(h.MaxHealth)) or ""
					t.Text = string.format("%s%s%s%s  %dm",
						tag and ("[" .. tag .. "] ") or "",
						plr and plr.DisplayName or ent.label,
						held and (" [" .. held .. "]") or "",
						hpTxt, math.floor(ent.dist))
					t.Position = Vector2.new(96, 120 + li * 16)
					t.Color = tag and Color3.fromRGB(255, 140, 60) or CFG.PlayerColor
					t.Visible = true
				end
			end
		end
	end
	for i = li + 1, #infoLines do
		if infoLines[i] then infoLines[i].Visible = false end
	end

	-- Inventory / armor viewer (right side, read-only)
	local invOn = CFG.InvViewer or CFG.ArmorViewer
	if INV.title then INV.title.Visible = invOn end
	if invOn then
		if now - INV.cacheAt >= 1 then
			INV.cacheAt = now
			INV.snap = nil
			pcall(function()
				INV.snap = require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
			end)
			table.clear(INV.armor)
			local ch = LP.Character
			local arm = ch and ch:FindFirstChild("BW_Armor")
			if arm then
				for _, c in ipairs(arm:GetChildren()) do INV.armor[#INV.armor + 1] = c.Name end
			end
		end
		local x = math.max(12, vp.X - 320)
		local baseY = 120
		local n = 0
		local function put(txt: string, col: Color3)
			n += 1
			local t = INV.lines[n]
			if t then
				t.Text = txt
				t.Position = Vector2.new(x, baseY + n * 15)
				t.Color = col
				t.Visible = true
			end
		end
		if CFG.InvViewer and type(INV.snap) == "table" then
			INV.title.Text = string.format("INVENTORY  %.1f/%.0f", tonumber(INV.snap.weight) or 0, tonumber(INV.snap.cap) or 0)
			INV.title.Position = Vector2.new(x, baseY)
			INV.title.Color = Color3.fromRGB(160, 255, 210)
			local c = INV.snap.c
			local activeSlot = tonumber(INV.snap.active)
			local function entryLabel(e: any): string
				local nm = prettyItem(tostring(e.i))
				local q = tonumber(e.q) or 1
				local mark = (tonumber(e.s) == activeSlot) and "*" or ""
				return string.format("%s%s x%d", mark, nm, q)
			end
			if type(c) == "table" and type(c.hotbar) == "table" then
				for _, e in ipairs(c.hotbar) do
					if type(e) == "table" and e.i then put(entryLabel(e), Color3.fromRGB(210, 235, 255)) end
				end
			end
			if type(c) == "table" and type(c.inv) == "table" then
				for _, e in ipairs(c.inv) do
					if type(e) == "table" and e.i then put(entryLabel(e), Color3.fromRGB(150, 190, 220)) end
				end
			end
		elseif CFG.ArmorViewer then
			INV.title.Text = "ARMOR"
			INV.title.Position = Vector2.new(x, baseY)
			INV.title.Color = Color3.fromRGB(255, 210, 150)
		end
		if CFG.ArmorViewer then
			if #INV.armor == 0 then
				put("no armor equipped", Color3.fromRGB(160, 160, 160))
			else
				for _, nm in ipairs(INV.armor) do put(prettyItem(nm), Color3.fromRGB(255, 210, 150)) end
			end
		end
		for i = n + 1, #INV.lines do
			if INV.lines[i] then INV.lines[i].Visible = false end
		end
	else
		for _, t in ipairs(INV.lines) do
			if t then t.Visible = false end
		end
	end
end

do
	local lastT = os.clock()
	connectSignal(RunService.Heartbeat, function()
		local now = os.clock()
		local dt = math.min(now - lastT, 0.25)
		lastT = now
		stepFreecam(dt)
		stepKnockback(dt)
		guardScreen(now)
	end)
	connectSignal(RunService.RenderStepped, function()
		local cam = workspace.CurrentCamera
		if not cam then return end
		renderOverlays(cam, cam.ViewportSize)
	end)
end
end

-- ========================== /New overlay systems =============================

-- Unload / Cleanup
	local function unload()
	if unloaded then
		return
	end
	unloaded = true
	hideAllDrawings()
	for _, c in ipairs(suiteConns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(suiteConns)
	if getgenv().__PSA_AFTER then
		getgenv().__PSA_AFTER = nil
	end
	if getgenv().__HIT_PENDING then
		getgenv().__HIT_PENDING = nil
	end
	if TR.folder and TR.folder.Parent then
		pcall(function() TR.folder:Destroy() end)
		TR.folder = nil
	end
	for _, d in ipairs(allDrawings) do
		pcall(function()
			d:Remove()
		end)
	end
	table.clear(allDrawings)
	uninstallAimHook()
	if askConn then
		pcall(function() askConn:Disconnect() end)
		askConn = nil
	end
	for _, con in ipairs(disabledAskCons) do
		pcall(function() con:Enable() end)
	end
	table.clear(disabledAskCons)
	if healthConn then
		pcall(function() healthConn:Disconnect() end)
	end
	restorePlayerState()
	if windowRef then
		pcall(function()
			windowRef:Unload()
		end)
		windowRef = nil
	end
	-- Only clear the global if it still belongs to THIS generation. On a live-reload the previous
	-- generation's teardown runs after the new chunk has already published its table; an unguarded
	-- nil there would wipe the fresh suite and leave getgenv().BadWaveSuite nil until the next load.
	local g = getgenv().BadWaveSuite
	if type(g) == "table" and g.__rawUnload == unload then
		getgenv().BadWaveSuite = nil
	end
end

if type(LR_STATE) == "table" and type(LR_STATE.onCleanup) == "function" then
	LR_STATE.onCleanup(unload)
end

-- Build Rayfield Gen2 UI
local okLib, Rayfield = pcall(function()
	return getgenv().__PE_RAYFIELD -- single-file build: native PrimalUI shim, no network
end)
if not okLib or type(Rayfield) ~= "table" then
	warn("[BadWaveSuite] Rayfield Gen2 load failed: " .. tostring(Rayfield))
	return
end

-- The whole UI lives in a do-block: its tab locals would otherwise sit live for the rest of the
-- chunk and count against the 200-local ceiling the injector enforces.
do
local window = Rayfield:CreateWindow({
	name = "BAD WAVE // SUITE",
	subtitle = "Rayfield Gen2",
	sidebarLayout = true,
})
windowRef = window

-- Creature species whitelist ---------------------------------------------------
-- Options are the species currently in the world; the map is the truth (false = hidden). The
-- scanner auto-adds new species as true so nothing silently disappears when a dino walks in.
local function currentSpeciesList(): { string }
	local set, out = {}, {}
	local folder = workspace:FindFirstChild("BadWaveCreatures")
	if folder then
		for _, cr in ipairs(folder:GetChildren()) do
			local sp = tostring(cr:GetAttribute("Species") or cr.Name)
			if not set[sp] then
				set[sp] = true
				table.insert(out, sp)
			end
		end
	end
	table.sort(out)
	return out
end

local speciesDropdown: any = nil
local speciesOptions: { string } = currentSpeciesList()

syncSpeciesDropdown = function()
	local list = currentSpeciesList()
	if #list == 0 then
		return
	end
	speciesOptions = list
	if speciesDropdown and type(speciesDropdown.Refresh) == "function" then
		pcall(function()
			speciesDropdown:Refresh(list)
		end)
	end
end

-- Tab 1: ESP & Radar
local espTab = window:CreateTab({ name = "ESP & Radar" })
espTab:CreateDivider({ text = "General" })
espTab:CreateToggle({ name = "ESP Enabled", value = CFG.EspEnabled, callback = function(v) CFG.EspEnabled = v end })
espTab:CreateToggle({ name = "Performance Mode (max FPS)", value = CFG.PerformanceMode, callback = function(v)
	CFG.PerformanceMode = v
	getgenv().PSA_PERF = v
	if v then hideAllDrawings() end
end })
espTab:CreateSlider({ name = "Max Distance", range = { 100, 3000 }, increment = 50, value = CFG.EspMaxDist, suffix = "m", callback = function(v) CFG.EspMaxDist = v end })
espTab:CreateSlider({ name = "Scan Interval", range = { 0.1, 1.0 }, increment = 0.05, value = CFG.EspRefresh, suffix = "s", callback = function(v) CFG.EspRefresh = v end })

espTab:CreateDivider({ text = "Categories" })
espTab:CreateToggle({ name = "Players", value = CFG.EspPlayers, callback = function(v) CFG.EspPlayers = v end })
espTab:CreateToggle({ name = "Creatures", value = CFG.EspCreatures, callback = function(v) CFG.EspCreatures = v end })
espTab:CreateSlider({ name = "Min Creature Level", range = { 1, 150 }, increment = 5, value = CFG.EspMinCreatureLvl, callback = function(v) CFG.EspMinCreatureLvl = v end })

espTab:CreateDivider({ text = "Player ESP" })
espTab:CreateToggle({ name = "Player Name", value = CFG.PlayerShowName, callback = function(v) CFG.PlayerShowName = v end })
espTab:CreateToggle({ name = "Player HP", value = CFG.PlayerShowHealth, callback = function(v) CFG.PlayerShowHealth = v end })
espTab:CreateToggle({ name = "Player Distance", value = CFG.PlayerShowDistance, callback = function(v) CFG.PlayerShowDistance = v end })
espTab:CreateToggle({ name = "Player Weapon", value = CFG.PlayerShowWeapon, callback = function(v) CFG.PlayerShowWeapon = v end })
espTab:CreateToggle({ name = "Player Box", value = CFG.PlayerShowBox, callback = function(v) CFG.PlayerShowBox = v end })
espTab:CreateToggle({ name = "Player Tracer", value = CFG.PlayerShowTracer, callback = function(v) CFG.PlayerShowTracer = v end })
espTab:CreateToggle({ name = "Same-Team Players", value = CFG.PlayerTeamCheck, callback = function(v) CFG.PlayerTeamCheck = v end })
espTab:CreateSlider({ name = "Player Range", range = { 50, 3000 }, increment = 50, value = CFG.PlayerMaxDist, suffix = "m", callback = function(v) CFG.PlayerMaxDist = v end })
espTab:CreateToggle({ name = "Staff / Mod Tags", value = CFG.StaffTags, callback = function(v) CFG.StaffTags = v end })
espTab:CreateToggle({ name = "Player Info Panel (side list)", value = CFG.PlayerInfoPanel, callback = function(v) CFG.PlayerInfoPanel = v end })

espTab:CreateDivider({ text = "NPC / Creature ESP" })
espTab:CreateToggle({ name = "Creature Level", value = CFG.CreatureShowLevel, callback = function(v) CFG.CreatureShowLevel = v end })
espTab:CreateToggle({ name = "Creature Torpor", value = CFG.CreatureShowTorpor, callback = function(v) CFG.CreatureShowTorpor = v end })
espTab:CreateToggle({ name = "Creature Owner", value = CFG.CreatureShowOwner, callback = function(v) CFG.CreatureShowOwner = v end })
espTab:CreateToggle({ name = "Creature State", value = CFG.CreatureShowState, callback = function(v) CFG.CreatureShowState = v end })
espTab:CreateToggle({ name = "Creature Distance", value = CFG.CreatureShowDistance, callback = function(v) CFG.CreatureShowDistance = v end })
espTab:CreateToggle({ name = "Creature Box", value = CFG.CreatureShowBox, callback = function(v) CFG.CreatureShowBox = v end })
espTab:CreateToggle({ name = "Creature Tracer", value = CFG.CreatureShowTracer, callback = function(v) CFG.CreatureShowTracer = v end })
espTab:CreateSlider({ name = "Creature Range", range = { 50, 3000 }, increment = 50, value = CFG.CreatureMaxDist, suffix = "m", callback = function(v) CFG.CreatureMaxDist = v end })
espTab:CreateDivider({ text = "Creature Species Filter" })
speciesDropdown = espTab:CreateDropdown({
	name = "ESP Creature Species",
	options = speciesOptions,
	value = speciesOptions,
	multi = true,
	callback = function(sel)
		-- Ignore the initial creation callback and any empty selection: a Rayfield multiselect
		-- Refresh can fire with nothing selected, and treating that as "hide everything" would
		-- blank the ESP. Use the Show All button to deliberately reset.
		if #speciesOptions == 0 then return end
		local selCount = (type(sel) == "table" and #sel) or (type(sel) == "string" and 1) or 0
		if selCount == 0 then return end
		-- The scanner keys CFG.CreatureList by lowercase species; the dropdown shows display case.
		-- Normalize both sides to lowercase so a selection actually lands on the filter.
		local selMap = {}
		if type(sel) == "table" then
			for _, v in ipairs(sel) do selMap[tostring(v):lower()] = true end
		elseif type(sel) == "string" then
			selMap[sel:lower()] = true
		end
		-- Every known species becomes selected (true) or filtered out (false). A false survives the
		-- scanner's nil-only auto-add, so a deselected dino stays hidden.
		for sp in pairs(CFG.CreatureList) do
			CFG.CreatureList[sp] = selMap[sp] == true
		end
		for _, sp in ipairs(speciesOptions) do
			local k = tostring(sp):lower()
			if CFG.CreatureList[k] == nil then
				CFG.CreatureList[k] = selMap[k] == true
			end
		end
	end,
})
espTab:CreateButton({ name = "Rescan Creature Species", callback = function() syncSpeciesDropdown() notify("ESP", "Species list refreshed") end })
espTab:CreateButton({ name = "Show All Creatures (clear filter)", callback = function()
	table.clear(CFG.CreatureList)
	pendingSpecies = {}
	syncSpeciesDropdown()
	notify("ESP", "Creature filter cleared")
end })
espTab:CreateToggle({ name = "Only Checked Species", value = CFG.CreatureOnlyListed, callback = function(v) CFG.CreatureOnlyListed = v end })
espTab:CreateToggle({ name = "Alpha / Dodorex Always", value = CFG.AlphaAlways, callback = function(v) CFG.AlphaAlways = v end })
espTab:CreateDivider({ text = "Explorer Notes" })
espTab:CreateToggle({ name = "Explorer Notes ESP", value = CFG.EspNotes, callback = function(v) CFG.EspNotes = v end })
espTab:CreateDivider({ text = "Radar / Map" })
espTab:CreateToggle({ name = "Radar Enabled", value = CFG.RadarEnabled, callback = function(v) CFG.RadarEnabled = v end })
espTab:CreateToggle({ name = "Radar: Players", value = CFG.RadarPlayers, callback = function(v) CFG.RadarPlayers = v end })
espTab:CreateToggle({ name = "Radar: Creatures", value = CFG.RadarCreatures, callback = function(v) CFG.RadarCreatures = v end })
espTab:CreateSlider({ name = "Radar Size", range = { 100, 380 }, increment = 10, value = CFG.RadarSize, callback = function(v) CFG.RadarSize = v end })
espTab:CreateSlider({ name = "Radar Zoom Range", range = { 100, 3000 }, increment = 50, value = CFG.RadarZoom, suffix = "m", callback = function(v) CFG.RadarZoom = v end })
espTab:CreateToggle({ name = "Sleepers", value = CFG.EspSleepers, callback = function(v) CFG.EspSleepers = v end })
espTab:CreateToggle({ name = "Supply Drops & Eggs", value = CFG.EspDropsEggs, callback = function(v) CFG.EspDropsEggs = v end })
espTab:CreateToggle({ name = "Beaver Dams & Containers", value = CFG.EspDamsContainers, callback = function(v) CFG.EspDamsContainers = v end })
espTab:CreateToggle({ name = "Resource Nodes", value = CFG.EspNodes, callback = function(v) CFG.EspNodes = v end })

espTab:CreateDivider({ text = "Chams" })
espTab:CreateToggle({ name = "Player Chams", value = CFG.ChamsPlayers, callback = function(v) CFG.ChamsPlayers = v end })
espTab:CreateToggle({ name = "Creature Chams", value = CFG.ChamsCreatures, callback = function(v) CFG.ChamsCreatures = v end })
espTab:CreateSlider({ name = "Chams Fill", range = { 0, 1 }, increment = 0.05, value = CFG.ChamsFill, callback = function(v) CFG.ChamsFill = v end })

espTab:CreateDivider({ text = "World ESP (Caves)" })
espTab:CreateToggle({ name = "Cave Crates / Storage", value = CFG.EspCaveCrates, callback = function(v) CFG.EspCaveCrates = v end })
espTab:CreateSlider({ name = "Crate Range", range = { 100, 3000 }, increment = 50, value = CFG.EspCaveCrateDist, suffix = "m", callback = function(v) CFG.EspCaveCrateDist = v end })
espTab:CreateToggle({ name = "Cave Entrances", value = CFG.EspCaveEntrances, callback = function(v) CFG.EspCaveEntrances = v end })
espTab:CreateSlider({ name = "Cave Range", range = { 200, 5000 }, increment = 100, value = CFG.EspCaveDist, suffix = "m", callback = function(v) CFG.EspCaveDist = v end })

espTab:CreateDivider({ text = "Inventory / Armor Viewer" })
espTab:CreateToggle({ name = "Show Inventory", value = CFG.InvViewer, callback = function(v) CFG.InvViewer = v end })
espTab:CreateToggle({ name = "Show Armor", value = CFG.ArmorViewer, callback = function(v) CFG.ArmorViewer = v end })

espTab:CreateDivider({ text = "Style" })
espTab:CreateToggle({ name = "Show Boxes", value = CFG.EspBoxes, callback = function(v) CFG.EspBoxes = v end })
espTab:CreateToggle({ name = "Show Info Labels", value = CFG.EspInfo, callback = function(v) CFG.EspInfo = v end })
espTab:CreateToggle({ name = "Tracers", value = CFG.EspTracers, callback = function(v) CFG.EspTracers = v end })

-- Tab 2: Combat
local combatTab = window:CreateTab({ name = "Combat" })
combatTab:CreateDivider({ text = "Ranged Silent Aim (PSA engine only)" })
combatTab:CreateToggle({ name = "Silent Aim", value = PSA_CFG.Enabled, callback = function(v) PSA_CFG.Enabled = v end })
combatTab:CreateDivider({ text = "Custom Crosshair" })
combatTab:CreateToggle({ name = "Custom Crosshair", value = PSA_CFG.CustomCrosshair, callback = function(v) PSA_CFG.CustomCrosshair = v end })
combatTab:CreateToggle({ name = "Crosshair Follows Mouse", value = PSA_CFG.CrosshairFollowMouse, callback = function(v) PSA_CFG.CrosshairFollowMouse = v end })
combatTab:CreateSlider({ name = "Crosshair Size", range = { 4, 24 }, increment = 1, value = PSA_CFG.CrosshairSize, suffix = "px", callback = function(v) PSA_CFG.CrosshairSize = v end })
combatTab:CreateSlider({ name = "Crosshair Gap", range = { 0, 16 }, increment = 1, value = PSA_CFG.CrosshairGap, suffix = "px", callback = function(v) PSA_CFG.CrosshairGap = v end })
combatTab:CreateDropdown({ name = "Target Filter", options = { "Both", "Players", "Creatures" }, value = PSA_CFG.Targets, callback = function(v) PSA_CFG.Targets = v end })
combatTab:CreateToggle({ name = "Aim Head (creatures)", value = PSA_CFG.HeadAim, callback = function(v) PSA_CFG.HeadAim = v end })
combatTab:CreateToggle({ name = "Predict Moving Targets", value = PSA_CFG.Lead, callback = function(v) PSA_CFG.Lead = v end })
combatTab:CreateToggle({ name = "Sticky Lock", value = PSA_CFG.Sticky, callback = function(v) PSA_CFG.Sticky = v end })
combatTab:CreateSlider({ name = "FOV Radius (master)", range = { 40, 500 }, increment = 10, value = PSA_CFG.FOVPixels, suffix = "px", callback = function(v) PSA_CFG.FOVPixels = v end })
combatTab:CreateSlider({ name = "Max Redirect Angle", range = { 5, 180 }, increment = 5, value = PSA_CFG.MaxRedirectDeg, suffix = "deg", callback = function(v) PSA_CFG.MaxRedirectDeg = v end })
combatTab:CreateSlider({ name = "Max Aim Range", range = { 20, 5000 }, increment = 20, value = PSA_CFG.MaxDistance, suffix = "m", callback = function(v) PSA_CFG.MaxDistance = v end })
combatTab:CreateDropdown({ name = "Player Bone", options = { "Head", "Torso" }, value = PSA_CFG.PlayerBone, callback = function(v) PSA_CFG.PlayerBone = v end })
combatTab:CreateToggle({ name = "Backtrack Players", value = PSA_CFG.BacktrackPlayers, callback = function(v) PSA_CFG.BacktrackPlayers = v end })
combatTab:CreateSlider({ name = "Backtrack (ms)", range = { 40, 400 }, increment = 10, value = PSA_CFG.BacktrackMs, suffix = "ms", callback = function(v) PSA_CFG.BacktrackMs = v end })
combatTab:CreateDropdown({
	name = "Ignore Player States",
	options = { "Dead", "Unconscious", "Sleeping", "Alive" },
	value = {},
	multi = true,
	callback = function(sel)
		local set = {}
		if type(sel) == "table" then for _, v in ipairs(sel) do set[tostring(v)] = true end
		elseif type(sel) == "string" then set[sel] = true end
		PSA_CFG.IgnorePlayerStates = set
	end,
})
combatTab:CreateDropdown({
	name = "Ignore Creature States",
	options = { "Dead", "Unconscious", "Tamed", "Wild" },
	value = {},
	multi = true,
	callback = function(sel)
		local set = {}
		if type(sel) == "table" then for _, v in ipairs(sel) do set[tostring(v)] = true end
		elseif type(sel) == "string" then set[sel] = true end
		PSA_CFG.IgnoreCreatureStates = set
	end,
})
combatTab:CreateToggle({ name = "Show FOV Circle", value = PSA_CFG.ShowFOV, callback = function(v) PSA_CFG.ShowFOV = v end })
combatTab:CreateToggle({ name = "Show Snapline", value = PSA_CFG.ShowSnapline, callback = function(v) PSA_CFG.ShowSnapline = v end })
combatTab:CreateToggle({ name = "Visible Only (in FOV)", value = PSA_CFG.VisibleOnly, callback = function(v) PSA_CFG.VisibleOnly = v end })
combatTab:CreateToggle({ name = "Bullet Tracers", value = CFG.BulletTracers, callback = function(v) CFG.BulletTracers = v end })
combatTab:CreateToggle({ name = "Arrow Tracers", value = CFG.ArrowTracers, callback = function(v) CFG.ArrowTracers = v end })
combatTab:CreateDivider({ text = "Melee / Kill Suite" })
combatTab:CreateToggle({ name = "Kill Aura", value = CFG.KillAura, callback = function(v) CFG.KillAura = v end })
combatTab:CreateSlider({ name = "Aura Fire Rate", range = { 0.05, 0.6 }, increment = 0.01, value = CFG.AuraGap, suffix = "s", callback = function(v) CFG.AuraGap = v end })
combatTab:CreateDropdown({ name = "Aura Weapon", options = { "Auto", "Gun", "Bow" }, value = CFG.AuraWeapon, callback = function(v) CFG.AuraWeapon = v end })
combatTab:CreateDivider({ text = "Weapon Options" })
combatTab:CreateToggle({ name = "Bow Instant Charge", value = PSA_CFG.BowFullDraw, callback = function(v) PSA_CFG.BowFullDraw = v end })
combatTab:CreateDivider({ text = "Projectile Manipulation" })
combatTab:CreateToggle({ name = "Enable Manip", value = PSA_CFG.Manip, callback = function(v) PSA_CFG.Manip = v end })
combatTab:CreateToggle({ name = "Manip: Arrows", value = PSA_CFG.ManipBow, callback = function(v) PSA_CFG.ManipBow = v end })
combatTab:CreateToggle({ name = "Manip: Bullets", value = PSA_CFG.ManipFireGun, callback = function(v) PSA_CFG.ManipFireGun = v end })
combatTab:CreateToggle({ name = "Manip: Bola / Throw", value = PSA_CFG.ManipThrow, callback = function(v) PSA_CFG.ManipThrow = v end })
combatTab:CreateSlider({ name = "Manip Spawn Offset", range = { 1, 30 }, increment = 1, value = PSA_CFG.ManipMaxOffset, suffix = "studs", callback = function(v) PSA_CFG.ManipMaxOffset = v end })
combatTab:CreateToggle({ name = "Bola Silent Aim", value = PSA_CFG.BolaAim, callback = function(v) PSA_CFG.BolaAim = v end })
combatTab:CreateDivider({ text = "Tracers & Hitmarkers" })
combatTab:CreateDropdown({ name = "Tracer Style", options = { "Line", "Beam", "Lightning" }, value = CFG.TracerStyle, callback = function(v) CFG.TracerStyle = v end })
combatTab:CreateToggle({ name = "Bola Tracers", value = CFG.BolaTracers, callback = function(v) CFG.BolaTracers = v end })
combatTab:CreateToggle({ name = "Hitmarkers", value = CFG.Hitmarkers, callback = function(v) CFG.Hitmarkers = v end })
combatTab:CreateToggle({ name = "Hitmarker Sound", value = CFG.HitmarkerSound, callback = function(v) CFG.HitmarkerSound = v end })
combatTab:CreateDivider({ text = "Creatures: Stats + Auto Tame" })
combatTab:CreateToggle({ name = "Show Dino HP Stats", value = CFG.CreatureStats, callback = function(v) CFG.CreatureStats = v end })
combatTab:CreateToggle({ name = "Creature HUD Card", value = CFG.CreatureHud, callback = function(v) CFG.CreatureHud = v end })
combatTab:CreateToggle({ name = "HUD Card FOV-Aware (only in aim circle)", value = CFG.CreatureHudFov, callback = function(v) CFG.CreatureHudFov = v end })
combatTab:CreateDivider({ text = "Awareness" })
combatTab:CreateToggle({ name = "Aim Indicators (player aiming at you)", value = CFG.AimIndicators, callback = function(v) CFG.AimIndicators = v end })
combatTab:CreateToggle({ name = "Chase Indicators (dino hunting you)", value = CFG.ChaseIndicators, callback = function(v) CFG.ChaseIndicators = v end })
combatTab:CreateSlider({ name = "Indicator Range", range = { 50, 800 }, increment = 10, value = CFG.IndicatorDist, suffix = "m", callback = function(v) CFG.IndicatorDist = v end })
combatTab:CreateToggle({ name = "Auto Tame (tranq > claim > feed)", value = CFG.AutoTame, callback = function(v) CFG.AutoTame = v end })
combatTab:CreateToggle({ name = "Auto Deposit Best Food", value = CFG.AutoDepositFood, callback = function(v) CFG.AutoDepositFood = v end })
combatTab:CreateSlider({ name = "Tame Range", range = { 20, 400 }, increment = 10, value = CFG.TameRange, suffix = "m", callback = function(v) CFG.TameRange = v end })
combatTab:CreateKeybind({
	name = "Toggle Silent Aim Key",
	value = Enum.KeyCode.RightBracket,
	callback = function()
		PSA_CFG.Enabled = not PSA_CFG.Enabled
		notify("Silent Aim", PSA_CFG.Enabled and "Enabled" or "Disabled")
	end,
})

combatTab:CreateDivider({ text = "Melee Aura (Strike)" })
combatTab:CreateToggle({ name = "Melee Aura", value = CFG.MeleeAura, callback = function(v) CFG.MeleeAura = v end })
combatTab:CreateDropdown({ name = "Melee Targets", options = { "Creatures", "Players", "Both" }, value = CFG.MeleeTargetMode, callback = function(v) CFG.MeleeTargetMode = v end })
combatTab:CreateSlider({ name = "Melee Range", range = { 6, 25 }, increment = 1, value = CFG.MeleeRange, suffix = "m", callback = function(v) CFG.MeleeRange = v end })

-- Tab 3: Farm & Loot
local farmTab = window:CreateTab({ name = "Farm & Loot" })
farmTab:CreateDivider({ text = "Auto Harvest" })
farmTab:CreateToggle({ name = "Auto Harvest Nodes", value = CFG.AutoHarvest, callback = function(v) CFG.AutoHarvest = v end })
farmTab:CreateSlider({ name = "Harvest Speed", range = { 0.05, 0.5 }, increment = 0.01, value = CFG.HarvestGap, suffix = "s", callback = function(v) CFG.HarvestGap = v end })
farmTab:CreateDropdown({ name = "Node Filter", options = { "All", "Pickables Only", "Trees & Rocks", "Rare Ores" }, value = CFG.HarvestMode, callback = function(v) CFG.HarvestMode = v end })
farmTab:CreateSlider({ name = "Harvest Range", range = { 8, 30 }, increment = 1, value = CFG.HarvestRange, suffix = "m", callback = function(v) CFG.HarvestRange = v end })

farmTab:CreateDivider({ text = "Loot & Pickups" })
farmTab:CreateToggle({ name = "Auto Pickup Eggs / Nearby", value = CFG.AutoPickup, callback = function(v) CFG.AutoPickup = v end })
farmTab:CreateSlider({ name = "Pickup Speed", range = { 0.06, 0.6 }, increment = 0.01, value = CFG.PickupGap, suffix = "s", callback = function(v) CFG.PickupGap = v end })
farmTab:CreateButton({
	name = "Pick Up Nearest Egg",
	callback = function()
		local root = getRoot()
		local eggs = workspace:FindFirstChild("BadWaveEggs")
		if not root or not eggs then
			notify("Loot", "No eggs folder or character")
			return
		end
		local bestId: number? = nil
		local bestDist = 40
		for _, e in ipairs(eggs:GetChildren()) do
			local eid = tonumber(e:GetAttribute("EggId"))
			local p = getPos(e)
			if eid and p then
				local d = (p - root.Position).Magnitude
				if d < bestDist then
					bestDist = d
					bestId = eid
				end
			end
		end
		if bestId then
			RemoteEggAction:FireServer("pickup", bestId, "")
			notify("Loot", "Tried picking egg #" .. tostring(bestId))
		else
			notify("Loot", "No egg within 40m")
		end
	end,
})

-- Tab 4: Player Exploits
local playerTab = window:CreateTab({ name = "Player Exploits" })
playerTab:CreateDivider({ text = "Inventory / Survival" })
playerTab:CreateButton({
	name = "Grab All From External Container",
	callback = function()
		pcall(function() RemoteTransferAll:FireServer("ext", "inv") end)
		notify("Player", "Transfer ext -> inv sent")
	end,
})
playerTab:CreateButton({
	name = "Dump Inventory To External",
	callback = function()
		pcall(function() RemoteTransferAll:FireServer("inv", "ext") end)
		notify("Player", "Transfer inv -> ext sent")
	end,
})
playerTab:CreateButton({
	name = "Repair Held Item",
	callback = function()
		local slot = tonumber(LP:GetAttribute("EquippedSlot")) or 1
		pcall(function() RemoteRepairItem:FireServer("inv", slot) end)
		notify("Player", "Repair sent for slot " .. tostring(slot))
	end,
})
playerTab:CreateButton({
	name = "Repair Every Slot",
	callback = function()
		local sent = 0
		for slot = 1, 24 do
			pcall(function() RemoteRepairItem:FireServer("inv", slot) end)
			sent += 1
		end
		notify("Player", "Repair sweep sent for " .. sent .. " slots")
	end,
})
playerTab:CreateDivider({ text = "World Actions" })
playerTab:CreateButton({
	name = "Pick Up All Nearby",
	callback = function()
		pcall(function() RemotePickUpAll:FireServer() end)
		notify("Player", "PickUpAllNearby sent")
	end,
})
playerTab:CreateButton({
	name = "Sprint On",
	callback = function() pcall(function() RemoteSetSprint:FireServer(true) end) notify("Player", "Sprint on") end,
})
playerTab:CreateButton({
	name = "Sprint Off",
	callback = function() pcall(function() RemoteSetSprint:FireServer(false) end) notify("Player", "Sprint off") end,
})
playerTab:CreateButton({
	name = "Teleport To Nearest Crate",
	callback = function()
		local root = getRoot()
		local conts = workspace:FindFirstChild("BadWaveContainers")
		if not root or not conts then notify("Player", "No containers") return end
		local best, bestD = nil, math.huge
		for _, ct in ipairs(conts:GetChildren()) do
			local n = string.lower(ct.Name)
			if string.find(n, "storage", 1, true) or string.find(n, "crate", 1, true) or string.find(n, "box", 1, true) then
				local p = getPos(ct)
				if p then
					local d = (p - root.Position).Magnitude
					if d < bestD then bestD = d best = p end
				end
			end
		end
		if best then
			pcall(function() root.CFrame = CFrame.new(best + Vector3.new(0, 4, 0)) end)
			notify("Player", string.format("Teleported to crate %.0fm away", bestD))
		else
			notify("Player", "No crate found")
		end
	end,
})
playerTab:CreateButton({
	name = "Teleport To Nearest Cave",
	callback = function()
		local root = getRoot()
		local caves = workspace:FindFirstChild("BadWaveCaves")
		if not root or not caves then notify("Player", "No caves") return end
		local best, bestName, bestD = nil, "", math.huge
		for _, cv in ipairs(caves:GetChildren()) do
			local p = getPos(cv)
			if p then
				local d = (p - root.Position).Magnitude
				if d < bestD then bestD = d bestName = cv.Name best = p end
			end
		end
		if best then
			pcall(function() root.CFrame = CFrame.new(best + Vector3.new(0, 6, 0)) end)
			notify("Player", string.format("%s (%.0fm)", bestName, bestD))
		else
			notify("Player", "No cave found")
		end
	end,
})
playerTab:CreateDivider({ text = "Read-Only Inspect" })
playerTab:CreateButton({
	name = "List Worn Armor",
	callback = function()
		local ch = LP.Character
		local arm = ch and ch:FindFirstChild("BW_Armor")
		if not arm then notify("Armor", "no BW_Armor folder") return end
		local names = {}
		for _, c in ipairs(arm:GetChildren()) do names[#names + 1] = prettyItem(c.Name) end
		notify("Armor", #names > 0 and table.concat(names, ", ") or "nothing equipped")
	end,
})

-- Tab 5: Movement & QoL
local moveTab = window:CreateTab({ name = "Movement & QoL" })
moveTab:CreateDivider({ text = "Character (Safe - No BodyMovers)" })
moveTab:CreateToggle({
	name = "WalkSpeed Override",
	value = CFG.SpeedEnabled,
	callback = function(v)
		CFG.SpeedEnabled = v
		if not v then
			local ch = LP.Character
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if h then
				h.WalkSpeed = ORIG_HUM.WalkSpeed
			end
		end
	end,
})
moveTab:CreateSlider({ name = "WalkSpeed", range = { 12, 60 }, increment = 1, value = CFG.WalkSpeed, callback = function(v) CFG.WalkSpeed = v end })
moveTab:CreateDivider({ text = "Adaptive Speed (level / weight / posture)" })
moveTab:CreateToggle({ name = "Auto Adaptive Speed", value = CFG.AutoSpeed, callback = function(v) CFG.AutoSpeed = v end })
moveTab:CreateToggle({ name = "Bypass Snapbacks", value = CFG.AntiSnapback, callback = function(v) CFG.AntiSnapback = v end })
moveTab:CreateSlider({ name = "Speed Boost", range = { 1, 2.5 }, increment = 0.05, value = CFG.SpeedBoost, suffix = "x", callback = function(v) CFG.SpeedBoost = v end })
moveTab:CreateSlider({ name = "Level Gain", range = { 0, 0.1 }, increment = 0.005, value = CFG.SpeedLevelGain, callback = function(v) CFG.SpeedLevelGain = v end })
moveTab:CreateSlider({ name = "Weight Ref", range = { 40, 400 }, increment = 10, value = CFG.SpeedWeightRef, callback = function(v) CFG.SpeedWeightRef = v end })
moveTab:CreateSlider({ name = "Weight Drag", range = { 0, 1 }, increment = 0.05, value = CFG.SpeedWeightDrag, callback = function(v) CFG.SpeedWeightDrag = v end })
moveTab:CreateSlider({ name = "Ramp Rate", range = { 10, 200 }, increment = 5, value = CFG.SpeedRamp, callback = function(v) CFG.SpeedRamp = v end })
moveTab:CreateToggle({
	name = "JumpPower Override",
	value = CFG.JumpEnabled,
	callback = function(v)
		CFG.JumpEnabled = v
		if not v then
			local ch = LP.Character
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if h then
				h.JumpPower = ORIG_HUM.JumpPower
			end
		end
	end,
})
moveTab:CreateSlider({ name = "JumpPower", range = { 50, 140 }, increment = 2, value = CFG.JumpPower, callback = function(v) CFG.JumpPower = v end })
moveTab:CreateToggle({ name = "Infinite Jump", value = CFG.InfJump, callback = function(v) CFG.InfJump = v end })
moveTab:CreateToggle({ name = "Auto Sprint", value = CFG.AutoSprint, callback = function(v) CFG.AutoSprint = v end })

moveTab:CreateDivider({ text = "Environment & Survival" })
moveTab:CreateToggle({
	name = "FullBright & No Fog",
	value = CFG.FullBright,
	callback = function(v)
		CFG.FullBright = v
		applyLighting()
	end,
})
moveTab:CreateToggle({
	name = "No Fog (separate)",
	value = CFG.NoFog,
	callback = function(v)
		CFG.NoFog = v
		applyLighting()
	end,
})
moveTab:CreateToggle({ name = "Auto Drink (when Water < 60)", value = CFG.AutoDrink, callback = function(v) CFG.AutoDrink = v end })
moveTab:CreateButton({
	name = "Drink Now",
	callback = function()
		RemoteDrink:FireServer()
		notify("Survival", "Fired Drink remote")
	end,
})
moveTab:CreateDivider({ text = "Protection" })
moveTab:CreateToggle({ name = "Anti Blinded (sand / spit / venom)", value = CFG.AntiBlinded, callback = function(v) CFG.AntiBlinded = v end })
moveTab:CreateToggle({ name = "Anti Slowed", value = CFG.AntiSlow, callback = function(v) CFG.AntiSlow = v end })
moveTab:CreateToggle({ name = "Anti Knockback", value = CFG.AntiKnockback, callback = function(v) CFG.AntiKnockback = v end })
moveTab:CreateSlider({ name = "Knockback Threshold", range = { 20, 150 }, increment = 5, value = CFG.KnockbackLimit, callback = function(v) CFG.KnockbackLimit = v end })
moveTab:CreateDivider({ text = "Camera" })
moveTab:CreateToggle({ name = "Freecam (WASD + mouse)", value = CFG.Freecam, callback = function(v) CFG.Freecam = v end })
moveTab:CreateSlider({ name = "Freecam Speed", range = { 20, 200 }, increment = 5, value = CFG.FreecamSpeed, callback = function(v) CFG.FreecamSpeed = v end })

-- Tab 5: Raid & Base
local raidTab = window:CreateTab({ name = "Raid & Base" })
raidTab:CreateDivider({ text = "Structure ESP" })
raidTab:CreateToggle({ name = "Structure ESP", value = CFG.StructEsp, callback = function(v) CFG.StructEsp = v end })
raidTab:CreateSlider({ name = "Structure Max Dist", range = { 50, 1500 }, increment = 50, value = CFG.StructMaxDist, suffix = "m", callback = function(v) CFG.StructMaxDist = v end })
raidTab:CreateToggle({ name = "Hide Own Structures", value = CFG.StructHideMine, callback = function(v) CFG.StructHideMine = v end })
raidTab:CreateDropdown({ name = "Tier Filter", options = { "All", "Thatch/Wood", "Stone+", "Metal/Tek" }, value = CFG.StructTier, callback = function(v) CFG.StructTier = v end })

raidTab:CreateDivider({ text = "Actions" })
raidTab:CreateButton({
	name = "Scan Nearby Bases",
	callback = function()
		local root = getRoot()
		local stRoot = workspace:FindFirstChild("BadWaveStructures")
		if not root or not stRoot then
			notify("Raid", "No structures found")
			return
		end
		local byOwner: { [string]: number } = {}
		local total = 0
		for _, reg in ipairs(stRoot:GetChildren()) do
			for _, st in ipairs(reg:GetChildren()) do
				if st:GetAttribute("Uid") then
					local p = getPos(st)
					if p and (p - root.Position).Magnitude <= CFG.StructMaxDist then
						local o = tostring(st:GetAttribute("OwnerName") or st:GetAttribute("Owner") or "unknown")
						byOwner[o] = (byOwner[o] or 0) + 1
						total += 1
					end
				end
			end
		end
		local parts: { string } = {}
		for o, cnt in pairs(byOwner) do
			table.insert(parts, string.format("%s:%d", o, cnt))
		end
		notify("Nearby Bases (" .. tostring(total) .. ")", if #parts > 0 then table.concat(parts, ", ") else "None in range")
	end,
})
raidTab:CreateButton({
	name = "Detonate C4",
	callback = function()
		RemoteDetonate:FireServer()
		notify("Raid", "Detonate fired")
	end,
})

-- Tab 6: Settings
local setTab = window:CreateTab({ name = "Settings" })
setTab:CreateText({ name = "Safety Note", text = "ESP uses Drawing (0 PlayerGui instances). Movement avoids legacy BodyMovers monitored by GuiSentinel." })
setTab:CreateButton({
	name = "Show Live Stats",
	callback = function()
		notify("Stats", string.format("Shots:%d | Melee:%d | Harvests:%d | CachedESP:%d", STATS.redirectedShots, STATS.meleeHits, STATS.harvests, #cachedEntities))
	end,
})
setTab:CreateButton({ name = "Unload Suite", callback = unload })

end -- UI do-block

-- Connections
installHooks()

connectSignal(UserInputService.JumpRequest, function()
	if not isAlive() or not CFG.InfJump then
		return
	end
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if h then
		h:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end)

local function updateTracers(cam: Camera)
	local now = os.clock()
	for i = #tracerActive, 1, -1 do
		local tr = tracerActive[i]
		local life = tracerLife[tr.kind] or 0.12
		if now - tr.born > life then
			table.remove(tracerActive, i)
		end
	end
	local style = CFG.TracerStyle
	-- hide all line slots; each frame redraws only the live ones
	for i = 1, TR.n do
		local l = tracerPool[i]
		if l then l.Visible = false end
	end
	if style == "Beam" then
		local bi = 0
		for _, tr in ipairs(tracerActive) do
			bi = bi + 1
			local slot = TR.beams[bi]
			if slot then
				local life = tracerLife[tr.kind] or 0.12
				local age = math.clamp((now - tr.born) / math.max(life, 0.001), 0, 1)
				slot.p0.CFrame = CFrame.new(tr.from)
				slot.p1.CFrame = CFrame.new(tr.to)
				slot.beam.Color = ColorSequence.new(tracerColors[tr.kind] or tracerColors.arrow)
				slot.beam.Transparency = NumberSequence.new(age)
				slot.beam.Enabled = true
			end
		end
		for i = bi + 1, TR.bp do
			local slot = TR.beams[i]
			if slot then slot.beam.Enabled = false end
		end
		return
	end
	local li = 0
	for _, tr in ipairs(tracerActive) do
		local life = tracerLife[tr.kind] or 0.12
		local age = math.clamp((now - tr.born) / math.max(life, 0.001), 0, 1)
		local col = tracerColors[tr.kind] or tracerColors.arrow
		local a, onA = cam:WorldToViewportPoint(tr.from)
		local b, onB = cam:WorldToViewportPoint(tr.to)
		if onA and onB and a.Z > 0 and b.Z > 0 then
			if style == "Lightning" then
				local K = 6
				local prev = Vector2.new(a.X, a.Y)
				for s = 1, K do
					local t = s / K
					local wp = tr.from:Lerp(tr.to, t)
					local j = (1 - math.abs(2 * t - 1)) * 1.3
					wp = wp + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * j
					local sp, onS = cam:WorldToViewportPoint(wp)
					if onS and sp.Z > 0 and li < TR.n then
						li = li + 1
						local l = tracerPool[li]
						if l then
							l.From = prev
							l.To = Vector2.new(sp.X, sp.Y)
							l.Color = col
							l.Thickness = 1.3
							l.Transparency = age
							l.Visible = true
						end
						prev = Vector2.new(sp.X, sp.Y)
					end
				end
			elseif li < TR.n then
				li = li + 1
				local l = tracerPool[li]
				if l then
					l.From = Vector2.new(a.X, a.Y)
					l.To = Vector2.new(b.X, b.Y)
					l.Color = col
					l.Thickness = tr.kind == "bola" and 2.4 or 1.6
					l.Transparency = age
					l.Visible = true
				end
			end
		end
	end
	for _, slot in pairs(TR.beams) do
		if slot then slot.beam.Enabled = false end
	end
end

local lastHudAt = 0
local hudTextCache: { string } = {}
local hudPosCache: Vector2? = nil
local hudModelRef: Model? = nil

local function hideHud()
	if hudBg then hudBg.Visible = false end
	if hudBorder then hudBorder.Visible = false end
	for _, t in ipairs(hudLines) do
		if t then t.Visible = false end
	end
	table.clear(hudTextCache)
	hudPosCache = nil
	hudModelRef = nil
	lastHudAt = 0
end

local function attrOf(m: Model, names: { string }): any
	for _, n in ipairs(names) do
		local v = m:GetAttribute(n)
		if v ~= nil then
			return v
		end
	end
	return nil
end

local function titleCase(s: string): string
	return (s:gsub("^%l", string.upper))
end

local function updateCreatureHud(cam: Camera, vp: Vector2)
	if not CFG.CreatureHud then
		hideHud()
		return
	end
	local m = currentTarget and currentTarget.model
	if not m or not m:IsA("Model") or type(m:GetAttribute("CreatureId")) ~= "number" then
		hideHud()
		return
	end
	local point = currentTarget.point or currentTarget.part.Position
	local sp, onScreen = cam:WorldToViewportPoint(point)
	if not onScreen or sp.Z <= 0 then
		hideHud()
		return
	end
	-- FOV aware: the card is part of the aim overlay, so it only exists while the creature is
	-- inside the circle the shot engine is actually willing to redirect toward.
	if CFG.CreatureHudFov then
		local centre2 = aimPoint(vp)
		if (Vector2.new(sp.X, sp.Y) - centre2).Magnitude > PSA_CFG.FOVPixels then
			hideHud()
			return
		end
	end

	local now = os.clock()
	local modelChanged = hudModelRef ~= m
	if not modelChanged and now - lastHudAt < 0.2 then
		return
	end
	lastHudAt = now
	hudModelRef = m

	local species = titleCase(tostring(m:GetAttribute("Species") or m.Name))
	local lvl = tonumber(m:GetAttribute("Level") or 1) or 1
	local state = tostring(m:GetAttribute("State") or "")
	local owner = tostring(m:GetAttribute("Owner") or "w")
	local tameId = tonumber(m:GetAttribute("TameId") or 0) or 0
	local torpor = tonumber(m:GetAttribute("Torpor") or 0) or 0
	local maxTorpor = tonumber(m:GetAttribute("MaxTorpor") or 0) or 0
	local cid = tonumber(m:GetAttribute("CreatureId") or 0) or 0
	local hpRow = STATS.creatureHealth[cid]
	local hpText = "HP ?/?"
	if hpRow then
		hpText = string.format("HP %d/%d", math.floor(hpRow[1]), math.floor(hpRow[2]))
	end
	local followName = tostring(attrOf(m, { "FollowingName", "FollowName", "Following" }) or "")
	local followLvl = tostring(attrOf(m, { "FollowingLevel", "FollowLevel" }) or "")
	local status = {}
	if attrOf(m, { "Saddled" }) == true then status[#status+1] = "[SADDLE]" end
	if attrOf(m, { "MateBoosted" }) == true then status[#status+1] = "[MATE]" end
	if attrOf(m, { "ReadyToMate", "CanMate" }) == true then status[#status+1] = "[READY]" end
	if m:GetAttribute("Baby") == true then status[#status+1] = "[BABY]" end
	if state == "Unconscious" then status[#status+1] = "[KO]" end
	if owner ~= "w" then status[#status+1] = "[TAMED]" end
	local root = getRoot()
	local dist = root and math.floor((point - root.Position).Magnitude) or 0

	local lines = {
		string.format("%s  Lv %d", species, lvl),
		if tameId > 0 then string.format("Tamed by %s (T%d)", owner, tameId) else "Wild creature",
		string.format("%s  TOR %.0f/%.0f", hpText, torpor, maxTorpor),
		if followName ~= "" then string.format("Following: %s (Lv %s)", followName, followLvl) else "State: " .. state,
		table.concat(status, " "),
		string.format("[%dm]", dist),
	}
	local w = 300
	local h = 10 + #lines * 20
	local x = math.clamp(sp.X + 20, 6, math.max(6, vp.X - w - 6))
	local y = math.clamp(sp.Y - h - 10, 6, math.max(6, vp.Y - h - 6))
	local pos = Vector2.new(x, y)
	if hudBg then
		if not hudPosCache or (pos - hudPosCache).Magnitude > 1.5 then
			hudBg.Position = pos
			hudBg.Size = Vector2.new(w, h)
			if hudBorder then
				hudBorder.Position = pos
				hudBorder.Size = Vector2.new(w, h)
			end
			for i, t in ipairs(hudLines) do
				if t then
					t.Position = Vector2.new(x + w * 0.5, y + 10 + (i - 1) * 20)
				end
			end
			hudPosCache = pos
		end
		hudBg.Visible = true
	end
	if hudBorder then
		hudBorder.Visible = true
	end
	for i, t in ipairs(hudLines) do
		if t then
			local s = lines[i]
			if s then
				t.Size = if i == 1 then 17 else 13
				t.Color = if i == 1 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(220, 232, 232)
				if hudTextCache[i] ~= s then
					t.Text = s
					hudTextCache[i] = s
				end
				t.Visible = true
			else
				t.Visible = false
			end
		end
	end
end
-- RenderStepped: project cached ESP & aim visuals
connectSignal(RunService.RenderStepped, function()
	if not isAlive() or CFG.PerformanceMode then
		hideAllDrawings()
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)

	-- PSA draws the one FOV circle, the one target dot and the one snapline. This layer only
	-- mirrors its lock for the HUD/triggerbot, so a second line can never appear on screen.
	local psState = getgenv().PSA and getgenv().PSA.state
	local psTarget = psState and psState.target
	if psTarget and psTarget.part and psTarget.part.Parent then
		currentTarget = { model = psTarget.model, part = psTarget.part, point = aimPosition(psTarget), screen = psTarget.screen, dist = psTarget.dist }
	else
		currentTarget = nil
	end

	if not CFG.PerformanceMode then
		updateCreatureHud(cam, vp)
		updateTracers(cam)
	end

	-- Pooled ESP projection at 20 Hz; fully skipped in performance mode
	espFrame += 1
	if not CFG.PerformanceMode and espFrame % 3 == 0 then
	local used = 0
	if CFG.EspEnabled then
		for i = 1, math.min(#cachedEntities, ESP_POOL_SIZE) do
			local ent = cachedEntities[i]
			local inst = ent.inst
			-- Validate every frame against the live instance. A player who left, a character that
			-- respawned, or a dino that died/despawned must drop its box on the next projection
			-- instead of hanging in space until the next timer scan.
			local live: Vector3? = nil
			if inst and inst.Parent then
				if ent.kind == "player" then
					local plr = Players:FindFirstChild(inst.Name)
					if plr and plr.Character == inst then
						local hum = inst:FindFirstChildOfClass("Humanoid")
						if not hum or hum.Health > 0 then
							local head = inst:FindFirstChild("Head")
							live = (head and head:IsA("BasePart") and head.Position) or getPos(inst)
						end
					end
				elseif ent.kind == "creature" then
					if inst:GetAttribute("State") ~= "Dead" then
						live = aimPointOf(inst) or getPos(inst)
					end
				else
					live = getPos(inst)
				end
			end
			if not live then
				continue
			end
			ent.pos = live
			local sp, onScreen = cam:WorldToViewportPoint(live)
			if onScreen and sp.Z > 0 then
				used += 1
				local slot = espPool[used]
				if slot.text then
					if CFG.EspInfo then
						slot.text.Text = ent.label
						slot.text.Position = Vector2.new(sp.X, sp.Y - 18)
						slot.text.Color = ent.color
						slot.text.Visible = true
					else
						slot.text.Visible = false
					end
				end
				if slot.box then
					if (if ent.wantBox == nil then CFG.EspBoxes else ent.wantBox) and ent.isBoxed then
						local sz = math.clamp(1600 / math.max(sp.Z, 1), 12, 90)
						slot.box.Size = Vector2.new(sz * 0.7, sz)
						slot.box.Position = Vector2.new(sp.X - sz * 0.35, sp.Y - sz * 0.5)
						slot.box.Color = ent.color
						slot.box.Visible = true
					else
						slot.box.Visible = false
					end
				end
				if slot.tracer then
					if (if ent.wantTracer == nil then CFG.EspTracers else ent.wantTracer) then
						slot.tracer.From = Vector2.new(vp.X * 0.5, vp.Y)
						slot.tracer.To = Vector2.new(sp.X, sp.Y)
						slot.tracer.Color = ent.color
						slot.tracer.Visible = true
					else
						slot.tracer.Visible = false
					end
				end
			end
		end
	end
	for i = used + 1, ESP_POOL_SIZE do
		local slot = espPool[i]
		if slot.text then
			slot.text.Visible = false
		end
		if slot.box then
			slot.box.Visible = false
		end
		if slot.tracer then
			slot.tracer.Visible = false
		end
	end

	-- Project pooled Structure ESP
	local sUsed = 0
	if CFG.StructEsp then
		for i = 1, math.min(#cachedStructs, STRUCT_POOL_SIZE) do
			local st = cachedStructs[i]
			local sp, onScreen = cam:WorldToViewportPoint(st.pos)
			if onScreen and sp.Z > 0 then
				sUsed += 1
				local t = structPool[sUsed]
				if t then
					t.Text = string.format("%s [%dm]", st.label, math.floor(st.dist))
					t.Position = Vector2.new(sp.X, sp.Y)
					t.Color = st.color
					t.Visible = true
				end
			end
		end
	end
	for i = sUsed + 1, STRUCT_POOL_SIZE do
		if structPool[i] then
			structPool[i].Visible = false
		end
	end
	end
end)

-- Heartbeat: apply movement overrides & throttled background scanners
local lastEspScan = 0
local lastLightAt = 0
local lastHarvestAt = 0
local lastMeleeAt = 0
local lastAuraAt = 0
local lastPickupAt = 0
local lastDrinkAt = 0
local lastSprintAt = 0
local lastTameAt = 0
local lastClaimId: number? = nil
local lastFeedAt = 0
local feedOptionIdx = 1
local activeTameId: number? = nil
local nodeCache: { { id: number, type: string, pos: Vector3, pick: boolean } } = {}
local lastNodeScan = 0
local dropCache: { { inst: Instance, id: number?, item: any, pos: Vector3 } } = {}
local lastDropScan = 0
local pickupShape = 0

local function refreshNodeCache(now: number)
	if now - lastNodeScan < 0.8 then
		return
	end
	lastNodeScan = now
	table.clear(nodeCache)
	local rn = workspace:FindFirstChild("ResourceNodes")
	if not rn then
		return
	end
	for _, d in ipairs(rn:GetDescendants()) do
		if d:IsA("Model") and d:GetAttribute("Alive") ~= false then
			local id = tonumber(d:GetAttribute("NodeId"))
			local nt = tostring(d:GetAttribute("NodeType") or "")
			local p = getPos(d)
			if id and nt ~= "" and p then
				nodeCache[#nodeCache + 1] = { id = id, type = nt, pos = p, pick = PICK_TYPES[nt] == true }
			end
		end
	end
end

local function refreshDropCache(now: number)
	if now - lastDropScan < 0.5 then
		return
	end
	lastDropScan = now
	table.clear(dropCache)
	local roots: { Instance } = { workspace }
	for _, name in ipairs({ "BadWaveDrops", "WorldLoot", "SupplyDrops", "BadWaveContainers" }) do
		local f = workspace:FindFirstChild(name)
		if f then
			roots[#roots + 1] = f
		end
	end
	for _, root in ipairs(roots) do
		for _, o in ipairs(root:GetChildren()) do
			if o ~= LP.Character and not o:IsA("Folder") then
				local item = o:GetAttribute("Item") or o:GetAttribute("ItemId")
				local id = tonumber(o:GetAttribute("DropId") or o:GetAttribute("PickupId"))
				local p = getPos(o)
				if p and (type(item) == "string" or id) then
					dropCache[#dropCache + 1] = { inst = o, id = id, item = item, pos = p }
				end
			end
		end
	end
end

local function findCreatureForTame(myPos: Vector3): Model?
	local folder = workspace:FindFirstChild("BadWaveCreatures")
	if not folder then
		return nil
	end
	local best: Model? = nil
	local bestDist = CFG.TameRange
	for _, cr in ipairs(folder:GetChildren()) do
		if cr:IsA("Model") and tostring(cr:GetAttribute("State") or "") ~= "Dead" then
			local cid = tonumber(cr:GetAttribute("CreatureId"))
			local p = getPos(cr)
			if p and cid then
				local d = (p - myPos).Magnitude
				-- stick to the creature already being knocked out so torpor accumulates
				if activeTameId == cid then
					d -= CFG.TameRange
				end
				if d < bestDist then
					bestDist = d
					best = cr
				end
			end
		end
	end
	return best
end

local function feedArgFor(model: Model): string
	local species = tostring(model:GetAttribute("Species") or "")
	local ok, list = pcall(function()
		return require(ReplicatedStorage.BadWave.Shared.TameFeedRules).options(species)
	end)
	if ok and type(list) == "table" and #list > 0 then
		feedOptionIdx = ((feedOptionIdx - 1) % #list) + 1
		local opt = list[feedOptionIdx]
		if type(opt) == "table" and type(opt.arg) == "string" then
			return opt.arg
		end
	end
	return "auto"
end

local depositShape = 0
local lastDepositAt = 0
local foodCache: { [string]: string } = {}
local slotCacheAt = 0
local slotCacheItem = ""
local slotCacheSlot: number? = nil

-- highest-value food the species actually accepts, from the game's own feed rules
local function bestFoodFor(model: Model): string
	local species = tostring(model:GetAttribute("Species") or "")
	if foodCache[species] then
		return foodCache[species]
	end
	local ok, item = pcall(function()
		local shared = ReplicatedStorage.BadWave.Shared
		local defs = require(shared.CreatureDefs)
		local rules = require(shared.TameFeedRules)
		local def = if type(defs.get) == "function" then defs.get(species) else nil
		if not def then
			return nil
		end
		local best: any = nil
		for _, f in ipairs(rules.foods(def) or {}) do
			if type(f) == "table" and type(f.item) == "string" then
				if not best or (tonumber(f.food) or 0) > (tonumber(best.food) or 0) then
					best = f
				end
			end
		end
		return best and best.item or nil
	end)
	if ok and type(item) == "string" then
		foodCache[species] = item
		return item
	end
	foodCache[species] = "auto"
	return "auto"
end

-- find the item's slot in the player's inventory snapshot
local function slotForItem(item: string): number?
	local now = os.clock()
	if item == slotCacheItem and now - slotCacheAt < 0.5 then
		return slotCacheSlot
	end
	slotCacheItem = item
	slotCacheAt = now
	local ok, snap = pcall(function()
		return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
	end)
	if not ok or type(snap) ~= "table" or type(snap.c) ~= "table" then
		return nil
	end
	local function scan(t: any, depth: number): number?
		if type(t) ~= "table" or depth > 3 then
			return nil
		end
		if t.i == item and type(t.s) == "number" then
			return t.s
		end
		for _, v in pairs(t) do
			local found = scan(v, depth + 1)
			if found then
				return found
			end
		end
		return nil
	end
	slotCacheSlot = scan(snap.c, 0)
	return slotCacheSlot
end

local bowSlotCache: number? = nil
local bowSlotAt = 0
local function bowSlotFor(): number?
	if bowSlotCache and os.clock() - bowSlotAt < 1 then
		return bowSlotCache
	end
	bowSlotAt = os.clock()
	bowSlotCache = nil
	local ok, snap = pcall(function()
		return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
	end)
	if not ok or type(snap) ~= "table" then
		return nil
	end
	local function scan(t: any, depth: number): number?
		if type(t) ~= "table" or depth > 3 then
			return nil
		end
		if type(t.i) == "string" and type(t.s) == "number" and
			(t.i:find("bow") or t.i:find("crossbow")) then
			return t.s
		end
		for _, v in pairs(t) do
			local f = scan(v, depth + 1)
			if f then
				return f
			end
		end
		return nil
	end
	bowSlotCache = scan(snap.c or snap, 0)
	return bowSlotCache
end

-- deposit the best food straight into the tame container; rotate arg shapes until one lands
local function depositBestFood(model: Model, item: string, now: number): boolean
	if now - lastDepositAt < 0.18 then
		return false
	end
	lastDepositAt = now
	local box = tonumber(model:GetAttribute("TameContainerId"))
	if not box then
		return false
	end
	depositShape = (depositShape % 4) + 1
	local slot = slotForItem(item) or 1
	pcall(function()
		STATS.deposits += 1
		if depositShape == 1 and RemoteMoveItem then
			RemoteMoveItem:FireServer(-1, slot, box, 1, 1)
		elseif depositShape == 2 and RemoteMoveItem then
			RemoteMoveItem:FireServer(slot, box, 1)
		elseif depositShape == 3 and RemoteContainerAction then
			RemoteContainerAction:FireServer(box, "deposit", slot, 1)
		elseif RemoteContainerAction then
			RemoteContainerAction:FireServer(box, "deposit", item, 1)
		end
	end)
	return true
end

-- adaptive speed: base comes from the game's own config, then level/burden/posture scale it
local baseWalkSpeed = 16
pcall(function()
	local B = require(ReplicatedStorage.BadWave.Shared.Config.Balance)
	baseWalkSpeed = tonumber(B.Movement and B.Movement.WalkSpeed) or 16
end)
local curSpeed = baseWalkSpeed
local speedPenaltyUntil = 0
local lastRootPos: Vector3? = nil
local lastSpeedTick = os.clock()

local function speedStateOf(h: Humanoid): string
	if h.Crouching then
		return "crouch"
	end
	if h:GetAttribute("Sprinting") == true or LP:GetAttribute("Sprinting") == true then
		return "run"
	end
	return h.MoveDirection.Magnitude > 0.6 and "walk" or "idle"
end

local function updateAutoSpeed()
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if not h or not root or not root:IsA("BasePart") then
		lastRootPos = nil
		return
	end
	local now = os.clock()
	local dt = math.clamp(now - lastSpeedTick, 0.001, 0.1)
	lastSpeedTick = now

	-- a snapback shows up as a position jump far larger than the speed we asked for
	if lastRootPos and not CFG.AntiSnapback then
		local jump = (root.Position - lastRootPos).Magnitude
		if jump > math.max(4, curSpeed * dt * 2.5) then
			speedPenaltyUntil = now + 0.7
			curSpeed = baseWalkSpeed
		end
	end
	lastRootPos = root.Position

	if now < speedPenaltyUntil then
		if h.WalkSpeed ~= baseWalkSpeed then
			h.WalkSpeed = baseWalkSpeed
		end
		return
	end

	local level = tonumber(LP:GetAttribute("Level") or ch:GetAttribute("Level")) or 1
	local weight = tonumber(LP:GetAttribute("Weight") or ch:GetAttribute("Weight") or LP:GetAttribute("InventoryWeight")) or 0
	local state = speedStateOf(h)
	local levelGain = math.clamp(1 + (level - 1) * CFG.SpeedLevelGain, 1, 3)
	local weightDrag = 1 / (1 + math.max(weight, 0) / CFG.SpeedWeightRef * CFG.SpeedWeightDrag)
	local stateMult = if state == "crouch" then CFG.SpeedCrouchMult
		elseif state == "run" then CFG.SpeedRunMult
		elseif state == "walk" then 1 else 0.9
	local boost = if state == "idle" then 1 else CFG.SpeedBoost
	local target = math.clamp(baseWalkSpeed * levelGain * weightDrag * stateMult * boost, 4, 220)
	local step = CFG.SpeedRamp * dt
	curSpeed += math.clamp(target - curSpeed, -step, step)
	if math.abs(h.WalkSpeed - curSpeed) > 0.05 then
		h.WalkSpeed = curSpeed
	end
end

connectSignal(RunService.PostSimulation, function()
	if not unloaded and CFG.AutoSpeed then
		pcall(updateAutoSpeed)
	end
end)

connectSignal(RunService.Heartbeat, function()
	if not isAlive() then
		return
	end
	local now = os.clock()

	-- Movement
	local ch = LP.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if h then
		if CFG.SpeedEnabled and not CFG.AutoSpeed and h.WalkSpeed ~= CFG.WalkSpeed then
			h.WalkSpeed = CFG.WalkSpeed
		end
		if CFG.JumpEnabled and h.JumpPower ~= CFG.JumpPower then
			h.JumpPower = CFG.JumpPower
		end
		-- Anti-slow: the server applies slow by dropping WalkSpeed; restore the last speed the game
		-- let us keep and clear the matching debuff attributes. When a speed override is already
		-- running this is redundant but harmless.
		if CFG.AntiSlow then
			if not CFG.AutoSpeed and not CFG.SpeedEnabled then
				if h.WalkSpeed >= 1 then
					if h.WalkSpeed < STATS.goodSpeed - 0.75 then
						h.WalkSpeed = STATS.goodSpeed
					else
						STATS.goodSpeed = h.WalkSpeed
					end
				end
			end
			if h:GetAttribute("Slowed") ~= nil then pcall(function() h:SetAttribute("Slowed", nil) end) end
			if h:GetAttribute("Slow") ~= nil then pcall(function() h:SetAttribute("Slow", nil) end) end
		end
		if CFG.AutoSprint and h.MoveDirection.Magnitude > 0.1 and now - lastSprintAt >= 0.4 then
			lastSprintAt = now
			pcall(function()
				RemoteSetSprint:FireServer(true)
			end)
		end
	end
	-- Fall damage is computed from impact velocity server-side. Clamping the terminal fall speed
	-- is the only client-legal lever: it does not stop the game's own damage formula, but on a
	-- velocity-scaled one it keeps the impact under the threshold.
	if CFG.NoFallDamage and root and root:IsA("BasePart") then
		local v = root.AssemblyLinearVelocity
		if v.Y < -55 then
			root.AssemblyLinearVelocity = Vector3.new(v.X, -55, v.Z)
		end
	end

	-- ESP cache refresh (skipped in performance mode)
	if not CFG.PerformanceMode and now - lastEspScan >= CFG.EspRefresh then
		lastEspScan = now
		pcall(refreshEspCache)
	end

	if not root or not root:IsA("BasePart") then
		return
	end
	local myPos = root.Position

	-- Kill aura: fire the game's own weapon packet at the resolved head
	if CFG.KillAura and now - lastAuraAt >= CFG.AuraGap then
		lastAuraAt = now
		local t = currentTarget or findAimTarget()
		if t and t.part and t.part.Parent then
			local delta = (t.point or t.part.Position) - myPos
			local dir = delta.Magnitude > 0.01 and delta.Unit or Vector3.new(0, 0, -1)
			if dir.Magnitude <= CFG.AuraRange then
				local slot = tonumber(LP:GetAttribute("EquippedSlot")) or 1
				local shotId = math.floor(os.clock() * 1000000)
				local ts = workspace:GetServerTimeNow()
				pcall(function()
					-- Pick the remote the held weapon actually uses. A bow going out as FireGun is
					-- exactly the mismatch that spammed FireGun at 15/s from a bow slot.
					local rdef = heldRanged(slot)
					local heldBow = rdef and (rdef.speedMin or 0) > 0
					local useBow
					if CFG.AuraWeapon == "Bow" then
						useBow = true
					elseif CFG.AuraWeapon == "Gun" then
						useBow = false
					else
						useBow = heldBow == true
					end
					if useBow and RemoteFire then
						RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, 1, shotId, ts)
					elseif RemoteFireGun then
						RemoteFireGun:FireServer(slot, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, true, shotId, ts)
					elseif RemoteFire then
						RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
							dir.X, dir.Y, dir.Z, 1, shotId, ts)
					end
				end)
				STATS.redirectedShots += 1
			end
		end
	end

	-- Bow rapid fire (standalone when kill aura is off)
	if CFG.BowRapidFire and not CFG.KillAura and RemoteFire and now - lastAuraAt >= CFG.AuraGap then
		lastAuraAt = now
		local t = currentTarget or findAimTarget()
		if t and t.part and t.part.Parent then
			local slot = bowSlotFor() or tonumber(LP:GetAttribute("EquippedSlot")) or 1
			local p = t.point or t.part.Position
			pcall(function()
				RemoteFire:FireServer(slot, 1, myPos.X, myPos.Y, myPos.Z,
					(p - myPos).Unit.X, (p - myPos).Unit.Y, (p - myPos).Unit.Z,
					1, math.floor(os.clock() * 1000000), workspace:GetServerTimeNow())
			end)
			STATS.redirectedShots += 1
		end
	end

	-- Auto tame: fire tranq darts until unconscious, then claim and feed
	if CFG.AutoTame and now - lastTameAt >= CFG.TameGap then
		lastTameAt = now
		local cr = findCreatureForTame(myPos)
		if cr then
			local cid = tonumber(cr:GetAttribute("CreatureId"))
			local state = tostring(cr:GetAttribute("State") or "")
			STATS.tameTargetId = cid or 0
			STATS.tameTargetState = state
			local part = getAimPart(cr)
			local aimPos = aimPointOf(cr) or (part and part.Position)
			if cid and aimPos then
				activeTameId = cid
				local tameTarget: AimTarget = {
					model = cr, part = part or cr, point = aimPos, label = "Tame", screen = Vector2.new(),
				}
				if state == "Unconscious" then
					local best = bestFoodFor(cr)
					if CFG.AutoDepositFood then
						depositBestFood(cr, best, now)
					end
					if lastClaimId ~= cid then
						lastClaimId = cid
						STATS.knockouts += 1
						if RemoteTameAction then
							pcall(function() RemoteTameAction:FireServer(cid, "claimTame", true) end)
							STATS.claims += 1
						end
					end
					if now - lastFeedAt >= 0.8 and RemoteTameAction then
						lastFeedAt = now
						pcall(function() RemoteTameAction:FireServer(cid, "feed", best) end)
						STATS.feeds += 1
					end
				elseif state ~= "Dead" and RemoteFire then
					local delta = aimPos - myPos
					if delta.Magnitude <= CFG.TameRange and delta.Magnitude > 0.05 then
						local dir = delta.Unit
						local slot = bowSlotFor() or tonumber(LP:GetAttribute("EquippedSlot")) or 1
						overrideTarget = tameTarget
						pcall(function()
							RemoteFire:FireServer(slot, 2, myPos.X, myPos.Y, myPos.Z,
								dir.X, dir.Y, dir.Z, 1,
								math.floor(os.clock() * 1000000), workspace:GetServerTimeNow())
						end)
						overrideTarget = nil
						STATS.tameShots += 1
					end
				end
			end
		end
	end

	-- Auto Harvest: cached node list, then only nearest-node math per tick
	if CFG.AutoHarvest and now - lastHarvestAt >= CFG.HarvestGap then
		lastHarvestAt = now
		refreshNodeCache(now)
		local bestNodeId: number? = nil
		local bestPick = false
		local bestDist = CFG.HarvestRange
		for _, node in ipairs(nodeCache) do
			local okMode = CFG.HarvestMode == "All"
				or (CFG.HarvestMode == "Pickables Only" and node.pick)
				or (CFG.HarvestMode == "Trees & Rocks" and (node.type == "Tree" or node.type == "Rock" or node.type == "FlintRock" or node.type == "RiverRock"))
				or (CFG.HarvestMode == "Rare Ores" and (node.type == "MetalRock" or node.type == "RichMetalRock" or node.type == "CrystalRock" or node.type == "ObsidianRock" or node.type == "SulfurRock" or node.type == "OilRock"))
			if okMode then
				local d = (node.pos - myPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestNodeId = node.id
					bestPick = node.pick
				end
			end
		end
		if bestNodeId then
			STATS.harvests += 1
			pcall(function()
				RemoteHarvest:FireServer(bestNodeId, bestPick)
			end)
		end
	end

	-- Auto Pickup: ground drops, eggs, item bags. Rotate arg shapes until one lands.
	if CFG.AutoPickup and now - lastPickupAt >= CFG.PickupGap then
		lastPickupAt = now
		refreshDropCache(now)
		pickupShape = (pickupShape % 3) + 1
		for _, drop in ipairs(dropCache) do
			if (drop.pos - myPos).Magnitude <= CFG.HarvestRange then
				pcall(function()
					if pickupShape == 1 then
						RemotePickUpItem:FireServer(drop.inst)
					elseif pickupShape == 2 and drop.id then
						RemotePickUpItem:FireServer(drop.id)
					elseif drop.item then
						RemotePickUpItem:FireServer(drop.inst, drop.item)
					end
				end)
				STATS.pickups += 1
				break
			end
		end
		local eggs = workspace:FindFirstChild("BadWaveEggs")
		if eggs then
			for _, e in ipairs(eggs:GetChildren()) do
				local eid = tonumber(e:GetAttribute("EggId"))
				local p = getPos(e)
				if eid and p and (p - myPos).Magnitude <= 16 then
					pcall(function() RemoteEggAction:FireServer("pickup", eid, "") end)
					STATS.pickups += 1
					break
				end
			end
		end
		local conts = workspace:FindFirstChild("BadWaveContainers")
		if conts then
			for _, ct in ipairs(conts:GetChildren()) do
				local cid = tonumber(ct:GetAttribute("ContainerId"))
				local p = getPos(ct)
				if cid and ct.Name == "ItemBag" and p and (p - myPos).Magnitude <= 14 then
					pcall(function() RemotePickUpAll:FireServer(cid) end)
					STATS.pickups += 1
					break
				end
			end
		end
	end
	-- Melee Aura
	if CFG.MeleeAura and now - lastMeleeAt >= 0.25 then
		lastMeleeAt = now
		local bestKind: string? = nil
		local bestId: number? = nil
		local bestPos: Vector3? = nil
		local bestDist = CFG.MeleeRange

		if CFG.MeleeTargetMode == "Creatures" or CFG.MeleeTargetMode == "Both" then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, cr in ipairs(folder:GetChildren()) do
					local cid = tonumber(cr:GetAttribute("CreatureId"))
					if cid and cr:GetAttribute("State") ~= "Dead" then
						local p = getPos(cr)
						if p then
							local d = (p - myPos).Magnitude
							if d < bestDist then
								bestDist = d
								bestKind = "creature"
								bestId = cid
								bestPos = p
							end
						end
					end
				end
			end
		end

		if CFG.MeleeTargetMode == "Players" or CFG.MeleeTargetMode == "Both" then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then
					local h2 = plr.Character:FindFirstChildOfClass("Humanoid")
					local p = getPos(plr.Character)
					if (not h2 or h2.Health > 0) and p then
						local d = (p - myPos).Magnitude
						if d < bestDist then
							bestDist = d
							bestKind = "survivor"
							bestId = plr.UserId
							bestPos = p
						end
					end
				end
			end
		end

		if bestKind and bestId and bestPos then
			local delta = bestPos - myPos
			local dir = if delta.Magnitude > 0.01 then delta.Unit else Vector3.new(0, 0, -1)
			STATS.meleeHits += 1
			pcall(function()
				RemoteStrike:FireServer(bestKind, bestId, dir.X, dir.Y, dir.Z, bestDist)
			end)
		end
	end

	-- Auto Drink
	if CFG.AutoDrink and now - lastDrinkAt >= 2.0 then
		local water = tonumber(LP:GetAttribute("Water"))
		if water and water < 60 then
			lastDrinkAt = now
			pcall(function()
				RemoteDrink:FireServer()
			end)
		end
	end
end)

getgenv().BadWaveSuite = {
	cfg = CFG,
	stats = STATS,
	unload = unload,
	__rawUnload = unload, -- identity token so a stale generation's teardown never clears the live global
	esp = function()
		local n, p, c = 0, 0, 0
		for _, e in ipairs(cachedEntities) do
			n += 1
			if e.kind == "player" then p += 1 elseif e.kind == "creature" then c += 1 end
		end
		return { total = n, players = p, creatures = c, pool = ESP_POOL_SIZE }
	end,
}

notify("Bad Wave Suite", "Loaded with Rayfield Gen2 | RightShift toggles menu")

-- ================= EXTRA MODULES (merged into unified suite) =================
do
	-- State folded into EX so this block declares only one table, not a dozen locals. The injector
	-- counts every live local against a 200 ceiling, and this block sits at the tail where the
	-- baseline is already highest.
	local EX = {
		Triggerbot = false, TriggerGap = 0.14, TriggerRadius = 45,
		Watermark = true, ConfigFile = "PRIMAL_config.txt",
		conns = {}, highlights = {}, lastTrigger = 0, lastWatermark = 0, lastChams = 0,
		charging = false, chargeStart = 0,
		wm = makeDrawing("Text"),
	}
	if EX.wm then EX.wm.Size = 13 EX.wm.Outline = true EX.wm.Color = Color3.fromRGB(160, 255, 200) EX.wm.Visible = false end

	-- VirtualInputManager drives the game's own click path, so a bow actually draws and a gun
	-- actually fires through RangedController. A synthetic FireServer skips the draw state and is
	-- what leaves a bow shot with no charge. Every send is guarded; some executors lack the service.
	EX.vim = nil
	pcall(function() EX.vim = game:GetService("VirtualInputManager") end)
	EX.mouseDown = function(down: boolean): boolean
		if not EX.vim then return false end
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
		local ok = pcall(function()
			EX.vim:SendMouseButtonEvent(math.floor(vp.X * 0.5), math.floor(vp.Y * 0.5), 1, down, nil)
		end)
		return ok
	end

	-- Which hotbar slot is equipped, and is it a bow? Resolved from the game's own snapshot rather
	-- than a name guess so a crossbow counts and a rifle does not.
	EX.heldIsBow = function(): boolean
		local ok, snap = pcall(function()
			return require(ReplicatedStorage.BadWave.Client.InventoryUI).snapshot()
		end)
		if not ok or type(snap) ~= "table" or type(snap.c) ~= "table" then
			return bowSlotFor() ~= nil
		end
		local slot = tonumber(LP:GetAttribute("EquippedSlot")) or tonumber(snap.active)
		local id: string? = nil
		if not slot then return bowSlotFor() ~= nil end
		local function scan(t: any, depth: number)
			if type(t) ~= "table" or depth > 3 or id then return end
			if t.s == slot and type(t.i) == "string" then id = t.i return end
			for _, v in pairs(t) do scan(v, depth + 1) end
		end
		scan(snap.c, 0)
		if not id then return false end
		return (id:find("bow") or id:find("crossbow")) ~= nil
	end

	EX.cleanup = function()
		for _, c in ipairs(EX.conns) do pcall(function() c:Disconnect() end) end
		table.clear(EX.conns)
		if EX.charging then pcall(EX.mouseDown, false) EX.charging = false end
		if EX.wm then pcall(function() EX.wm:Remove() end) end
		for _, h in pairs(EX.highlights) do pcall(function() h:Destroy() end) end
		table.clear(EX.highlights)
	end

	EX.updateChams = function()
		local wanted = {}
		if CFG.ChamsPlayers then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP and plr.Character then wanted[plr.Character] = CFG.ChamsPlayerColor end
			end
		end
		if CFG.ChamsCreatures then
			local folder = workspace:FindFirstChild("BadWaveCreatures")
			if folder then
				for _, m in ipairs(folder:GetChildren()) do
					if m:IsA("Model") and m:GetAttribute("State") ~= "Dead" then wanted[m] = CFG.ChamsCreatureColor end
				end
			end
		end
		for model, col in pairs(wanted) do
			local h = EX.highlights[model]
			if not h then
				pcall(function()
					h = Instance.new("Highlight")
					h.FillTransparency = math.clamp(CFG.ChamsFill, 0, 1)
					h.OutlineTransparency = 0.1
					local okH, hh = pcall(function() return gethui and gethui() end)
				h.Parent = (okH and hh) or LP:FindFirstChildOfClass("PlayerGui")
					EX.highlights[model] = h
				end)
			end
			if h then pcall(function() h.Adornee = model h.FillColor = col h.OutlineColor = col end) end
		end
		for model, h in pairs(EX.highlights) do
			if not wanted[model] or not model.Parent then pcall(function() h:Destroy() end) EX.highlights[model] = nil end
		end
	end

	-- Triggerbot: guns click instantly; bows hold the click for a full draw then release, so the
	-- game's RangedController builds a max-power Fire packet instead of a dry tap.
	table.insert(EX.conns, RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local cam = workspace.CurrentCamera
		local t = currentTarget
		local inRange = false
		if t and t.screen and cam then
			inRange = (t.screen - Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)).Magnitude <= EX.TriggerRadius
		end
		if EX.Triggerbot then
			local bow = EX.heldIsBow()
			if bow then
				if inRange then
					if not EX.charging then
						if now - EX.lastTrigger >= EX.TriggerGap and EX.mouseDown(true) then
							EX.charging = true
							EX.chargeStart = now
						end
					elseif now - EX.chargeStart >= CFG.TriggerBowCharge then
						EX.mouseDown(false)
						EX.charging = false
						EX.lastTrigger = now
					end
				elseif EX.charging then
					EX.mouseDown(false)
					EX.charging = false
				end
			else
				if EX.charging then EX.mouseDown(false) EX.charging = false end
				if inRange and now - EX.lastTrigger >= EX.TriggerGap then
					EX.lastTrigger = now
					EX.mouseDown(true)
					task.defer(function() pcall(EX.mouseDown, false) end)
				end
			end
		elseif EX.charging then
			EX.mouseDown(false)
			EX.charging = false
		end

		if (CFG.ChamsPlayers or CFG.ChamsCreatures) then
			if now - EX.lastChams >= 0.4 then
				EX.lastChams = now
				pcall(EX.updateChams)
			end
		elseif next(EX.highlights) ~= nil then
			for _, h in pairs(EX.highlights) do pcall(function() h:Destroy() end) end
			table.clear(EX.highlights)
		end

		if EX.Watermark and EX.wm then
			local wdt = now - EX.lastWatermark
			if wdt >= 0.5 then
				EX.lastWatermark = now
				local ping = "?"
				pcall(function() ping = tostring(math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue())) end)
				EX.wm.Text = string.format("PRIMAL EVOLVED  |  FPS %d  |  PING %s  |  TARGET %s", math.floor(1 / math.max(wdt, 0.001)), ping, currentTarget and currentTarget.label or "-")
				EX.wm.Position = Vector2.new(8, 8)
				EX.wm.Visible = true
			end
		end
	end))

	EX.saveConfig = function()
		if type(writefile) ~= "function" then return false end
		local lines = {}
		for k, v in pairs(CFG) do
			if type(v) == "boolean" or type(v) == "number" then lines[#lines + 1] = k .. "=" .. tostring(v) end
		end
		pcall(function() writefile(EX.ConfigFile, table.concat(lines, "\n")) end)
		return true
	end
	EX.loadConfig = function()
		if type(readfile) ~= "function" then return false end
		local ok, data = pcall(readfile, EX.ConfigFile)
		if not ok or type(data) ~= "string" then return false end
		for line in data:gmatch("[^\r\n]+") do
			local k, v = line:match("^([%w_]+)=(.*)$")
			if k and CFG[k] ~= nil then
				if v == "true" then CFG[k] = true elseif v == "false" then CFG[k] = false else CFG[k] = tonumber(v) or CFG[k] end
			end
		end
		return true
	end

	if windowRef then
		local tab = windowRef:CreateTab({ name = "Extra Modules" })
		tab:CreateDivider({ text = "Combat" })
		tab:CreateToggle({ name = "Triggerbot", value = EX.Triggerbot, callback = function(v) EX.Triggerbot = v end })
		tab:CreateSlider({ name = "Trigger Radius", range = { 10, 150 }, increment = 5, value = EX.TriggerRadius, suffix = "px", callback = function(v) EX.TriggerRadius = v end })
		tab:CreateSlider({ name = "Bow Charge Time", range = { 0.2, 2.0 }, increment = 0.05, value = CFG.TriggerBowCharge, suffix = "s", callback = function(v) CFG.TriggerBowCharge = v end })
		tab:CreateDivider({ text = "Visuals" })
		tab:CreateToggle({ name = "Watermark", value = EX.Watermark, callback = function(v) EX.Watermark = v if not v and EX.wm then EX.wm.Visible = false end end })
		tab:CreateButton({ name = "Teleport To Target", callback = function()
			local t = currentTarget
			local root = getRoot()
			if t and root and t.point then pcall(function() root.CFrame = CFrame.new(t.point + Vector3.new(0, 3, 0)) end) end
		end })
		tab:CreateDivider({ text = "Config" })
		tab:CreateButton({ name = "Save Config", callback = function() notify("Config", EX.saveConfig() and "saved" or "unavailable") end })
		tab:CreateButton({ name = "Load Config", callback = function() notify("Config", EX.loadConfig() and "loaded" or "unavailable") end })
	end

	local S = getgenv().BadWaveSuite
	if S and type(S.unload) == "function" then
		local old = S.unload
		S.unload = function()
			EX.cleanup()
			pcall(old)
		end
	end
end
end
__mod_Progression()

