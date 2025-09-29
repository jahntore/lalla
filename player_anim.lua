-- player_anim.lua
-- Lightweight, sprite-less animation for a boxy "dog" player using shapes.
-- Handles facing, run cycle bob, tail/ear motion, and a deer-like jump pose.

local M             = {}

-- Tunables
local RUN_STEP_RATE = 7.5 -- speed of leg cycle at full run
local BOB_AMP       = 3   -- pixels of vertical bob when running
local IDLE_TAIL_AMP = 4
local RUN_TAIL_AMP  = 10
local EAR_AMP       = 3
local JUMP_HANG_T   = 0.18 -- seconds of "hang" pose on takeoff

function M.load()
    -- nothing to load (no sprites); left here for symmetry
end

-- Update derives animation state from physics state in `player`.
function M.update(p, dt)
    p._lastOnGround = p._lastOnGround or false
    p.runT = (p.runT or 0)
    p.jumpT = (p.jumpT or 0)
    p.dir = p.dir or 1

    -- Update facing based on horizontal input/velocity
    if p.vx > 30 then p.dir = 1 elseif p.vx < -30 then p.dir = -1 end

    -- State machine
    local speed = math.abs(p.vx)
    if not p.onGround then
        p.state = (p.vy < 0) and "jump" or "fall"
    else
        if speed > 5 then p.state = "run" else p.state = "idle" end
    end

    -- Run cycle timer (normalized by "top" speed if available)
    local maxSp = rawget(_G, "MOVE_SPEED") or 240
    local rate = RUN_STEP_RATE * (speed / maxSp)
    if p.state == "run" then
        p.runT = p.runT + rate * dt
    else
        -- bleed towards phase 0 to avoid jarring resumes
        p.runT = p.runT - math.min(math.abs(p.runT), 6 * dt) * (p.runT > 0 and 1 or -1)
    end

    -- Detect jump takeoff for deer-like hang pose
    if p._lastOnGround and not p.onGround then
        p.jumpT = 0
    end
    if not p.onGround then
        p.jumpT = math.min(p.jumpT + dt, JUMP_HANG_T)
    end

    p._lastOnGround = p.onGround
end

-- Draw the dog using rectangles/circles, animated by state.
function M.draw(p)
    local px, py, pw, ph = p.x, p.y, p.w, p.h

    -- Animation parameters
    local bob = 0
    local tail = 0
    local ear = 0

    if p.state == "run" then
        bob  = math.sin(p.runT * math.pi * 2) * BOB_AMP
        tail = math.sin(p.runT * math.pi * 2 * 1.5) * RUN_TAIL_AMP
        ear  = math.sin(p.runT * math.pi * 2 * 1.2) * EAR_AMP
    elseif p.state == "idle" then
        tail = math.sin(love.timer.getTime() * 2) * IDLE_TAIL_AMP
        ear  = math.sin(love.timer.getTime() * 1.7) * (EAR_AMP * 0.5)
    else
        -- in air: gentle tail up, small ear lift
        tail = 6
        ear  = 2
    end

    -- Deer-like jump pose: slight stretch + head lift for a brief moment after takeoff
    local hangK = 0
    if not p.onGround then
        local t = p.jumpT / JUMP_HANG_T -- 0..1
        hangK = 1 - (1 - t) * (1 - t) -- ease out
    end

    -- Base offsets
    local baseY = py + bob - hangK * 2

    love.graphics.push()
    -- Flip around player's center-left so body stays aligned to collision box
    love.graphics.translate(px + pw / 2, baseY + ph / 2)
    love.graphics.scale(-p.dir, 1)
    love.graphics.translate(-pw / 2, -ph / 2)

    -- Colors
    local bodyCol = { 0.55, 0.40, 0.25 }
    local darkCol = { 0.35, 0.22, 0.10 }
    local earCol  = { 0.45, 0.30, 0.15 }

    -- Body (slight stretch in jump)
    love.graphics.setColor(bodyCol)
    local bodyH = ph * 2 / 3 + hangK * 4
    love.graphics.rectangle("fill", 0, ph / 3 - hangK * 2, pw, bodyH, 6, 6)

    -- Head (lift a bit in air)
    local headX = -pw * 0.6
    local headY = 0 - hangK * 2
    local headW = pw * 0.8
    local headH = ph * 0.6
    love.graphics.rectangle("fill", headX, headY, headW, headH, 4, 4)

    -- Snoot / muzzle
    local muzzleW = pw * 0.35
    local muzzleH = ph * 0.24
    local muzzleX = headX - muzzleW * 0.85
    local muzzleY = headY + headH * 0.50 - muzzleH * 0.5
    love.graphics.setColor(0.62, 0.47, 0.30)
    love.graphics.rectangle("fill", muzzleX, muzzleY, muzzleW, muzzleH, 3, 3)
    -- Nose
    love.graphics.setColor(0, 0, 0)
    love.graphics.circle("fill", muzzleX + muzzleW * 0.08, muzzleY + muzzleH * 0.5, pw * 0.05)
    -- Restore head/body color for following parts (ears will override next)
    love.graphics.setColor(0.55, 0.40, 0.25)

    -- Ears (animated)
    love.graphics.setColor(earCol)
    love.graphics.rectangle("fill", -pw * 0.6, -ph * 0.3 - ear, pw * 0.25, ph * 0.3, 2, 2)
    love.graphics.rectangle("fill", -pw * 0.3, -ph * 0.3 - ear * 0.7, pw * 0.25, ph * 0.3, 2, 2)

    -- Legs (alternate with run phase)
    love.graphics.setColor(darkCol)
    local legA = (p.state == "run") and (math.sin(p.runT * math.pi * 2) * ph * 0.1) or 0
    local legB = (p.state == "run") and (-math.sin(p.runT * math.pi * 2) * ph * 0.1) or 0
    love.graphics.rectangle("fill", pw * 0.10, ph * 0.80 + legA, pw * 0.20, ph * 0.20)
    love.graphics.rectangle("fill", pw * 0.55, ph * 0.80 + legB, pw * 0.20, ph * 0.20)

    -- Tail (wag or lifted)
    love.graphics.setColor(bodyCol)
    local tailY = ph * 0.40 - tail * 0.05
    love.graphics.rectangle("fill", pw * 0.90, tailY, pw * 0.30, ph * 0.15, 2, 2)

    -- Eye (faces direction automatically due to scaling)
    love.graphics.setColor(1, 1, 1)
    love.graphics.circle("fill", -pw * 0.40, ph * 0.20 - hangK * 2, pw * 0.10)
    love.graphics.setColor(0, 0, 0)
    love.graphics.circle("fill", -pw * 0.40, ph * 0.20 - hangK * 2, pw * 0.05)

    love.graphics.pop()
end

return M
