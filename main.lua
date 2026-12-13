-- ============================================
-- BA Pal
-- ============================================
local constants = require("constants")
local helpers = require("helpers")

local VAR = constants.VAR
local ROLE_NAMES = constants.ROLE_NAMES
local location = require("ba_location")
local BA_SOURCE_SQUARES = constants.BA_SOURCE_SQUARES or {}

local parent = ui.Interfaces:GetComponent(
    id.Component.TOPLEVEL_V2__GAME_AREA
)

local ba_app = prettyui.Window.new(parent, {
    title = "BA Pal",
    x = 149,
    y = 336,
    width = 550,
    height = 650,
    minWidth = 510,
    minHeight = 350,
    rowBackgroundColours = {
        0x24211EFF,
        0x2E2825FF
    },
    resizable = true,
    -- categoryID = "auto",
})


-- ============================================
-- Configuration
-- ============================================

-- Set to "previous" if the round timer resets
-- on the same tick as the wave number changes.
-- Set to "current" if the completed time is
-- still available on the transition tick.
local SPLIT_TIMER_SOURCE = "previous"

-- Assumes 4690 represents game ticks.
-- One RuneScape game tick is approximately 0.6s.
-- Change to 1 if 4690 already represents seconds.
local SECONDS_PER_TIMER_UNIT = 0.6

-- ============================================
-- Shared application state
-- ============================================

local state = {
    tick = 0,
    serverTick = 0, -- Monotonic tick counter, including time between waves
    waveStartTick = nil,
    waveElapsedTicks = nil,

    currentMode = nil,
    currentWave = nil,
    previousTimer = nil,
    lastCallValue = nil,
    lastCallTick = nil,

    -- Wave state follows known source map squares.
    inWave = false,
    activeWave = nil,
    activeMode = nil,
    awaitingArenaExit = false,
    lastLocationSignature = nil,

    -- Set at arena exit, consumed at the next arena entry.
    quickstartStartTick = nil,
    quickstartTargetWave = nil,
    quickstartMode = nil,

    splits = { normal = {}, hard = {} },
    quickstarts = { normal = {}, hard = {} },

    kingActive = false,
    kingStartTick = nil,
    kingSpawnDetected = false,
    kingFoodStartTick = nil,
    queenStored = nil,
    lastQueenBlock = nil,
    lastQueenKilled = nil
}

-- ============================================
-- Tabs
-- ============================================

local tabs = ba_app:AddTabs({
    { text = "Wave Splits" },
    { text = "Wave Tick" },
    { text = "Penance King" }
}, {
    height = 365,
    activeIndex = 1
})

local splitPage = tabs:GetPage(1)
local tickPage = tabs:GetPage(2)
local kingPage = tabs:GetPage(3)

-- ============================================
-- Wave Splits UI
-- ============================================

local modeLabel = splitPage:AddText({
    text = "Mode: --",
    colour = 0xE8BD83FF
})

local waveLabel = splitPage:AddText({
    text = "Current Wave: --"
})

-- Fixed-width inline columns avoid spacing drift with proportional fonts.
local function splitCell(text, width, colour, first)
    return splitPage:AddText({
        text = text,
        width = width,
        height = 22,
        inline = not first,
        columnGap = 4,
        colour = colour,
        marginTop = 0,
        marginBottom = 0
    })
end

splitCell("WAVE", 115, 0xE8BD83FF, true)
splitCell("Time (M:SS)", 90, 0xE8BD83FF, false)
splitCell("QuickStart (ticks)", 140, 0xE8BD83FF, false)

local splitRows = {}
for wave = 1, 9 do
    splitCell("Wave " .. wave, 115, nil, true)
    local timeCell = splitCell("--:--", 90, nil, false)
    local quickCell = splitCell("--", 140, nil, false)
    splitRows[wave] = { time = timeCell, quick = quickCell }
end

local totalLabel = splitPage:AddText({
    text = "Total (1-9): --:--",
    colour = 0xE8BD83FF,
    marginTop = 10
})


local function refreshSplits()
    local mode = state.currentMode

    modeLabel.content = "Mode: " .. (
        mode == "hard" and "Hard"
        or mode == "normal" and "Normal"
        or "--"
    )

    waveLabel.content = "Current Wave: " ..
        tostring(state.currentWave or "--")

    local totalTicks = 0
    local complete = mode ~= nil
    for wave = 1, 9 do
        local split = mode and state.splits[mode][wave] or nil
        -- Quickstart belongs to the wave being exited, not the next wave.
        local quickstart = (mode and wave < 9)
            and state.quickstarts[mode][wave] or nil
        splitRows[wave].time.content = helpers.formatTime(split)
        splitRows[wave].quick.content = wave == 9 and "--"
            or quickstart ~= nil and (tostring(quickstart)) or "--"
        if split == nil or (wave < 9 and quickstart == nil) then
            complete = false
        else
            totalTicks = totalTicks + split + (quickstart or 0)
        end
    end
    totalLabel.content = "Total (1-9): " .. (complete and helpers.formatTime(totalTicks) or "--:--")
end

-- ============================================
-- Wave Tick UI
-- ============================================

tickPage:AddTitle("Current Tick")

local tickLabel = tickPage:AddText({
    text = "--",
    colour = 0xE8BD83FF,
    height = 50
})

tickPage:AddText("Repeats every 10 server ticks (during wave only)")

local tickStatusLabel = tickPage:AddText({
    text = "Status: Waiting for wave"
})

local timerLabel = tickPage:AddText({
    text = "Wave time (ticks): --"
})

local callChangeLabels = {
    green = tickPage:AddText({
        text = "Call change in: --",
        colour = 0x44DD66FF,
        width = 155
    }),
    yellow = tickPage:AddText({
        text = "",
        colour = 0xFFE04AFF,
        width = 155,
        -- inline = true
    }),
    red = tickPage:AddText({
        text = "",
        colour = 0xFF5555FF,
        width = 155,
        -- inline = true
    })
}

local function showCallTimer(text, colour)
    for name, label in pairs(callChangeLabels) do
        label.content = (name == colour) and text or ""
    end
end

-- Exactly 50 game ticks = 30 seconds per call cycle.
local CALL_CHANGE_TICKS = 50
local SECONDS_PER_GAME_TICK = 0.6


local function updateWaveTimers()
    if state.inWave and state.waveStartTick ~= nil then
        local elapsed = math.max(
            0, state.serverTick - state.waveStartTick
        )

        state.waveElapsedTicks = elapsed
        timerLabel.content = "Wave time (ticks): " .. tostring(elapsed)

        -- Reset every 50 ticks (30 seconds).
        local remainingTicks = 50 - (elapsed % 50)
        local remainingSeconds = remainingTicks * 0.6

        local colour = remainingSeconds <= 6 and "red"
            or remainingSeconds <= 15 and "yellow"
            or "green"

        showCallTimer(
            string.format("Call change in: %.1fs", remainingSeconds),
            colour
        )
    else
        timerLabel.content = "Wave time (ticks): " ..
            tostring(state.waveElapsedTicks ~= nil
                and state.waveElapsedTicks or "--")

        showCallTimer("Call change in: --", "green")
    end
end

local tickWaveLabel = tickPage:AddText({
    text = "Wave: --"
})

local tickModeLabel = tickPage:AddText({
    text = "Mode: --"
})

-- ============================================
-- Penance King UI and timing
-- ============================================

local KING_SPAWN_TICKS = 600  -- 6 minutes at 600 ms per server tick
local KING_FOOD_TICKS = 36
local KING_GREEN = 0x44DD66FF
local KING_YELLOW = 0xFFE04AFF
local KING_RED = 0xFF5555FF

kingPage:AddTitle("Time till spawn")
-- Three fixed-size, inline labels share one visual row. Only the active
-- colour label contains text. Native ui.Text.height is read-only, so do not
-- attempt to resize or hide labels by assigning to .height.
local kingSpawnLabels = {
    green = kingPage:AddText({ text = "06:00", colour = KING_GREEN,
        width = 105, height = 42, marginBottom = 0 }),
    yellow = kingPage:AddText({ text = "", colour = KING_YELLOW,
        width = 105, height = 42, inline = true, marginBottom = 0 }),
    red = kingPage:AddText({ text = "", colour = KING_RED,
        width = 105, height = 42, inline = true, marginBottom = 0 })
}
local function showKingTimer(text, colour)
    for name, label in pairs(kingSpawnLabels) do
        label.content = (name == colour) and text or ""
    end
end

local kingStatusLabel = kingPage:AddText({
    text = "Waiting for hard-mode wave 10"
})

kingPage:AddTitle("5 bucket 1st food drop:")
local kingFoodLabel = kingPage:AddText({
    text = "--",
    height = 45
})

kingPage:AddTitle("Stored BA kills")
local kingKillsLabel = kingPage:AddText({ text = "King kills: -- / 50" })
local queenKillsLabel = kingPage:AddText({ text = "Queen kills: -- / 1" })

local function updateStoredKills()
    local kingKills = helpers.vp(VAR.KING_KILL_CURRENCY)
    local queenBlock = helpers.vp(VAR.QUEEN_TICKET_BLOCK)
    local queenKilled = helpers.vp(VAR.QUEEN_KILLED)

    -- Heuristic: a change in the queen-killed flag indicates a new kill;
    -- a change in ticket block indicates a possible redemption.
    -- Prioritize kill if both change in the same server tick.
    local blockChanged = queenBlock ~= nil and state.lastQueenBlock ~= nil
        and queenBlock ~= state.lastQueenBlock
    local killChanged = queenKilled ~= nil and state.lastQueenKilled ~= nil
        and queenKilled ~= state.lastQueenKilled
    if blockChanged then
        state.queenStored = 0
        print("BA queen ticket block changed: " .. tostring(state.lastQueenBlock)
            .. " -> " .. tostring(queenBlock))
    end
    if killChanged then
        state.queenStored = 1
        print("BA queen killed flag changed: " .. tostring(state.lastQueenKilled)
            .. " -> " .. tostring(queenKilled))
    end
    if queenBlock ~= nil then state.lastQueenBlock = queenBlock end
    if queenKilled ~= nil then state.lastQueenKilled = queenKilled end
    kingKillsLabel.content = "King kills: " .. tostring(kingKills ~= nil and kingKills or "--") .. " / 50"
    queenKillsLabel.content = "Queen kills: " .. tostring(state.queenStored ~= nil and state.queenStored or "--") .. " / 1"
end

local function resetKing()
    state.kingActive = false
    state.kingStartTick = nil
    state.kingSpawnDetected = false
    state.kingFoodStartTick = nil
    showKingTimer("06:00", "green")
    kingFoodLabel.content = "--"
    kingStatusLabel.content = "Waiting for hard-mode wave 10"
end

local function startKing()
    if state.kingActive then return end
    state.kingActive = true
    state.kingStartTick = state.serverTick
    state.kingSpawnDetected = false
    state.kingFoodStartTick = nil
    showKingTimer("06:00", "green")
    kingFoodLabel.content = "--"
    kingStatusLabel.content = "Waiting for Penance King"
    print("BA Penance King: hard-mode wave 10 region entered")
end

local function updateKing()
    if not state.kingActive then return end

    local elapsed = math.max(0, state.serverTick - state.kingStartTick)
    local remaining = math.max(0, KING_SPAWN_TICKS - elapsed)
    local seconds = math.ceil(remaining * 0.6)
    local colour = remaining <= 50 and "red"
        or remaining <= 100 and "yellow" or "green"
    showKingTimer(string.format("%02d:%02d",
        math.floor(seconds / 60), seconds % 60), colour)

    -- The 36-tick timer is started exclusively by the King chat announcement.
    if state.kingFoodStartTick ~= nil then
        local foodElapsed = state.serverTick - state.kingFoodStartTick
        kingFoodLabel.content = tostring(math.max(0, KING_FOOD_TICKS - foodElapsed))
    else
        kingFoodLabel.content = "--"
    end
end

-- ============================================
-- Player Information UI
-- ============================================

ba_app:AddText({
    text = "PLAYER INFORMATION",
    colour = 0xE8BD83FF,
    marginTop = 8
})

local roleLabel = ba_app:AddText({
    text = "Role: --"
})

local rewardTypeLabel = ba_app:AddText({
    text = "Reward Type: --"
})

ba_app:AddText({
    text = "Current Points",
    colour = 0xE8BD83FF
})

local currentPointsLabel = ba_app:AddText({
    text = "A: --  D: --  C: --  H: --",
    height = 24
})

ba_app:AddText({
    text = "Highscore Points",
    colour = 0xE8BD83FF
})

local highscorePointsLabel = ba_app:AddText({
    text = "A: --  D: --  C: --  H: --",
    height = 24
})

ba_app:AddText({ text = "TEAMMATES", colour = 0xE8BD83FF, marginTop = 8 })
local teamLabels = {}
for slot = 1, 5 do
    teamLabels[slot] = ba_app:AddText({
        text = string.format("%d. --", slot), height = 21,
        marginTop = 0, marginBottom = 0
    })
end

-- ============================================
-- Player Information Updates
-- ============================================

local function pointString(value)
    if value == nil then
        return "--"
    end

    local formatted = tostring(value)

    -- Insert commas every 3 digits
    while true do
        local result, count = formatted:gsub(
            "^(-?%d+)(%d%d%d)",
            "%1,%2"
        )

        formatted = result

        if count == 0 then
            break
        end
    end

    return formatted
end

local function formatPoints(a, d, c, h)
    return string.format(
        "A: %s  D: %s  C: %s  H: %s",
        pointString(a),
        pointString(d),
        pointString(c),
        pointString(h)
    )
end

local function updatePlayerInfo()
    local role = helpers.vp(VAR.ROLE)
    local rewardType = helpers.vp(VAR.REWARD_TYPE)

    rewardTypeLabel.content = "Reward Type: " .. (
        rewardType == 0 and "Points"
        or rewardType == 1 and "BXP"
        or "Unknown"
    )

    roleLabel.content =
        "Role: " .. (
            ROLE_NAMES[role]
            or tostring(role or "--")
        )

    currentPointsLabel.content = formatPoints(
        helpers.vp(VAR.CURRENT_ATTACKER),
        helpers.vp(VAR.CURRENT_DEFENDER),
        helpers.vp(VAR.CURRENT_COLLECTOR),
        helpers.vp(VAR.CURRENT_HEALER)
    )

    highscorePointsLabel.content = formatPoints(
        helpers.vp(VAR.HIGHSCORE_ATTACKER),
        helpers.vp(VAR.HIGHSCORE_DEFENDER),
        helpers.vp(VAR.HIGHSCORE_COLLECTOR),
        helpers.vp(VAR.HIGHSCORE_HEALER)
    )

    for slot = 1, 5 do
        local value = helpers.vc(2434 + slot)
        local name = type(value) == "string" and value:match("^%s*(.-)%s*$") or nil
        teamLabels[slot].content = string.format("%d. %s", slot,
            name and name ~= "" and name or "--")
    end


end

-- ============================================
-- Game State / Wave Tracking
-- ============================================

local function resetRun()
    resetKing()
    state.splits = { normal = {}, hard = {} }
    state.quickstarts = { normal = {}, hard = {} }
    state.inWave = false
    state.activeWave = nil
    state.activeMode = nil
    state.awaitingArenaExit = false
    state.tick = 0
    state.waveStartTick = nil
    state.waveElapsedTicks = nil
    state.quickstartStartTick = nil
    state.quickstartTargetWave = nil
    state.quickstartMode = nil
    tickLabel.content = "--"
    tickStatusLabel.content = "Status: Waiting for wave"
    updateWaveTimers()
end

local function modeNow()
    local v = helpers.vp(VAR.MODE)
    return v == 1 and "hard" or v == 0 and "normal" or nil
end

local function startWave()
    if state.inWave then return end

    local mode = helpers.getMode()
    local wave = helpers.getWave()

    if not mode then return end

    if type(wave) ~= "number" or wave < 1 or wave > 10 then
        print("BA: Invalid wave number: " .. tostring(wave))
        return
    end

    -- Record quickstart only for sequential wave progression.
    if state.quickstartStartTick ~= nil
        and state.quickstartTargetWave == wave
        and state.quickstartMode == mode
        and wave > 1 and wave <= 9 then

        state.quickstarts[mode][wave - 1] =
            state.serverTick - state.quickstartStartTick
    end

    -- Clear previous attempt at this wave.
    state.splits[mode][wave] = nil
    state.quickstarts[mode][wave] = nil

    -- Clear pending quickstart information.
    state.quickstartStartTick = nil
    state.quickstartTargetWave = nil
    state.quickstartMode = nil

    -- Synchronize directly with the game variable.
    state.currentWave = wave
    state.currentMode = mode
    state.activeWave = wave
    state.activeMode = mode

    state.inWave = true
    state.tick = 0
    state.waveStartTick = state.serverTick
    state.waveElapsedTicks = 0

    tickLabel.content = "0"
    tickStatusLabel.content = "Status: In wave"

    updateWaveTimers()
    refreshSplits()

    -- print(string.format("BA wave START: %s wave %d", mode, wave))
end

local function endWave()
    if not state.inWave then return end

    local elapsed = math.max(
        0, state.serverTick - state.waveStartTick
    )

    local wave = state.activeWave
    local mode = state.activeMode

    state.waveElapsedTicks = elapsed

    -- Save the split using the wave number captured at entry.
    if wave and mode and wave <= 9 then
        state.splits[mode][wave] = elapsed
    end

    -- Prepare a quickstart for the NEXT wave only.
    if wave and mode and wave < 9 then
        state.quickstartStartTick = state.serverTick
        state.quickstartTargetWave = wave + 1
        state.quickstartMode = mode
    else
        state.quickstartStartTick = nil
        state.quickstartTargetWave = nil
        state.quickstartMode = nil
    end

    state.inWave = false
    state.waveStartTick = nil
    state.activeWave = nil
    state.activeMode = nil
    state.tick = 0

    tickLabel.content = "--"
    tickStatusLabel.content = "Status: Between waves"

    updateWaveTimers()
    refreshSplits()

    -- print(string.format(
    --     "BA wave END: %s wave %s (%d ticks)",
    --     tostring(mode), tostring(wave), elapsed
    -- ))
end

local function initializeWaveState()
    local wave = nil
    local mode = helpers.getMode()
    if mode == "normal" then
        wave = helpers.vp(VAR.NM_WAVE)
    elseif mode == "hard" then
        wave = helpers.vp(VAR.HM_WAVE)
    end

    state.currentMode = mode

    if type(wave) == "number" and wave >= 1 and wave <= 10 then
        state.currentWave = wave
    end

    refreshSplits()
end

local function updateGameState()
    local mode = modeNow()
    local wave = helpers.getWave()
    local pos, locationError = location.read()
    local area = location.classify(pos, BA_SOURCE_SQUARES)
    local arena = area == "wave" or area == "queen"
    local validWave = type(wave) == "number" and wave >= 1 and wave <= 10

    -- Log transitions only, including source lookup failures.
    local signature = table.concat({tostring(area),
        tostring(pos and pos.key), tostring(mode), tostring(wave),
        tostring(locationError)}, " | ")
    if signature ~= state.lastLocationSignature then
        -- print("BA location: " .. signature .. " | inWave=" .. tostring(state.inWave))
        state.lastLocationSignature = signature
    end

    -- A sequential wave-number advance is a completion fallback even
    -- if the source coordinate still reports the previous arena.
    if state.inWave and mode == state.activeMode and validWave
        and wave == state.activeWave + 1 then
        -- print("BA completion: wave variable advanced")
        endWave()
        state.awaitingArenaExit = true
    end

    -- Never interpret a failed coordinate read as an arena exit.
    if area ~= nil then
        if arena then
            if state.kingActive then resetKing() end
            -- Do not start the next wave while still in the old arena.
            if mode and not state.inWave and not state.awaitingArenaExit then
                startWave()
            end
        else
            if state.inWave then endWave() end
            if state.awaitingArenaExit and state.quickstartStartTick ~= nil then
                state.quickstartStartTick = state.serverTick
            end
            state.awaitingArenaExit = false
            if area == "king" and mode == "hard" then
                state.currentWave = 10
                state.currentMode = mode
                startKing()
            elseif state.kingActive then
                resetKing()
            end
        end
    end

    -- Keep lobby labels synchronized without changing the captured split ID.
    if not state.inWave and not state.kingActive then
        if mode then state.currentMode = mode end
        if validWave then state.currentWave = wave end
    end
    tickModeLabel.content = "Mode: " .. (mode == "hard" and "Hard" or mode == "normal" and "Normal" or "--")
    tickWaveLabel.content = "Wave: " .. tostring(state.currentWave or "--")
    refreshSplits()
end

-- ============================================
-- Server Tick
-- ============================================

Event.ServerLogic.Subscribe(
    "serverLogicEvent",
    function()
        state.serverTick = state.serverTick + 1
        -- Detect wave completion before advancing the display counter.
        updateGameState()
        updateKing()
        updateWaveTimers()
        updateStoredKills()

        if state.inWave then
            state.tick = (state.serverTick - state.waveStartTick) % 10
            tickLabel.content = tostring(state.tick)
        else
            tickLabel.content = "--"
        end

        updatePlayerInfo()
    end
)

-- Requires chatAccess permission in the plugin manifest.
-- Match the actual in-game announcement text if it differs.
local chatSubscribed = pcall(function()
    Event.ChatMessage.Subscribe("baKingAnnouncement", function(event)
        if not state.kingActive or state.kingSpawnDetected then return end
        local msg = tostring(event.chatMessage or "")
        local plain = msg:gsub("<[^>]*>", ""):lower()
        if plain:find("penance king", 1, true)
            and (plain:find("appear", 1, true)
                or plain:find("spawn", 1, true)
                or plain:find("emerge", 1, true)) then
            state.kingSpawnDetected = true
            state.kingFoodStartTick = state.serverTick
            kingStatusLabel.content = "King announcement detected"
            print("BA King food timer started by chat: " .. plain)
        end
    end)
end)

-- ============================================
-- Initialization
-- ============================================

refreshSplits()
resetKing()
initializeWaveState()
updateGameState()
updateWaveTimers()
updateStoredKills()
updatePlayerInfo()

ba_app:RefreshRowBackgrounds()

-- ============================================
-- Shutdown
-- ============================================

function PluginShutdown()
    pcall(function()
        Event.ServerLogic.Unsubscribe("serverLogicEvent")
    end)

    if chatSubscribed then
        pcall(function()
            Event.ChatMessage.Unsubscribe("baKingAnnouncement")
        end)
    end

    if ba_app then
        local ok, err = pcall(function()
            ba_app:Destroy()
        end)

        if ok then
            ba_app = nil
        else
            print("BA Pal cleanup failed: " .. tostring(err))
        end
    end
end
