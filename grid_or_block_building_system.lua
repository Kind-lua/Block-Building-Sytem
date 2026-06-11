-- Connected Discord-GitHub

-- placement settings
local GRID_SIZE = 2
local MAX_REACH = 50

-- block configurations
local BLOCK_CONFIGS = {
	[1] = { Name = "Wood Plank", Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(150, 110, 70), Size = Vector3.new(2, 2, 2) },
	[2] = { Name = "Red Brick", Material = Enum.Material.Brick, Color = Color3.fromRGB(180, 80, 80), Size = Vector3.new(2, 2, 2) },
	[3] = { Name = "Blue Neon", Material = Enum.Material.Neon, Color = Color3.fromRGB(80, 180, 255), Size = Vector3.new(2, 2, 2) }
}

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

type BlockConfig = {
	Name: string,
	Material: Enum.Material,
	Color: Color3,
	Size: Vector3
}

type PlacementState = {
	Active: boolean,
	GridSize: number,
	BlockConfigs: { [number]: BlockConfig },
	CurrentIndex: number,
	CurrentRotation: CFrame,
	PreviewPart: Part?,
	Highlight: Highlight?,
	PlacedBlocks: { [number]: Part },
	OverlapParams: OverlapParams,
	Connection: RBXScriptConnection?,
	InputConnection: RBXScriptConnection?,
	
	Start: (self: PlacementState) -> (),
	Stop: (self: PlacementState) -> (),
	Update: (self: PlacementState) -> (),
	PlaceBlock: (self: PlacementState) -> (),
	Rotate: (self: PlacementState) -> (),
	SwitchBlock: (self: PlacementState, index: number) -> (),
	Undo: (self: PlacementState) -> (),
	CheckCollision: (self: PlacementState) -> boolean
}

local GridPlacement = {}
GridPlacement.__index = GridPlacement

function GridPlacement.new(): PlacementState
	local self = setmetatable({}, GridPlacement)
	
	self.Active = true
	self.GridSize = GRID_SIZE
	self.BlockConfigs = BLOCK_CONFIGS
	self.CurrentIndex = 1
	self.CurrentRotation = CFrame.identity
	self.PlacedBlocks = {}
	
	-- set up overlap check parameters (exclude player character and preview block)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	self.OverlapParams = overlap
	
	return (self :: any) :: PlacementState
end

function GridPlacement:Start()
	local player = Players.LocalPlayer
	local character = player.Character or player.CharacterAdded:Wait()
	
	self.OverlapParams.FilterDescendantsInstances = {character}
	
	-- spawn initial preview
	self:SwitchBlock(self.CurrentIndex)
	
	-- update preview placement position on render step
	self.Connection = RunService.RenderStepped:Connect(function()
		self:Update()
	end)
	
	-- handle key inputs
	self.InputConnection = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		
		if input.KeyCode == Enum.KeyCode.R then
			self:Rotate()
		elseif input.KeyCode == Enum.KeyCode.Z then
			self:Undo()
		elseif input.KeyCode == Enum.KeyCode.One then
			self:SwitchBlock(1)
		elseif input.KeyCode == Enum.KeyCode.Two then
			self:SwitchBlock(2)
		elseif input.KeyCode == Enum.KeyCode.Three then
			self:SwitchBlock(3)
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			self:PlaceBlock()
		end
	end)
end

function GridPlacement:Stop()
	self.Active = false
	if self.Connection then
		self.Connection:Disconnect()
		self.Connection = nil
	end
	if self.InputConnection then
		self.InputConnection:Disconnect()
		self.InputConnection = nil
	end
	if self.PreviewPart then
		self.PreviewPart:Destroy()
		self.PreviewPart = nil
	end
	if self.Highlight then
		self.Highlight:Destroy()
		self.Highlight = nil
	end
end

-- rotate block 90 degrees on press
function GridPlacement:Rotate()
	self.CurrentRotation = self.CurrentRotation * CFrame.Angles(0, math.rad(90), 0)
end

-- swaps preview models depending on selected hotkey
function GridPlacement:SwitchBlock(index: number)
	if not self.BlockConfigs[index] then return end
	self.CurrentIndex = index
	local config = self.BlockConfigs[index]
	
	if self.PreviewPart then
		self.PreviewPart:Destroy()
	end
	if self.Highlight then
		self.Highlight:Destroy()
	end
	
	local preview = Instance.new("Part")
	preview.Name = "PlacementPreview"
	preview.Size = config.Size
	preview.Material = config.Material
	preview.Color = config.Color
	preview.Transparency = 0.5
	preview.CanCollide = false
	preview.Anchored = true
	preview.Parent = Workspace
	self.PreviewPart = preview
	
	local player = Players.LocalPlayer
	local character = player.Character
	local filter = {preview}
	if character then
		table.insert(filter, character)
	end
	self.OverlapParams.FilterDescendantsInstances = filter
	
	-- outline highlighter for feedback
	local highlight = Instance.new("Highlight")
	highlight.Adornee = preview
	highlight.FillTransparency = 0.8
	highlight.OutlineTransparency = 0.1
	highlight.Parent = preview
	self.Highlight = highlight
end

-- check if the preview is colliding with other baseparts
function GridPlacement:CheckCollision(): boolean
	local preview = self.PreviewPart
	if not preview then return false end
	
	local parts = Workspace:GetPartsInPart(preview, self.OverlapParams)
	return #parts > 0
end

function GridPlacement:Update()
	local preview = self.PreviewPart
	if not preview then return end
	
	local mousePos = UserInputService:GetMouseLocation()
	local camera = Workspace.CurrentCamera
	local unitRay = camera:ViewportPointToRay(mousePos.X, mousePos.Y)
	
	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	
	local character = Players.LocalPlayer.Character
	local filter = {preview}
	if character then
		table.insert(filter, character)
	end
	raycastParams.FilterDescendantsInstances = filter
	
	local rayResult = Workspace:Raycast(unitRay.Origin, unitRay.Direction * MAX_REACH, raycastParams)
	
	if rayResult then
		local hitPos = rayResult.Position
		local hitNormal = rayResult.Normal
		local config = self.BlockConfigs[self.CurrentIndex]
		
		-- offset the target position by half the block height along surface normal
		-- so the block rests perfectly on the face we pointed at
		local targetPos = hitPos + (hitNormal * (config.Size.Y / 2))
		
		-- round to grid coordinates
		local snapX = math.round(targetPos.X / self.GridSize) * self.GridSize
		local snapY = math.round(targetPos.Y / self.GridSize) * self.GridSize
		local snapZ = math.round(targetPos.Z / self.GridSize) * self.GridSize
		
		preview.CFrame = CFrame.new(Vector3.new(snapX, snapY, snapZ)) * self.CurrentRotation
		preview.Transparency = 0.5
		
		-- change highlight colors based on placement validity
		local isColliding = self:CheckCollision()
		if self.Highlight then
			if isColliding then
				self.Highlight.FillColor = Color3.fromRGB(255, 50, 50)
				self.Highlight.OutlineColor = Color3.fromRGB(255, 0, 0)
			else
				self.Highlight.FillColor = Color3.fromRGB(50, 255, 50)
				self.Highlight.OutlineColor = Color3.fromRGB(0, 255, 0)
			end
		end
	else
		-- hide preview off-screen if mouse is pointing at the sky
		preview.CFrame = CFrame.new(0, -9999, 0)
	end
end

-- instantiates the block permanently in the workspace
function GridPlacement:PlaceBlock()
	local preview = self.PreviewPart
	if not preview or preview.Position.Y < -5000 then return end
	if self:CheckCollision() then return end
	
	local config = self.BlockConfigs[self.CurrentIndex]
	
	local placedPart = Instance.new("Part")
	placedPart.Name = "PlacedBlock"
	placedPart.Size = config.Size
	placedPart.Material = config.Material
	placedPart.Color = config.Color
	placedPart.CFrame = preview.CFrame
	placedPart.Anchored = true
	placedPart.CanCollide = true
	placedPart.Parent = Workspace
	
	-- save references for undo stack
	table.insert(self.PlacedBlocks, placedPart)
end

-- undo last placement
function GridPlacement:Undo()
	if #self.PlacedBlocks == 0 then return end
	
	local lastBlock = table.remove(self.PlacedBlocks, #self.PlacedBlocks)
	if lastBlock then
		lastBlock:Destroy()
	end
end

-- ================================================================================
-- INITIALIZATION & DEMO UI
-- ================================================================================

-- apply grid visual to baseplate and create simple info UI
local function setupDemoEnvironment()
	local existingBaseplate = Workspace:WaitForChild("Baseplate", 10)
	if existingBaseplate and existingBaseplate:IsA("BasePart") then
		local texture = existingBaseplate:FindFirstChild("GridTexture") or Instance.new("Texture")
		texture.Name = "GridTexture"
		texture.Texture = "rbxassetid://132174360"
		texture.Face = Enum.NormalId.Top
		texture.StudsPerTileU = 2
		texture.StudsPerTileV = 2
		texture.Transparency = 0.8
		texture.Parent = existingBaseplate
	end
	
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "GridPlacementUI"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui
	
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, 280, 0, 160)
	frame.Position = UDim2.new(0, 20, 0, 20)
	frame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	frame.BackgroundTransparency = 0.3
	frame.BorderSizePixel = 0
	frame.Parent = screenGui
	
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame
	
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -20, 1, -20)
	label.Position = UDim2.new(0, 10, 0, 10)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.Font = Enum.Font.SourceSansBold
	label.TextSize = 18
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = "🔨 GRID BUILDING CONTROLS:\n\n" ..
		"• Left Click: Place Block\n" ..
		"• R Key: Rotate Block (90°)\n" ..
		"• 1, 2, 3 Keys: Change Block Type\n" ..
		"• Z Key: Undo Last Block\n\n" ..
		"Selected: Wood Plank"
	label.Parent = frame
	
	local function updateLabel(index: number)
		local config = BLOCK_CONFIGS[index]
		label.Text = "🔨 GRID BUILDING CONTROLS:\n\n" ..
			"• Left Click: Place Block\n" ..
			"• R Key: Rotate Block (90°)\n" ..
			"• 1, 2, 3 Keys: Change Block Type\n" ..
			"• Z Key: Undo Last Block\n\n" ..
			"Selected: " .. config.Name
	end
	
	return updateLabel
end

local updateLabelCallback = setupDemoEnvironment()

local placementSession = GridPlacement.new()
placementSession:Start()

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.One then
		updateLabelCallback(1)
	elseif input.KeyCode == Enum.KeyCode.Two then
		updateLabelCallback(2)
	elseif input.KeyCode == Enum.KeyCode.Three then
		updateLabelCallback(3)
	end
end)
