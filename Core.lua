-- LAGDeathRattles: plays a death rattle when a guildmate who also runs this addon dies.
--
-- Two ways a death reaches you:
--  1. Group (works inside dungeons/raids): every client watches its own party/raid
--     with UnitIsDeadOrGhost, which WoW Forever does not hide from addons. When a
--     member who runs LAGDeathRattles goes from alive to dead, the rattle plays.
--     Who runs the addon is learned from hidden "hello" messages, which can only be
--     sent outside the chat messaging lockdown (so: before zoning in, usually).
--  2. Guild (open world only, opt-in): the dying player's addon sends a hidden guild
--     message. Addon messages are blocked inside dungeons/raids and during encounters.
-- The same death arriving both ways only plays once.
--
-- Every character seen running the addon (group or guild "hello") is registered in
-- LAGDeathRattlesDB.knownUsers, as is every character of your own you log in with;
-- the options panel lets you choose whose deaths you hear.
--
-- Accounts (0.4.0+): every client has a random 10-character account ID, shared by all
-- characters on that WoW account, and sends it in its hello ("H:<version>:<id>").
-- Characters with the same ID are alts of one player and share a sound.
-- Older clients send "H:<version>" (or just "H"); those characters stand on their own.
--
-- Which sound plays for a character:
--   1. your pick for its account (options panel)
--   2. your pick for the character (only for characters not linked to an account)
--   3. Sounds.lua, for this character
--   4. Sounds.lua, for another character on the same account
--   5. "default"
local ADDON_NAME, LDR = ...

LDR.version = "0.4.4"

local PREFIX = "LAGDR"
local SOUND_DIR = "Interface\\AddOns\\LAGDeathRattles\\Sounds\\"
local DEFAULT_SOUND = SOUND_DIR .. "deathrattle_default.mp3"
local FALLBACK_SOUND = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
local SOUND_TIMEOUT = 4      -- safety net for "is the sound still playing"
local DEDUPE_WINDOW = 10     -- seconds in which the same player's death plays once
local POLL_INTERVAL = 0.25

local MSG_HELLO = "H"        -- "I run LAGDeathRattles"
local MSG_DIED = "D"         -- "I just died"
local MSG_TEST = "T"         -- "/ldr testgroup"

local defaults = {
    enabled = true,
    guildAlerts = false,     -- opt-in: rattles for guild deaths outside your group
    ownDeath = false,        -- also play when you die yourself
    chatMessage = true,      -- print "<name> has died" in chat
}

local addonUsers = {}        -- [name] = { heard, seen, sound?, account? } (saved)
local accounts = {}          -- [accountId] = { sound? } (saved)
local helloMsg               -- "H:<version>:<account id>", built at ADDON_LOADED
local deadByName = {}        -- [name] = true/false, last seen state of group members
local lastRattle = {}        -- [name] = GetTime() of last rattle, for dedupe
local announced = {}         -- [name] = true once their death played, until seen alive

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff9b59b6LAGDeathRattles|r: " .. tostring(msg))
end
LDR.Print = Print

local function IsSecret(v) return issecretvalue and issecretvalue(v) end

-- "Name" for same-realm players, "Name-Realm" otherwise (matches addon message senders).
local function NormalizeName(name)
    if not name or IsSecret(name) then return nil end
    return Ambiguate and Ambiguate(name, "none") or name
end

-- Account IDs are 10 letters/digits.
local function IsAccountId(s)
    return type(s) == "string" and #s == 10 and s:match("^%w+$") ~= nil
end

-- Case- and realm-insensitive key: "Grenford Crowley-Realm" -> "grenford crowley"
local function NameKey(name)
    return strlower(strtrim((strsplit("-", name))))
end

local function UnitFullName(unit)
    local name = GetUnitName and GetUnitName(unit, true) or UnitName(unit)
    return NormalizeName(name)
end

local myName

local function InLockdown()
    return C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

local function GroupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

local function Send(msg, channel)
    if not channel or InLockdown() then return false end
    local result = C_ChatInfo.SendAddonMessage(PREFIX, msg, channel)
    -- Older clients return a boolean, Forever returns an Enum.SendAddonMessageResult.
    return result == true or result == 0
end

---------------------------------------------------------------------------
-- Registered addon users
---------------------------------------------------------------------------

-- Adds a character to the list (heard by default). Returns true if it was new.
-- account comes from its hello (nil for older clients and for death/test messages).
-- Your own characters are added at login (allowSelf), so you can pick their sound too.
local function RegisterUser(name, account, allowSelf)
    if not name or (name == myName and not allowSelf) then return false end
    local u = addonUsers[name]
    local isNew, changed = false, false
    if type(u) ~= "table" then
        u = { heard = true }
        addonUsers[name] = u
        isNew, changed = true, true
    end
    u.seen = time()
    u.version = nil              -- stored by 0.4.0, never used
    if account and u.account ~= account then
        -- Newly linked (or the player's account ID changed): carry the pick over to the
        -- account, unless the account already has one.
        local carried = u.sound or (u.account and accounts[u.account] and accounts[u.account].sound)
        if carried then
            accounts[account] = accounts[account] or {}
            accounts[account].sound = accounts[account].sound or carried
        end
        u.sound = nil
        u.account = account
        changed = true
    end
    if changed and LDR.RefreshOptions then LDR.RefreshOptions() end
    return isNew
end

local function IsHeard(name)
    local u = addonUsers[name]
    return type(u) == "table" and u.heard ~= false
end

-- For the options panel: sorted list of registered names.
function LDR.GetUsers()
    local list = {}
    for name in pairs(addonUsers) do list[#list + 1] = name end
    table.sort(list)
    return list
end

LDR.IsHeard = IsHeard

-- Registered name matching what was typed, ignoring case and realm ("sarang ashmoore"
-- -> "Sarang Ashmoore"), or nil.
function LDR.FindUser(typed)
    local key = NameKey(typed)
    for name in pairs(addonUsers) do
        if NameKey(name) == key then return name end
    end
end

function LDR.SetHeard(name, heard)
    if type(addonUsers[name]) == "table" then addonUsers[name].heard = heard end
end

function LDR.SetAllHeard(heard)
    for _, u in pairs(addonUsers) do
        if type(u) == "table" then u.heard = heard end
    end
    if LDR.RefreshOptions then LDR.RefreshOptions() end
end

---------------------------------------------------------------------------
-- Per-character sounds
---------------------------------------------------------------------------

-- A "sound" is a name; its file is Sounds\deathrattle_<name>.mp3.
-- Available sounds = LDR.SOUNDS (Sounds.lua, shipped) + LDR.db.extraSounds (added in-game).

local soundList = {}         -- "default" first, then alphabetical
local soundSet = {}          -- [sound] = true
local soundByKey = {}        -- [lowercase name without realm] = sound, from Sounds.lua
local listWarnings = {}      -- names listed under two sounds, printed at login

local function BuildSoundList()
    wipe(soundList); wipe(soundSet); wipe(soundByKey); wipe(listWarnings)
    local function add(s)
        s = strlower(s)
        if not soundSet[s] then
            soundSet[s] = true
            soundList[#soundList + 1] = s
        end
    end
    add("default")
    -- alphabetical, so a name listed twice always resolves the same way
    local shipped = {}
    for sound in pairs(LDR.SOUNDS) do shipped[#shipped + 1] = sound end
    table.sort(shipped)
    for _, sound in ipairs(shipped) do
        add(sound)
        for _, charName in ipairs(LDR.SOUNDS[sound]) do
            local key = NameKey(charName)
            local other = soundByKey[key]
            if other then
                listWarnings[#listWarnings + 1] = ("Sounds.lua lists %s under both '%s' and '%s'.")
                    :format(charName, other, strlower(sound))
            else
                soundByKey[key] = strlower(sound)
            end
        end
    end
    for _, s in ipairs(LDR.db and LDR.db.extraSounds or {}) do add(s) end
    table.sort(soundList, function(a, b)
        if a == "default" then return true elseif b == "default" then return false end
        return a < b
    end)
end

function LDR.GetSoundList() return soundList end

-- Other registered characters on the same account as name (sorted), or nil.
function LDR.GetAlts(name)
    local u = addonUsers[name]
    local account = type(u) == "table" and u.account
    if not account then return nil end
    local alts = {}
    for other, o in pairs(addonUsers) do
        if other ~= name and type(o) == "table" and o.account == account then
            alts[#alts + 1] = other
        end
    end
    table.sort(alts)
    return alts
end

-- Sound from Sounds.lua: for this character, else for another character on its account.
function LDR.DefaultSound(name)
    if not name then return "default" end
    local s = soundByKey[NameKey(name)]
    if s then return s end
    for _, alt in ipairs(LDR.GetAlts(name) or {}) do
        s = soundByKey[NameKey(alt)]
        if s then return s end
    end
    return "default"
end

-- Sound picked in the options panel (account pick first), or nil for Default.
function LDR.GetAssignedSound(name)
    local u = addonUsers[name]
    if type(u) ~= "table" then return nil end
    local a = u.account and accounts[u.account]
    local s = a and a.sound
    if s and soundSet[s] then return s end
    s = u.sound
    return (s and soundSet[s]) and s or nil
end

-- Linked characters: the pick applies to the whole account.
function LDR.SetAssignedSound(name, sound)
    local u = addonUsers[name]
    if type(u) ~= "table" then return end
    if u.account then
        accounts[u.account] = accounts[u.account] or {}
        accounts[u.account].sound = sound
        u.sound = nil
    else
        u.sound = sound
    end
end

-- The sound that will actually play for a character.
function LDR.ResolveSound(name)
    return LDR.GetAssignedSound(name) or LDR.DefaultSound(name)
end

local function SoundFile(sound)
    return SOUND_DIR .. "deathrattle_" .. sound .. ".mp3"
end

-- Adds an in-game sound. Returns ok, message.
function LDR.AddSound(sound)
    sound = strlower(strtrim(sound or ""))
    sound = sound:gsub("^deathrattle_", ""):gsub("%.mp3$", "")
    if not sound:match("^[%w_]+$") then
        return false, "Use only letters, numbers and _ (the part after deathrattle_)."
    end
    if soundSet[sound] then return false, ("'%s' is already in the list."):format(sound) end
    LDR.db.extraSounds = LDR.db.extraSounds or {}
    table.insert(LDR.db.extraSounds, sound)
    BuildSoundList()
    if LDR.RefreshOptions then LDR.RefreshOptions() end
    return true, ("Added '%s' (Sounds\\deathrattle_%s.mp3)."):format(sound, sound)
end

-- Removes a sound added in-game (shipped sounds stay). Characters using it go back to Default.
function LDR.RemoveSound(sound)
    sound = strlower(strtrim(sound or ""))
    local extra = LDR.db.extraSounds or {}
    for i, s in ipairs(extra) do
        if s == sound then
            table.remove(extra, i)
            BuildSoundList()
            if not soundSet[sound] then   -- still shipped in Sounds.lua: keep the picks
                for _, u in pairs(addonUsers) do
                    if type(u) == "table" and u.sound == sound then u.sound = nil end
                end
                for _, a in pairs(accounts) do
                    if a.sound == sound then a.sound = nil end
                end
            end
            if LDR.RefreshOptions then LDR.RefreshOptions() end
            return true, ("Removed '%s'."):format(sound)
        end
    end
    return false, ("'%s' isn't a sound you added in-game."):format(sound)
end


---------------------------------------------------------------------------
-- Sound (never overlapping)
---------------------------------------------------------------------------

local soundHandle, soundStarted

local function SoundBusy()
    if not soundHandle then return false end
    if C_Sound and C_Sound.IsPlaying then
        if not C_Sound.IsPlaying(soundHandle) then soundHandle = nil end
    elseif GetTime() - soundStarted > SOUND_TIMEOUT then
        soundHandle = nil
    end
    return soundHandle ~= nil
end

-- Plays a sound by name ("default", "sarang", ...). verbose = print what the game reports.
-- interrupt = stop a rattle that is still playing and play this one (Test buttons);
-- without it a new rattle is skipped while one is playing (real deaths never overlap).
function LDR.PlaySoundName(sound, verbose, interrupt)
    if interrupt and soundHandle then
        StopSound(soundHandle)
        soundHandle = nil
    end
    if SoundBusy() then
        if verbose then Print("A rattle is still playing - skipped.") end
        return
    end
    local file = SoundFile(sound or "default")
    local willPlay, handle = PlaySoundFile(file, "Master")
    if verbose then
        Print(("PlaySoundFile(%s): willPlay=%s"):format(file:match("[^\\]+$"), tostring(willPlay)))
    end
    if not willPlay and file ~= DEFAULT_SOUND then
        -- in the list but the file is missing (or the game wasn't restarted): use the default
        willPlay, handle = PlaySoundFile(DEFAULT_SOUND, "Master")
        if verbose then Print("Default sound: willPlay=" .. tostring(willPlay)) end
    end
    if not willPlay then
        -- no mp3 at all (or it can't be played): use a built-in sound
        willPlay, handle = PlaySound(FALLBACK_SOUND, "Master", false, true)
        if verbose then Print("Fallback built-in sound: willPlay=" .. tostring(willPlay)) end
    end
    if willPlay and handle then
        soundHandle, soundStarted = handle, GetTime()
    end
end

-- Plays the rattle chosen for a character (nil = default sound).
function LDR.PlayRattle(name, verbose, interrupt)
    LDR.PlaySoundName(name and LDR.ResolveSound(name) or "default", verbose, interrupt)
end

-- /ldr sound: report sound settings that can silence the rattle
function LDR.SoundReport()
    local function cv(name)
        local get = (C_CVar and C_CVar.GetCVar) or GetCVar
        return tostring(get and get(name))
    end
    Print(("Sound_EnableAllSound=%s  Sound_MasterVolume=%s  Sound_EnableSFX=%s  Sound_SFXVolume=%s"):format(
        cv("Sound_EnableAllSound"), cv("Sound_MasterVolume"), cv("Sound_EnableSFX"), cv("Sound_SFXVolume")))
    local willPlay = PlaySound(FALLBACK_SOUND, "Master")
    Print("Built-in test sound (raid warning) willPlay=" .. tostring(willPlay) .. " - did you hear it?")
end

-- Plays the rattle for a death, unless muted for this player or already played.
-- The same death can arrive twice (group watcher + their guild message), sometimes far
-- apart, so a death is skipped when:
--  * it already played for a group member the watcher still sees dead (they haven't been
--    alive since, so it's the same death - however late the second report arrives), or
--  * it already played for this name in the last DEDUPE_WINDOW seconds (covers players
--    outside the group, whom the watcher can't see).
local function OnDeath(name, source)
    if not LDR.db.enabled or not name then return end
    if source ~= "self" and not IsHeard(name) then return end
    if announced[name] and deadByName[name] == true then return end
    local now = GetTime()
    if lastRattle[name] and now - lastRattle[name] < DEDUPE_WINDOW then return end
    lastRattle[name] = now
    announced[name] = true
    if LDR.db.chatMessage then
        Print(("|cffff4040%s has died.|r"):format(name) .. (LDR.db.debug and (" (" .. source .. ")") or ""))
    end
    LDR.PlayRattle(name)
end

---------------------------------------------------------------------------
-- Hello: learn which group members run the addon
---------------------------------------------------------------------------

local helloPending = false
local lastHello = 0

local function SendHello()
    helloPending = false
    lastHello = GetTime()
    Send(helloMsg, GroupChannel())
end

-- Debounced: roster changes and incoming hellos come in bursts.
local function ScheduleHello(delay)
    if helloPending or not GroupChannel() then return end
    helloPending = true
    C_Timer.After(delay or 2, SendHello)
end

-- Once per login: say hello to the guild so every guildmate registers us.
-- Guildmates answer a newcomer with a whispered hello, so we register them too.
local guildHelloSent = false
local repliedTo = {}         -- [name] = true, whispered hellos sent this session

local function SendGuildHello()
    if guildHelloSent or not IsInGuild() then return end
    if Send(helloMsg, "GUILD") then guildHelloSent = true end
end

local function ReplyHello(name)
    if repliedTo[name] then return end
    repliedTo[name] = true
    -- small random delay so a whole guild doesn't answer in the same frame
    C_Timer.After(1 + math.random() * 4, function()
        if not InLockdown() then
            C_ChatInfo.SendAddonMessage(PREFIX, helloMsg, "WHISPER", name)
        end
    end)
end

---------------------------------------------------------------------------
-- Group death watcher (local detection, works in instances)
---------------------------------------------------------------------------

local groupUnits = {}

local function RebuildGroupUnits()
    wipe(groupUnits)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do groupUnits[#groupUnits + 1] = "raid" .. i end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do groupUnits[#groupUnits + 1] = "party" .. i end
    end
    -- Forget the state of players who left the group: the watcher can't see them any more,
    -- so a stale "still dead" must not block a later (guild) report of a new death.
    local inGroup = {}
    for _, unit in ipairs(groupUnits) do
        local name = UnitFullName(unit)
        if name then inGroup[name] = true end
    end
    for name in pairs(deadByName) do
        if not inGroup[name] then deadByName[name] = nil end
    end
end

-- Returns true/false, or nil when the state can't be read (secret / unknown unit).
local function IsUnitReallyDead(unit)
    if not UnitExists(unit) then return nil end
    local dead = UnitIsDeadOrGhost(unit)
    if IsSecret(dead) then return nil end
    if dead and UnitIsFeignDeath then
        local feign = UnitIsFeignDeath(unit)
        if not IsSecret(feign) and feign then return false end
    end
    return dead and true or false
end

local function PollGroup()
    for _, unit in ipairs(groupUnits) do
        local name = UnitFullName(unit)
        if name and name ~= myName then
            local dead = IsUnitReallyDead(unit)
            if dead ~= nil then
                local was = deadByName[name]
                deadByName[name] = dead
                if not dead then announced[name] = nil end   -- alive: next death is new
                -- was == nil: first time we see this player, don't treat as a fresh death
                if dead and was == false and type(addonUsers[name]) == "table" then
                    OnDeath(name, "group")
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function OnAddonMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX then return end
    local name = NormalizeName(sender)
    if not name or name == myName then return end
    local cmd, _, account = strsplit(":", text)

    if cmd == MSG_HELLO then
        -- "H", "H:<version>" (0.3.x) or "H:<version>:<account id>" (0.4.0+)
        if not IsAccountId(account) then account = nil end
        local isNew = RegisterUser(name, account)
        if channel == "GUILD" then
            ReplyHello(name)          -- so the newcomer registers us too
        elseif channel ~= "WHISPER" and isNew and GetTime() - lastHello > 10 then
            ScheduleHello(3)          -- answer group newcomers (rate limited)
        end
    elseif cmd == MSG_DIED then
        RegisterUser(name)
        local inMyGroup = UnitInParty(name) or UnitInRaid(name)
        if inMyGroup or LDR.db.guildAlerts then
            OnDeath(name, channel)
        end
    elseif cmd == MSG_TEST then
        RegisterUser(name)
        if IsHeard(name) then
            Print(name .. " sent a test rattle.")
            LDR.PlayRattle(name)
        end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_DEAD")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        LAGDeathRattlesDB = LAGDeathRattlesDB or {}
        for k, v in pairs(defaults) do
            if LAGDeathRattlesDB[k] == nil then LAGDeathRattlesDB[k] = v end
        end
        LDR.db = LAGDeathRattlesDB
        -- Known addon users are saved, so a /reload inside a dungeon (where hello
        -- messages can't be sent) doesn't forget them.
        LAGDeathRattlesDB.knownUsers = LAGDeathRattlesDB.knownUsers or {}
        addonUsers = LAGDeathRattlesDB.knownUsers
        for name, u in pairs(addonUsers) do   -- v0.1 stored plain `true`
            if type(u) ~= "table" then addonUsers[name] = { heard = true, seen = time() } end
        end
        LAGDeathRattlesDB.accounts = LAGDeathRattlesDB.accounts or {}
        accounts = LAGDeathRattlesDB.accounts
        -- Random ID shared by every character on this WoW account (saved account-wide).
        if not IsAccountId(LAGDeathRattlesDB.accountId) then
            local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
            local id = {}
            for i = 1, 10 do
                local n = math.random(#chars)
                id[i] = chars:sub(n, n)
            end
            LAGDeathRattlesDB.accountId = table.concat(id)
        end
        helloMsg = MSG_HELLO .. ":" .. LDR.version .. ":" .. LAGDeathRattlesDB.accountId
        LAGDeathRattlesDB.extraSounds = LAGDeathRattlesDB.extraSounds or {}
        BuildSoundList()
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    elseif event == "PLAYER_LOGIN" then
        myName = UnitFullName("player")
        RegisterUser(myName, LDR.db.accountId, true)
        RebuildGroupUnits()
        C_Timer.NewTicker(POLL_INTERVAL, PollGroup)
        Print("v" .. LDR.version .. " loaded. Type /ldr for options.")
        for _, w in ipairs(listWarnings) do Print("|cffff6060" .. w .. "|r") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        RebuildGroupUnits()
        ScheduleHello(5)
        C_Timer.After(8, SendGuildHello)   -- retried on every zone change until it gets out
    elseif event == "GROUP_ROSTER_UPDATE" then
        RebuildGroupUnits()
        ScheduleHello(2)
    elseif event == "PLAYER_DEAD" then
        if UnitIsFeignDeath and UnitIsFeignDeath("player") then return end
        Send(MSG_DIED, "GUILD")        -- blocked in dungeons/raids; group members see it locally
        if LDR.db.ownDeath then OnDeath(myName, "self") end
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
    end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff0000off|r" end

function LDR:Toggle(key, label)
    self.db[key] = not self.db[key]
    Print(label .. " " .. OnOff(self.db[key]))
    if self.RefreshOptions then self.RefreshOptions() end
end

SLASH_LAGDEATHRATTLES1 = "/ldr"
SlashCmdList.LAGDEATHRATTLES = function(msg)
    local cmd = strlower(strtrim(msg or ""))
    local db = LDR.db
    if cmd == "test" or cmd:match("^test ") then
        -- /ldr test [full name]: play that character's rattle (default if none).
        -- Taken from msg, not cmd, and matched ignoring case: cmd is lowercased.
        local who = strtrim(msg):match("^%S+%s+(.+)$")
        who = who and (LDR.FindUser(who) or who)
        Print(("Playing %s rattle:"):format(who and (who .. "'s") or "the default"))
        LDR.PlayRattle(who, true, true)
    elseif cmd:match("^addsound%s") then
        local ok, text = LDR.AddSound(cmd:match("^addsound%s+(.+)$"))
        Print(text)
        if ok then Print("If the file is new, restart the game before testing it.") end
    elseif cmd:match("^removesound%s") then
        local _, text = LDR.RemoveSound(cmd:match("^removesound%s+(.+)$"))
        Print(text)
    elseif cmd == "sounds" then
        Print("Available sounds: " .. table.concat(LDR.GetSoundList(), ", "))
    elseif cmd == "sound" then
        LDR.SoundReport()
    elseif cmd == "testgroup" then
        if Send(MSG_TEST, GroupChannel()) then
            Print("Test rattle sent to your group.")
        else
            Print(GroupChannel() and "Can't send right now (dungeon/raid/encounter lockdown)."
                or "You're not in a group.")
        end
    elseif cmd == "guild" then
        LDR:Toggle("guildAlerts", "Guild death alerts (outside your group)")
    elseif cmd == "own" then
        LDR:Toggle("ownDeath", "Rattle on your own death")
    elseif cmd == "chat" then
        LDR:Toggle("chatMessage", "Chat message")
    elseif cmd == "toggle" then
        LDR:Toggle("enabled", "LAGDeathRattles")
    elseif cmd == "config" or cmd == "options" then
        if LDR.OpenOptions then LDR.OpenOptions() end
    elseif cmd == "users" then
        local list = {}
        for _, name in ipairs(LDR.GetUsers()) do
            list[#list + 1] = ("%s [%s]%s"):format(name, LDR.ResolveSound(name),
                IsHeard(name) and "" or " (muted)")
        end
        Print(#list > 0 and ("Known addon users: " .. table.concat(list, ", "))
            or "No addon users seen yet.")
    elseif cmd == "debug" then
        db.debug = not db.debug
        Print(("debug %s | messaging lockdown: %s | group channel: %s"):format(
            OnOff(db.debug), tostring(InLockdown()), GroupChannel() or "none (not in a group)"))
        for _, unit in ipairs(groupUnits) do
            local name = UnitFullName(unit)
            local dead = UnitExists(unit) and UnitIsDeadOrGhost(unit)
            Print(("  %s: %s, dead=%s, addon=%s"):format(unit, tostring(name or "<secret name>"),
                IsSecret(dead) and "<SECRET>" or tostring(dead), tostring(name and addonUsers[name] ~= nil)))
        end
    else
        Print("commands:")
        print("  /ldr test [full name]  - play the default rattle, or that character's")
        print("  /ldr sound  - check sound settings + play a built-in sound")
        print("  /ldr sounds  - list available death rattles")
        print("  /ldr addsound <name> | removesound <name>  - for Sounds\\deathrattle_<name>.mp3")
        print("  /ldr testgroup  - play it for your group (only outside dungeons/raids)")
        print("  /ldr users  - list group/guild members known to run the addon")
        print("  /ldr guild  - guild death alerts outside your group (" .. OnOff(db.guildAlerts) .. ")")
        print("  /ldr own  - rattle on your own death (" .. OnOff(db.ownDeath) .. ")")
        print("  /ldr chat  - chat message on death (" .. OnOff(db.chatMessage) .. ")")
        print("  /ldr toggle  - enable/disable (" .. OnOff(db.enabled) .. ")")
        print("  /ldr config  - options panel")
        print("  /ldr debug  - diagnostics")
    end
end
