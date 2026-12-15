lua_code = '''local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local BASE_DETECT_RANGE = 5
local DEFAULT_STAT_VALUE = 52
local DEFAULT_CAMERA_MAX_DIST = 100

local C_BLACK = Color3.fromRGB(0, 0, 0)
local C_PANEL = Color3.fromRGB(28, 28, 30)
local C_CARD = Color3.fromRGB(44, 44, 46)
local C_DARK_GRAY = Color3.fromRGB(62, 62, 66)
local C_BORDER_LIGHT = Color3.fromRGB(165, 165, 170)
local C_ORANGE = Color3.fromRGB(255, 159, 10)
local C_ORANGE_DIM = Color3.fromRGB(145, 84, 0)
local C_RED_BTN = Color3.fromRGB(175, 34, 28)
local C_TEXT = Color3.fromRGB(242, 242, 247)
local C_MUTED = Color3.fromRGB(165, 165, 172)

local function safeFont(name, fallback)
	local ok, f = pcall(function() return Enum.Font[name] end)
	return (ok and f) or fallback or Enum.Font.SourceSans
end

local FONT_BOLD = safeFont("GothamBold", Enum.Font.SourceSansBold)
local FONT_MED = safeFont("GothamMedium", Enum.Font.SourceSans)

local function cleanText(inst)
	if inst and (inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")) then
		inst.TextStrokeTransparency = 1
		inst.TextStrokeColor3 = C_BLACK
	end
	return inst
end

local isDestroyed = false
local conns = {}
local charConns = {}
local function track(c)
	if c then table.insert(conns, c) end
	return c
end

local CYCLE_STEPS = { 3, 5, 10, 30, 52 }
local TIME_CYCLE = {
	{ label = "DEF", hour = nil },
	{ label = "AM", hour = 6 },
	{ label = "DAY", hour = 12 },
	{ label = "PM", hour = 18 },
	{ label = "NGT", hour = 0 },
}

local baseClockTime = nil
pcall(function() baseClockTime = Lighting.ClockTime end)

local state = {
	walkSpeed = DEFAULT_STAT_VALUE,
	jumpPower = DEFAULT_STAT_VALUE,
	keepPos = false,
	afkGuard = true,
	autoAttack = false,
	headSit = false,
	sitSpot = "head",
	sitDist = 2.4,
	noclip = false,
	mimic = false,
	spectate = false,
	mimicCollapsed = false,
	collapsed = false,
	micro = false,
	coordAnchor = false,
	faTarget = false,
	cycleIndex = 0,
	timeCycleIndex = 1,
	sitListOpen = false,
	mimicListOpen = false,
}

local EXPANDED_SIZE = UDim2.fromOffset(236, 250)
local SCALE = 0.7
local TILE_SIZE = math.floor(42 * SCALE)
local TILE_GAP = math.max(2, math.floor(3 * SCALE))
local BAR_HEIGHT = math.floor(22 * SCALE)
local GRID_TOP = math.floor(14 * SCALE)
local GRID_ROWS = 4
local GRID_H = TILE_SIZE * GRID_ROWS + TILE_GAP * (GRID_ROWS - 1)
local BAR_GAP_FROM_GRID = math.floor(12 * SCALE)
local COLLAPSED_SIZE = UDim2.fromOffset(
	TILE_SIZE * 4 + TILE_GAP * 3 + math.floor(16 * SCALE),
	GRID_TOP + GRID_H + BAR_GAP_FROM_GRID + BAR_HEIGHT + math.floor(8 * SCALE)
)
local MICRO_SIZE = UDim2.fromOffset(44, 44)

local char, hum, root = nil, nil, nil
local lastSafeCf, snapCf, lockedCf = nil, nil, nil
local snapUntil = 0
local hbConn, rsConn = nil, nil
local guarded = {}
local savedColl = {}
local holdingJump = false
local lastJump = 0
local jumpingNow = false

local selSit, selMimic = nil, nil
local mimicTracks = {}
local mimicTimer, scanTimer, saveTimer, capTimer = 0, 0, 0, 0

local specYaw, specPitch, specDist = 0, math.rad(16), 9
local specDrag = false
local lastPtr = Vector2.zero

local lockedTool = nil
local swappingTool = false
local hlChar, hlObj = nil, nil
local atkCount, lastAps, lastFa = 0, os.clock(), 0

track(player.Idled:Connect(function()
	if isDestroyed then return end
	pcall(function()
		local cam = workspace.CurrentCamera
		local cf = cam and cam.CFrame or CFrame.new()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.zero, cf)
	end)
end))

local function blockPromptUi(inst)
	if not inst then return end
	if inst:IsA("ScreenGui") or inst:IsA("Frame") or inst:IsA("ImageLabel") then
		local n = string.lower(inst.Name)
		if string.find(n, "purchase", 1, true) or string.find(n, "prompt", 1, true) or string.find(n, "robux", 1, true) or string.find(n, "product", 1, true) then
			pcall(function()
				if inst:IsA("GuiObject") then inst.Visible = false end
				if inst:IsA("ScreenGui") then inst.Enabled = false end
			end)
		end
	end
end

track(playerGui.DescendantAdded:Connect(function(d)
	if not isDestroyed then blockPromptUi(d) end
end))
for _, d in ipairs(playerGui:GetDescendants()) do blockPromptUi(d) end

pcall(function()
	for _, ev in ipairs({ "PromptPurchaseFinished", "PromptProductPurchaseFinished", "PromptGamePassPurchaseFinished", "PromptSubscriptionPurchaseFinished" }) do
		if MarketplaceService[ev] then
			track(MarketplaceService[ev]:Connect(function() end))
		end
	end
end)

local function suppressVisualDistortion()
	if isDestroyed then return end
	pcall(function()
		if hum and hum.CameraOffset.Magnitude > 0.001 then
			hum.CameraOffset = Vector3.zero
		end
		for _, eff in ipairs(Lighting:GetChildren()) do
			if eff:IsA("BlurEffect") or eff:IsA("DepthOfFieldEffect") or eff:IsA("ColorCorrectionEffect") or eff:IsA("SunRaysEffect") then
				eff.Enabled = false
			end
		end
		for _, p in ipairs(workspace:GetDescendants()) do
			if p:IsA("ParticleEmitter") or p:IsA("Beam") or p:IsA("Trail") then
				if p.Rate > 25 then p.Rate = 25 end
			end
		end
	end)
end

track(Lighting.DescendantAdded:Connect(function(d)
	if not isDestroyed and (d:IsA("BlurEffect") or d:IsA("DepthOfFieldEffect") or d:IsA("ColorCorrectionEffect") or d:IsA("SunRaysEffect")) then
		pcall(function() d.Enabled = false end)
	end
end))

local function applyCamMax()
	if state.spectate or isDestroyed then return end
	pcall(function()
		player.CameraMaxZoomDistance = DEFAULT_CAMERA_MAX_DIST
		if player.CameraMinZoomDistance > DEFAULT_CAMERA_MAX_DIST then
			player.CameraMinZoomDistance = 0.5
		end
	end)
end

local function applyStats()
	if not hum or isDestroyed then return end
	pcall(function()
		if not hum.UseJumpPower then hum.UseJumpPower = true end
		if hum.JumpPower ~= state.jumpPower then hum.JumpPower = state.jumpPower end
		if hum.WalkSpeed ~= state.walkSpeed then hum.WalkSpeed = state.walkSpeed end
	end)
end

local function applyTimeLock()
	if isDestroyed then return end
	local entry = TIME_CYCLE[state.timeCycleIndex]
	if not entry then return end
	local targetHour = entry.hour
	if targetHour == nil then targetHour = baseClockTime end
	if targetHour ~= nil then
		pcall(function()
			if math.abs(Lighting.ClockTime - targetHour) > 0.02 then
				Lighting.ClockTime = targetHour
			end
		end)
	end
end

local function snapTo(cf, sec)
	snapCf = cf
	snapUntil = os.clock() + (sec or 0.35)
	local r = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
	local h = hum or (player.Character and player.Character:FindFirstChildOfClass("Humanoid"))
	if not r then return end
	pcall(function()
		if h and not state.headSit then h.Sit = false end
		if h then h.PlatformStand = false end
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		r.CFrame = cf
	end)
end

local function guardPos(r)
	if not r or not r.Parent then return end
	if state.coordAnchor and lockedCf then
		if (r.Position - lockedCf.Position).Magnitude > 0.05 or r.CFrame ~= lockedCf then
			pcall(function()
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				r.CFrame = lockedCf
			end)
		end
		return
	end
	if snapCf then
		if os.clock() > snapUntil then
			snapCf = nil
			return
		end
		if (r.Position - snapCf.Position).Magnitude > 5 then
			pcall(function()
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				r.CFrame = snapCf
			end)
		end
	end
end

local function getTargetPlayer()
	if selSit and selSit.Parent then return selSit end
	if selMimic and selMimic.Parent then return selMimic end
	return nil
end

local function getTargetParts(tChar)
	local out = {}
	if not tChar then return out end
	for _, n in ipairs({ "HumanoidRootPart", "Torso", "UpperTorso", "LowerTorso", "Head" }) do
		local p = tChar:FindFirstChild(n)
		if p and p:IsA("BasePart") then table.insert(out, p) end
	end
	return out
end

local function strikeTargetWithoutTeleport(targetPlr)
	if not targetPlr or not targetPlr.Parent or not char or isDestroyed then return false end
	local now = os.clock()
	if (now - lastFa) < 0.08 then return true end
	lastFa = now

	local tChar = targetPlr.Character
	local tParts = getTargetParts(tChar)
	if #tParts == 0 then return false end

	local tool = char:FindFirstChildOfClass("Tool") or (lockedTool and lockedTool.Parent and lockedTool)
	if tool then
		pcall(function()
			for _, d in ipairs(tool:GetDescendants()) do
				if d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") and typeof(firetouchinterest) == "function" then
					for _, tp in ipairs(tParts) do
						pcall(function()
							firetouchinterest(tp, d.Parent, 0)
							firetouchinterest(tp, d.Parent, 1)
						end)
					end
				end
			end
			tool:Activate()
		end)
	end

	if typeof(firetouchinterest) == "function" then
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then
				local p = d.Parent
				if not char:IsAncestorOf(p) and not tChar:IsAncestorOf(p) then
					for _, tp in ipairs(tParts) do
						if (p.Position - tp.Position).Magnitude <= 14 then
							pcall(function()
								firetouchinterest(tp, p, 0)
								firetouchinterest(tp, p, 1)
							end)
							break
						end
					end
				end
			end
		end
	end
	return true
end

local gui = Instance.new("ScreenGui")
gui.Name = "UtGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = playerGui

local mainFrame = Instance.new("Frame")
mainFrame.Size = EXPANDED_SIZE
mainFrame.Position = UDim2.fromScale(0.66, 0.14)
mainFrame.BackgroundColor3 = C_BLACK
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = gui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 14)

local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = C_BORDER_LIGHT
mainStroke.Thickness = 1

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 26)
header.BackgroundColor3 = C_PANEL
header.BorderSizePixel = 0
header.Active = true
header.Parent = mainFrame
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 14)

local headerCover = Instance.new("Frame")
headerCover.Size = UDim2.new(1, 0, 0, 10)
headerCover.Position = UDim2.new(0, 0, 1, -10)
headerCover.BackgroundColor3 = C_PANEL
headerCover.BorderSizePixel = 0
headerCover.Parent = header

local collapseBtn = cleanText(Instance.new("TextButton"))
collapseBtn.Size = UDim2.fromOffset(26, 18)
collapseBtn.Position = UDim2.new(1, -32, 0.5, -9)
collapseBtn.BackgroundColor3 = C_CARD
collapseBtn.BorderSizePixel = 0
collapseBtn.Text = "<"
collapseBtn.TextColor3 = C_ORANGE
collapseBtn.TextSize = 11
collapseBtn.Font = FONT_MED
collapseBtn.Parent = header
Instance.new("UICorner", collapseBtn).CornerRadius = UDim.new(0, 8)

local microBtn = cleanText(Instance.new("TextButton"))
microBtn.Size = MICRO_SIZE
microBtn.Position = UDim2.fromOffset(0, 0)
microBtn.BackgroundColor3 = C_ORANGE
microBtn.BorderSizePixel = 0
microBtn.Text = ""
microBtn.AutoButtonColor = false
microBtn.Visible = false
microBtn.Parent = mainFrame
Instance.new("UICorner", microBtn).CornerRadius = UDim.new(1, 0)
local microOuterStroke = Instance.new("UIStroke", microBtn)
microOuterStroke.Color = C_BORDER_LIGHT
microOuterStroke.Thickness = 1.5

local microInnerRing = Instance.new("Frame")
microInnerRing.Size = UDim2.fromOffset(32, 32)
microInnerRing.Position = UDim2.fromOffset(6, 6)
microInnerRing.BackgroundTransparency = 1
microInnerRing.BorderSizePixel = 0
microInnerRing.InputTransparent = true
microInnerRing.Parent = microBtn
Instance.new("UICorner", microInnerRing).CornerRadius = UDim.new(1, 0)
local microInnerStroke = Instance.new("UIStroke", microInnerRing)
microInnerStroke.Color = C_BLACK
microInnerStroke.Thickness = 1.5

local collapsedGrid = Instance.new("Frame")
collapsedGrid.Size = UDim2.new(1, -math.floor(16 * SCALE), 0, GRID_H)
collapsedGrid.Position = UDim2.fromOffset(math.floor(8 * SCALE), GRID_TOP)
collapsedGrid.BackgroundTransparency = 1
collapsedGrid.Active = true
collapsedGrid.Visible = false
collapsedGrid.Parent = mainFrame

local function makeRow(order, yOff)
	local r = Instance.new("Frame")
	r.LayoutOrder = order
	r.Size = UDim2.new(1, 0, 0, TILE_SIZE)
	r.Position = UDim2.fromOffset(0, yOff)
	r.BackgroundTransparency = 1
	r.Parent = collapsedGrid
	local l = Instance.new("UIListLayout", r)
	l.FillDirection = Enum.FillDirection.Horizontal
	l.Padding = UDim.new(0, TILE_GAP)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	return r
end

local row1 = makeRow(1, 0)
local row2 = makeRow(2, TILE_SIZE + TILE_GAP)
local row3 = makeRow(3, (TILE_SIZE + TILE_GAP) * 2)
local row4 = makeRow(4, (TILE_SIZE + TILE_GAP) * 3)

local function makeCircle(parent, order, txt, bg, w, h, tSize)
	local b = cleanText(Instance.new("TextButton"))
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(w or TILE_SIZE, h or TILE_SIZE)
	b.BackgroundColor3 = bg
	b.BorderSizePixel = 0
	b.Text = txt
	b.TextColor3 = C_TEXT
	b.TextSize = tSize or math.max(7, math.floor(10 * SCALE))
	b.Font = FONT_BOLD
	b.AutoButtonColor = false
	b.Parent = parent
	Instance.new("UICorner", b).CornerRadius = UDim.new(1, 0)
	return b
end

local exTile = makeCircle(row1, 1, "EX", C_DARK_GRAY)
local irTile = makeCircle(row1, 2, "IR", C_ORANGE_DIM)
local aaTile = makeCircle(row1, 3, "AA", C_DARK_GRAY)
local xModeTile = makeCircle(row1, 4, "x", C_RED_BTN, nil, nil, 15)

local hsTile = makeCircle(row2, 1, "HS", C_DARK_GRAY)
local ncTile = makeCircle(row2, 2, "NC", C_DARK_GRAY)
local timeLockTile = makeCircle(row2, 3, "DEF", C_DARK_GRAY)
local rsTile = makeCircle(row2, 4, "RS", C_DARK_GRAY)

local halfW = TILE_SIZE * 2 + TILE_GAP - math.floor(TILE_GAP / 2)

local coordSplitFrame = Instance.new("Frame")
coordSplitFrame.LayoutOrder = 1
coordSplitFrame.Size = UDim2.fromOffset(halfW, TILE_SIZE)
coordSplitFrame.BackgroundTransparency = 1
coordSplitFrame.Parent = row3

local splitW1 = math.floor((halfW - TILE_GAP) / 2)
local afkCircle = makeCircle(coordSplitFrame, 1, "AFK", C_ORANGE, splitW1, TILE_SIZE)
afkCircle.Position = UDim2.fromOffset(0, 0)

local caCircle = makeCircle(coordSplitFrame, 2, "CA", C_DARK_GRAY, splitW1, TILE_SIZE)
caCircle.Position = UDim2.fromOffset(splitW1 + TILE_GAP, 0)

local faSplitFrame = Instance.new("Frame")
faSplitFrame.LayoutOrder = 2
faSplitFrame.Size = UDim2.fromOffset(halfW, TILE_SIZE)
faSplitFrame.BackgroundTransparency = 1
faSplitFrame.Parent = row3

local splitW2 = math.floor((halfW - TILE_GAP) / 2)
local stepCycleCircle = makeCircle(faSplitFrame, 1, "OFF", C_DARK_GRAY, splitW2, TILE_SIZE)
stepCycleCircle.Position = UDim2.fromOffset(0, 0)

local faCircle = makeCircle(faSplitFrame, 2, "FA", C_DARK_GRAY, splitW2, TILE_SIZE)
faCircle.Position = UDim2.fromOffset(splitW2 + TILE_GAP, 0)

local cpTile = makeCircle(row4, 1, "CP", C_DARK_GRAY)

local infoBar = Instance.new("Frame")
infoBar.Size = UDim2.new(1, -math.floor(16 * SCALE), 0, BAR_HEIGHT)
infoBar.Position = UDim2.fromOffset(math.floor(8 * SCALE), GRID_TOP + GRID_H + BAR_GAP_FROM_GRID)
infoBar.BackgroundColor3 = C_BLACK
infoBar.BorderSizePixel = 0
infoBar.ClipsDescendants = true
infoBar.Visible = false
infoBar.Parent = mainFrame
Instance.new("UICorner", infoBar).CornerRadius = UDim.new(1, 0)

local barLay = Instance.new("UIListLayout", infoBar)
barLay.FillDirection = Enum.FillDirection.Horizontal
barLay.HorizontalAlignment = Enum.HorizontalAlignment.Center
barLay.VerticalAlignment = Enum.VerticalAlignment.Center
barLay.Padding = UDim.new(0, 3)
barLay.SortOrder = Enum.SortOrder.LayoutOrder

local function makeCapSlot(order, w, txt)
	local l = cleanText(Instance.new("TextLabel"))
	l.LayoutOrder = order
	l.Size = UDim2.new(w, 0, 1, 0)
	l.BackgroundTransparency = 1
	l.Text = txt
	l.TextColor3 = C_ORANGE
	l.TextSize = 8
	l.Font = FONT_BOLD
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextScaled = false
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = infoBar
	return l
end

local pingLbl = makeCapSlot(1, 0.25, "0ms")
local cntLbl = makeCapSlot(2, 0.16, tostring(#Players:GetPlayers()))
local tgtLbl = makeCapSlot(3, 0.52, "Valentine")

local bodyScroll = Instance.new("ScrollingFrame")
bodyScroll.Size = UDim2.new(1, -12, 1, -34)
bodyScroll.Position = UDim2.fromOffset(6, 30)
bodyScroll.BackgroundTransparency = 1
bodyScroll.BorderSizePixel = 0
bodyScroll.ScrollBarThickness = 3
bodyScroll.ScrollBarImageColor3 = C_ORANGE
bodyScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
bodyScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
bodyScroll.Parent = mainFrame

local layout = Instance.new("UIListLayout", bodyScroll)
layout.Padding = UDim.new(0, 5)
layout.SortOrder = Enum.SortOrder.LayoutOrder
local padR = Instance.new("UIPadding", bodyScroll)
padR.PaddingRight = UDim.new(0, 4)

local function cornerOnly(obj, r)
	Instance.new("UICorner", obj).CornerRadius = UDim.new(0, r or 6)
end

local statRow = Instance.new("Frame")
statRow.LayoutOrder = 1
statRow.Size = UDim2.new(1, 0, 0, 22)
statRow.BackgroundColor3 = C_PANEL
statRow.BorderSizePixel = 0
statRow.Parent = bodyScroll
cornerOnly(statRow, 6)

local wsInput = cleanText(Instance.new("TextBox"))
wsInput.Size = UDim2.new(0.28, -2, 0, 16)
wsInput.Position = UDim2.fromOffset(4, 3)
wsInput.BackgroundColor3 = C_CARD
wsInput.BorderSizePixel = 0
wsInput.Text = tostring(state.walkSpeed)
wsInput.PlaceholderText = "52"
wsInput.PlaceholderColor3 = C_MUTED
wsInput.TextColor3 = C_ORANGE
wsInput.TextSize = 9
wsInput.Font = FONT_MED
wsInput.ClearTextOnFocus = false
wsInput.Parent = statRow
cornerOnly(wsInput, 4)

local wsBtn = cleanText(Instance.new("TextButton"))
wsBtn.Size = UDim2.new(0.20, -2, 0, 16)
wsBtn.Position = UDim2.new(0.28, 3, 0, 3)
wsBtn.BackgroundColor3 = C_CARD
wsBtn.BorderSizePixel = 0
wsBtn.Text = "WS"
wsBtn.TextColor3 = C_ORANGE
wsBtn.TextSize = 9
wsBtn.Font = FONT_MED
wsBtn.Parent = statRow
cornerOnly(wsBtn, 4)

local jpInput = cleanText(Instance.new("TextBox"))
jpInput.Size = UDim2.new(0.28, -2, 0, 16)
jpInput.Position = UDim2.new(0.50, 2, 0, 3)
jpInput.BackgroundColor3 = C_CARD
jpInput.BorderSizePixel = 0
jpInput.Text = tostring(state.jumpPower)
jpInput.PlaceholderText = "52"
jpInput.PlaceholderColor3 = C_MUTED
jpInput.TextColor3 = C_ORANGE
jpInput.TextSize = 9
jpInput.Font = FONT_MED
jpInput.ClearTextOnFocus = false
jpInput.Parent = statRow
cornerOnly(jpInput, 4)

local jpBtn = cleanText(Instance.new("TextButton"))
jpBtn.Size = UDim2.new(0.20, -4, 0, 16)
jpBtn.Position = UDim2.new(0.78, 2, 0, 3)
jpBtn.BackgroundColor3 = C_CARD
jpBtn.BorderSizePixel = 0
jpBtn.Text = "JP"
jpBtn.TextColor3 = C_ORANGE
jpBtn.TextSize = 9
jpBtn.Font = FONT_MED
jpBtn.Parent = statRow
cornerOnly(jpBtn, 4)

local respawnRow = Instance.new("Frame")
respawnRow.LayoutOrder = 2
respawnRow.Size = UDim2.new(1, 0, 0, 20)
respawnRow.BackgroundTransparency = 1
respawnRow.Parent = bodyScroll

local keepBtn = cleanText(Instance.new("TextButton"))
keepBtn.Size = UDim2.new(0.5, -2, 1, 0)
keepBtn.BorderSizePixel = 0
keepBtn.TextSize = 9
keepBtn.Font = FONT_MED
keepBtn.TextColor3 = C_TEXT
keepBtn.Parent = respawnRow
cornerOnly(keepBtn, 6)

local instantBtn = cleanText(Instance.new("TextButton"))
instantBtn.Size = UDim2.new(0.5, -2, 1, 0)
instantBtn.Position = UDim2.new(0.5, 2, 0, 0)
instantBtn.BackgroundColor3 = C_ORANGE_DIM
instantBtn.BorderSizePixel = 0
instantBtn.Text = "IR"
instantBtn.TextSize = 9
instantBtn.Font = FONT_MED
instantBtn.TextColor3 = C_TEXT
instantBtn.Parent = respawnRow
cornerOnly(instantBtn, 6)

local sitSection = Instance.new("Frame")
sitSection.LayoutOrder = 3
sitSection.Size = UDim2.new(1, 0, 0, 66)
sitSection.BackgroundColor3 = C_PANEL
sitSection.BorderSizePixel = 0
sitSection.Parent = bodyScroll
cornerOnly(sitSection, 7)

local sitTop = Instance.new("Frame")
sitTop.Size = UDim2.new(1, -8, 0, 18)
sitTop.Position = UDim2.fromOffset(4, 4)
sitTop.BackgroundTransparency = 1
sitTop.Parent = sitSection

local hsToggleBtn = cleanText(Instance.new("TextButton"))
hsToggleBtn.Size = UDim2.new(0.56, -2, 1, 0)
hsToggleBtn.BorderSizePixel = 0
hsToggleBtn.TextSize = 9
hsToggleBtn.Font = FONT_MED
hsToggleBtn.TextColor3 = C_TEXT
hsToggleBtn.Parent = sitTop
cornerOnly(hsToggleBtn, 6)

local spotPicker = Instance.new("Frame")
spotPicker.Size = UDim2.new(0.44, -2, 1, 0)
spotPicker.Position = UDim2.new(0.56, 2, 0, 0)
spotPicker.BackgroundColor3 = C_CARD
spotPicker.BorderSizePixel = 0
spotPicker.Parent = sitTop
cornerOnly(spotPicker, 6)
local spotLay = Instance.new("UIListLayout", spotPicker)
spotLay.FillDirection = Enum.FillDirection.Horizontal
spotLay.Padding = UDim.new(0, 2)
spotLay.SortOrder = Enum.SortOrder.LayoutOrder

local function makeSpot(ord, txt, w)
	local b = cleanText(Instance.new("TextButton"))
	b.LayoutOrder = ord
	b.Size = UDim2.new(w, -1, 1, 0)
	b.BorderSizePixel = 0
	b.Text = txt
	b.TextSize = 8
	b.Font = FONT_MED
	b.TextColor3 = C_TEXT
	b.Parent = spotPicker
	cornerOnly(b, 5)
	return b
end

local spotH = makeSpot(1, "H", 0.34)
local spotF = makeSpot(2, "F", 0.33)
local spotB = makeSpot(3, "B", 0.33)

local sdRow = Instance.new("Frame")
sdRow.Size = UDim2.new(1, -8, 0, 17)
sdRow.Position = UDim2.fromOffset(4, 25)
sdRow.BackgroundTransparency = 1
sdRow.Parent = sitSection

local sdInput = cleanText(Instance.new("TextBox"))
sdInput.Size = UDim2.new(0.68, -2, 1, 0)
sdInput.BackgroundColor3 = C_CARD
sdInput.BorderSizePixel = 0
sdInput.Text = tostring(state.sitDist)
sdInput.PlaceholderText = "2.4"
sdInput.PlaceholderColor3 = C_MUTED
sdInput.TextColor3 = C_ORANGE
sdInput.TextSize = 9
sdInput.Font = FONT_MED
sdInput.ClearTextOnFocus = false
sdInput.Parent = sdRow
cornerOnly(sdInput, 5)

local sdBtn = cleanText(Instance.new("TextButton"))
sdBtn.Size = UDim2.new(0.32, -2, 1, 0)
sdBtn.Position = UDim2.new(0.68, 2, 0, 0)
sdBtn.BackgroundColor3 = C_CARD
sdBtn.BorderSizePixel = 0
sdBtn.Text = "SD"
sdBtn.TextSize = 9
sdBtn.Font = FONT_MED
sdBtn.TextColor3 = C_ORANGE
sdBtn.Parent = sdRow
cornerOnly(sdBtn, 5)

local pSearch = cleanText(Instance.new("TextBox"))
pSearch.Size = UDim2.new(1, -8, 0, 17)
pSearch.Position = UDim2.fromOffset(4, 45)
pSearch.BackgroundColor3 = C_CARD
pSearch.BorderSizePixel = 0
pSearch.Text = ""
pSearch.PlaceholderText = "SR"
pSearch.PlaceholderColor3 = C_MUTED
pSearch.TextColor3 = C_ORANGE
pSearch.TextSize = 9
pSearch.Font = FONT_MED
pSearch.ClearTextOnFocus = false
pSearch.Parent = sitSection
cornerOnly(pSearch, 5)

local pScroll = Instance.new("ScrollingFrame")
pScroll.Size = UDim2.new(1, -8, 0, 42)
pScroll.Position = UDim2.fromOffset(4, 65)
pScroll.BackgroundColor3 = C_BLACK
pScroll.BorderSizePixel = 0
pScroll.ScrollBarThickness = 3
pScroll.ScrollBarImageColor3 = C_ORANGE
pScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
pScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
pScroll.Visible = false
pScroll.Parent = sitSection
cornerOnly(pScroll, 5)
local pLay = Instance.new("UIListLayout", pScroll)
pLay.Padding = UDim.new(0, 2)
pLay.SortOrder = Enum.SortOrder.LayoutOrder

local mimicSec = Instance.new("Frame")
mimicSec.LayoutOrder = 4
mimicSec.Size = UDim2.new(1, 0, 0, 46)
mimicSec.BackgroundColor3 = C_PANEL
mimicSec.BorderSizePixel = 0
mimicSec.Parent = bodyScroll
cornerOnly(mimicSec, 7)

local mHead = Instance.new("Frame")
mHead.Size = UDim2.new(1, -8, 0, 18)
mHead.Position = UDim2.fromOffset(4, 3)
mHead.BackgroundTransparency = 1
mHead.Parent = mimicSec

local mTitle = cleanText(Instance.new("TextLabel"))
mTitle.Size = UDim2.new(0.76, -2, 1, 0)
mTitle.BackgroundTransparency = 1
mTitle.Text = "CP · Valentine"
mTitle.TextColor3 = C_ORANGE
mTitle.TextSize = 9
mTitle.Font = FONT_MED
mTitle.TextXAlignment = Enum.TextXAlignment.Left
mTitle.TextTruncate = Enum.TextTruncate.AtEnd
mTitle.Parent = mHead

local mColBtn = cleanText(Instance.new("TextButton"))
mColBtn.Size = UDim2.new(0.24, 0, 1, 0)
mColBtn.Position = UDim2.new(0.76, 0, 0, 0)
mColBtn.BackgroundColor3 = C_CARD
mColBtn.BorderSizePixel = 0
mColBtn.Text = "CL"
mColBtn.TextSize = 9
mColBtn.Font = FONT_MED
mColBtn.TextColor3 = C_ORANGE
mColBtn.Parent = mHead
cornerOnly(mColBtn, 5)

local mBox = Instance.new("Frame")
mBox.Size = UDim2.new(1, -8, 0, 20)
mBox.Position = UDim2.fromOffset(4, 23)
mBox.BackgroundTransparency = 1
mBox.Parent = mimicSec

local mSearch = cleanText(Instance.new("TextBox"))
mSearch.Size = UDim2.new(1, 0, 0, 17)
mSearch.BackgroundColor3 = C_CARD
mSearch.BorderSizePixel = 0
mSearch.Text = ""
mSearch.PlaceholderText = "SR"
mSearch.PlaceholderColor3 = C_MUTED
mSearch.TextColor3 = C_ORANGE
mSearch.TextSize = 9
mSearch.Font = FONT_MED
mSearch.ClearTextOnFocus = false
mSearch.Parent = mBox
cornerOnly(mSearch, 5)

local mScroll = Instance.new("ScrollingFrame")
mScroll.Size = UDim2.new(1, 0, 0, 42)
mScroll.Position = UDim2.fromOffset(0, 20)
mScroll.BackgroundColor3 = C_BLACK
mScroll.BorderSizePixel = 0
mScroll.ScrollBarThickness = 3
mScroll.ScrollBarImageColor3 = C_ORANGE
mScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
mScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
mScroll.Visible = false
mScroll.Parent = mBox
cornerOnly(mScroll, 5)
local mLay = Instance.new("UIListLayout", mScroll)
mLay.Padding = UDim.new(0, 2)
mLay.SortOrder = Enum.SortOrder.LayoutOrder

local killBottomBtn = cleanText(Instance.new("TextButton"))
killBottomBtn.LayoutOrder = 5
killBottomBtn.Size = UDim2.new(1, 0, 0, 20)
killBottomBtn.BackgroundColor3 = C_RED_BTN
killBottomBtn.BorderSizePixel = 0
killBottomBtn.Text = "OFF"
killBottomBtn.TextColor3 = C_TEXT
killBottomBtn.TextSize = 9
killBottomBtn.Font = FONT_MED
killBottomBtn.Parent = bodyScroll
cornerOnly(killBottomBtn, 6)

local refreshBtns, refreshDropdowns, ensureLoop, stopLoop = function() end, function() end, function() end, function() end

local function isMounted()
	if state.headSit or state.coordAnchor or not hum or not char then return false end
	if hum.Sit or hum.SeatPart ~= nil then return true end
	local t = char:FindFirstChildOfClass("Tool")
	if t then
		local n = string.lower(t.Name)
		if string.find(n, "carpet", 1, true) or string.find(n, "양탄자", 1, true) or string.find(n, "mount", 1, true) or string.find(n, "fly", 1, true) then
			return true
		end
	end
	return false
end

local function setNoclipChar(on)
	if not char then return end
	if on then
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then
				if savedColl[d] == nil then savedColl[d] = d.CanCollide end
				pcall(function() d.CanCollide = false end)
			end
		end
	else
		for p, v in pairs(savedColl) do
			if p and p.Parent then pcall(function() p.CanCollide = v end) end
			savedColl[p] = nil
		end
	end
end

local function setNoclip(on)
	state.noclip = on
	setNoclipChar(on)
	refreshBtns()
	if on then ensureLoop() else stopLoop() end
end

local HAZARDS = { "kill", "lava", "death", "dead", "spike", "hazard", "damage", "banana", "slip", "trip", "stun", "trap", "peel", "ragdoll", "킬", "용암", "사망", "바나나", "함정", "기절" }
local ovp = OverlapParams.new()
ovp.MaxParts = 32

local function isHazard(p)
	if not p or not p.Parent or (char and p:IsDescendantOf(char)) then return false end
	if p:IsA("SpawnLocation") or p:IsA("Seat") or p:IsA("VehicleSeat") then return false end
	local n = string.lower(p.Name)
	for _, k in ipairs(HAZARDS) do if string.find(n, k, 1, true) then return true end end
	if p.Parent and p.Parent ~= workspace then
		local pn = string.lower(p.Parent.Name)
		for _, k in ipairs(HAZARDS) do if string.find(pn, k, 1, true) then return true end end
	end
	return p.Size.Magnitude < 80 and (p:FindFirstChildOfClass("TouchTransmitter") ~= nil or p:FindFirstChildOfClass("Script") ~= nil)
end

local function guardPart(p)
	if not state.afkGuard or isMounted() or not isHazard(p) then return end
	guarded[p] = true
	pcall(function()
		p.CanTouch = false
		if p.Size.Magnitude < 25 and not p.Anchored then p.CanCollide = false end
	end)
end

local function unguardParts()
	for p in pairs(guarded) do
		if p and p.Parent then pcall(function() p.CanTouch = true end) end
		guarded[p] = nil
	end
end

track(workspace.DescendantAdded:Connect(function(d)
	if isDestroyed or not state.afkGuard or isMounted() then return end
	if d:IsA("BasePart") then guardPart(d)
	elseif d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then guardPart(d.Parent) end
end))

local function releaseLocks(h)
	if not h then return end
	pcall(function()
		h.Sit = false
		h.PlatformStand = false
		h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
		h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
		h:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
	end)
end

local function instantRespawn()
	if root then lastSafeCf = root.CFrame end
	if hum then
		releaseLocks(hum)
		pcall(function()
			hum.Health = 0
			hum:ChangeState(Enum.HumanoidStateType.Dead)
		end)
	end
	local sc = char
	task.delay(2.0, function()
		if not isDestroyed and player.Character == sc and (not hum or hum.Health <= 0) then
			releaseLocks(hum)
			pcall(function() player:LoadCharacter() end)
		end
	end)
end

local function setHighlight(tChar)
	if hlChar == tChar then return end
	hlChar = tChar
	if hlObj then pcall(function() hlObj:Destroy() end) hlObj = nil end
	if hlChar then
		pcall(function()
			local h = Instance.new("Highlight")
			h.FillColor = C_ORANGE
			h.OutlineColor = C_TEXT
			h.FillTransparency = 0.6
			h.Parent = hlChar
			hlObj = h
		end)
	end
end

local function setAutoAtk(on)
	if on then
		local t = (char and char:FindFirstChildOfClass("Tool")) or (lockedTool and lockedTool.Parent and lockedTool) or backpack:FindFirstChildOfClass("Tool")
		if not t then return end
		lockedTool = t
		state.autoAttack = true
		atkCount = 0
		lastAps = os.clock()
		ensureLoop()
	else
		state.autoAttack = false
		setHighlight(nil)
		stopLoop()
	end
	refreshBtns()
end

local function stepAutoAtk()
	if not root or not hum or hum.Health <= 0 then return end
	local activeTool = (lockedTool and lockedTool.Parent) and lockedTool or (char and char:FindFirstChildOfClass("Tool")) or backpack:FindFirstChildOfClass("Tool")
	if not activeTool then setAutoAtk(false) return end
	lockedTool = activeTool

	local closest = nil
	local best = BASE_DETECT_RANGE
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player and op.Character then
			local oroot = op.Character:FindFirstChild("HumanoidRootPart")
			local ohum = op.Character:FindFirstChildOfClass("Humanoid")
			if oroot and ohum and ohum.Health > 0 then
				local d = (root.Position - oroot.Position).Magnitude
				if d <= best then best = d closest = op.Character end
			end
		end
	end
	setHighlight(closest)
	if closest then
		pcall(function()
			swappingTool = true
			hum:UnequipTools()
			hum:EquipTool(activeTool)
			swappingTool = false
			activeTool:Activate()
		end)
		atkCount = atkCount + 1
	end
end

local function desiredSitCf(tp)
	local tChar = tp.Character
	local th = tChar and tChar:FindFirstChild("Head")
	local tr = tChar and tChar:FindFirstChild("HumanoidRootPart")
	local d = math.max(0, state.sitDist)
	if state.sitSpot == "head" then
		local bp = th or tr
		return bp and (bp.CFrame * CFrame.new(0, 1.65, math.clamp(d - 2.3, -2, 6))) or nil
	end
	local br = tr or th
	if not br then return nil end
	local _, y, _ = br.CFrame:ToOrientation()
	local fl = CFrame.new(br.Position) * CFrame.Angles(0, y, 0)
	if state.sitSpot == "front" then return fl * CFrame.new(0, -0.35, -d) * CFrame.Angles(0, math.rad(180), 0) end
	return fl * CFrame.new(0, -0.35, d)
end

local function updateSit()
	if not hum or not root or hum.Health <= 0 then return end
	if not selSit or not selSit.Parent then
		state.headSit = false
		snapCf = nil
		pcall(function() if hum.Sit then hum.Sit = false end end)
		refreshBtns()
		stopLoop()
		return
	end
	local thum = selSit.Character and selSit.Character:FindFirstChildOfClass("Humanoid")
	local cf = desiredSitCf(selSit)
	if cf and thum and thum.Health > 0 then
		pcall(function() if not hum.Sit then hum.Sit = true end end)
		snapTo(cf, 0.25)
	end
end

local function setHeadSit(on)
	if on then
		if not selSit or not selSit.Parent then return end
		state.headSit = true
		updateSit()
		ensureLoop()
	else
		state.headSit = false
		snapCf = nil
		pcall(function() if hum then hum.Sit = false end end)
		stopLoop()
	end
	refreshBtns()
end

local function updateSpec()
	local cam = workspace.CurrentCamera
	if not cam or not state.spectate or isDestroyed then return end
	local tp = getTargetPlayer()
	if not tp or not tp.Parent then return end
	local fp = tp.Character and (tp.Character:FindFirstChild("HumanoidRootPart") or tp.Character:FindFirstChild("Head"))
	if not fp then return end
	pcall(function()
		local fpos = fp.Position + Vector3.new(0, 1.2, 0)
		specDist = math.clamp(specDist, 2, DEFAULT_CAMERA_MAX_DIST)
		specPitch = math.clamp(specPitch, math.rad(-80), math.rad(80))
		local rot = CFrame.fromOrientation(specPitch, specYaw, 0)
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = CFrame.lookAt(fpos + (rot * Vector3.new(0, 0, specDist)), fpos)
	end)
end

local function setSpectate(on)
	state.spectate = on
	local cam = workspace.CurrentCamera
	if on then
		local tp = getTargetPlayer()
		if not tp or not tp.Parent then state.spectate = false refreshBtns() return end
		pcall(function()
			if cam then
				local lk = cam.CFrame.LookVector
				specYaw = math.atan2(-lk.X, -lk.Z)
				specPitch = math.asin(math.clamp(lk.Y, -0.95, 0.95))
			end
		end)
		updateSpec()
		ensureLoop()
	else
		specDrag = false
		pcall(function()
			if cam then
				cam.CameraType = Enum.CameraType.Custom
				if hum then cam.CameraSubject = hum end
			end
		end)
		applyCamMax()
		stopLoop()
	end
	refreshBtns()
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp or not state.spectate then return end
	if inp.UserInputType == Enum.UserInputType.MouseButton2 or inp.UserInputType == Enum.UserInputType.Touch then
		specDrag = true
		lastPtr = Vector2.new(inp.Position.X, inp.Position.Y)
	end
end))
track(UserInputService.InputEnded:Connect(function(inp)
	if isDestroyed or not state.spectate then return end
	if inp.UserInputType == Enum.UserInputType.MouseButton2 or inp.UserInputType == Enum.UserInputType.Touch then specDrag = false end
end))
track(UserInputService.InputChanged:Connect(function(inp, gp)
	if isDestroyed or not state.spectate then return end
	if specDrag and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
		local np = Vector2.new(inp.Position.X, inp.Position.Y)
		local d = np - lastPtr
		lastPtr = np
		specYaw = specYaw - d.X * 0.006
		specPitch = math.clamp(specPitch - d.Y * 0.005, math.rad(-80), math.rad(80))
		updateSpec()
	elseif not gp and inp.UserInputType == Enum.UserInputType.MouseWheel then
		specDist = math.clamp(specDist - inp.Position.Z * 1.5, 2, DEFAULT_CAMERA_MAX_DIST)
		updateSpec()
	end
end))

local function getAnim(c)
	local h = c and c:FindFirstChildOfClass("Humanoid")
	return h and h:FindFirstChildOfClass("Animator") or nil
end

local function clearMimic()
	for id, tr in pairs(mimicTracks) do
		pcall(function() tr:Stop(0.1) tr:Destroy() end)
		mimicTracks[id] = nil
	end
	pcall(function()
		local s = char and char:FindFirstChild("Animate")
		if s and s:IsA("LocalScript") then s.Disabled = false end
	end)
end

local function syncMimic()
	local tp = selMimic
	local ta = getAnim(tp and tp.Character)
	local ma = getAnim(char)
	if not tp or not tp.Parent or not ta or not ma then return end
	pcall(function()
		local s = char and char:FindFirstChild("Animate")
		if s and s:IsA("LocalScript") and not s.Disabled then s.Disabled = true end
		local active = {}
		for _, tr in ipairs(ta:GetPlayingAnimationTracks()) do
			if tr.IsPlaying and tr.Animation and tr.Animation.AnimationId ~= "" then active[tr.Animation.AnimationId] = tr end
		end
		for _, mt in ipairs(ma:GetPlayingAnimationTracks()) do
			local id = mt.Animation and mt.Animation.AnimationId
			if id and not active[id] and not mimicTracks[id] then mt:Stop(0.1) end
		end
		for id, mt in pairs(mimicTracks) do
			if not active[id] then mt:Stop(0.1) mt:Destroy() mimicTracks[id] = nil end
		end
		for id, ttr in pairs(active) do
			local mt = mimicTracks[id]
			if not mt then
				local a = Instance.new("Animation")
				a.AnimationId = id
				local ld = ma:LoadAnimation(a)
				if ld then
					ld.Priority = Enum.AnimationPriority.Action4
					ld.Looped = ttr.Looped
					ld:Play(0.08, math.max(ttr.WeightCurrent, 0.1), ttr.Speed)
					ld.TimePosition = ttr.TimePosition
					mimicTracks[id] = ld
					mt = ld
				end
			end
			if mt then
				if not mt.IsPlaying then mt:Play(0.05, math.max(ttr.WeightCurrent, 0.1), ttr.Speed) end
				mt:AdjustSpeed(ttr.Speed)
				mt:AdjustWeight(math.max(ttr.WeightCurrent, 0.1), 0.05)
				if math.abs(mt.TimePosition - ttr.TimePosition) > 0.18 then mt.TimePosition = ttr.TimePosition end
			end
		end
	end)
end

local function setMimic(on)
	if on then
		local tp = selMimic or selSit
		if not tp or not tp.Parent then return end
		selMimic = tp
		state.mimic = true
		mimicTimer = 0
		ensureLoop()
	else
		state.mimic = false
		clearMimic()
		stopLoop()
	end
	refreshBtns()
end

local function refreshCapsule()
	if isDestroyed then return end
	local ms = 0
	pcall(function()
		local it = Stats and Stats.Network and Stats.Network.ServerStatsItem and Stats.Network.ServerStatsItem["Data Ping"]
		if it then ms = math.floor(it:GetValue() + 0.5) end
	end)
	pingLbl.Text = tostring(ms) .. "ms"
	cntLbl.Text = tostring(#Players:GetPlayers())
	tgtLbl.Text = ((selSit and selSit.Parent) and selSit.DisplayName) or ((selMimic and selMimic.Parent) and selMimic.DisplayName) or "Valentine"
end

refreshDropdowns = function()
	if isDestroyed then return end
	pScroll.Visible = state.sitListOpen
	sitSection.Size = state.sitListOpen and UDim2.new(1, 0, 0, 111) or UDim2.new(1, 0, 0, 66)

	local mOpen = (not state.mimicCollapsed) and state.mimicListOpen
	mScroll.Visible = mOpen
	if state.mimicCollapsed then
		mBox.Visible = false
		mimicSec.Size = UDim2.new(1, 0, 0, 24)
	else
		mBox.Visible = true
		mBox.Size = mOpen and UDim2.new(1, -8, 0, 64) or UDim2.new(1, -8, 0, 20)
		mimicSec.Size = mOpen and UDim2.new(1, 0, 0, 90) or UDim2.new(1, 0, 0, 46)
	end
end

local function rebuildList(scroll, qRaw, sel, star, onPick)
	for _, c in ipairs(scroll:GetChildren()) do
		if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end
	end
	local q = string.lower(string.match(qRaw, "^%s*(.-)%s*$") or "")
	local n = 0
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			if q == "" or string.find(string.lower(op.Name), q, 1, true) or string.find(string.lower(op.DisplayName), q, 1, true) then
				n = n + 1
				local picked = (sel == op)
				local b = cleanText(Instance.new("TextButton"))
				b.LayoutOrder = n
				b.Size = UDim2.new(1, -4, 0, 17)
				b.BackgroundColor3 = picked and C_ORANGE or C_CARD
				b.BorderSizePixel = 0
				b.Text = (picked and (star and "★ " or "● ") or "") .. string.format("%s (@%s)", op.DisplayName, op.Name)
				b.TextColor3 = picked and C_BLACK or C_TEXT
				b.TextSize = 9
				b.Font = FONT_MED
				b.TextXAlignment = Enum.TextXAlignment.Left
				b.TextTruncate = Enum.TextTruncate.AtEnd
				b.Parent = scroll
				cornerOnly(b, 4)
				local p = Instance.new("UIPadding", b)
				p.PaddingLeft = UDim.new(0, 6)
				b.Activated:Connect(function() onPick(op) end)
			end
		end
	end
	if n == 0 then
		local l = cleanText(Instance.new("TextLabel"))
		l.Size = UDim2.new(1, 0, 0, 17)
		l.BackgroundTransparency = 1
		l.Text = "NONE"
		l.TextColor3 = C_MUTED
		l.TextSize = 9
		l.Font = FONT_MED
		l.Parent = scroll
	end
end

local function refreshLists()
	rebuildList(pScroll, pSearch.Text, selSit, false, function(op)
		selSit = op
		if not selMimic then selMimic = op end
		state.sitListOpen = false
		if state.headSit then updateSit() elseif state.spectate then updateSpec() end
		refreshDropdowns() refreshLists() refreshBtns() refreshCapsule()
	end)
	rebuildList(mScroll, mSearch.Text, selMimic, true, function(op)
		selMimic = op
		state.mimicListOpen = false
		clearMimic()
		refreshDropdowns() refreshLists() refreshBtns() refreshCapsule()
	end)
end

track(pSearch.Focused:Connect(function()
	state.sitListOpen = true
	refreshDropdowns()
end))
track(pSearch.InputBegan:Connect(function(inp)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		state.sitListOpen = not state.sitListOpen
		refreshDropdowns()
	end
end))
track(mSearch.Focused:Connect(function()
	state.mimicListOpen = true
	refreshDropdowns()
end))
track(mSearch.InputBegan:Connect(function(inp)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		state.mimicListOpen = not state.mimicListOpen
		refreshDropdowns()
	end
end))
track(pSearch:GetPropertyChangedSignal("Text"):Connect(refreshLists))
track(mSearch:GetPropertyChangedSignal("Text"):Connect(refreshLists))
track(Players.PlayerAdded:Connect(function() if not isDestroyed then refreshLists() refreshCapsule() end end))
track(Players.PlayerRemoving:Connect(function(lp)
	if isDestroyed then return end
	if selSit == lp then selSit = nil if state.headSit then setHeadSit(false) end end
	if selMimic == lp then selMimic = nil if state.mimic then setMimic(false) end end
	task.defer(function() if not isDestroyed then refreshLists() refreshBtns() refreshCapsule() end end)
end))

refreshBtns = function()
	if isDestroyed then return end
	keepBtn.BackgroundColor3 = state.keepPos and C_ORANGE or C_CARD
	keepBtn.TextColor3 = state.keepPos and C_BLACK or C_TEXT
	keepBtn.Text = state.keepPos and "KP ON" or "KP OFF"

	local tn = (selSit and selSit.Parent) and selSit.DisplayName or "Valentine"
	hsToggleBtn.BackgroundColor3 = state.headSit and C_ORANGE or C_CARD
	hsToggleBtn.TextColor3 = state.headSit and C_BLACK or C_TEXT
	hsToggleBtn.Text = string.format("HS(%s): %s", tn, state.headSit and "ON" or "OFF")

	spotH.BackgroundColor3 = (state.sitSpot == "head") and C_ORANGE or C_PANEL
	spotH.TextColor3 = (state.sitSpot == "head") and C_BLACK or C_TEXT
	spotF.BackgroundColor3 = (state.sitSpot == "front") and C_ORANGE or C_PANEL
	spotF.TextColor3 = (state.sitSpot == "front") and C_BLACK or C_TEXT
	spotB.BackgroundColor3 = (state.sitSpot == "back") and C_ORANGE or C_PANEL
	spotB.TextColor3 = (state.sitSpot == "back") and C_BLACK or C_TEXT

	mTitle.Text = "CP · " .. (((selMimic and selMimic.Parent) and selMimic.DisplayName) or "Valentine")

	local function stTile(b, on)
		b.BackgroundColor3 = on and C_ORANGE or C_DARK_GRAY
		b.TextColor3 = on and C_BLACK or C_TEXT
	end
	stTile(aaTile, state.autoAttack)
	stTile(hsTile, state.headSit)
	stTile(ncTile, state.noclip)

	local tEntry = TIME_CYCLE[state.timeCycleIndex] or TIME_CYCLE[1]
	timeLockTile.Text = tEntry.label
	stTile(timeLockTile, state.timeCycleIndex > 1)

	stTile(rsTile, state.spectate)
	stTile(afkCircle, state.afkGuard and state.coordAnchor)
	stTile(caCircle, state.coordAnchor)

	local cycVal = CYCLE_STEPS[state.cycleIndex]
	stTile(stepCycleCircle, cycVal ~= nil)
	stepCycleCircle.Text = cycVal and tostring(cycVal) or "OFF"

	stTile(faCircle, state.faTarget)
	stTile(cpTile, state.mimic)
	refreshCapsule()
end

local function killScript()
	if isDestroyed then return end
	isDestroyed = true
	state.autoAttack = false state.headSit = false state.noclip = false state.mimic = false
	state.spectate = false state.afkGuard = false state.coordAnchor = false
	state.faTarget = false state.cycleIndex = 0 state.timeCycleIndex = 1
	snapCf = nil lockedCf = nil
	if hbConn then pcall(function() hbConn:Disconnect() end) hbConn = nil end
	if rsConn then pcall(function() rsConn:Disconnect() end) rsConn = nil end
	for _, c in ipairs(charConns) do pcall(function() c:Disconnect() end) end
	table.clear(charConns)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	table.clear(conns)
	unguardParts()
	setNoclipChar(false)
	clearMimic()
	if hlObj then pcall(function() hlObj:Destroy() end) hlObj = nil end
	pcall(function()
		if baseClockTime ~= nil then Lighting.ClockTime = baseClockTime end
		local cam = workspace.CurrentCamera
		if cam then cam.CameraType = Enum.CameraType.Custom if hum then cam.CameraSubject = hum end end
		if hum then releaseLocks(hum) hum.WalkSpeed = DEFAULT_STAT_VALUE hum.UseJumpPower = true hum.JumpPower = DEFAULT_STAT_VALUE end
		gui:Destroy()
	end)
end

local function applyLayoutMode()
	if isDestroyed then return end
	if state.micro then
		bodyScroll.Visible = false
		collapsedGrid.Visible = false
		infoBar.Visible = false
		header.Visible = false
		mainFrame.BackgroundTransparency = 1
		mainStroke.Enabled = false
		mainFrame.Size = MICRO_SIZE
		microBtn.Visible = true
	elseif state.collapsed then
		bodyScroll.Visible = false
		collapsedGrid.Visible = true
		infoBar.Visible = true
		header.Visible = false
		microBtn.Visible = false
		mainFrame.BackgroundTransparency = 1
		mainStroke.Enabled = false
		mainFrame.Size = COLLAPSED_SIZE
		refreshCapsule()
	else
		bodyScroll.Visible = true
		collapsedGrid.Visible = false
		infoBar.Visible = false
		header.Visible = true
		microBtn.Visible = false
		mainFrame.BackgroundTransparency = 0
		mainStroke.Enabled = true
		mainFrame.Size = EXPANDED_SIZE
		applyCamMax()
	end
	refreshBtns()
end

local function setCollapsed(on)
	if isDestroyed then return end
	state.micro = false
	state.collapsed = on
	applyLayoutMode()
end

local function setMicro(on)
	if isDestroyed then return end
	state.micro = on
	if on then state.collapsed = true end
	applyLayoutMode()
end

local function setAfkCombined(on)
	state.afkGuard = on
	state.coordAnchor = on
	lockedCf = (on and root) and root.CFrame or nil
	if not on then
		unguardParts()
		pcall(function()
			if hum then
				hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
				hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
			end
		end)
	else
		pcall(function()
			if hum then
				hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
			end
		end)
	end
	refreshBtns()
	if on then ensureLoop() else stopLoop() end
end

do
	local drag, inpObj, startPos, startInput = false, nil, UDim2.new(), Vector3.zero
	local function beginDrag(inp)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			drag = true
			startInput = inp.Position
			startPos = mainFrame.Position
		end
	end
	local function trackDrag(inp)
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			inpObj = inp
		end
	end
	for _, obj in ipairs({ header, collapsedGrid, infoBar, microBtn }) do
		track(obj.InputBegan:Connect(beginDrag))
		track(obj.InputChanged:Connect(trackDrag))
	end
	track(UserInputService.InputChanged:Connect(function(inp)
		if drag and inp == inpObj then
			local d = inp.Position - startInput
			mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end))
	track(UserInputService.InputEnded:Connect(function(inp)
		if drag and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
			drag = false
		end
	end))
end

track(collapseBtn.Activated:Connect(function() setCollapsed(true) end))
track(microBtn.Activated:Connect(function() setMicro(false) end))
track(xModeTile.Activated:Connect(function() setMicro(true) end))
track(killBottomBtn.Activated:Connect(killScript))

track(wsBtn.Activated:Connect(function()
	local n = tonumber(string.match(wsInput.Text, "^%s*(.-)%s*$") or "")
	if n and n >= 0 and n <= 500 then
		state.walkSpeed = n
		applyStats()
	end
end))
track(jpBtn.Activated:Connect(function()
	local n = tonumber(string.match(jpInput.Text, "^%s*(.-)%s*$") or "")
	if n and n >= 0 and n <= 500 then
		state.jumpPower = n
		applyStats()
	end
end))

track(keepBtn.Activated:Connect(function()
	state.keepPos = not state.keepPos
	if state.keepPos and root then lastSafeCf = root.CFrame end
	refreshBtns()
	if state.keepPos then ensureLoop() else stopLoop() end
end))
track(instantBtn.Activated:Connect(instantRespawn))
track(hsToggleBtn.Activated:Connect(function() setHeadSit(not state.headSit) end))
track(spotH.Activated:Connect(function() state.sitSpot = "head" if state.headSit then updateSit() end refreshBtns() end))
track(spotF.Activated:Connect(function() state.sitSpot = "front" if state.headSit then updateSit() end refreshBtns() end))
track(spotB.Activated:Connect(function() state.sitSpot = "back" if state.headSit then updateSit() end refreshBtns() end))
track(sdBtn.Activated:Connect(function()
	local n = tonumber(string.match(sdInput.Text, "^%s*(.-)%s*$") or "")
	if n and n >= 0 and n <= 100 then state.sitDist = n if state.headSit then updateSit() end refreshBtns() end
end))
track(mColBtn.Activated:Connect(function()
	state.mimicCollapsed = not state.mimicCollapsed
	refreshDropdowns()
	mColBtn.Text = state.mimicCollapsed and "EX" or "CL"
end))

track(exTile.Activated:Connect(function() setCollapsed(false) end))
track(irTile.Activated:Connect(instantRespawn))
track(aaTile.Activated:Connect(function() setAutoAtk(not state.autoAttack) end))
track(hsTile.Activated:Connect(function() setHeadSit(not state.headSit) end))
track(ncTile.Activated:Connect(function() setNoclip(not state.noclip) end))

track(timeLockTile.Activated:Connect(function()
	state.timeCycleIndex = (state.timeCycleIndex % #TIME_CYCLE) + 1
	applyTimeLock()
	refreshBtns()
end))

track(rsTile.Activated:Connect(function() setSpectate(not state.spectate) end))

track(afkCircle.Activated:Connect(function()
	setAfkCombined(not (state.afkGuard and state.coordAnchor))
end))

track(caCircle.Activated:Connect(function()
	state.coordAnchor = not state.coordAnchor
	lockedCf = (state.coordAnchor and root) and root.CFrame or nil
	refreshBtns()
	if state.coordAnchor then ensureLoop() else stopLoop() end
end))

track(stepCycleCircle.Activated:Connect(function()
	state.cycleIndex = (state.cycleIndex + 1) % (#CYCLE_STEPS + 1)
	refreshBtns()
	if state.cycleIndex > 0 then ensureLoop() else stopLoop() end
end))

track(faCircle.Activated:Connect(function()
	local tp = getTargetPlayer()
	if not state.faTarget and not tp then return end
	state.faTarget = not state.faTarget
	refreshBtns()
	if state.faTarget then ensureLoop() else stopLoop() end
end))

track(cpTile.Activated:Connect(function() setMimic(not state.mimic) end))

local function doJump(h, r)
	local now = os.clock()
	if (now - lastJump) < 0.12 then return end
	lastJump = now
	jumpingNow = true
	pcall(function()
		local v = r.AssemblyLinearVelocity
		r.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y, state.jumpPower), v.Z)
		h.Jump = true
		h:ChangeState(Enum.HumanoidStateType.Jumping)
	end)
	task.delay(0.1, function() jumpingNow = false end)
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.Space then
		holdingJump = true
	elseif state.faTarget and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
		local tp = getTargetPlayer()
		if tp then strikeTargetWithoutTeleport(tp) end
	end
end))
track(UserInputService.InputEnded:Connect(function(inp)
	if inp.KeyCode == Enum.KeyCode.Space then holdingJump = false end
end))
track(UserInputService.JumpRequest:Connect(function()
	if isDestroyed or not hum or not root or hum.Health <= 0 or isMounted() or state.coordAnchor then return end
	if state.headSit then setHeadSit(false) return end
	doJump(hum, root)
end))

stopLoop = function()
	if not state.keepPos and not state.afkGuard and not state.autoAttack
		and not state.headSit and not state.noclip and not state.mimic and not state.spectate
		and not state.coordAnchor and not state.faTarget and state.cycleIndex == 0
	then
		if hbConn then pcall(function() hbConn:Disconnect() end) hbConn = nil end
	end
end

rsConn = track(RunService.RenderStepped:Connect(function(dt)
	if isDestroyed then return end
	suppressVisualDistortion()
	applyTimeLock()
	if state.collapsed and not state.micro then
		capTimer = capTimer + dt
		if capTimer >= 0.5 then capTimer = 0 refreshCapsule() end
	end
	if state.spectate then updateSpec() else applyCamMax() end
	if not hum or not root or hum.Health <= 0 then return end
	guardPos(root)
	applyStats()
	if (holdingJump or hum.Jump) and not isMounted() and not state.coordAnchor then
		if state.headSit then setHeadSit(false) return end
		doJump(hum, root)
	end
end))

ensureLoop = function()
	if isDestroyed or hbConn then return end
	hbConn = RunService.Heartbeat:Connect(function(dt)
		if isDestroyed or not hum or not root or hum.Health <= 0 then return end
		guardPos(root)
		applyStats()
		if state.noclip then setNoclipChar(true) end
		if state.keepPos then
			saveTimer = saveTimer + dt
			if saveTimer >= 0.2 then saveTimer = 0 lastSafeCf = root.CFrame end
		end
		if state.mimic then
			mimicTimer = mimicTimer + dt
			if mimicTimer >= 0.05 then mimicTimer = 0 syncMimic() end
		end
		if state.headSit then updateSit() end
		if state.spectate then updateSpec() end
		if not isMounted() and state.afkGuard then
			scanTimer = scanTimer + dt
			if scanTimer >= 0.08 then
				scanTimer = 0
				pcall(function()
					ovp.FilterDescendantsInstances = { char }
					for _, p in ipairs(workspace:GetPartBoundsInRadius(root.Position, 20, ovp)) do
						if not guarded[p] then guardPart(p) end
					end
				end)
			end
			if not state.headSit and not state.coordAnchor then
				pcall(function()
					root.AssemblyAngularVelocity = Vector3.zero
					local md = hum.MoveDirection
					local fm = Vector3.new(md.X, 0, md.Z)
					local v = root.AssemblyLinearVelocity
					local sy = v.Y
					if not jumpingNow and not holdingJump and not hum.Jump and v.Y > 2 then
						sy = 0
					elseif sy < -110 then
						sy = -110
					end
					if fm.Magnitude > 0.05 then
						local thz = fm.Unit * state.walkSpeed
						root.AssemblyLinearVelocity = Vector3.new(thz.X, sy, thz.Z)
					else
						root.AssemblyLinearVelocity = Vector3.new(0, sy, 0)
					end
				end)
			end
		end
		if state.faTarget then
			local tp = getTargetPlayer()
			if tp then strikeTargetWithoutTeleport(tp) end
		end
		if state.autoAttack then stepAutoAtk() end
	end)
end

local function bindChar(c)
	if isDestroyed then return end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	table.clear(mimicTracks)
	table.clear(savedColl)
	char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	holdingJump = false
	if not hum or not root then return end
	releaseLocks(hum)
	applyCamMax()
	applyStats()
	suppressVisualDistortion()
	if state.coordAnchor then lockedCf = root.CFrame end
	if state.noclip then setNoclipChar(true) end
	if state.keepPos or state.afkGuard or state.autoAttack or state.headSit
		or state.noclip or state.mimic or state.spectate or state.coordAnchor or state.faTarget or state.cycleIndex > 0
	then
		ensureLoop()
	end
	table.insert(charConns, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(applyStats))
	table.insert(charConns, hum:GetPropertyChangedSignal("JumpPower"):Connect(applyStats))
	table.insert(charConns, c.ChildAdded:Connect(function(ch)
		if not isDestroyed and ch:IsA("Tool") and not swappingTool then
			lockedTool = ch
			if state.faTarget then
				local tp = getTargetPlayer()
				if tp then strikeTargetWithoutTeleport(tp) end
			end
		end
	end))
	if state.keepPos and lastSafeCf then
		task.defer(function()
			if not isDestroyed and lastSafeCf then snapTo(lastSafeCf + Vector3.new(0, 2, 0), 0.5) end
		end)
	end
end

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))

suppressVisualDistortion()
applyCamMax()
applyTimeLock()
refreshDropdowns()
refreshLists()
refreshBtns()
refreshCapsule()
if state.afkGuard then ensureLoop() end
'''

with open("utility_script.lua", "w", encoding="utf-8") as f:
    f.write(lua_code)

print("Generated lines:", len(lua_code.splitlines()))
