local anim = require("player_anim")

-- main.lua
-- A tiny 2D platformer for teaching LÖVE (Love2D) basics
-- No assets required: everything is drawn with rectangles
-- Controls: Left/Right to move, Z or Space to jump, R to restart, Esc to quit

local world = {}
local player = {}
local camera = { x = 0, y = 0 }

local GRAVITY = 1400
local MOVE_SPEED = 240
local JUMP_SPEED = 520
local KILL_PLANE_Y = 900 -- fall below this to respawn (tweak to taste)

local deathFade = 0

local function respawn()
    deathFade = 1.0
    -- reset player to spawn (or checkpoint)
    player.x = world.spawn.x
    player.y = world.spawn.y
    player.vx, player.vy = 0, 0
    player.onGround = false
    player.coyoteTime = 0
    player.jumpBuffer = 0
    player.jumpT = 0
    if player.maxAirJumps then
        player.airJumpsLeft = player.maxAirJumps
    end

    -- optional: recentre camera and clear title
    camera.x, camera.y = 0, 0
    love.window.setTitle("LALLA")

    -- optional: play a sound if you added SFX earlier
    if sfx and sfx.land then
        sfx.land:setPitch(0.8)
        sfx.land:stop(); sfx.land:play()
    end
end

local sfx = {}

local function loadSfx()
    -- One-shots
    sfx.jump       = love.audio.newSource("jump.mp3", "static")
    sfx.doublejump = love.audio.newSource("jump.mp3", "static")
    sfx.land       = love.audio.newSource("thud.mp3", "static")
    sfx.land:setVolume(0.2)
    -- Looping ambience
    --[[
    sfx.footsteps  = love.audio.newSource("sfx/footsteps_loop.wav", "static")
    sfx.footsteps:setLooping(true)
    sfx.footsteps:setVolume(0) -- we’ll fade it in/out by volume
    ]]
    -- optional falling whoosh
    sfx.fall = love.audio.newSource("fall.mp3", "static")
    sfx.fall:setLooping(true)
    sfx.fall:setVolume(0)
end

local function newLevel()
    world.platforms = {
        { x = -200, y = 100, w = 600, h = 40 },
        { x = 420,  y = 260, w = 120, h = 30 },
        { x = 620,  y = 220, w = 120, h = 30 },
        { x = 850,  y = 180, w = 160, h = 30 },
        { x = 1150, y = 140, w = 160, h = 30 },
        { x = 1400, y = 320, w = 300, h = 40 },
        { x = 1800, y = 420, w = 300, h = 40 },
        { x = 2000, y = 420, w = 300, h = 40 },
    }

    world.spawn     = { x = 0, y = 0 }
    world.goal      = { x = 2500, y = 280, w = 24, h = 40 }

    player          = {
        x = world.spawn.x,
        y = world.spawn.y,
        w = 26,
        h = 34,
        vx = 0,
        vy = 0,
        onGround = false,
        coyoteTime = 0,                                   -- small grace window after leaving a ledge
        jumpBuffer = 0,                                   -- small buffer to capture early jump press

        maxAirJumps = player and player.maxAirJumps or 2, -- keep from earlier answer; default 1
        airJumpsLeft = 0,

        stepTimer = 0,        -- accumulates time between footstep accents
        stepInterval = 0.28,  -- base interval at MOVE_SPEED; scales with velocity
        lastVy = 0,           -- used to detect landings
        isFootLoopOn = false, -- whether footsteps loop is playing
        isFallLoopOn = false, -- whether fall whoosh loop is playing

        -- animation-related fields
        dir = 1,   -- 1 = right, -1 = left
        runT = 0,  -- run cycle timer
        jumpT = 0, -- time since takeoff (for the deer-like hang)
    }
end

-- Axis-aligned bounding box collision check
local function aabb(ax, ay, aw, ah, bx, by, bw, bh)
    return ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by
end

-- Resolve collisions along one axis (swept-separable resolution)
local function resolveAxis(px, py, pw, ph, dx, dy)
    local nx, ny = px + dx, py + dy
    local hitX, hitY = false, false

    -- First resolve X
    if dx ~= 0 then
        for _, p in ipairs(world.platforms) do
            if aabb(nx, py, pw, ph, p.x, p.y, p.w, p.h) then
                if dx > 0 then nx = p.x - pw else nx = p.x + p.w end
                hitX = true
            end
        end
    end

    -- Then resolve Y
    if dy ~= 0 then
        for _, p in ipairs(world.platforms) do
            if aabb(nx, ny, pw, ph, p.x, p.y, p.w, p.h) then
                if dy > 0 then
                    ny = p.y - ph
                    hitY = "down"
                else
                    ny = p.y + p.h
                    hitY = "up"
                end
            end
        end
    end

    return nx, ny, hitX, hitY
end

function love.load()
    love.window.setTitle("LALLA")
    love.window.setMode(1280, 720, { resizable = true })
    love.graphics.setBackgroundColor(0.10, 0.11, 0.14)
    -- load and play background music
    bgm = love.audio.newSource("Lalla the Street Fox2.mp3", "stream")
    bgm:setLooping(true)
    bgm:setVolume(0.6) -- adjust volume (0.0–1.0)
    bgm:play()
    loadSfx()
    anim.load()
    newLevel()
end

function love.update(dt)
    local fallSpeed = math.max(0, player.vy) -- vy > 0 = falling
    local whooshThreshold = 1000             -- speed to start fading in
    local whooshMax = 1200                   -- speed at full intensity

    if player.onGround then
        -- stop whoosh when landed
        if player.isFallLoopOn then
            sfx.fall:stop()
            player.isFallLoopOn = false
        end
    else
        local t = 0
        if fallSpeed > whooshThreshold then
            t = math.min(1, (fallSpeed - whooshThreshold) / (whooshMax - whooshThreshold))
        end

        if t > 0 and not player.isFallLoopOn then
            sfx.fall:play()
            player.isFallLoopOn = true
        end

        if player.isFallLoopOn then
            sfx.fall:setVolume(0.15 + 0.35 * t) -- louder the faster you fall
            sfx.fall:setPitch(0.9 + 0.2 * t)    -- pitch rises with speed
        end
    end
    -- Input
    local left  = love.keyboard.isDown("left") or love.keyboard.isDown("a")
    local right = love.keyboard.isDown("right") or love.keyboard.isDown("d")

    player.vx   = 0
    if left then player.vx = player.vx - MOVE_SPEED end
    if right then player.vx = player.vx + MOVE_SPEED end

    -- Timers for coyote time & jump buffer
    player.coyoteTime = math.max(0, player.coyoteTime - dt)
    player.jumpBuffer = math.max(0, player.jumpBuffer - dt)

    -- Apply gravity
    player.vy = player.vy + GRAVITY * dt

    -- Movement & collision
    local nx, ny, hitX, hitY = resolveAxis(player.x, player.y, player.w, player.h, player.vx * dt, player.vy * dt)

    player.x, player.y = nx, ny

    if hitX then player.vx = 0 end

    -- Ground detection & coyote time refresh
    if hitY == "down" then
        if player.lastVy > 180 then
            sfx.land:stop(); sfx.land:play()
        end
        player.vy = 0
        player.onGround = true
        player.coyoteTime = 0.08
        player.airJumpsLeft = player.maxAirJumps
    elseif hitY == "up" then
        if player.vy < 0 then player.vy = 0 end
        player.onGround = false
    else
        player.onGround = false
    end

    -- Execute buffered jump if possible (ground/coyote or air jump)
    if player.jumpBuffer > 0 then
        local didJump = false
        local usedAir = false

        if player.onGround or player.coyoteTime > 0 then
            player.vy = -JUMP_SPEED
            didJump = true
        elseif player.airJumpsLeft and player.airJumpsLeft > 0 then
            player.vy = -JUMP_SPEED
            player.airJumpsLeft = player.airJumpsLeft - 1
            didJump = true
            usedAir = true
        end

        if didJump then
            player.onGround = false
            player.coyoteTime = 0
            player.jumpBuffer = 0
            player.jumpT = 0

            -- SFX: jump vs double jump (with slight pitch variance)
            local src = usedAir and sfx.doublejump or sfx.jump
            local p = love.math.random() * 0.08 + 0.96 -- 0.96–1.04
            src:setPitch(p)
            src:stop(); src:play()
        end
    end

    anim.update(player, dt)
    -- Goal check
    local g = world.goal
    if aabb(player.x, player.y, player.w, player.h, g.x, g.y, g.w, g.h) then
        love.window.setTitle("Lalla vant! Press R to restart.")
    end

    -- Camera follows player with slight lag
    local targetX = player.x + player.w / 2 - love.graphics.getWidth() / 2
    local targetY = player.y + player.h / 2 - love.graphics.getHeight() / 2
    camera.x = camera.x + (targetX - camera.x) * math.min(1, dt * 6)
    camera.y = camera.y + (targetY - camera.y) * math.min(1, dt * 6)

    player.lastVy = player.vy
    if player.y > KILL_PLANE_Y then
        respawn()
    end
    if deathFade > 0 then
        deathFade = math.max(0, deathFade - dt * 2.0) -- 0.5s fade out
    end
end

function love.keypressed(key)
    if key == "space" or key == "z" or key == "up" or key == "w" then
        -- buffer the jump for a short time to improve feel
        player.jumpBuffer = 0.12
    elseif key == "r" then
        newLevel()
    elseif key == "escape" then
        love.event.quit()
    end
end

function love.mousepressed(x, y, button, istouch, presses)
    if button == 1 then -- 1 = left mouse button
        player.jumpBuffer = 0.12
        print("Left click at: ", x, y)
    elseif button == 2 then -- 2 = right mouse button
        print("Right click at: ", x, y)
        newLevel()
    end
end

-- === Background helpers ===
local function drawSkyGradient()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local r1, g1, b1 = 0.12, 0.14, 0.28 -- top color
    local r2, g2, b2 = 0.60, 0.78, 0.98 -- horizon color
    local steps = 80
    for i = 0, steps do
        local t = i / steps
        local r = r1 + (r2 - r1) * t
        local g = g1 + (g2 - g1) * t
        local b = b1 + (b2 - b1) * t
        love.graphics.setColor(r, g, b)
        local y = math.floor(t * h)
        love.graphics.rectangle("fill", 0, y, w, math.ceil(h / steps) + 1)
    end
end

-- Simple sine-wave hills that parallax with camera.x
local function drawHills(baseY, amplitude, wavelength, scrollFactor, color)
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local points = {}
    for x = -200, w + 200, 12 do
        local worldX = x + camera.x * scrollFactor
        local y = baseY + math.sin(worldX / wavelength) * amplitude
        table.insert(points, x)
        table.insert(points, y)
    end
    -- close polygon to bottom of screen
    table.insert(points, w + 200); table.insert(points, h)
    table.insert(points, -200); table.insert(points, h)
    love.graphics.setColor(color[1], color[2], color[3])
    love.graphics.polygon("fill", points)
end

function love.draw()
    -- Sky & distant background (screen-space, no camera translate)
    drawSkyGradient()
    -- Far and mid hills with different parallax factors (smaller = farther)
    drawHills(260, 18, 220, 0.20, { 0.20, 0.28, 0.38 })
    drawHills(300, 28, 180, 0.45, { 0.16, 0.22, 0.30 })

    love.graphics.push()
    love.graphics.translate(-math.floor(camera.x), -math.floor(camera.y))

    -- Platforms
    love.graphics.setColor(0.30, 0.75, 0.55)
    for _, p in ipairs(world.platforms) do
        love.graphics.rectangle("fill", p.x, p.y, p.w, p.h, 6, 6)
    end

    -- Goal (a tiny flag)
    love.graphics.setColor(0.95, 0.80, 0.20)
    local g = world.goal
    love.graphics.rectangle("fill", g.x, g.y, g.w, g.h, 4, 4)
    love.graphics.setColor(0.95, 0.30, 0.30)
    love.graphics.polygon("fill", g.x + g.w, g.y, g.x + g.w + 14, g.y + 6, g.x + g.w, g.y + 12)

    -- Player (animated dog)
    anim.draw(player)

    -- HUD (drawn in world space for simplicity)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("LALLA — Left/Right to move, Space/Z to jump, R to restart", camera.x + 12,
        camera.y + 12)

    love.graphics.pop()

    -- Edge vignette to make it feel nicer
    love.graphics.setColor(0, 0, 0, 0.25)
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    love.graphics.rectangle("fill", 0, 0, w, 8)
    love.graphics.rectangle("fill", 0, h - 8, w, 8)
    love.graphics.rectangle("fill", 0, 0, 8, h)
    love.graphics.rectangle("fill", w - 8, 0, 8, h)
    if deathFade > 0 then
        love.graphics.setColor(0, 0, 0, deathFade)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
    end
end

-- Teaching notes / tweakables (change and hot-reload with Ctrl+R in some editors)
-- MOVE_SPEED, JUMP_SPEED, and GRAVITY are at the top.
-- Add platforms by pushing more rectangles into world.platforms in newLevel().
-- Try adding friction or acceleration instead of setting vx directly.
-- Extend: collectibles, enemies, ladders, moving platforms, slopes, or a tilemap.
