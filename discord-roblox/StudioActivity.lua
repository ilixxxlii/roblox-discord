--[[
    Studio Activity Plugin for Discord Rich Presence
    Version: 1.0.0
    
    Install: Paste this file into Roblox Studio's plugin folder or use as a Script in PluginScript
    GitHub: https://github.com/your-username/studio-discord-rpc
--]]

local HttpService    = game:GetService("HttpService")
local RunService     = game:GetService("RunService")
local StudioService  = game:GetService("StudioService")

-- ╔══════════════════════════════════════════╗
-- ║            CONFIGURATION                ║
-- ╚══════════════════════════════════════════╝
local DEFAULT_SERVER  = "https://your-server.com"  -- change to your hosted server
local HEARTBEAT_SECS  = 15                          -- how often to send activity (seconds)

-- ╔══════════════════════════════════════════╗
-- ║         PERSISTENT SETTINGS             ║
-- ╚══════════════════════════════════════════╝
local SERVER_URL   = plugin:GetSetting("SAP_ServerURL")   or DEFAULT_SERVER
local SESSION_TOKEN = plugin:GetSetting("SAP_Token")
local IS_ENABLED   = plugin:GetSetting("SAP_Enabled")
if IS_ENABLED == nil then IS_ENABLED = true end

local startTimestamp = os.time()
local lastHeartbeat  = 0
local isLinked       = false
local linkedUsername = nil
local currentLinkCode = nil
local pollThread     = nil

-- ╔══════════════════════════════════════════╗
-- ║              PLUGIN TOOLBAR             ║
-- ╚══════════════════════════════════════════╝
local toolbar    = plugin:CreateToolbar("Discord Activity")
local mainButton = toolbar:CreateButton(
    "Discord Activity",
    "Open Discord Rich Presence settings",
    "rbxassetid://7072725342"  -- wrench icon; replace with a Discord icon asset if you have one
)

-- ╔══════════════════════════════════════════╗
-- ║              WIDGET SETUP               ║
-- ╚══════════════════════════════════════════╝
local widgetInfo = DockWidgetPluginGuiInfo.new(
    Enum.InitialDockState.Float,
    false, false,
    340, 500,
    340, 500
)
local widget = plugin:CreateDockWidgetPluginGui("SAP_Widget_v1", widgetInfo)
widget.Title    = "Studio Activity"
widget.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

-- ╔══════════════════════════════════════════╗
-- ║               BUILD THE UI              ║
-- ╚══════════════════════════════════════════╝
local function makeCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = parent
end

local function makePadding(parent, px)
    local p = Instance.new("UIPadding")
    p.PaddingLeft   = UDim.new(0, px)
    p.PaddingRight  = UDim.new(0, px)
    p.PaddingTop    = UDim.new(0, px)
    p.PaddingBottom = UDim.new(0, px)
    p.Parent = parent
end

-- Root frame
local root = Instance.new("Frame")
root.Size = UDim2.new(1,0,1,0)
root.BackgroundColor3 = Color3.fromRGB(28, 29, 33)
root.BorderSizePixel = 0
root.Parent = widget

-- Header bar
local header = Instance.new("Frame")
header.Size = UDim2.new(1,0,0,56)
header.BackgroundColor3 = Color3.fromRGB(20, 21, 24)
header.BorderSizePixel = 0
header.Parent = root

local headerTitle = Instance.new("TextLabel")
headerTitle.Size = UDim2.new(1,-20,1,0)
headerTitle.Position = UDim2.new(0,14,0,0)
headerTitle.BackgroundTransparency = 1
headerTitle.Text = "⚡ Studio Activity"
headerTitle.TextColor3 = Color3.fromRGB(255,255,255)
headerTitle.TextSize = 17
headerTitle.Font = Enum.Font.GothamBold
headerTitle.TextXAlignment = Enum.TextXAlignment.Left
headerTitle.Parent = header

-- Active toggle row
local activeRow = Instance.new("Frame")
activeRow.Size = UDim2.new(1,-24,0,44)
activeRow.Position = UDim2.new(0,12,0,66)
activeRow.BackgroundColor3 = Color3.fromRGB(37,38,43)
activeRow.BorderSizePixel = 0
activeRow.Parent = root
makeCorner(activeRow)

local activeLabel = Instance.new("TextLabel")
activeLabel.Size = UDim2.new(1,-60,1,0)
activeLabel.Position = UDim2.new(0,12,0,0)
activeLabel.BackgroundTransparency = 1
activeLabel.Text = "Active"
activeLabel.TextColor3 = Color3.fromRGB(210,210,215)
activeLabel.TextSize = 14
activeLabel.Font = Enum.Font.GothamMedium
activeLabel.TextXAlignment = Enum.TextXAlignment.Left
activeLabel.Parent = activeRow

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(0,46,0,26)
toggleBtn.Position = UDim2.new(1,-54,0.5,-13)
toggleBtn.Text = ""
toggleBtn.BorderSizePixel = 0
toggleBtn.BackgroundColor3 = IS_ENABLED and Color3.fromRGB(88,101,242) or Color3.fromRGB(72,72,80)
toggleBtn.Parent = activeRow
makeCorner(toggleBtn,13)

local toggleDot = Instance.new("Frame")
toggleDot.Size = UDim2.new(0,20,0,20)
toggleDot.Position = IS_ENABLED and UDim2.new(1,-23,0.5,-10) or UDim2.new(0,3,0.5,-10)
toggleDot.BackgroundColor3 = Color3.fromRGB(255,255,255)
toggleDot.BorderSizePixel = 0
toggleDot.Parent = toggleBtn
makeCorner(toggleDot,10)

-- Status card
local statusCard = Instance.new("Frame")
statusCard.Size = UDim2.new(1,-24,0,72)
statusCard.Position = UDim2.new(0,12,0,122)
statusCard.BackgroundColor3 = Color3.fromRGB(37,38,43)
statusCard.BorderSizePixel = 0
statusCard.Parent = root
makeCorner(statusCard)

local statusText = Instance.new("TextLabel")
statusText.Size = UDim2.new(1,-20,1,0)
statusText.Position = UDim2.new(0,12,0,0)
statusText.BackgroundTransparency = 1
statusText.Text = "⚪  Not linked to Discord"
statusText.TextColor3 = Color3.fromRGB(160,160,165)
statusText.TextSize = 13
statusText.Font = Enum.Font.Gotham
statusText.TextXAlignment = Enum.TextXAlignment.Left
statusText.TextWrapped = true
statusText.Parent = statusCard

-- Link button
local linkBtn = Instance.new("TextButton")
linkBtn.Size = UDim2.new(1,-24,0,44)
linkBtn.Position = UDim2.new(0,12,0,206)
linkBtn.BackgroundColor3 = Color3.fromRGB(88,101,242)
linkBtn.Text = "🔗  Link Discord Account"
linkBtn.TextColor3 = Color3.fromRGB(255,255,255)
linkBtn.TextSize = 14
linkBtn.Font = Enum.Font.GothamBold
linkBtn.BorderSizePixel = 0
linkBtn.Parent = root
makeCorner(linkBtn)

-- Auth URL panel (hidden until linking)
local authPanel = Instance.new("Frame")
authPanel.Size = UDim2.new(1,-24,0,90)
authPanel.Position = UDim2.new(0,12,0,262)
authPanel.BackgroundColor3 = Color3.fromRGB(37,38,43)
authPanel.BorderSizePixel = 0
authPanel.Visible = false
authPanel.Parent = root
makeCorner(authPanel)

local authInstruction = Instance.new("TextLabel")
authInstruction.Size = UDim2.new(1,-16,0,22)
authInstruction.Position = UDim2.new(0,8,0,6)
authInstruction.BackgroundTransparency = 1
authInstruction.Text = "1. Copy this link and open it in your browser:"
authInstruction.TextColor3 = Color3.fromRGB(155,155,165)
authInstruction.TextSize = 12
authInstruction.Font = Enum.Font.Gotham
authInstruction.TextXAlignment = Enum.TextXAlignment.Left
authInstruction.Parent = authPanel

local authUrlBox = Instance.new("TextBox")
authUrlBox.Size = UDim2.new(1,-16,0,36)
authUrlBox.Position = UDim2.new(0,8,0,30)
authUrlBox.BackgroundColor3 = Color3.fromRGB(20,21,24)
authUrlBox.Text = ""
authUrlBox.TextColor3 = Color3.fromRGB(100,160,255)
authUrlBox.TextSize = 11
authUrlBox.Font = Enum.Font.Code
authUrlBox.ClearTextOnFocus = false
authUrlBox.BorderSizePixel = 0
authUrlBox.Parent = authPanel
makeCorner(authUrlBox,5)

local authHint = Instance.new("TextLabel")
authHint.Size = UDim2.new(1,-16,0,18)
authHint.Position = UDim2.new(0,8,0,68)
authHint.BackgroundTransparency = 1
authHint.Text = "2. Authorize → return here automatically"
authHint.TextColor3 = Color3.fromRGB(130,130,140)
authHint.TextSize = 11
authHint.Font = Enum.Font.Gotham
authHint.TextXAlignment = Enum.TextXAlignment.Left
authHint.Parent = authPanel

-- Server URL row
local serverRow = Instance.new("Frame")
serverRow.Size = UDim2.new(1,-24,0,62)
serverRow.Position = UDim2.new(0,12,0,365)
serverRow.BackgroundColor3 = Color3.fromRGB(37,38,43)
serverRow.BorderSizePixel = 0
serverRow.Parent = root
makeCorner(serverRow)

local serverLabel = Instance.new("TextLabel")
serverLabel.Size = UDim2.new(1,-12,0,20)
serverLabel.Position = UDim2.new(0,10,0,5)
serverLabel.BackgroundTransparency = 1
serverLabel.Text = "Server URL"
serverLabel.TextColor3 = Color3.fromRGB(130,130,140)
serverLabel.TextSize = 11
serverLabel.Font = Enum.Font.GothamMedium
serverLabel.TextXAlignment = Enum.TextXAlignment.Left
serverLabel.Parent = serverRow

local serverUrlInput = Instance.new("TextBox")
serverUrlInput.Size = UDim2.new(1,-16,0,28)
serverUrlInput.Position = UDim2.new(0,8,0,26)
serverUrlInput.BackgroundColor3 = Color3.fromRGB(20,21,24)
serverUrlInput.Text = SERVER_URL
serverUrlInput.TextColor3 = Color3.fromRGB(220,220,225)
serverUrlInput.TextSize = 12
serverUrlInput.Font = Enum.Font.Code
serverUrlInput.BorderSizePixel = 0
serverUrlInput.Parent = serverRow
makeCorner(serverUrlInput,5)

-- Footer version
local versionLabel = Instance.new("TextLabel")
versionLabel.Size = UDim2.new(1,0,0,20)
versionLabel.Position = UDim2.new(0,0,1,-24)
versionLabel.BackgroundTransparency = 1
versionLabel.Text = "Studio Activity v1.0.0"
versionLabel.TextColor3 = Color3.fromRGB(70,70,80)
versionLabel.TextSize = 10
versionLabel.Font = Enum.Font.Gotham
versionLabel.Parent = root

-- ╔══════════════════════════════════════════╗
-- ║             PLUGIN LOGIC                ║
-- ╚══════════════════════════════════════════╝

local function setStatus(text, color)
    statusText.Text = text
    statusText.TextColor3 = color or Color3.fromRGB(160,160,165)
end

local function getPlaceInfo()
    local name = "Unknown Place"
    local placeId = 0
    pcall(function()
        name    = game.Name ~= "" and game.Name or "Untitled Place"
        placeId = game.PlaceId
    end)
    return name, placeId
end

local function sendActivity()
    if not SESSION_TOKEN or not IS_ENABLED or not isLinked then return end

    local placeName, placeId = getPlaceInfo()
    local body = HttpService:JSONEncode({
        token    = SESSION_TOKEN,
        activity = {
            details        = placeName,
            state          = "Editing in Studio",
            placeId        = placeId,
            startTimestamp = startTimestamp,
        }
    })

    -- Fire and forget; ignore errors silently
    pcall(function()
        HttpService:PostAsync(
            SERVER_URL .. "/api/activity",
            body,
            Enum.HttpContentType.ApplicationJson,
            false
        )
    end)
end

local function ensureToken()
    if not SESSION_TOKEN then
        SESSION_TOKEN = HttpService:GenerateGUID(false):gsub("-",""):sub(1,32)
        plugin:SetSetting("SAP_Token", SESSION_TOKEN)
    end
end

local function startLinking()
    ensureToken()
    SERVER_URL = serverUrlInput.Text
    plugin:SetSetting("SAP_ServerURL", SERVER_URL)

    local ok, raw = pcall(function()
        return HttpService:PostAsync(
            SERVER_URL .. "/api/link/generate",
            HttpService:JSONEncode({ token = SESSION_TOKEN }),
            Enum.HttpContentType.ApplicationJson,
            false
        )
    end)

    if not ok then
        setStatus("❌  Cannot reach server. Check URL.", Color3.fromRGB(240,71,71))
        return
    end

    local data = HttpService:JSONDecode(raw)
    currentLinkCode = data.code
    authUrlBox.Text = data.authUrl
    authPanel.Visible = true
    authPanel.Position = UDim2.new(0,12,0,262)

    setStatus("⏳  Waiting for Discord auth…", Color3.fromRGB(255,200,60))

    -- Async poll until linked or expired
    if pollThread then task.cancel(pollThread) end
    pollThread = task.spawn(function()
        for _ = 1, 200 do   -- up to ~10 minutes
            task.wait(3)
            local pOk, pRaw = pcall(function()
                return HttpService:GetAsync(SERVER_URL .. "/api/link/poll/" .. currentLinkCode)
            end)
            if pOk and pRaw then
                local pd = HttpService:JSONDecode(pRaw)
                if pd.status == "linked" then
                    isLinked       = true
                    linkedUsername = pd.username
                    authPanel.Visible = false
                    linkBtn.Text           = "✅  Linked as @" .. (pd.username or "?")
                    linkBtn.BackgroundColor3 = Color3.fromRGB(67,181,129)
                    setStatus("🟢  Connected as @" .. (pd.username or "?"), Color3.fromRGB(67,181,129))
                    return
                elseif pd.status == "expired" then
                    authPanel.Visible = false
                    setStatus("❌  Link expired. Try again.", Color3.fromRGB(240,71,71))
                    return
                end
            end
        end
        authPanel.Visible = false
        setStatus("❌  Timed out. Try again.", Color3.fromRGB(240,71,71))
    end)
end

local function unlinkAccount()
    pcall(function()
        HttpService:PostAsync(
            SERVER_URL .. "/api/unlink",
            HttpService:JSONEncode({ token = SESSION_TOKEN }),
            Enum.HttpContentType.ApplicationJson,
            false
        )
    end)
    isLinked       = false
    linkedUsername = nil
    linkBtn.Text           = "🔗  Link Discord Account"
    linkBtn.BackgroundColor3 = Color3.fromRGB(88,101,242)
    setStatus("⚪  Not linked to Discord")
end

-- Check existing session on load
if SESSION_TOKEN then
    task.spawn(function()
        local ok, raw = pcall(function()
            return HttpService:GetAsync(SERVER_URL .. "/api/session/" .. SESSION_TOKEN)
        end)
        if ok and raw then
            local d = HttpService:JSONDecode(raw)
            if d.linked then
                isLinked       = true
                linkedUsername = d.username
                linkBtn.Text           = "✅  Linked as @" .. (d.username or "?")
                linkBtn.BackgroundColor3 = Color3.fromRGB(67,181,129)
                setStatus("🟢  Connected as @" .. (d.username or "?"), Color3.fromRGB(67,181,129))
            end
        end
    end)
end

-- ╔══════════════════════════════════════════╗
-- ║               EVENT HOOKS               ║
-- ╚══════════════════════════════════════════╝
mainButton.Click:Connect(function()
    widget.Enabled = not widget.Enabled
end)

linkBtn.MouseButton1Click:Connect(function()
    if isLinked then
        unlinkAccount()
    else
        startLinking()
    end
end)

toggleBtn.MouseButton1Click:Connect(function()
    IS_ENABLED = not IS_ENABLED
    plugin:SetSetting("SAP_Enabled", IS_ENABLED)
    toggleBtn.BackgroundColor3 = IS_ENABLED and Color3.fromRGB(88,101,242) or Color3.fromRGB(72,72,80)
    toggleDot.Position = IS_ENABLED and UDim2.new(1,-23,0.5,-10) or UDim2.new(0,3,0.5,-10)
end)

serverUrlInput.FocusLost:Connect(function()
    SERVER_URL = serverUrlInput.Text
    plugin:SetSetting("SAP_ServerURL", SERVER_URL)
end)

-- Heartbeat sender
RunService.Heartbeat:Connect(function()
    local now = os.time()
    if now - lastHeartbeat >= HEARTBEAT_SECS then
        lastHeartbeat = now
        task.spawn(sendActivity)
    end
end)
