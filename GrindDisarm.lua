-- In a Target Room, type grinddisarm start to sweep every practice target.
-- Each unarmed target or successful disarm advances to the next target.
-- A failed disarm retries after roundtime. Below 3 fatigue it waits and resumes.
-- Use grinddisarm status for progress and grinddisarm stop to end the sweep.

local options = ...
local stance = options and options.stance
local GrindDisarm = {}
local session
local minimumFatigue = 3
local conflictingCommands = {
    disarm = true, kill = true, attack = true, att = true, punch = true,
    bite = true, claw = true, fire = true, throw = true, advance = true,
    adv = true, retreat = true, ret = true,
}

local function say(message)
    echo("\n[GrindDisarm] " .. message .. "\n")
end

local function state()
    local char = gmcp and gmcp.Char or {}
    return char.Status or {}, char.Vitals or {}, gmcp and gmcp.Room and gmcp.Room.Info or {}
end

local function clean(raw)
    local line = raw:match("^[%s%c]*(.-)[%s%c]*$")
    line = line:gsub("^%[%d+%]%s+%d+/%d+ hp,%s*%d+/%d+ ftg%s*>", ">")
    return (line:gsub("^>[%s%c]*(%S)", "%1"))
end

local function targetName(index)
    if index == 1 then return "target" end
    local endings = { [1] = "st", [2] = "nd", [3] = "rd" }
    local suffix = index % 100 >= 11 and index % 100 <= 13 and "th" or endings[index % 10] or "th"
    return index .. suffix .. " target"
end

local function otherCombat()
    for name, entry in pairs(DGCombatPackages and DGCombatPackages.entries or {}) do
        if name ~= "GrindDisarm" and entry.isRunning and entry.isRunning() then return name end
    end
    if GrindTarget and GrindTarget.isRunning() then return "GrindTarget" end
    if GrindShield and GrindShield.isRunning and GrindShield.isRunning() then return "GrindShield" end
    if OldCemeteryHunt and OldCemeteryHunt.running then return "TheHunt" end
end

function GrindDisarm.isRunning()
    return session ~= nil
end

function GrindDisarm.stop(reason)
    local previous = session
    if not previous then return end
    session = nil
    killTimer(previous.timer)
    killTrigger(previous.trigger)
    for _, handler in ipairs(previous.handlers) do killAnonymousEventHandler(handler) end
    for _, name in ipairs(previous.pausedTriggers) do enableTrigger(name) end
    say(reason or "Stopped.")
end

function GrindDisarm.pauseForUpdate()
    local previous = session
    GrindDisarm.stop("Paused to apply the update.")
    return previous
end

local function issue(command, kind, now)
    session.pending = { kind = kind, command = command, deadline = now + 10, count = 0 }
    session.readyAt = now + 0.4
    session.sending = true
    send(command)
    if session then session.sending = nil end
end

local function finish(now)
    session.pending = nil
    session.readyAt = math.max(session.readyAt, now + 0.25)
end

local function readRoundtime(now, vitals)
    local delay = tonumber(vitals.roundtime)
    if delay and delay >= 0 and delay ~= session.gmcpDelay then
        session.gmcpDelay = delay
        session.gmcpReadyAt = now + delay + (delay > 0 and 0.2 or 0)
    end
end

local function readRoster(pending, line, now)
    if line:match("^standing in this rank ") or line:match("^standing in front of you at ")
        or line:match("^standing behind you at ") then
        pending.lastRow, pending.tail = now, nil
    elseif pending.lastRow and line:match("^[%a][%a ,'*%-]*$") then
        local roster = (pending.tail or "") .. line:gsub("%s+", " ")
        local _, count = roster:gsub("%f[%a]practice target%f[%A]", "")
        pending.count = pending.count + count
        pending.tail = roster:match("%f[%a]practice$") and "practice " or nil
        if count > 0 or pending.tail then pending.lastRow = now end
    elseif pending.lastRow and line == ">" then
        pending.complete = true
    end
end

local function nextTarget(now)
    if not session.pending.targetGone then session.index = session.index + 1 end
    session.rechecking = nil
    session.move, session.moves = nil, 0
    finish(now)
end

local function lostTarget(now)
    if session.pending.targetGone then return nextTarget(now) end
    if session.rechecking ~= session.index then
        session.rechecking, session.count = session.index, nil
        session.move, session.moves = nil, 0
        return finish(now)
    end
    session.rechecking = nil
    nextTarget(now)
end

local function observe(raw)
    if not session then return end
    if stance then stance.observe(raw) end
    local line, now = clean(raw):lower(), getEpoch()
    if DGAutoLight and DGAutoLight.waitForLocalLight(session, raw) then
        session.pending, session.move, session.count = nil, nil, nil
        session.moves = 0
        return
    end
    local pending = session.pending
    local delay = tonumber(line:match("^%[([%d.]+) sec%. delay%]$"))
    if delay then
        session.textReadyAt = math.max(session.textReadyAt, now + delay + 0.25)
        if pending then pending.deadline = math.max(pending.deadline, session.textReadyAt + 4) end
        return
    end
    if line:find("command queue cleared", 1, true) or line:find("type-ahead queue full", 1, true) then
        return GrindDisarm.stop("The game queue changed. Use grinddisarm start when ready.")
    end
    if line:match("^the practice target falls into several pieces")
        or line:match("^the %d+%a+ practice target falls into several pieces") then
        local fallen = tonumber(line:match("^the (%d+)")) or 1
        if session.count then session.count = math.max(0, session.count - 1) end
        if pending and pending.kind == "tac" then pending.rosterChanged = true end
        if fallen < session.index and not (pending and pending.targetGone) then
            session.index = session.index - 1
            session.rechecking = nil
        elseif fallen == session.index then
            session.rechecking = nil
            session.move, session.moves = nil, 0
            if pending and pending.kind ~= "tac" then pending.targetGone = true end
        end
    end
    local arrivals = tonumber(line:match("^(%d+) practice targets just wandered in"))
        or (line:match("^a practice target just wandered in") and 1)
    if arrivals and session.count then session.count = session.count + arrivals end
    if arrivals and pending and pending.kind == "tac" then pending.rosterChanged = true end
    if not pending then return end
    if pending.kind == "tac" then return readRoster(pending, line, now) end
    if line:find("don't have enough energy", 1, true) or line:find("too fatigued", 1, true)
        or line:find("too tired", 1, true) then
        local _, vitals = state()
        session.fatigueNeeded = math.max(minimumFatigue, (tonumber(vitals.fatigue) or 0) + 1)
        local max = tonumber(vitals.fatigue_max)
        if max and session.fatigueNeeded > max then
            return GrindDisarm.stop("The game rejected disarm at full fatigue. Check your character before restarting.")
        end
        session.fatigueRetryAt = now + 5
        return finish(now)
    end
    if line == "you need only to search or strip the dead."
        or line:match("^but the .-practice target is dead!")
        or line == "i don't see what you are referring to." or line:match("^i see no .+ in the room") then
        return lostTarget(now)
    end
    if pending.kind == "disarm" then
        if line:match("^you successfully disarm .-practice target ") then
            session.disarmed = session.disarmed + 1
            return nextTarget(now)
        elseif line == "but the target is not armed!" then
            session.unarmed = session.unarmed + 1
            return nextTarget(now)
        elseif line:match("^you fail to disarm .-practice target!") then
            return finish(now)
        end
    elseif line:match("^you advance ") or line:match("^you retreat ") then
        return finish(now)
    end
    local direction = line:match("^you must (advance) to that target") or line:match("^you must (retreat) to that target")
    if direction or line:match("^you must move closer to your opponent") then
        if pending.targetGone then return nextTarget(now) end
        if session.moves >= 3 then
            return GrindDisarm.stop("Could not reach " .. targetName(session.index) .. ". Adjust tactical position and restart.")
        end
        session.move = direction or (session.moves % 2 == 0 and "advance" or "retreat")
        return finish(now)
    end
    if line:match("^you don't have ") or line:match("^you must be standing") or line:match("^you must ready ") then
        return GrindDisarm.stop("The game rejected " .. pending.command .. ". " .. line)
    end
end

local function tick()
    if session and DGAutoLight and DGAutoLight.waiting(session) then return end
    if not session then return end
    local status, vitals, room = state()
    if status.name ~= session.character or tonumber(room.num) ~= session.room then
        return GrindDisarm.stop("Room or character changed.")
    end
    if tonumber(vitals.hp) and tonumber(vitals.hp) <= 0 then return GrindDisarm.stop("HP reached zero.") end
    local other = otherCombat()
    if other then return GrindDisarm.stop(other .. " started. GrindDisarm stopped.") end
    local now = getEpoch()
    readRoundtime(now, vitals)
    if now < math.max(session.readyAt, session.textReadyAt, session.gmcpReadyAt) then return end
    local pending = session.pending
    if pending then
        if pending.kind == "tac" and (pending.complete or (pending.lastRow and now >= pending.lastRow + 0.6)) then
            if not pending.rosterChanged or session.rescannedRoster then
                session.count, session.rescannedRoster = pending.count, nil
            else
                session.rescannedRoster = true
            end
            return finish(now)
        end
        if now >= pending.deadline then
            return GrindDisarm.stop("No confirmed reply to " .. pending.command .. ". Check the log and restart.")
        end
        return
    end
    if stance and stance.step("defensive", now) then return end
    if not session.count then return issue("tac", "tac", now) end
    if session.index > session.count then
        return GrindDisarm.stop(("Sweep complete. Disarmed %d. Already unarmed %d."):format(session.disarmed, session.unarmed))
    end
    local fatigue = tonumber(vitals.fatigue)
    local needed = session.fatigueNeeded or minimumFatigue
    if not fatigue or fatigue < needed or now < (session.fatigueRetryAt or 0) then
        if not session.waitingForFatigue then
            session.waitingForFatigue = true
            say("Waiting for fatigue to recover to " .. needed .. ".")
        end
        return
    end
    session.waitingForFatigue, session.fatigueNeeded, session.fatigueRetryAt = nil, nil, nil
    local target = targetName(session.index)
    if session.move then
        local move = session.move
        session.move, session.moves = nil, session.moves + 1
        return issue(move .. " " .. target, "move", now)
    end
    issue("disarm " .. target, "disarm", now)
end

local function start(previous)
    if session then return say("Already running. Use grinddisarm status or grinddisarm stop.") end
    local status, vitals, room = state()
    local number = tonumber(room.num)
    local zone = (room.name or ""):lower():gsub("%.$", "")
    if not status.name or not number then return say("Wait for character and room GMCP.") end
    if zone ~= "target room" and zone ~= "practice target room" then return say("Start inside a Target Room.") end
    if tonumber(vitals.hp) and tonumber(vitals.hp) <= 0 then return say("Your character cannot practice right now.") end
    if previous and (previous.character ~= status.name or previous.room ~= number) then
        return say("Room or character changed. Start a new sweep when ready.")
    end
    local other = otherCombat()
    if other then return say("Stop " .. other .. " before starting.") end
    local now = getEpoch()
    session = previous or { character = status.name, room = number, index = 1, moves = 0,
        readyAt = now, textReadyAt = 0, gmcpReadyAt = 0, disarmed = 0, unarmed = 0 }
    session.handlers, session.pausedTriggers = {}, {}
    for _, name in ipairs({ "Hunting", "Grinding", "First Aid", "Looking", "Lay hands" }) do
        if isActive(name, "trigger", true) > 0 then
            disableTrigger(name)
            session.pausedTriggers[#session.pausedTriggers + 1] = name
        end
    end
    session.handlers[1] = registerAnonymousEventHandler("sysDisconnectionEvent", function()
        if stance then stance.reset() end
        GrindDisarm.stop("Disconnected.")
    end)
    session.handlers[2] = registerAnonymousEventHandler("sysDataSendRequest", function(_, command)
        if session and not session.sending and conflictingCommands[command:lower():match("^%s*(%a+)")] then
            GrindDisarm.stop("Another combat command was sent. Use grinddisarm start when ready.")
        end
    end)
    session.trigger = tempRegexTrigger([[^(.+)$]], function() observe(matches[2]) end)
    session.timer = tempTimer(0.25, tick, true)
    say((previous and "Resumed" or "Started") .. " for " .. status.name .. ".")
    tick()
end

function GrindDisarm.resumeAfterUpdate(previous)
    if previous then start(previous) end
end

function GrindDisarm.command(action)
    action = (action or ""):lower():match("^%s*(.-)%s*$")
    if action == "" then action = session and "stop" or "start" end
    if action == "start" then return start() end
    if action == "stop" then return GrindDisarm.stop() end
    if action == "status" then
        if type(options) == "table" and options.statusBox then
            local waiting = session and session.waitingForFatigue
            local state = waiting and "WAITING" or session and "RUNNING" or "STOPPED"
            local color = waiting and "yellow" or session and "green" or "red"
            local rows = { { "Session", state, color } }
            if session then
                rows[#rows + 1] = { "Target", ("%s / %s"):format(targetName(session.index), session.count or "Unknown") }
                rows[#rows + 1] = { "Disarmed", session.disarmed }
                rows[#rows + 1] = { "Already unarmed", session.unarmed }
                if waiting then rows[#rows + 1] = { "Waiting for", "Fatigue", "yellow" } end
            end
            if stance then
                local current, eligible = stance.status()
                rows[#rows + 1] = { "Stance eligible", eligible }
                rows[#rows + 1] = { "Combat stance", current }
            end
            return options.statusBox("GrindDisarm", options.version, rows)
        end
        if not session then return say("Stopped. Use grinddisarm start inside a Target Room.") end
        local status = ("%s of %s. Disarmed %d. Already unarmed %d."):format(
            targetName(session.index), session.count or "unknown", session.disarmed, session.unarmed)
        if session.waitingForFatigue then status = status .. " Waiting for fatigue." end
        return say(status)
    end
    say("grinddisarm toggles the session. Use grinddisarm start | stop | status | check | update | rollback.")
end

_G.GrindDisarm = GrindDisarm
