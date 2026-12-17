--!strict
--[[
	SecurityCameras: maths the server (detection) and client (visuals) share, so
	both agree on where a camera points without replicating its head every frame.

	A camera is a Model tagged Tags.SecurityCamera:
	  Head        part that turns (the controller moves it on the client only)
	  Lens        part on the head's front (sight starts here; it moves with Head)
	  attribute Pivot     CFrame  the head's hinge at yaw 0 / pitch 0, LookVector out of the wall
	  attribute DockId    string  the DroneDock its drones launch from
	  optional overrides: SweepAngle, SweepPeriod, Pitch, ConeAngle, Range, Phase (0-1)
	Server-set state attributes on the Model:
	  CameraState  "Sweep" | "Suspicious" | "Alarm" | "Cooldown" | "Off"
	  Detect       0-1 the spotted meter
	  TargetUserId number (0 = none)
	  AimYaw, AimPitch  degrees, while tracking (Suspicious / Alarm)
	  AlarmUntil   server time (workspace:GetServerTimeNow) the alarm ends
	  LensOffset   CFrame of Lens relative to Head (set once by the server)
]]

local SecurityCameras = {}

export type Tuning = { [string]: any }

-- Per-camera value: model attribute, then tuning.
function SecurityCameras.Get(model: Instance, key: string, tuning: Tuning): any
	local value = model:GetAttribute(key)
	if value ~= nil then
		return value
	end
	return tuning[key]
end

-- Sweep yaw (degrees) at server time t: a ping-pong between -angle and +angle,
-- eased, with a pause at each end.
function SecurityCameras.SweepYaw(model: Instance, t: number, tuning: Tuning): number
	local angle = SecurityCameras.Get(model, "SweepAngle", tuning) :: number
	local period = math.max(SecurityCameras.Get(model, "SweepPeriod", tuning) :: number, 0.5)
	local pause = math.clamp(tuning.SweepPause :: number, 0, 0.45)
	local phase = (model:GetAttribute("Phase") :: number?) or 0
	local u = ((t / period) + phase) % 1 -- 0..1 over a full cycle
	-- Two halves: 0 -> 0.5 goes left to right, 0.5 -> 1 back.
	local half = if u < 0.5 then u * 2 else (u - 0.5) * 2
	local move = math.clamp((half - pause) / math.max(1 - 2 * pause, 1e-3), 0, 1)
	local eased = (1 - math.cos(move * math.pi)) / 2
	local s = if u < 0.5 then -1 + 2 * eased else 1 - 2 * eased
	return s * angle
end

function SecurityCameras.Pivot(model: Instance): CFrame?
	local pivot = model:GetAttribute("Pivot")
	return if typeof(pivot) == "CFrame" then pivot else nil
end

function SecurityCameras.HeadCFrame(pivot: CFrame, yaw: number, pitch: number): CFrame
	return pivot * CFrame.Angles(0, math.rad(-yaw), 0) * CFrame.Angles(math.rad(-pitch), 0, 0)
end

-- Where the camera points now (state + attributes + sweep): yaw, pitch in degrees.
function SecurityCameras.Aim(model: Instance, t: number, tuning: Tuning): (number, number)
	local state = model:GetAttribute("CameraState")
	if state == "Suspicious" or state == "Alarm" then
		local yaw = model:GetAttribute("AimYaw")
		local pitch = model:GetAttribute("AimPitch")
		if typeof(yaw) == "number" and typeof(pitch) == "number" then
			return yaw, pitch
		end
	end
	return SecurityCameras.SweepYaw(model, t, tuning), SecurityCameras.Get(model, "Pitch", tuning) :: number
end

-- Yaw/pitch (degrees, relative to the pivot) that point the lens at a world point.
function SecurityCameras.AimAt(pivot: CFrame, point: Vector3): (number, number)
	local localDir = pivot:PointToObjectSpace(point)
	local yaw = math.deg(math.atan2(-localDir.X, -localDir.Z))
	local flat = Vector2.new(localDir.X, localDir.Z).Magnitude
	local pitch = math.deg(math.atan2(-localDir.Y, flat))
	return -yaw, pitch
end

-- Is a point inside the cone (no line-of-sight check)?
function SecurityCameras.InCone(lens: CFrame, point: Vector3, coneAngle: number, range: number): boolean
	local offset = point - lens.Position
	local distance = offset.Magnitude
	if distance > range or distance < 1e-3 then
		return false
	end
	return lens.LookVector:Dot(offset / distance) >= math.cos(math.rad(coneAngle / 2))
end

return SecurityCameras
