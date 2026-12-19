local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local BASE_DETECT_RANGE = 5
local STAT_VALUE = 52
local DEFAULT_CAMERA_MAX_DIST = 100
local MAX_SELECTED_POOL = 5
local DEFAULT_SIT_DIST = 2.4
local DEFAULT_SIT_SPOT = "head"
local DEFAULT_HITBOX_TRANSPARENCY = 0.72
local MICRO_DOUBLE_TAP_SEC = 0.32
local ESP_TAG_STUD_OFFSET = Vector3.new(0, 4.4, 0)

local C_BLACK = Color3.fromRGB(0, 0, 0)
local C_PANEL = Color3.fromRGB(28, 28, 30)
local C_CARD = Color3.fromRGB(44, 44, 46)
local C_DARK_GRAY = Color3.fromRGB(62, 62, 66)
local C_LIGHT_GRAY = Color3.fromRGB(185, 185, 192)
local C_BORDER_LIGHT = Color3.fromRGB(165, 165, 170)
local C_ORANGE = Color3.fromRGB(255, 159, 10)
local C_ORANGE_DIM = Color3.fromRGB(145, 84, 0)
local C_RED_BTN = Color3.fromRGB(175, 34, 28)
local C_RED_ACCENT = Color3.fromRGB(255, 59, 48)
local C_BLUE = Color3.fromRGB(10, 132, 255)
local C_BRIGHT_BLUE = Color3.fromRGB(90, 200, 250)
local C_TEXT = Color3.fromRGB(242, 242, 247)
local C_MUTED = Color3.fromRGB(142, 142, 148)

local VERSION_TEXT = "Valentine X5.1"

local function safeFont(name, fallback)
	local ok, f = pcall(function() return Enum.Font[name] end)
	return (ok and f) or fallback or Enum.Font.SourceSans
end

local FONT_BOLD = safeFont("GothamBold", Enum.Font.SourceSansBold)
local FONT_MED = safeFont("GothamMedium", Enum.Font.SourceSans)

local function cleanText(inst)
	if inst and (inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")) then
		inst.TextStrokeTransparency = 1
	end
	return inst
end

local function trimFrontWithDots(str, maxLen)
	str = tostring(str or "")
	if #str <= maxLen then return str end
	if maxLen <= 3 then return string.rep(".", math.max(0, maxLen)) end
	return "..." .. string.sub(str, #str - (maxLen - 3) + 1)
end

local isDestroyed = false
local conns, charConns = {}, {}
local function track(c)
	if c then table.insert(conns, c) end
	return c
end

local state = {
	afkGuard = true,
	autoAttack = false,
	headSit = false,
	sitSpot = DEFAULT_SIT_SPOT,
	sitDist = DEFAULT_SIT_DIST,
	spectate = false,
	collapsed = true,
	micro = false,
	menuLocked = false,
	bringTarget = false,
	dEspPlus = false,
	chaseRedAlert = false,
	holdSkyAlert = false,
	listExpanded = true,
}

local SCALE = 0.7
local TILE_SIZE = math.floor(42 * SCALE)
local TILE_GAP = math.max(2, math.floor(3 * SCALE))
local BAR_HEIGHT = math.floor(22 * SCALE)
local GRID_TOP = math.floor(14 * SCALE)
local GRID_H = TILE_SIZE * 3 + TILE_GAP * 2
local BAR_GAP_FROM_GRID = math.floor(12 * SCALE)
local COLLAPSED_SIZE = UDim2.fromOffset(
	TILE_SIZE * 4 + TILE_GAP * 3 + math.floor(16 * SCALE),
	GRID_TOP + GRID_H + BAR_GAP_FROM_GRID + BAR_HEIGHT + math.floor(8 * SCALE)
)
local EXPANDED_W = 206
local EXPANDED_SIZE = UDim2.fromOffset(EXPANDED_W, 212)
local MICRO_SIZE = UDim2.fromOffset(44, 44)

local char, hum, root = nil, nil, nil
local snapCf = nil
local snapUntil = 0
local hbConn, rsConn = nil, nil
local guarded = {}
local friendCache = {}
local holdingJump, jumpingNow = false, false
local lastJump, scanTimer, capTimer, immTimer = 0, 0, 0, 0
local menuPos = UDim2.fromScale(0.66, 0.14)
local microPos = UDim2.fromScale(0.84, 0.14)
local lastMicroTapTime = 0
local microDidDrag = false

local playerRecords = {}
local selectedPoolIds = {}
local selectedOrder = {}
local activeChaseId = nil
local offlineDisplayText = nil
local searchQuery = ""

local specYaw, specPitch, specDist = 0, math.rad(16), 9
local specDrag, lastPtr = false, Vector2.zero
local lockedTool, swappingTool = nil, false
local espVisuals = {}
local savedHitboxParts = {}

local gui = Instance.new("ScreenGui")
gui.Name = "UtGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = playerGui

local function isFriendPlayer(op)
	if not op or op == player then return false end
	local uid = op.UserId
	if friendCache[uid] ~= nil then
		return friendCache[uid]
	end
	local ok, res = pcall(function()
		return player:IsFriendsWith(uid)
	end)
	local isFriend = ok and (res == true)
	friendCache[uid] = isFriend
	return isFriend
end

local function registerPlayerRecord(op)
	if not op or op == player then return end
	local uid = op.UserId
	playerRecords[uid] = {
		playerObj = op,
		displayName = op.DisplayName,
		userName = op.Name,
		online = true,
	}
	task.spawn(function()
		isFriendPlayer(op)
	end)
end

local function syncPlayerRecords()
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			registerPlayerRecord(op)
		end
	end
end

local function touchSelectedOrder(uid)
	for i = #selectedOrder, 1, -1 do
		if selectedOrder[i] == uid then
			table.remove(selectedOrder, i)
		end
	end
	table.insert(selectedOrder, uid)
end

local function promoteChaseToTop(uid)
	if not uid then return end
	for i = #selectedOrder, 1, -1 do
		if selectedOrder[i] == uid then
			table.remove(selectedOrder, i)
		end
	end
	table.insert(selectedOrder, 1, uid)
end

local function getOrderedSelectedIds()
	local ordered = {}
	local seen = {}
	if activeChaseId and selectedPoolIds[activeChaseId] and playerRecords[activeChaseId] then
		table.insert(ordered, activeChaseId)
		seen[activeChaseId] = true
	end
	for _, uid in ipairs(selectedOrder) do
		if not seen[uid] and selectedPoolIds[uid] and playerRecords[uid] then
			table.insert(ordered, uid)
			seen[uid] = true
		end
	end
	for uid, on in pairs(selectedPoolIds) do
		if on and not seen[uid] and playerRecords[uid] then
			table.insert(ordered, uid)
			seen[uid] = true
		end
	end
	return ordered
end

local function getSelectedPoolCount()
	local n = 0
	for uid, on in pairs(selectedPoolIds) do
		if on and playerRecords[uid] then
			n = n + 1
		end
	end
	return n
end

local function getActiveChaseTarget()
	if not activeChaseId then return nil end
	local rec = playerRecords[activeChaseId]
	if rec and rec.online and rec.playerObj and rec.playerObj.Parent then
		return rec.playerObj
	end
	return nil
end

local function applyCamMax()
	if state.spectate or isDestroyed then return end
	pcall(function()
		player.CameraMaxZoomDistance = DEFAULT_CAMERA_MAX_DIST
		if player.CameraMinZoomDistance > DEFAULT_CAMERA_MAX_DIST then player.CameraMinZoomDistance = 0.5 end
	end)
end

local function applyStats52()
	if not hum or isDestroyed then return end
	pcall(function()
		if not hum.UseJumpPower then hum.UseJumpPower = true end
		if hum.JumpPower ~= STAT_VALUE then hum.JumpPower = STAT_VALUE end
		if hum.WalkSpeed ~= STAT_VALUE then hum.WalkSpeed = STAT_VALUE end
	end)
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
	if snapCf then
		if os.clock() > snapUntil then snapCf = nil return end
		if (r.Position - snapCf.Position).Magnitude > 5 then
			pcall(function()
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				r.CFrame = snapCf
			end)
		end
	end
end

local function getMyReferencePos()
	local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
	local myHum = hum or (player.Character and player.Character:FindFirstChildOfClass("Humanoid"))
	if myHum and myHum.SeatPart and myHum.SeatPart:IsA("BasePart") then
		return myHum.SeatPart.Position
	end
	if myRoot and myRoot:IsA("BasePart") and myRoot.Parent then
		return myRoot.Position
	end
	local myChar = char or player.Character
	local fallbackPart = myChar and (myChar:FindFirstChild("Head") or myChar:FindFirstChildWhichIsA("BasePart", true))
	if fallbackPart and fallbackPart:IsA("BasePart") then
		return fallbackPart.Position
	end
	local cam = Workspace.CurrentCamera
	return cam and cam.CFrame.Position or nil
end

local function getTargetPartForPlayer(tp)
	local tChar = tp and tp.Character
	if not tChar then return nil end
	return tChar:FindFirstChild("HumanoidRootPart")
		or tChar:FindFirstChild("UpperTorso")
		or tChar:FindFirstChild("Torso")
		or tChar:FindFirstChild("Head")
		or tChar:FindFirstChildWhichIsA("BasePart", true)
end

local function getTargetDistanceMeters(tp)
	tp = tp or getActiveChaseTarget()
	local myPos = getMyReferencePos()
	local tPart = getTargetPartForPlayer(tp)
	if myPos and tPart and tPart:IsA("BasePart") then
		return math.floor((myPos - tPart.Position).Magnitude + 0.5)
	end
	return nil
end

local function restoreSingleHitboxPart(part, orig)
	if not orig then return end
	if orig.outlineBox then
		pcall(function() orig.outlineBox:Destroy() end)
		orig.outlineBox = nil
	end
	if part and part.Parent then
		pcall(function()
			part.Size = orig.Size
			part.Transparency = orig.Transparency
			part.CanCollide = orig.CanCollide
		end)
	end
end

local function restoreFlexibleHitboxes()
	for part, orig in pairs(savedHitboxParts) do
		restoreSingleHitboxPart(part, orig)
		savedHitboxParts[part] = nil
	end
end

local function ensureHitboxOutline(hrp, orig)
	if not orig.outlineBox or not orig.outlineBox.Parent then
		local ok, sb = pcall(function()
			local box = Instance.new("SelectionBox")
			box.Name = "DEspPlusOutline"
			box.Adornee = hrp
			box.Color3 = C_BLACK
			box.LineThickness = 0.035
			box.Transparency = 0
			box.Parent = gui
			return box
		end)
		if ok then orig.outlineBox = sb end
	else
		orig.outlineBox.Adornee = hrp
		orig.outlineBox.Color3 = C_BLACK
	end
end

local function stepFlexibleHitbox()
	if isDestroyed or not state.dEspPlus then
		restoreFlexibleHitboxes()
		return
	end
	local tp = getActiveChaseTarget()
	local tPart = getTargetPartForPlayer(tp)
	if not tp or not tp.Character or not tPart or not tPart:IsA("BasePart") then
		restoreFlexibleHitboxes()
		return
	end

	local myPos = getMyReferencePos()
	local distToTarget = myPos and (myPos - tPart.Position).Magnitude or 0
	local baseReach = math.max(5, (tonumber(state.sitDist) or DEFAULT_SIT_DIST) * 2.5)
	local flexSpan = math.clamp(math.max(baseReach, distToTarget + baseReach), 5, 600)

	for part, orig in pairs(savedHitboxParts) do
		if part ~= tPart then
			restoreSingleHitboxPart(part, orig)
			savedHitboxParts[part] = nil
		end
	end

	if not savedHitboxParts[tPart] then
		savedHitboxParts[tPart] = {
			Size = tPart.Size,
			Transparency = tPart.Transparency,
			CanCollide = tPart.CanCollide,
			outlineBox = nil,
		}
	end

	local orig = savedHitboxParts[tPart]
	ensureHitboxOutline(tPart, orig)

	pcall(function()
		tPart.Size = Vector3.new(flexSpan, math.max(7, baseReach * 1.4), flexSpan)
		tPart.Transparency = DEFAULT_HITBOX_TRANSPARENCY
		tPart.CanCollide = false
	end)
end

local function clearEspVisuals()
	for uid, vis in pairs(espVisuals) do
		if vis.highlight then pcall(function() vis.highlight:Destroy() end) end
		if vis.banner then pcall(function() vis.banner:Destroy() end) end
		espVisuals[uid] = nil
	end
end

local function createBannerForPlayer(tp, accentColor, labelText)
	local adornee = tp and tp.Character and (tp.Character:FindFirstChild("Head") or getTargetPartForPlayer(tp))
	if not adornee or not adornee:IsA("BasePart") then return nil end
	local created = nil
	pcall(function()
		local bb = Instance.new("BillboardGui")
		bb.Name = "ChaseEspBanner"
		bb.Adornee = adornee
		bb.Size = UDim2.fromOffset(126, 20)
		bb.StudsOffset = ESP_TAG_STUD_OFFSET
		bb.AlwaysOnTop = true
		bb.Parent = gui

		local pill = Instance.new("Frame")
		pill.Size = UDim2.fromScale(1, 1)
		pill.BackgroundColor3 = accentColor
		pill.BackgroundTransparency = 0.78
		pill.BorderSizePixel = 0
		pill.Parent = bb
		Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

		local stroke = Instance.new("UIStroke", pill)
		stroke.Color = accentColor
		stroke.Transparency = 0.25
		stroke.Thickness = 1.5

		local lbl = cleanText(Instance.new("TextLabel"))
		lbl.Size = UDim2.new(1, -10, 1, 0)
		lbl.Position = UDim2.fromOffset(5, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = C_TEXT
		lbl.TextSize = 8
		lbl.Font = FONT_BOLD
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Parent = pill

		created = bb
	end)
	return created
end

local function applyEspToPlayer(tp, accentColor)
	if not tp or not tp.Character then return end
	local hl = nil
	pcall(function()
		local h = Instance.new("Highlight")
		h.Name = "ChaseEspOutline"
		h.Adornee = tp.Character
		h.FillTransparency = 1
		h.OutlineColor = accentColor
		h.OutlineTransparency = 0
		h.Parent = tp.Character
		hl = h
	end)
	local d = getTargetDistanceMeters(tp)
	local txt = d and string.format("%s · %dm", tp.DisplayName, d) or tp.DisplayName
	local bb = createBannerForPlayer(tp, accentColor, txt)
	espVisuals[tp.UserId] = { highlight = hl, banner = bb }
end

local function updateChaseVisuals()
	clearEspVisuals()
	if isDestroyed then return end

	local chasePlr = getActiveChaseTarget()
	if chasePlr and state.chaseRedAlert then
		applyEspToPlayer(chasePlr, C_RED_ACCENT)
	end

	if state.holdSkyAlert then
		for _, uid in ipairs(getOrderedSelectedIds()) do
			if uid ~= activeChaseId then
				local rec = playerRecords[uid]
				if rec and rec.online and rec.playerObj and rec.playerObj.Parent then
					applyEspToPlayer(rec.playerObj, C_BRIGHT_BLUE)
				end
			end
		end
	end
end

local function pullTargetFacingMe()
	if not state.bringTarget or isDestroyed then return end
	local myPos = getMyReferencePos()
	if not myPos then return end
	local tp = getActiveChaseTarget()
	local tChar = tp and tp.Character
	local tRoot = tChar and (tChar:FindFirstChild("HumanoidRootPart") or tChar:FindFirstChild("Torso") or tChar:FindFirstChild("UpperTorso"))
	if not tRoot or not tRoot:IsA("BasePart") then return end

	local dist = math.max(0, state.sitDist)
	local yaw = 0
	if root and root.Parent then
		local _, ry, _ = root.CFrame:ToOrientation()
		yaw = ry
	end
	local frontPos = (CFrame.new(myPos) * CFrame.Angles(0, yaw, 0) * CFrame.new(0, 0, -dist)).Position
	local faceMyPos = Vector3.new(myPos.X, frontPos.Y, myPos.Z)
	local targetFaceCf = ((faceMyPos - frontPos).Magnitude > 1e-4) and CFrame.lookAt(frontPos, faceMyPos) or CFrame.new(frontPos)

	pcall(function()
		for _, part in ipairs(tChar:GetDescendants()) do
			if part:IsA("BasePart") then
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
			end
		end
		tRoot.CFrame = targetFaceCf
	end)
end

local microFrame = Instance.new("Frame")
microFrame.Name = "UtMicroFrame"
microFrame.Size = MICRO_SIZE
microFrame.Position = microPos
microFrame.BackgroundTransparency = 1
microFrame.BorderSizePixel = 0
microFrame.Active = true
microFrame.Visible = false
microFrame.Parent = gui

local microBtn = Instance.new("TextButton")
microBtn.Name = "MicroToggle"
microBtn.Size = UDim2.fromScale(1, 1)
microBtn.Position = UDim2.fromOffset(0, 0)
microBtn.BackgroundColor3 = C_ORANGE
microBtn.BorderSizePixel = 0
microBtn.Text = ""
microBtn.AutoButtonColor = false
microBtn.Active = true
microBtn.Parent = microFrame
Instance.new("UICorner", microBtn).CornerRadius = UDim.new(1, 0)

local microOuterStroke = Instance.new("UIStroke", microBtn)
microOuterStroke.Name = "BlackBorder"
microOuterStroke.Color = C_BLACK
microOuterStroke.Thickness = 3

local microInnerRing = Instance.new("Frame")
microInnerRing.Size = UDim2.new(1, -12, 1, -12)
microInnerRing.Position = UDim2.fromOffset(6, 6)
microInnerRing.BackgroundColor3 = C_ORANGE
microInnerRing.BorderSizePixel = 0
microInnerRing.Active = false
microInnerRing.Parent = microBtn
Instance.new("UICorner", microInnerRing).CornerRadius = UDim.new(1, 0)

local microInnerStroke = Instance.new("UIStroke", microInnerRing)
microInnerStroke.Name = "InnerBlackBorder"
microInnerStroke.Color = C_BLACK
microInnerStroke.Thickness = 2

local mainFrame = Instance.new("Frame")
mainFrame.Size = state.collapsed and COLLAPSED_SIZE or EXPANDED_SIZE
mainFrame.Position = menuPos
mainFrame.BackgroundColor3 = C_BLACK
mainFrame.BackgroundTransparency = state.collapsed and 1 or 0
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = gui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 14)

local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = C_BORDER_LIGHT
mainStroke.Thickness = 1
mainStroke.Enabled = not state.collapsed

local isDraggingFrame = false

local function getViewportBounds()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local guiSize = gui.AbsoluteSize
	local w = (guiSize.X > 10) and guiSize.X or vp.X
	local h = (guiSize.Y > 10) and guiSize.Y or vp.Y
	return w, h
end

local function clampFrameToScreen(frame, fallbackSize, isMicroTarget, force)
	if isDestroyed or not frame or not frame.Parent then return end
	if isDraggingFrame and not force then return end
	local vpW, vpH = getViewportBounds()
	local w = frame.Size.X.Offset
	local h = frame.Size.Y.Offset
	if w <= 0 or h <= 0 then
		w = fallbackSize and fallbackSize.X.Offset or math.max(1, frame.AbsoluteSize.X)
		h = fallbackSize and fallbackSize.Y.Offset or math.max(1, frame.AbsoluteSize.Y)
	end
	local margin = 4
	local curX = frame.Position.X.Scale * vpW + frame.Position.X.Offset
	local curY = frame.Position.Y.Scale * vpH + frame.Position.Y.Offset

	local maxX = math.max(margin, vpW - w - margin)
	local maxY = math.max(margin, vpH - h - margin)
	local nextX = math.clamp(curX, margin, maxX)
	local nextY = math.clamp(curY, margin, maxY)

	if math.abs(nextX - curX) > 1 or math.abs(nextY - curY) > 1 then
		frame.Position = UDim2.fromOffset(math.floor(nextX + 0.5), math.floor(nextY + 0.5))
	end
	if isMicroTarget then
		microPos = frame.Position
	else
		menuPos = frame.Position
	end
end

local function clampMainFrameToScreen(force)
	if state.micro then
		clampFrameToScreen(microFrame, MICRO_SIZE, true, force)
	else
		clampFrameToScreen(mainFrame, state.collapsed and COLLAPSED_SIZE or EXPANDED_SIZE, false, force)
	end
end

do
	local cam = Workspace.CurrentCamera
	if cam then
		track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(function() clampMainFrameToScreen(true) end))
	end
	track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local newCam = Workspace.CurrentCamera
		if newCam then
			track(newCam:GetPropertyChangedSignal("ViewportSize"):Connect(function() clampMainFrameToScreen(true) end))
		end
		clampMainFrameToScreen(true)
	end))
end

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 24)
header.BackgroundColor3 = C_PANEL
header.BorderSizePixel = 0
header.Active = true
header.Visible = not state.collapsed
header.Parent = mainFrame
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 14)

local headerCover = Instance.new("Frame")
headerCover.Size = UDim2.new(1, 0, 0, 9)
headerCover.Position = UDim2.new(0, 0, 1, -9)
headerCover.BackgroundColor3 = C_PANEL
headerCover.BorderSizePixel = 0
headerCover.Parent = header

local versionLabel = cleanText(Instance.new("TextLabel"))
versionLabel.Name = "VersionLabel"
versionLabel.Size = UDim2.new(1, -44, 1, 0)
versionLabel.Position = UDim2.fromOffset(8, 0)
versionLabel.BackgroundTransparency = 1
versionLabel.Text = VERSION_TEXT
versionLabel.TextColor3 = C_LIGHT_GRAY
versionLabel.TextSize = 8
versionLabel.Font = FONT_MED
versionLabel.TextXAlignment = Enum.TextXAlignment.Left
versionLabel.TextYAlignment = Enum.TextYAlignment.Center
versionLabel.TextTruncate = Enum.TextTruncate.AtEnd
versionLabel.Active = false
versionLabel.Parent = header

local collapseBtn = cleanText(Instance.new("TextButton"))
collapseBtn.Size = UDim2.fromOffset(30, 16)
collapseBtn.Position = UDim2.new(1, -35, 0.5, -8)
collapseBtn.BackgroundColor3 = C_CARD
collapseBtn.BorderSizePixel = 0
collapseBtn.Text = "<"
collapseBtn.TextColor3 = C_ORANGE
collapseBtn.TextSize = 10
collapseBtn.Font = FONT_BOLD
collapseBtn.Parent = header
Instance.new("UICorner", collapseBtn).CornerRadius = UDim.new(0, 7)

local collapsedGrid = Instance.new("Frame")
collapsedGrid.Size = UDim2.new(1, -math.floor(16 * SCALE), 0, GRID_H)
collapsedGrid.Position = UDim2.fromOffset(math.floor(8 * SCALE), GRID_TOP)
collapsedGrid.BackgroundTransparency = 1
collapsedGrid.Active = true
collapsedGrid.Visible = state.collapsed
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

local totalGridW = TILE_SIZE * 4 + TILE_GAP * 3
local dEspPlusW = TILE_SIZE * 2 + TILE_GAP

local exTile = makeCircle(row1, 1, ">", C_DARK_GRAY, nil, nil, 12)
local srpTile = makeCircle(row1, 2, "SRP", C_ORANGE_DIM)
local kTile = makeCircle(row1, 3, "K", C_DARK_GRAY)
local xModeTile = makeCircle(row1, 4, "x", C_RED_BTN, nil, nil, 15)

local hsTile = makeCircle(row2, 1, "HS", C_DARK_GRAY)
local tvTile = makeCircle(row2, 2, "TV", C_DARK_GRAY)
local dEspPlusTile = makeCircle(row2, 3, "D-ESP+", C_DARK_GRAY, dEspPlusW, TILE_SIZE, 8)

local faW = TILE_SIZE * 2 + TILE_GAP
local afkW = math.max(TILE_SIZE * 2, totalGridW - faW - TILE_GAP)

local faCircle = makeCircle(row3, 1, "FA", C_DARK_GRAY, faW, TILE_SIZE)
local afkCircle = makeCircle(row3, 2, "AFK", C_ORANGE, afkW, TILE_SIZE)

local infoBar = Instance.new("Frame")
infoBar.Size = UDim2.new(1, -math.floor(16 * SCALE), 0, BAR_HEIGHT)
infoBar.Position = UDim2.fromOffset(math.floor(8 * SCALE), GRID_TOP + GRID_H + BAR_GAP_FROM_GRID)
infoBar.BackgroundColor3 = C_BLACK
infoBar.BorderSizePixel = 0
infoBar.ClipsDescendants = true
infoBar.Visible = state.collapsed
infoBar.Parent = mainFrame
Instance.new("UICorner", infoBar).CornerRadius = UDim.new(1, 0)

local chaseInfoLbl = cleanText(Instance.new("TextLabel"))
chaseInfoLbl.Size = UDim2.new(1, -8, 1, 0)
chaseInfoLbl.Position = UDim2.fromOffset(4, 0)
chaseInfoLbl.BackgroundTransparency = 1
chaseInfoLbl.Text = "NONE"
chaseInfoLbl.TextColor3 = C_ORANGE
chaseInfoLbl.TextSize = 8
chaseInfoLbl.Font = FONT_BOLD
chaseInfoLbl.TextXAlignment = Enum.TextXAlignment.Center
chaseInfoLbl.TextYAlignment = Enum.TextYAlignment.Center
chaseInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd
chaseInfoLbl.Parent = infoBar

local bodyScroll = Instance.new("ScrollingFrame")
bodyScroll.Size = UDim2.new(1, -6, 1, -30)
bodyScroll.Position = UDim2.fromOffset(3, 27)
bodyScroll.BackgroundTransparency = 1
bodyScroll.BorderSizePixel = 0
bodyScroll.ScrollBarThickness = 0
bodyScroll.ScrollingEnabled = false
bodyScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
bodyScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
bodyScroll.Visible = not state.collapsed
bodyScroll.Parent = mainFrame

local layout = Instance.new("UIListLayout", bodyScroll)
layout.Padding = UDim.new(0, 3)
layout.SortOrder = Enum.SortOrder.LayoutOrder

local function cornerOnly(obj, r) Instance.new("UICorner", obj).CornerRadius = UDim.new(0, r or 6) end

local function makeBtn(parent, size, pos, bg, txt, tColor, tSize, font, r)
	local b = cleanText(Instance.new("TextButton"))
	b.Size = size
	if pos then b.Position = pos end
	b.BackgroundColor3 = bg
	b.BorderSizePixel = 0
	b.Text = txt
	b.TextColor3 = tColor or C_TEXT
	b.TextSize = tSize or 8
	b.Font = font or FONT_MED
	b.Parent = parent
	cornerOnly(b, r or 5)
	return b
end

local function makeBox(parent, size, pos, txt, ph)
	local tb = cleanText(Instance.new("TextBox"))
	tb.Size = size
	if pos then tb.Position = pos end
	tb.BackgroundColor3 = C_CARD
	tb.BorderSizePixel = 0
	tb.Text = txt
	tb.PlaceholderText = ph
	tb.PlaceholderColor3 = C_MUTED
	tb.TextColor3 = C_ORANGE
	tb.TextSize = 8
	tb.Font = FONT_MED
	tb.ClearTextOnFocus = false
	tb.Parent = parent
	cornerOnly(tb, 5)
	return tb
end

local sitSection = Instance.new("Frame")
sitSection.LayoutOrder = 1
sitSection.Size = UDim2.new(1, 0, 0, 152)
sitSection.BackgroundColor3 = C_PANEL
sitSection.BorderSizePixel = 0
sitSection.Parent = bodyScroll
cornerOnly(sitSection, 6)

local sitTop = Instance.new("Frame")
sitTop.Size = UDim2.new(1, -4, 0, 17)
sitTop.Position = UDim2.fromOffset(2, 2)
sitTop.BackgroundTransparency = 1
sitTop.Parent = sitSection

local hsToggleBtn = makeBtn(sitTop, UDim2.new(0.56, -1, 1, 0), nil, C_CARD, "HS OFF", C_TEXT, 7, FONT_BOLD, 5)
hsToggleBtn.TextTruncate = Enum.TextTruncate.AtEnd

local spotPicker = Instance.new("Frame")
spotPicker.Size = UDim2.new(0.44, -1, 1, 0)
spotPicker.Position = UDim2.new(0.56, 1, 0, 0)
spotPicker.BackgroundColor3 = C_CARD
spotPicker.BorderSizePixel = 0
spotPicker.Parent = sitTop
cornerOnly(spotPicker, 5)
local spotLay = Instance.new("UIListLayout", spotPicker)
spotLay.FillDirection = Enum.FillDirection.Horizontal
spotLay.Padding = UDim.new(0, 1)
spotLay.SortOrder = Enum.SortOrder.LayoutOrder

local spotH = makeBtn(spotPicker, UDim2.new(0.34, -1, 1, 0), nil, C_PANEL, "H", C_TEXT, 7, FONT_MED, 4)
spotH.LayoutOrder = 1
local spotF = makeBtn(spotPicker, UDim2.new(0.33, -1, 1, 0), nil, C_PANEL, "F", C_TEXT, 7, FONT_MED, 4)
spotF.LayoutOrder = 2
local spotB = makeBtn(spotPicker, UDim2.new(0.33, -1, 1, 0), nil, C_PANEL, "B", C_TEXT, 7, FONT_MED, 4)
spotB.LayoutOrder = 3

local sdRow = Instance.new("Frame")
sdRow.Size = UDim2.new(1, -4, 0, 16)
sdRow.Position = UDim2.fromOffset(2, 21)
sdRow.BackgroundTransparency = 1
sdRow.Parent = sitSection

local sdInput = makeBox(sdRow, UDim2.new(0.28, -1, 1, 0), nil, tostring(state.sitDist), "2.4")
sdInput.TextSize = 7
local sdBtn = makeBtn(sdRow, UDim2.new(0.18, -1, 1, 0), UDim2.new(0.28, 0, 0, 0), C_CARD, "SD", C_ORANGE, 7, FONT_BOLD, 4)
local redAlertToggleBtn = makeBtn(sdRow, UDim2.new(0.27, -1, 1, 0), UDim2.new(0.46, 1, 0, 0), C_CARD, "RED OFF", C_TEXT, 7, FONT_BOLD, 4)
local skyAlertToggleBtn = makeBtn(sdRow, UDim2.new(0.27, -1, 1, 0), UDim2.new(0.73, 1, 0, 0), C_CARD, "SKY OFF", C_BRIGHT_BLUE, 7, FONT_BOLD, 4)

local searchFoldRow = Instance.new("Frame")
searchFoldRow.Size = UDim2.new(1, -4, 0, 15)
searchFoldRow.Position = UDim2.fromOffset(2, 39)
searchFoldRow.BackgroundTransparency = 1
searchFoldRow.Parent = sitSection

local directInputBox = makeBox(searchFoldRow, UDim2.new(0.76, -1, 1, 0), nil, "", "SR")
directInputBox.TextSize = 7

local listFoldBtn = makeBtn(searchFoldRow, UDim2.new(0.24, 0, 1, 0), UDim2.new(0.76, 0, 0, 0), C_CARD, "LIST-", C_ORANGE, 7, FONT_BOLD, 4)

local pScroll = Instance.new("ScrollingFrame")
pScroll.Size = UDim2.new(1, -4, 0, 44)
pScroll.Position = UDim2.fromOffset(2, 56)
pScroll.BackgroundColor3 = C_BLACK
pScroll.BorderSizePixel = 0
pScroll.ScrollBarThickness = 2
pScroll.ScrollBarImageColor3 = C_ORANGE
pScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
pScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
pScroll.Visible = true
pScroll.Parent = sitSection
cornerOnly(pScroll, 5)
local pLay = Instance.new("UIListLayout", pScroll)
pLay.Padding = UDim.new(0, 2)
pLay.SortOrder = Enum.SortOrder.LayoutOrder

local selectedChaseBar = Instance.new("Frame")
selectedChaseBar.Size = UDim2.new(1, -4, 0, 20)
selectedChaseBar.Position = UDim2.fromOffset(2, 102)
selectedChaseBar.BackgroundColor3 = C_BLACK
selectedChaseBar.BorderSizePixel = 0
selectedChaseBar.ClipsDescendants = true
selectedChaseBar.Visible = true
selectedChaseBar.Parent = sitSection
cornerOnly(selectedChaseBar, 5)

local selPad = Instance.new("UIPadding", selectedChaseBar)
selPad.PaddingTop = UDim.new(0, 1)
selPad.PaddingBottom = UDim.new(0, 1)
selPad.PaddingLeft = UDim.new(0, 1)
selPad.PaddingRight = UDim.new(0, 1)

local selLay = Instance.new("UIListLayout", selectedChaseBar)
selLay.FillDirection = Enum.FillDirection.Vertical
selLay.Padding = UDim.new(0, 1)
selLay.SortOrder = Enum.SortOrder.LayoutOrder

local bottomActionRow = Instance.new("Frame")
bottomActionRow.LayoutOrder = 2
bottomActionRow.Size = UDim2.new(1, 0, 0, 18)
bottomActionRow.BackgroundTransparency = 1
bottomActionRow.Parent = bodyScroll

local resetSettingsBtn = makeBtn(bottomActionRow, UDim2.new(1 / 3, -1, 1, 0), nil, C_BLUE, "RESET", C_TEXT, 8, FONT_BOLD, 5)
local pinMenuBtn = makeBtn(bottomActionRow, UDim2.new(1 / 3, -1, 1, 0), UDim2.new(1 / 3, 0.5, 0, 0), C_CARD, "PIN:OFF", C_TEXT, 7, FONT_BOLD, 5)
local killBottomBtn = makeBtn(bottomActionRow, UDim2.new(1 / 3, -1, 1, 0), UDim2.new(2 / 3, 1, 0, 0), C_RED_BTN, "OFF", C_TEXT, 8, FONT_BOLD, 5)

local refreshBtns, refreshDropdowns, refreshCapsule, rebuildAllUis, ensureLoop, stopLoop = function() end, function() end, function() end, function() end, function() end, function() end

local function isMounted()
	if state.headSit or state.bringTarget or not hum or not char then return false end
	if hum.Sit or hum.SeatPart ~= nil then return true end
	local t = char:FindFirstChildOfClass("Tool")
	if t then
		local n = string.lower(t.Name)
		if string.find(n, "carpet", 1, true) or string.find(n, "양탄자", 1, true) or string.find(n, "mount", 1, true) or string.find(n, "fly", 1, true) then return true end
	end
	return false
end

local HAZARDS = {
	"kill", "lava", "death", "dead", "spike", "hazard", "damage",
	"banana", "slip", "trip", "stun", "trap", "peel", "ragdoll", "freeze", "ice", "bat", "stunned",
	"킬", "용암", "사망", "바나나", "함정", "기절", "넉백", "동결", "얼음", "빠따"
}
local ovp = OverlapParams.new()
ovp.MaxParts = 48

local function isHazard(p)
	if not p or not p.Parent or (char and p:IsDescendantOf(char)) then return false end
	if p:IsA("SpawnLocation") or p:IsA("Seat") or p:IsA("VehicleSeat") then return false end
	local n = string.lower(p.Name)
	for _, k in ipairs(HAZARDS) do if string.find(n, k, 1, true) then return true end end
	if p.Parent and p.Parent ~= workspace then
		local pn = string.lower(p.Parent.Name)
		for _, k in ipairs(HAZARDS) do if string.find(pn, k, 1, true) then return true end end
	end
	if p:IsA("BasePart") then
		for _, child in ipairs(p:GetChildren()) do
			if child:IsA("BodyVelocity") or child:IsA("BodyPosition") or child:IsA("LinearVelocity") or child:IsA("VectorForce") or child:IsA("AlignPosition") then return true end
		end
		return p.Size.Magnitude < 120 and (p:FindFirstChildOfClass("TouchTransmitter") ~= nil or p:FindFirstChildOfClass("Script") ~= nil)
	end
	return false
end

local function guardPart(p)
	if not state.afkGuard or isMounted() or not isHazard(p) or not p:IsA("BasePart") then return end
	guarded[p] = true
	pcall(function()
		p.CanTouch = false
		p.CanQuery = false
		if not p.Anchored and p.Size.Magnitude < 40 then p.CanCollide = false end
	end)
end

local function unguardParts()
	for p in pairs(guarded) do
		if p and p.Parent then pcall(function() p.CanTouch = true p.CanQuery = true end) end
		guarded[p] = nil
	end
end

track(workspace.DescendantAdded:Connect(function(d)
	if isDestroyed or not state.afkGuard or isMounted() then return end
	if d:IsA("BasePart") then guardPart(d)
	elseif d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then guardPart(d.Parent) end
end))

local function setHumanoidStatesEnabled(h, enabled)
	if not h then return end
	pcall(function()
		for _, st in ipairs({ Enum.HumanoidStateType.FallingDown, Enum.HumanoidStateType.Ragdoll, Enum.HumanoidStateType.PlatformStand, Enum.HumanoidStateType.Physics }) do
			h:SetStateEnabled(st, enabled)
		end
	end)
end

local function enforceAfkImmunity()
	if not state.afkGuard or not hum or not root or not char or isDestroyed then return end
	pcall(function()
		if not state.headSit and hum.Sit then hum.Sit = false end
		if hum.PlatformStand then hum.PlatformStand = false end
		local st = hum:GetState()
		if st == Enum.HumanoidStateType.Ragdoll or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.PlatformStand or st == Enum.HumanoidStateType.Physics then
			hum:ChangeState(Enum.HumanoidStateType.Running)
		end
		if root.Anchored then root.Anchored = false end
	end)
end

local function instantRespawn()
	if hum then
		setHumanoidStatesEnabled(hum, true)
		pcall(function() hum.Sit = false hum.PlatformStand = false hum:SetStateEnabled(Enum.HumanoidStateType.Dead, true) hum.Health = 0 hum:ChangeState(Enum.HumanoidStateType.Dead) end)
	end
	local sc = char
	task.delay(2.0, function()
		if not isDestroyed and player.Character == sc and (not hum or hum.Health <= 0) then
			setHumanoidStatesEnabled(hum, true)
			pcall(function() player:LoadCharacter() end)
		end
	end)
end

local function setAutoAtk(on)
	if on then
		local t = (char and char:FindFirstChildOfClass("Tool")) or (lockedTool and lockedTool.Parent and lockedTool) or backpack:FindFirstChildOfClass("Tool")
		if not t then return end
		lockedTool = t
		state.autoAttack = true
		ensureLoop()
	else
		state.autoAttack = false
		stopLoop()
	end
	refreshBtns()
end

local function stepAutoAtk()
	local myPos = getMyReferencePos()
	if not myPos then return end
	local activeTool = (lockedTool and lockedTool.Parent) and lockedTool or (char and char:FindFirstChildOfClass("Tool")) or backpack:FindFirstChildOfClass("Tool")
	if not activeTool then setAutoAtk(false) return end
	lockedTool = activeTool

	local closestPart, best = nil, BASE_DETECT_RANGE
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player and not isFriendPlayer(op) and op.Character then
			local oroot = getTargetPartForPlayer(op)
			local ohum = op.Character:FindFirstChildOfClass("Humanoid")
			if oroot and (not ohum or ohum.Health > 0) then
				local d = (myPos - oroot.Position).Magnitude
				if d <= best then
					best = d
					closestPart = oroot
				end
			end
		end
	end

	if closestPart and hum and hum.Health > 0 then
		pcall(function()
			local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
			if myRoot and myRoot:IsA("BasePart") then
				local lookTarget = Vector3.new(closestPart.Position.X, myRoot.Position.Y, closestPart.Position.Z)
				if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
					myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
				end
			end
			swappingTool = true
			hum:UnequipTools()
			hum:EquipTool(activeTool)
			swappingTool = false
			activeTool:Activate()
		end)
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
	return (state.sitSpot == "front") and (fl * CFrame.new(0, -0.35, -d) * CFrame.Angles(0, math.rad(180), 0)) or (fl * CFrame.new(0, -0.35, d))
end

local function setHeadSit(on)
	if on then
		local tp = getActiveChaseTarget()
		if not tp then return end
		state.headSit = true
		local cf = desiredSitCf(tp)
		local thum = tp.Character and tp.Character:FindFirstChildOfClass("Humanoid")
		if cf and thum and thum.Health > 0 and hum then
			pcall(function() hum.Sit = true end)
			snapTo(cf, 0.25)
		end
		ensureLoop()
	else
		state.headSit = false
		snapCf = nil
		pcall(function() if hum then hum.Sit = false end end)
		stopLoop()
	end
	refreshBtns()
end

local function setBringTarget(on)
	if on then
		local tp = getActiveChaseTarget()
		if not tp then return end
		state.bringTarget = true
		pullTargetFacingMe()
		ensureLoop()
	else
		state.bringTarget = false
		stopLoop()
	end
	refreshBtns()
end

local function setChaseRedAlert(on)
	if isDestroyed then return end
	state.chaseRedAlert = (on == true)
	updateChaseVisuals()
	refreshBtns()
end

local function setHoldSkyAlert(on)
	if isDestroyed then return end
	state.holdSkyAlert = (on == true)
	updateChaseVisuals()
	refreshBtns()
end

local function setDEspPlus(on)
	if isDestroyed then return end
	if on then
		if not getActiveChaseTarget() then return end
		state.dEspPlus = true
		stepFlexibleHitbox()
		ensureLoop()
	else
		state.dEspPlus = false
		restoreFlexibleHitboxes()
		stopLoop()
	end
	updateChaseVisuals()
	refreshBtns()
end

local function updateSpec()
	local cam = workspace.CurrentCamera
	if not cam or not state.spectate or isDestroyed then return end
	local tp = getActiveChaseTarget()
	local fp = tp and getTargetPartForPlayer(tp)
	if not fp then return end
	pcall(function()
		local fpos = fp.Position + Vector3.new(0, 1.2, 0)
		specDist = math.clamp(specDist, 2, DEFAULT_CAMERA_MAX_DIST)
		specPitch = math.clamp(specPitch, math.rad(-80), math.rad(80))
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = CFrame.lookAt(fpos + (CFrame.fromOrientation(specPitch, specYaw, 0) * Vector3.new(0, 0, specDist)), fpos)
	end)
end

local function setSpectate(on)
	state.spectate = on
	local cam = workspace.CurrentCamera
	if on then
		local tp = getActiveChaseTarget()
		if not tp then state.spectate = false refreshBtns() return end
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
		pcall(function() if cam then cam.CameraType = Enum.CameraType.Custom if hum then cam.CameraSubject = hum end end end)
		applyCamMax()
		stopLoop()
	end
	refreshBtns()
end

local function resetCustomSettings()
	if isDestroyed then return end
	table.clear(selectedPoolIds)
	table.clear(selectedOrder)
	activeChaseId = nil
	offlineDisplayText = nil
	searchQuery = ""
	directInputBox.Text = ""
	state.autoAttack = false
	state.headSit = false
	state.bringTarget = false
	state.dEspPlus = false
	state.chaseRedAlert = false
	state.holdSkyAlert = false
	state.spectate = false
	state.sitSpot = DEFAULT_SIT_SPOT
	state.sitDist = DEFAULT_SIT_DIST
	snapCf = nil
	sdInput.Text = tostring(DEFAULT_SIT_DIST)
	restoreFlexibleHitboxes()
	clearEspVisuals()
	pcall(function()
		local cam = workspace.CurrentCamera
		if cam then
			cam.CameraType = Enum.CameraType.Custom
			if hum then cam.CameraSubject = hum end
		end
		if hum then
			hum.Sit = false
			hum.PlatformStand = false
		end
	end)
	if not state.afkGuard then
		state.afkGuard = true
		setHumanoidStatesEnabled(hum, false)
		enforceAfkImmunity()
	end
	applyCamMax()
	applyStats52()
	rebuildAllUis()
	refreshDropdowns()
	refreshBtns()
	refreshCapsule()
	if state.afkGuard then ensureLoop() else stopLoop() end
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

refreshCapsule = function()
	if isDestroyed then return end
	local tp = getActiveChaseTarget()
	if tp then
		local d = getTargetDistanceMeters(tp)
		if d ~= nil then
			chaseInfoLbl.Text = string.format("%s · %dm", tp.DisplayName, d)
		else
			chaseInfoLbl.Text = tp.DisplayName
		end
		chaseInfoLbl.TextColor3 = state.chaseRedAlert and C_RED_ACCENT or C_ORANGE
	elseif offlineDisplayText then
		chaseInfoLbl.Text = offlineDisplayText
		chaseInfoLbl.TextColor3 = C_MUTED
	else
		chaseInfoLbl.Text = "NONE"
		chaseInfoLbl.TextColor3 = C_MUTED
	end
end

refreshDropdowns = function()
	if isDestroyed then return end
	pScroll.Visible = state.listExpanded
	listFoldBtn.Text = state.listExpanded and "LIST-" or "LIST+"

	local scrollH = state.listExpanded and 44 or 0
	pScroll.Size = UDim2.new(1, -4, 0, scrollH)
	pScroll.Position = UDim2.fromOffset(2, 56)

	local selBarY = state.listExpanded and (56 + scrollH + 2) or 56
	local activeSelCount = #getOrderedSelectedIds()
	local selRows = math.max(1, activeSelCount)
	local selBarH = (activeSelCount == 0) and 17 or (2 + selRows * 15 + math.max(0, selRows - 1) * 1)

	selectedChaseBar.Position = UDim2.fromOffset(2, selBarY)
	selectedChaseBar.Size = UDim2.new(1, -4, 0, selBarH)

	local sectionH = selBarY + selBarH + 2
	sitSection.Size = UDim2.new(1, 0, 0, sectionH)

	local totalH = 29 + sectionH + 3 + 18 + 3
	EXPANDED_SIZE = UDim2.fromOffset(EXPANDED_W, totalH)
	if not state.collapsed and not state.micro then
		mainFrame.Size = EXPANDED_SIZE
		clampMainFrameToScreen(true)
	end
end

local function removeFromSelectedPool(uid)
	selectedPoolIds[uid] = nil
	for i = #selectedOrder, 1, -1 do
		if selectedOrder[i] == uid then
			table.remove(selectedOrder, i)
		end
	end
	if activeChaseId == uid then
		activeChaseId = nil
		if state.dEspPlus then
			state.dEspPlus = false
			restoreFlexibleHitboxes()
		end
		if state.headSit then setHeadSit(false) end
		if state.bringTarget then setBringTarget(false) end
		if state.spectate then setSpectate(false) end
	end
end

local function rebuildSelectedChaseBar()
	if isDestroyed then return end
	for _, c in ipairs(selectedChaseBar:GetChildren()) do
		if c:IsA("Frame") or c:IsA("TextLabel") then c:Destroy() end
	end

	local orderedIds = getOrderedSelectedIds()
	local count = #orderedIds

	for idx, uid in ipairs(orderedIds) do
		local rec = playerRecords[uid]
		if rec then
			local isChasing = (activeChaseId == uid)
			local isOffline = (rec.online == false)

			local row = Instance.new("Frame")
			row.LayoutOrder = idx
			row.Size = UDim2.new(1, 0, 0, 15)
			row.BackgroundColor3 = isChasing and C_RED_ACCENT or C_CARD
			row.BorderSizePixel = 0
			row.Parent = selectedChaseBar
			cornerOnly(row, 4)

			local selectArea = cleanText(Instance.new("TextButton"))
			selectArea.BackgroundTransparency = 1
			selectArea.BorderSizePixel = 0
			selectArea.TextXAlignment = Enum.TextXAlignment.Left
			selectArea.TextYAlignment = Enum.TextYAlignment.Center
			selectArea.Font = FONT_BOLD
			selectArea.TextSize = 7
			selectArea.Parent = row

			if isChasing then
				selectArea.Size = UDim2.new(1, -16, 1, 0)
				selectArea.Position = UDim2.fromOffset(3, 0)
				selectArea.TextColor3 = C_TEXT
				selectArea.Text = trimFrontWithDots(rec.displayName, 19)

				local activeDot = cleanText(Instance.new("TextLabel"))
				activeDot.Size = UDim2.fromOffset(12, 15)
				activeDot.Position = UDim2.new(1, -13, 0, 0)
				activeDot.BackgroundTransparency = 1
				activeDot.Text = "●"
				activeDot.TextColor3 = C_TEXT
				activeDot.TextSize = 8
				activeDot.Font = FONT_BOLD
				activeDot.TextXAlignment = Enum.TextXAlignment.Center
				activeDot.Parent = row
			else
				local delBtn = makeBtn(
					row,
					UDim2.fromOffset(13, 13),
					UDim2.new(1, -14, 0.5, -6.5),
					C_PANEL,
					"x",
					C_LIGHT_GRAY,
					7,
					FONT_BOLD,
					3
				)
				delBtn.Activated:Connect(function()
					removeFromSelectedPool(uid)
					updateChaseVisuals()
					rebuildAllUis()
					refreshDropdowns()
					refreshBtns()
					refreshCapsule()
				end)

				if isOffline then
					selectArea.Size = UDim2.new(1, -46, 1, 0)
					selectArea.Position = UDim2.fromOffset(3, 0)
					selectArea.TextColor3 = C_MUTED
					selectArea.Text = trimFrontWithDots(rec.displayName, 13)

					local offLbl = cleanText(Instance.new("TextLabel"))
					offLbl.Size = UDim2.fromOffset(29, 15)
					offLbl.Position = UDim2.new(1, -44, 0, 0)
					offLbl.BackgroundTransparency = 1
					offLbl.Text = "Offline"
					offLbl.TextColor3 = C_MUTED
					offLbl.TextSize = 6
					offLbl.Font = FONT_MED
					offLbl.TextXAlignment = Enum.TextXAlignment.Right
					offLbl.Parent = row
				else
					selectArea.Size = UDim2.new(1, -17, 1, 0)
					selectArea.Position = UDim2.fromOffset(3, 0)
					selectArea.TextColor3 = C_BRIGHT_BLUE
					selectArea.Text = trimFrontWithDots(rec.displayName, 18)
				end
			end

			selectArea.Activated:Connect(function()
				if activeChaseId == uid then
					activeChaseId = nil
					if state.dEspPlus then
						state.dEspPlus = false
						restoreFlexibleHitboxes()
					end
					if state.headSit then setHeadSit(false) end
					if state.bringTarget then setBringTarget(false) end
					if state.spectate then setSpectate(false) end
				else
					if rec.online == false then return end
					if state.dEspPlus and activeChaseId ~= uid then
						restoreFlexibleHitboxes()
					end
					activeChaseId = uid
					promoteChaseToTop(uid)
					offlineDisplayText = nil
					local tp = getActiveChaseTarget()
					if tp and state.headSit and hum then
						local cf = desiredSitCf(tp)
						if cf then snapTo(cf, 0.25) end
					elseif tp and state.spectate then
						updateSpec()
					end
					if state.bringTarget then pullTargetFacingMe() end
					if state.dEspPlus then stepFlexibleHitbox() end
				end
				updateChaseVisuals()
				rebuildAllUis()
				refreshDropdowns()
				refreshBtns()
				refreshCapsule()
			end)
		end
	end

	if count == 0 then
		local l = cleanText(Instance.new("TextLabel"))
		l.Size = UDim2.new(1, -4, 0, 14)
		l.Position = UDim2.fromOffset(3, 0)
		l.BackgroundTransparency = 1
		l.Text = "Selected"
		l.TextColor3 = C_MUTED
		l.TextSize = 8
		l.Font = FONT_MED
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.Parent = selectedChaseBar
	end
	refreshDropdowns()
end

local function rebuildPlayerList()
	if isDestroyed then return end
	syncPlayerRecords()
	for _, c in ipairs(pScroll:GetChildren()) do
		if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end
	end

	local q = string.lower(string.match(searchQuery or "", "^%s*(.-)%s*$") or "")
	local list = {}
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			local matchName = (q == "")
				or string.find(string.lower(op.DisplayName), q, 1, true)
				or string.find(string.lower(op.Name), q, 1, true)
			if matchName then
				table.insert(list, op)
			end
		end
	end
	table.sort(list, function(a, b)
		return string.lower(a.DisplayName) < string.lower(b.DisplayName)
	end)

	local n = 0
	for _, op in ipairs(list) do
		n = n + 1
		local uid = op.UserId
		local inPool = (selectedPoolIds[uid] == true)
		local isChasing = (activeChaseId == uid)
		local bg = isChasing and C_RED_ACCENT or (inPool and C_CARD or C_PANEL)
		local fg = isChasing and C_TEXT or (inPool and C_BRIGHT_BLUE or C_TEXT)

		local b = makeBtn(
			pScroll,
			UDim2.new(1, -2, 0, 16),
			nil,
			bg,
			string.format("%s (@%s)", op.DisplayName, op.Name),
			fg,
			7,
			(inPool or isChasing) and FONT_BOLD or FONT_MED,
			4
		)
		b.LayoutOrder = n
		b.TextXAlignment = Enum.TextXAlignment.Left
		b.TextTruncate = Enum.TextTruncate.AtEnd
		local p = Instance.new("UIPadding", b)
		p.PaddingLeft = UDim.new(0, 4)
		b.Activated:Connect(function()
			if selectedPoolIds[uid] then
				removeFromSelectedPool(uid)
			else
				if getSelectedPoolCount() >= MAX_SELECTED_POOL then
					return
				end
				selectedPoolIds[uid] = true
				touchSelectedOrder(uid)
				offlineDisplayText = nil
			end
			updateChaseVisuals()
			rebuildAllUis()
			refreshDropdowns()
			refreshBtns()
			refreshCapsule()
		end)
	end

	if n == 0 then
		local l = cleanText(Instance.new("TextLabel"))
		l.Size = UDim2.new(1, 0, 0, 16)
		l.BackgroundTransparency = 1
		l.Text = "NONE"
		l.TextColor3 = C_MUTED
		l.TextSize = 8
		l.Font = FONT_MED
		l.Parent = pScroll
	end
end

rebuildAllUis = function()
	rebuildPlayerList()
	rebuildSelectedChaseBar()
end

local function trySelectByTextInput(rawText)
	local q = string.lower(string.match(rawText or "", "^%s*(.-)%s*$") or "")
	searchQuery = q
	rebuildPlayerList()
	if q == "" then return end

	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			if string.lower(op.DisplayName) == q or string.lower(op.Name) == q
				or string.find(string.lower(op.DisplayName), q, 1, true)
				or string.find(string.lower(op.Name), q, 1, true) then
				local uid = op.UserId
				if not selectedPoolIds[uid] and getSelectedPoolCount() < MAX_SELECTED_POOL then
					selectedPoolIds[uid] = true
					touchSelectedOrder(uid)
					offlineDisplayText = nil
					updateChaseVisuals()
					rebuildAllUis()
					refreshDropdowns()
					refreshBtns()
					refreshCapsule()
				end
				break
			end
		end
	end
end

track(directInputBox:GetPropertyChangedSignal("Text"):Connect(function()
	searchQuery = directInputBox.Text or ""
	rebuildPlayerList()
end))

track(directInputBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		trySelectByTextInput(directInputBox.Text)
	end
end))

track(Players.PlayerAdded:Connect(function(op)
	if isDestroyed then return end
	if op ~= player then
		registerPlayerRecord(op)
		if offlineDisplayText and string.find(offlineDisplayText, op.DisplayName, 1, true) then
			offlineDisplayText = nil
		end
	end
	rebuildAllUis()
	refreshDropdowns()
	refreshCapsule()
	updateChaseVisuals()
end))

track(Players.PlayerRemoving:Connect(function(lp)
	if isDestroyed then return end
	local uid = lp.UserId
	friendCache[uid] = nil
	if playerRecords[uid] then
		playerRecords[uid].online = false
		playerRecords[uid].playerObj = nil
	else
		playerRecords[uid] = {
			playerObj = nil,
			displayName = lp.DisplayName,
			userName = lp.Name,
			online = false,
		}
	end

	if activeChaseId == uid then
		offlineDisplayText = string.format("%s · offline", lp.DisplayName)
		activeChaseId = nil
		if state.dEspPlus then
			state.dEspPlus = false
			restoreFlexibleHitboxes()
		end
		if state.headSit then setHeadSit(false) end
		if state.bringTarget then setBringTarget(false) end
		if state.spectate then setSpectate(false) end
	end

	updateChaseVisuals()
	task.defer(function()
		if not isDestroyed then
			rebuildAllUis()
			refreshDropdowns()
			refreshBtns()
			refreshCapsule()
		end
	end)
end))

refreshBtns = function()
	if isDestroyed then return end
	local chasePlr = getActiveChaseTarget()
	if state.headSit and chasePlr then
		hsToggleBtn.BackgroundColor3 = C_ORANGE
		hsToggleBtn.TextColor3 = C_BLACK
		hsToggleBtn.Text = string.format("HS : %s", chasePlr.DisplayName)
	else
		hsToggleBtn.BackgroundColor3 = C_CARD
		hsToggleBtn.TextColor3 = C_TEXT
		hsToggleBtn.Text = "HS OFF"
	end

	redAlertToggleBtn.BackgroundColor3 = state.chaseRedAlert and C_RED_ACCENT or C_CARD
	redAlertToggleBtn.TextColor3 = C_TEXT
	redAlertToggleBtn.Text = state.chaseRedAlert and "RED ON" or "RED OFF"

	skyAlertToggleBtn.BackgroundColor3 = state.holdSkyAlert and C_BRIGHT_BLUE or C_CARD
	skyAlertToggleBtn.TextColor3 = state.holdSkyAlert and C_BLACK or C_BRIGHT_BLUE
	skyAlertToggleBtn.Text = state.holdSkyAlert and "SKY ON" or "SKY OFF"

	for spotKey, b in pairs({ head = spotH, front = spotF, back = spotB }) do
		local active = (state.sitSpot == spotKey)
		b.BackgroundColor3 = active and C_ORANGE or C_PANEL
		b.TextColor3 = active and C_BLACK or C_TEXT
	end

	kTile.BackgroundColor3 = state.autoAttack and C_BLUE or C_DARK_GRAY
	kTile.TextColor3 = C_TEXT

	pinMenuBtn.BackgroundColor3 = state.menuLocked and C_ORANGE or C_CARD
	pinMenuBtn.TextColor3 = state.menuLocked and C_BLACK or C_TEXT
	pinMenuBtn.Text = state.menuLocked and "PIN:ON" or "PIN:OFF"

	for tileBtn, on in pairs({
		[hsTile] = state.headSit, [tvTile] = state.spectate,
		[dEspPlusTile] = state.dEspPlus, [afkCircle] = state.afkGuard,
		[faCircle] = state.bringTarget,
	}) do
		tileBtn.BackgroundColor3 = on and C_ORANGE or C_DARK_GRAY
		tileBtn.TextColor3 = on and C_BLACK or C_TEXT
	end
	refreshCapsule()
end

local function killScript()
	if isDestroyed then return end
	isDestroyed = true
	for k in pairs(state) do if type(state[k]) == "boolean" then state[k] = false end end
	snapCf = nil
	if hbConn then pcall(function() hbConn:Disconnect() end) hbConn = nil end
	if rsConn then pcall(function() rsConn:Disconnect() end) rsConn = nil end
	for _, c in ipairs(charConns) do pcall(function() c:Disconnect() end) end
	table.clear(charConns)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	table.clear(conns)
	unguardParts()
	restoreFlexibleHitboxes()
	clearEspVisuals()
	pcall(function()
		local cam = workspace.CurrentCamera
		if cam then cam.CameraType = Enum.CameraType.Custom if hum then cam.CameraSubject = hum end end
		if hum then setHumanoidStatesEnabled(hum, true) hum.Sit = false hum.PlatformStand = false hum.WalkSpeed = STAT_VALUE hum.UseJumpPower = true hum.JumpPower = STAT_VALUE end
		gui:Destroy()
	end)
end

local function applyLayoutMode()
	if isDestroyed then return end
	if state.micro then
		microFrame.Position = microPos
		microFrame.Visible = true
		mainFrame.Visible = false
		clampFrameToScreen(microFrame, MICRO_SIZE, true, true)
	else
		microFrame.Visible = false
		mainFrame.Visible = true
		mainFrame.Position = menuPos
		bodyScroll.Visible = not state.collapsed
		collapsedGrid.Visible = state.collapsed
		infoBar.Visible = state.collapsed
		header.Visible = not state.collapsed
		mainFrame.BackgroundTransparency = state.collapsed and 1 or 0
		mainStroke.Enabled = not state.collapsed
		mainFrame.Size = state.collapsed and COLLAPSED_SIZE or EXPANDED_SIZE
		if not state.collapsed then
			applyCamMax()
			refreshDropdowns()
			rebuildAllUis()
		end
		clampFrameToScreen(mainFrame, state.collapsed and COLLAPSED_SIZE or EXPANDED_SIZE, false, true)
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
	lastMicroTapTime = 0
	microDidDrag = false
	state.micro = on
	if on then state.collapsed = true end
	applyLayoutMode()
end

do
	local downTime = 0
	local downPos = Vector3.zero
	local trackingTap = false

	track(microBtn.InputBegan:Connect(function(inp)
		if isDestroyed then return end
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			trackingTap = true
			microDidDrag = false
			downTime = os.clock()
			downPos = inp.Position
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not trackingTap then return end
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType.MouseMovement then
			if (inp.Position - downPos).Magnitude > 5 then
				microDidDrag = true
			end
		end
	end))

	track(UserInputService.InputEnded:Connect(function(inp)
		if not trackingTap then return end
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			trackingTap = false
			local now = os.clock()
			if microDidDrag or (now - downTime) > 0.6 then
				lastMicroTapTime = 0
				return
			end

			if lastMicroTapTime > 0 and (now - lastMicroTapTime) <= MICRO_DOUBLE_TAP_SEC then
				lastMicroTapTime = 0
				setMicro(false)
			else
				lastMicroTapTime = now
			end
		end
	end))
end

local function bindDrag(targets, targetFrame, fallbackSize, isMicroTarget)
	local startPos, startInput = UDim2.new(), Vector3.zero
	local activeInput = nil
	local tracking = false

	for _, obj in ipairs(targets) do
		track(obj.InputBegan:Connect(function(inp)
			if isDestroyed or state.menuLocked or tracking then return end
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				local vpW, vpH = getViewportBounds()
				local curX = targetFrame.Position.X.Scale * vpW + targetFrame.Position.X.Offset
				local curY = targetFrame.Position.Y.Scale * vpH + targetFrame.Position.Y.Offset
				startPos = UDim2.fromOffset(curX, curY)
				startInput = inp.Position
				activeInput = inp
				tracking = true
				isDraggingFrame = true
			end
		end))
	end

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or inp ~= activeInput or state.menuLocked then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			targetFrame.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
			clampFrameToScreen(targetFrame, fallbackSize, isMicroTarget, true)
		end
	end))

	track(UserInputService.InputEnded:Connect(function(inp)
		if tracking and inp == activeInput then
			tracking = false
			activeInput = nil
			isDraggingFrame = false
			clampFrameToScreen(targetFrame, fallbackSize, isMicroTarget, true)
		end
	end))
end

bindDrag({ microFrame, microBtn, microInnerRing }, microFrame, MICRO_SIZE, true)
bindDrag({ header, versionLabel, collapsedGrid, infoBar, chaseInfoLbl }, mainFrame, EXPANDED_SIZE, false)

track(collapseBtn.Activated:Connect(function() setCollapsed(true) end))
track(xModeTile.Activated:Connect(function() setMicro(true) end))
track(pinMenuBtn.Activated:Connect(function()
	state.menuLocked = not state.menuLocked
	refreshBtns()
end))
track(resetSettingsBtn.Activated:Connect(resetCustomSettings))
track(killBottomBtn.Activated:Connect(killScript))
track(exTile.Activated:Connect(function() setCollapsed(false) end))
track(srpTile.Activated:Connect(instantRespawn))
track(hsToggleBtn.Activated:Connect(function() setHeadSit(not state.headSit) end))
track(hsTile.Activated:Connect(function() setHeadSit(not state.headSit) end))
track(faCircle.Activated:Connect(function() setBringTarget(not state.bringTarget) end))
track(listFoldBtn.Activated:Connect(function()
	state.listExpanded = not state.listExpanded
	refreshDropdowns()
end))
track(dEspPlusTile.Activated:Connect(function() setDEspPlus(not state.dEspPlus) end))
track(kTile.Activated:Connect(function() setAutoAtk(not state.autoAttack) end))
track(tvTile.Activated:Connect(function() setSpectate(not state.spectate) end))

track(redAlertToggleBtn.Activated:Connect(function()
	setChaseRedAlert(not state.chaseRedAlert)
end))

track(skyAlertToggleBtn.Activated:Connect(function()
	setHoldSkyAlert(not state.holdSkyAlert)
end))

for spotKey, b in pairs({ head = spotH, front = spotF, back = spotB }) do
	track(b.Activated:Connect(function()
		state.sitSpot = spotKey
		local tp = getActiveChaseTarget()
		if state.headSit and tp and hum then
			local cf = desiredSitCf(tp)
			if cf then snapTo(cf, 0.25) end
		end
		refreshBtns()
	end))
end

track(sdBtn.Activated:Connect(function()
	local n = tonumber(string.match(sdInput.Text, "^%s*(.-)%s*$") or "")
	if n and n >= 0 and n <= 100 then
		state.sitDist = n
		local tp = getActiveChaseTarget()
		if state.headSit and tp and hum then
			local cf = desiredSitCf(tp)
			if cf then snapTo(cf, 0.25) end
		end
		if state.bringTarget then pullTargetFacingMe() end
		if state.dEspPlus then stepFlexibleHitbox() end
		refreshBtns()
	end
end))

track(afkCircle.Activated:Connect(function()
	state.afkGuard = not state.afkGuard
	if not state.afkGuard then unguardParts() setHumanoidStatesEnabled(hum, true) else setHumanoidStatesEnabled(hum, false) enforceAfkImmunity() end
	refreshBtns()
	if state.afkGuard then ensureLoop() else stopLoop() end
end))

local function doJump(h, r)
	local now = os.clock()
	if (now - lastJump) < 0.12 then return end
	lastJump = now
	jumpingNow = true
	pcall(function()
		local v = r.AssemblyLinearVelocity
		r.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y, STAT_VALUE), v.Z)
		h.Jump = true
		h:ChangeState(Enum.HumanoidStateType.Jumping)
	end)
	task.delay(0.1, function() jumpingNow = false end)
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if not isDestroyed and not gp and inp.KeyCode == Enum.KeyCode.Space then holdingJump = true end
end))
track(UserInputService.InputEnded:Connect(function(inp)
	if inp.KeyCode == Enum.KeyCode.Space then holdingJump = false end
end))
track(UserInputService.JumpRequest:Connect(function()
	if isDestroyed or not hum or not root or hum.Health <= 0 or isMounted() then return end
	if state.headSit then setHeadSit(false) return end
	doJump(hum, root)
end))

stopLoop = function()
	if not (state.afkGuard or state.autoAttack or state.headSit or state.spectate or state.bringTarget or state.dEspPlus) then
		if hbConn then pcall(function() hbConn:Disconnect() end) hbConn = nil end
	end
end

rsConn = track(RunService.RenderStepped:Connect(function(dt)
	if isDestroyed then return end
	if state.dEspPlus then
		stepFlexibleHitbox()
	end
	if state.collapsed and not state.micro then
		capTimer = capTimer + dt
		if capTimer >= 0.2 then
			capTimer = 0
			refreshCapsule()
			local chasePlr = getActiveChaseTarget()
			if chasePlr and state.chaseRedAlert then
				local vis = espVisuals[chasePlr.UserId]
				if vis and vis.banner and vis.banner.Parent then
					local lbl = vis.banner:FindFirstChildWhichIsA("TextLabel", true)
					if lbl then
						local d = getTargetDistanceMeters(chasePlr)
						lbl.Text = d and string.format("%s · %dm", chasePlr.DisplayName, d) or chasePlr.DisplayName
					end
				end
			end
		end
	end
	if state.spectate then updateSpec() else applyCamMax() end
	if not hum or not root or hum.Health <= 0 then return end
	guardPos(root)
	applyStats52()
	if (holdingJump or hum.Jump) and not isMounted() then
		if state.headSit then setHeadSit(false) return end
		doJump(hum, root)
	end
end))

ensureLoop = function()
	if isDestroyed or hbConn then return end
	hbConn = RunService.Heartbeat:Connect(function(dt)
		if isDestroyed then return end
		if state.dEspPlus then stepFlexibleHitbox() end
		if state.bringTarget then pullTargetFacingMe() end
		if not hum or not root or hum.Health <= 0 then return end
		if state.afkGuard then
			immTimer = immTimer + dt
			if immTimer >= 0.1 then immTimer = 0 enforceAfkImmunity() end
		end
		guardPos(root)
		applyStats52()
		if state.headSit then
			local tp = getActiveChaseTarget()
			if not tp then setHeadSit(false)
			else
				local thum = tp.Character and tp.Character:FindFirstChildOfClass("Humanoid")
				local cf = desiredSitCf(tp)
				if cf and thum and thum.Health > 0 then pcall(function() if not hum.Sit then hum.Sit = true end end) snapTo(cf, 0.25) end
			end
		end
		if state.spectate then updateSpec() end
		if not isMounted() and state.afkGuard then
			scanTimer = scanTimer + dt
			if scanTimer >= 0.12 then
				scanTimer = 0
				pcall(function()
					ovp.FilterDescendantsInstances = { char }
					for _, p in ipairs(workspace:GetPartBoundsInRadius(root.Position, 24, ovp)) do
						if not guarded[p] then guardPart(p) end
					end
				end)
			end
			if not state.headSit and not state.bringTarget then
				pcall(function()
					root.AssemblyAngularVelocity = Vector3.zero
					local md = hum.MoveDirection
					local fm = Vector3.new(md.X, 0, md.Z)
					local sy = (not jumpingNow and not holdingJump and not hum.Jump and root.AssemblyLinearVelocity.Y > 2) and 0 or math.max(root.AssemblyLinearVelocity.Y, -110)
					local thz = (fm.Magnitude > 0.05) and (fm.Unit * STAT_VALUE) or Vector3.zero
					root.AssemblyLinearVelocity = Vector3.new(thz.X, sy, thz.Z)
				end)
			end
		end
		if state.autoAttack then stepAutoAtk() end
	end)
end

local function bindChar(c)
	if isDestroyed then return end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	restoreFlexibleHitboxes()
	char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	holdingJump = false
	if not hum or not root then return end
	if state.afkGuard then setHumanoidStatesEnabled(hum, false) enforceAfkImmunity() else setHumanoidStatesEnabled(hum, true) end
	applyCamMax()
	applyStats52()
	if state.afkGuard or state.autoAttack or state.headSit or state.spectate or state.bringTarget or state.dEspPlus then ensureLoop() end
	table.insert(charConns, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(applyStats52))
	table.insert(charConns, hum:GetPropertyChangedSignal("JumpPower"):Connect(applyStats52))
	table.insert(charConns, c.ChildAdded:Connect(function(ch)
		if not isDestroyed and ch:IsA("Tool") and not swappingTool then lockedTool = ch end
	end))
end

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))

syncPlayerRecords()
updateChaseVisuals()
applyCamMax()
rebuildAllUis()
refreshDropdowns()
refreshBtns()
refreshCapsule()
applyLayoutMode()
if state.afkGuard then ensureLoop() end
