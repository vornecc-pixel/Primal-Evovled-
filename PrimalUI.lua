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
        local tab = { name = name, sections = {}, active = false }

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
-- Demo usage
--==================================================
local window = ui:Window({
    title = "overtonight.ovx",
    size = Vector2.new(832, 475),
    toggleKey = Enum.KeyCode.Insert,
})

local tabCombat   = window:Tab("Combat")
local tabVisuals  = window:Tab("Visuals")
local tabMisc     = window:Tab("Misc")
local tabSettings = window:Tab("Settings")

-------------------- COMBAT --------------------
local aimbotSec = tabCombat:Section("Aimbot", "left")
local triggerSec = tabCombat:Section("Triggerbot", "right")

aimbotSec:Toggle({
    title = "Enable Aimbot", flag = "AimbotEnabled",
    tooltip = "Locks your aim onto the selected bone",
    callback = function(state) print("Aimbot:", state) end,
}):ColorPicker({
    flag = "AimbotColor", default = Color3.fromRGB(255, 0, 0),
    callback = function(color) print("Aimbot color:", color) end,
})

aimbotSec:Slider({
    title = "Aimbot FOV", min = 1, max = 360, default = 30, flag = "AimbotFOV",
    callback = function(value) print("FOV set to:", value) end,
})

aimbotSec:Slider({
    title = "Smoothness", min = 1, max = 100, default = 12, flag = "AimbotSmooth",
    callback = function(value) print("Smoothness:", value) end,
})

local silentAim = aimbotSec:Toggle({
    title = "Silent Aim", flag = "SilentAim",
    callback = function(state) print("Silent Aim:", state) end,
})
silentAim:Keybind({ default = Enum.KeyCode.Q, bindType = "Toggle", flag = "SilentAimKey" })

triggerSec:Toggle({
    title = "Enable Triggerbot", flag = "Triggerbot",
    callback = function(state) print("Triggerbot:", state) end,
}):Keybind({ default = Enum.KeyCode.X, bindType = "Hold", flag = "TriggerKey" })

triggerSec:Dropdown({
    title = "Aimbot Bone", options = { "Head", "Torso", "Random" }, default = "Head", flag = "AimbotBone",
    callback = function(option) print("Selected bone:", option) end,
})

triggerSec:MultiDropdown({
    title = "Target Selection", options = { "Enemies", "Teammates", "NPCs" },
    default = { "Enemies" }, flag = "TargetSelection",
    callback = function(opts) print("Targets:", table.concat(opts, ", ")) end,
})

triggerSec:Keybind({
    title = "Panic Key", default = Enum.KeyCode.P, flag = "PanicKey",
    callback = function(key) print("Panic!", key) end,
})

-------------------- VISUALS --------------------
local espSec   = tabVisuals:Section("ESP", "left")
local worldSec = tabVisuals:Section("World", "right")

espSec:Toggle({ title = "Enable ESP", flag = "ESP", callback = function(s) print("ESP:", s) end })
    :ColorPicker({ flag = "ESPColor", default = Color3.fromRGB(255, 0, 0) })
espSec:Toggle({ title = "Box ESP", flag = "BoxESP" })
espSec:Toggle({ title = "Name ESP", flag = "NameESP" })
espSec:ColorPicker({ title = "Tracer Color", flag = "TracerColor", default = Color3.fromRGB(91, 134, 198) })

worldSec:Slider({ title = "Field of View", min = 70, max = 120, default = 90, suffix = "°", flag = "WorldFOV" })
worldSec:Toggle({ title = "Fullbright", flag = "Fullbright" })

-------------------- MISC --------------------
local moveSec = tabMisc:Section("Movement", "left")

moveSec:Toggle({ title = "Fly", flag = "Fly" })
    :Keybind({ default = Enum.KeyCode.F, flag = "FlyKey" })
moveSec:Slider({ title = "Fly Speed", min = 16, max = 300, default = 50, flag = "FlySpeed" })
moveSec:Toggle({ title = "No Clip", flag = "NoClip" })
    :Keybind({ default = Enum.KeyCode.N, flag = "NoClipKey" })

local utilSec = tabMisc:Section("Utilities", "right")
utilSec:Button({ title = "Test Button", callback = function()
    ui:Notify({ Title = "Test", Text = "Button clicked!", Type = "info" })
end })
utilSec:TextBox({ title = "Player Name", placeholder = "Enter player name...", flag = "PlayerName",
    callback = function(text) print("Player:", text) end })

-------------------- SETTINGS --------------------
local configSec = tabSettings:Section("Configs", "left")
local menuSec   = tabSettings:Section("Menu", "right")

local configNameBox = configSec:TextBox({ title = "Config Name", placeholder = "Enter config name..." })
local configList = configSec:Dropdown({ title = "Config List", options = ui:ListConfigs() })

local function selectedConfig()
    local name = configNameBox:Get()
    if name == "" then name = configList:Get() end
    if name == "" or name == "None" then name = "default" end
    return name
end

configSec:Button({ title = "Save Config", callback = function()
    local name = selectedConfig()
    if ui:SaveConfig(name) then
        configList:RefreshOptions(ui:ListConfigs())
        configList:Set(name, true)
        ui:Notify({ Title = "Configs", Text = "Saved '" .. name .. "'", Type = "success" })
    else
        ui:Notify({ Title = "Configs", Text = "Failed to save '" .. name .. "'", Type = "error" })
    end
end })

configSec:Button({ title = "Load Config", callback = function()
    local name = configList:Get()
    if ui:LoadConfig(name) then
        ui:Notify({ Title = "Configs", Text = "Loaded '" .. name .. "'", Type = "success" })
    else
        ui:Notify({ Title = "Configs", Text = "Config '" .. name .. "' not found", Type = "error" })
    end
end })

configSec:Button({ title = "Delete Config", callback = function()
    local name = configList:Get()
    if ui:DeleteConfig(name) then
        configList:RefreshOptions(ui:ListConfigs())
        ui:Notify({ Title = "Configs", Text = "Deleted '" .. name .. "'", Type = "warning" })
    else
        ui:Notify({ Title = "Configs", Text = "Failed to delete '" .. name .. "'", Type = "error" })
    end
end })

configSec:Button({ title = "Set as Autoload", callback = function()
    local name = configList:Get()
    ui:SetAutoload(name)
    ui:Notify({ Title = "Configs", Text = "'" .. name .. "' will auto-load", Type = "info" })
end })

configSec:Button({ title = "Clear Autoload", callback = function()
    ui:ClearAutoload()
    ui:Notify({ Title = "Configs", Text = "Autoload cleared", Type = "info" })
end })

menuSec:Keybind({
    title = "Menu Toggle Key", default = Enum.KeyCode.Insert, flag = "MenuKey",
    callback = function(key) window:SetToggleKey(key) end,
})

menuSec:Toggle({ title = "Keybind List", default = true, notify = false, flag = "ShowKeybindList",
    callback = function(state) ui:SetKeybindListVisible(state) end })

menuSec:Toggle({ title = "Watermark", default = true, notify = false, flag = "ShowWatermark",
    callback = function(state) ui:SetWatermarkVisible(state) end })

menuSec:Toggle({ title = "Animated Background", default = true, notify = false, flag = "AsciiBackground",
    callback = function(state) ui:SetAsciiBackground(state) end })

menuSec:Toggle({ title = "UI Animations", default = true, notify = false, flag = "UIAnimations",
    callback = function(state) ui.Animations.Enabled = state end })

menuSec:Dropdown({ title = "Animation Style", options = { "Fade", "Slide", "Scale", "Bounce", "Slide Left" },
    default = "Fade", flag = "AnimationStyle",
    callback = function(option) ui.Animations.Style = option end })

-- Font picker (built-ins + any custom fonts registered below)
local fontDropdown = menuSec:Dropdown({ title = "UI Font", options = ui:ListFonts(), default = "Zekton",
    flag = "UIFont",
    callback = function(name) ui:SetFont(name) end })

ui.FontsChanged = function()
    fontDropdown:RefreshOptions(ui:ListFonts())
end

-- Theme preset picker
local themeDropdown = menuSec:Dropdown({ title = "UI Theme", options = ui:ListThemes(), default = "Default Blue",
    flag = "UITheme",
    callback = function(name) ui:SetTheme(name) end })

ui.ThemesChanged = function()
    themeDropdown:RefreshOptions(ui:ListThemes())
end

-- Custom fonts hosted in the repo (downloaded once, cached under overtonight.ovx/Fonts)
local FONT_BASE = "https://raw.githubusercontent.com/vornecc-pixel/Primal-Evovled-/arena/da1f921e-primal-evovled/fonts"
ui:RegisterFont("Hack",        FONT_BASE .. "/Hack-Regular.ttf",          FONT_BASE .. "/Hack-Bold.ttf")
ui:RegisterFont("DejaVu Mono", FONT_BASE .. "/DejaVuSansMono.ttf",        FONT_BASE .. "/DejaVuSansMono-Bold.ttf")

menuSec:Button({ title = "Unload Menu", callback = function() ui:Unload() end })

return ui
