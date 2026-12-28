-- BugCompass - Copyright (c) 2026 CompassFamilyDev. All Rights Reserved.
-- Sammelt Fehler der CompassFamily-Addons und getrennt davon die anderer Addons. Speichert bewusst keine lokalen Variablen (debuglocals),
-- weil darin Flüstertexte, Spielernamen oder Notizen stehen können.
local ADDON, ns = ...
local L = ns.L

local OURS = {}
local NAMES = { "!BugCompass", "BagCompass", "CampfireRoster", "CooldownCompass", "HealCompass", "KickCompass",
    "MetaCompass", "PetCompass", "PremadeCompass", "RecapCompass", "StatPuls", "TankCompass",
    "TankCompass_Routes", "Tuschel" }
for _, n in ipairs(NAMES) do OURS[n] = true end

local MAX_ERRORS, MAX_MSG, MAX_STACK_LINES, PAGE_LIMIT = 40, 400, 8, 1900

local errors = {}          -- bis ADDON_LOADED nur im Speicher, danach BugCompassDB.errors
local external = {}        -- andere Addons, eigene Liste und eigenes Limit
local second, burst = 0, 0 -- Bremse, falls ein fremdes Addon dauernd Fehler wirft
local muted = {}           -- stummgeschaltete fremde Addons ("a:Name") und Fehler ("e:Schlüssel")
local told = {}
local busy = false
local UpdateBadge = function() end
local Changed = function() end -- offenes Fenster nachziehen, wird beim Fensteraufbau gesetzt

-- Letzte Ereignisse vor einem Fehler (nur im Speicher, nur feste Texte, keine Namen)
local MAX_CRUMBS = 6
local crumbs = {}
local function Crumb(text)
    local last = crumbs[#crumbs]
    if last and last.text == text then last.time = date("%H:%M:%S") return end
    crumbs[#crumbs + 1] = { text = text, time = date("%H:%M:%S") }
    if #crumbs > MAX_CRUMBS then table.remove(crumbs, 1) end
end
local function Before()
    local out = {}
    for _, c in ipairs(crumbs) do out[#out + 1] = c.time .. " " .. c.text end
    return table.concat(out, ", ")
end

local SHORT = { ["!BugCompass"] = "BUG", BagCompass = "BAG", CampfireRoster = "CFR", CooldownCompass = "CD",
    HealCompass = "HEAL", KickCompass = "KICK", MetaCompass = "META", PetCompass = "PET",
    PremadeCompass = "PRE", RecapCompass = "REC", StatPuls = "SP", TankCompass = "TANK",
    TankCompass_Routes = "TCR", Tuschel = "TU", General = "GEN" }

-- gleiche Fehler bekommen bei allen Spielern dieselbe Kennung
local function ID(owner, msg)
    local head, tail = msg:match("([^/\\:]+%.lua[%]\"']*:%d+)(.*)$")
    tail = (tail or msg):gsub("0x%x+", "#"):gsub("%d+", "#")
    local hash = 5381
    local text = owner .. (head or "") .. tail
    for i = 1, #text do hash = (hash * 33 + text:byte(i)) % 65536 end
    return ("%s-%04X"):format(SHORT[owner] or (OURS[owner] and "CF" or "EXT"), hash)
end

local function Secret(v)
    if issecretvalue and issecretvalue(v) then return true end
    if canaccessvalue and not canaccessvalue(v) then return true end
    return false
end

local function Meta(name, key)
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return get and get(name, key)
end

do
    local count = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    for i = 1, (count and count() or 0) do
        local name = info(i)
        if name and not OURS[name] and Meta(name, "Category") == "CompassFamily" then
            OURS[name] = true
            NAMES[#NAMES + 1] = name
        end
    end
end

local function OurSegment(path)
    for seg in path:gmatch("[^/\\%[%]\"'@%s:]+") do
        if OURS[seg] then return seg end
    end
end

-- Addon-Name aus einer Zeile; abgeschnittene Pfade wie "...ddOns/" sind keine Addons
local function PathName(line)
    local name = line:match("AddOns[/\\]([^/\\]+)[/\\]")
    if name then return name end
    name = line:match("^%[?@?([^/\\:%s%[%]\"]+)[/\\]")
    if name and not name:find("^%.%.%.") and name ~= "Interface" and name ~= "AddOns" then return name end
end

-- Zuerst zählt der Pfad in der Meldung, sonst der oberste eigene Frame im Stack
-- "... (execution tainted by 'X')": das Spiel nennt den Verursacher selbst, die Datei ist oft von Blizzard
local function Tainted(msg)
    return msg:match("tainted by ['\"]([^'\"]+)['\"]")
end

local function Owner(msg, stack)
    local path = msg:match("^%[?@?([^:\n]-%.lua)") or msg:match("^%[?@?([^:\n]-%.xml)")
    if path then
        local own = OurSegment(path)
        if own then return own end
    end
    local by = Tainted(msg)
    if by then return OURS[by] and by or nil end
    if path then
        -- Fehler liegt eindeutig in einem fremden Addon
        local name = PathName(msg)
        if name and not name:find("^Blizzard_") then return nil end
    end
    for line in stack:gmatch("[^\n]+") do
        if not line:find("!BugCompass", 1, true) and not line:find("BugGrabber", 1, true) then
            local name = PathName(line)
            if name then
                -- der oberste Addon-Frame entscheidet, Blizzard-Frames zählen nicht
                if not name:find("^Blizzard_") then return OURS[name] and name or nil end
            else
                local own = OurSegment(line)
                if own then return own end
            end
        end
    end
end

-- Name eines fremden Addons aus Meldung oder Stack
local function Foreign(msg, stack)
    local by = Tainted(msg)
    if by then return by end
    local found = PathName(msg)
    if found and not found:find("^Blizzard_") then return found end
    local blizzard = found
    for line in stack:gmatch("[^\n]+") do
        local name = PathName(line)
        if name and not name:find("BugCompass") and not name:find("BugGrabber") then
            if not name:find("^Blizzard_") then return name end
            blizzard = blizzard or name
        end
    end
    return blizzard or "Unknown"
end

-- alle Addons, die in Meldung oder Stack vorkommen (Hinweis auf Überschneidungen)
local function Involved(msg, stack)
    local found, seen = {}, {}
    for line in (msg .. "\n" .. stack):gmatch("[^\n]+") do
        local name = PathName(line)
        if name and not seen[name] and not name:find("^Blizzard_")
            and not name:find("BugCompass") and not name:find("BugGrabber") then
            seen[name] = true
            found[#found + 1] = name
        end
    end
    return found
end

-- eigenen Charakter- und Realmnamen entfernen
local function Scrub(text)
    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    for _, word in ipairs({ realm, realm and realm:gsub("[%s%-]", ""), name }) do
        if type(word) == "string" and #word > 2 then
            text = text:gsub((word:gsub("%p", "%%%0")), "<hidden>")
        end
    end
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("`", "'"))
end

local function Cut(text, max)
    if #text <= max then return text end
    -- nicht mitten in einem UTF-8-Zeichen abschneiden
    while max > 0 and (text:byte(max + 1) or 0) >= 128 and text:byte(max + 1) < 192 do max = max - 1 end
    return text:sub(1, max) .. "..."
end

local function Trim(stack)
    local out = {}
    for line in stack:gmatch("[^\n]+") do
        if not line:find("!BugCompass[/\\]Core%.lua") then out[#out + 1] = Cut(line, 160) end
        if #out >= MAX_STACK_LINES then break end
    end
    return table.concat(out, "\n")
end

local function OpenLink()
    return "|cffffd200|Haddon:BugCompass:open|h[" .. L.OPEN .. "]|h|r"
end

local function Notify(addon, also)
    if told[addon] or not C_Timer then return end
    told[addon] = true
    local text = L.FOUND:format(addon)
    if also then text = text .. " " .. L.CONFLICT:format(also) end
    C_Timer.After(1, function() print("|cff4fc3f7BugCompass:|r " .. text .. " " .. OpenLink()) end)
end

-- replay = nachträglich aus BugGrabbers Liste gelesen (wird nicht gebremst)
-- Sitzung = von Login/Reload zu Login/Reload; umschaltbar: aktuelle, vorherige, alle
local session, view = 1, "now"
local VIEWS = { "now", "prev", "all" }
local function Old(e) return e.session ~= session end

-- was so lange nicht mehr aufgetreten ist, fliegt beim Laden raus
local KEEP_DAYS = 14
local function Expire(list)
    if not time then return end
    local now = time()
    for i = #list, 1, -1 do
        local e = list[i]
        if not e.at then
            e.at = now -- aus älteren Versionen ohne Zeitstempel: Frist beginnt jetzt
        elseif now - e.at > KEEP_DAYS * 86400 then
            table.remove(list, i)
        end
    end
end
local function InView(e, which)
    if which == "all" then return true end
    if which == "prev" then return e.session == session - 1 end
    return not Old(e)
end

local function Add(msg, stack, replay, owner, manual)
    msg = msg:gsub("^%u+_ERROR: ", "")
    owner = owner or Owner(msg, stack)
    local list = errors
    if not owner then
        owner, list = Foreign(msg, stack), external
    elseif manual == "other" or (not OURS[owner] and owner ~= "General") then
        list = external
    end
    if list == external and not replay and time then
        local now = time()
        if now ~= second then second, burst = now, 0 end
        burst = burst + 1
        if burst > 20 then return end
    end
    local others, ours = {}, nil
    if not manual then
        for _, name in ipairs(Involved(msg, stack)) do
            if name ~= owner then
                others[#others + 1] = name
                if OURS[name] then ours = name end
            end
        end
    end
    local also = #others > 0 and table.concat(others, ", ", 1, math.min(#others, 3)) or nil
    msg = Cut(Scrub(msg), MAX_MSG)
    local key = owner .. "|" .. msg
    if list == external and not manual and ((muted["a:" .. owner] and not ours) or muted["e:" .. key]) then return end
    local entry
    for i, e in ipairs(list) do
        if e.key == key then
            e.total = (e.total or e.count) + 1
            e.version = Meta(owner, "Version") or e.version
            e.time = date("%d.%m. %H:%M")
            e.at = time and time()
            e.before = Before()
            if not Old(e) then
                e.count = e.count + 1
                Changed()
                return
            end
            -- aus einer früheren Sitzung: wieder neu, zählt von vorn und meldet sich
            e.count, e.session, entry = 1, session, e
            table.remove(list, i)
            break
        end
    end
    list[#list + 1] = entry or { key = key, addon = owner, version = Meta(owner, "Version") or "?",
        msg = msg, stack = Scrub(Trim(stack)), count = 1, total = 1, time = date("%d.%m. %H:%M"), at = time and time(), session = session,
        id = ID(owner, msg), before = Before(), also = also, ours = list == external and ours or nil }
    while #list > MAX_ERRORS do table.remove(list, 1) end
    if not manual then
        Changed()
        if owner ~= "Unknown" then Notify(owner, also) end
        if BugCompassDB then
            local field = list == errors and "unread" or "unreadOther"
            BugCompassDB[field] = (BugCompassDB[field] or 0) + 1
            UpdateBadge()
        end
    end
end

local function Guard(fn, ...)
    if busy then return end
    busy = true
    pcall(fn, ...)
    busy = false
end

local function Capture(err, stack)
    local secret = Secret(err)
    if stack == nil or Secret(stack) then stack = "" end
    Add(secret and "<protected value>" or tostring(err), stack)
end

-- BugGrabber liefert teils kaum Stack: was im Moment des Fehlers sichtbar ist, kommt zuerst
local function Extend(stack, live)
    if type(live) ~= "string" or Secret(live) then return stack end
    local lines, seen = {}, {}
    local function Take(text, filter)
        for line in text:gmatch("[^\n]+") do
            if not seen[line] and (not filter or (line:find(".lua", 1, true) and not line:find("BugCompass[/\\]Core")
                and not line:find("BugGrabber") and not line:find("Blizzard_"))) then
                seen[line] = true
                lines[#lines + 1] = line
            end
        end
    end
    Take(live, true)
    Take(stack, false)
    return table.concat(lines, "\n")
end

local function FromGrabber(obj, live, replay)
    if type(obj) ~= "table" or obj.message == nil or Secret(obj.message) then return end
    if tostring(obj.message):find("ADDON_ACTION_", 1, true) then return end -- kommt über unser eigenes Ereignis
    local stack = obj.stack
    if stack == nil or Secret(stack) then stack = "" end
    Add(tostring(obj.message), Extend(tostring(stack), live), replay)
end

-- BugGrabber übernimmt den Error-Handler und sperrt seterrorhandler, dann lesen wir bei ihm mit:
-- einmal nachlesen, was vor uns passiert ist, danach jeder Fehler live
local connected = false
local function ConnectGrabber()
    if connected or not (BugGrabber and BugGrabber.GetDB) then return end
    connected = true
    pcall(function()
        local session = BugGrabber.GetSessionId and BugGrabber:GetSessionId()
        for _, obj in ipairs(BugGrabber:GetDB()) do
            if not session or obj.session == session then Guard(FromGrabber, obj, nil, true) end
        end
    end)
    -- läuft direkt im Fehlermoment, deshalb ist hier der Stack noch da
    if not (BugGrabber.GetErrorByID and EventRegistry) then return end
    pcall(EventRegistry.RegisterCallback, EventRegistry, "BugGrabber.BugGrabbed", function(_, id)
        local live = debugstack and debugstack(2)
        Guard(function() FromGrabber(BugGrabber:GetErrorByID(id), live) end)
    end, {})
end

-- Ab 12.2 liefert das Spiel Fehler als Ereignis SCRIPT_ERROR, davor über den Error-Handler
local function OnScriptError(_, err, stack)
    if err == nil then return end
    if stack == nil or Secret(stack) then stack = "" end
    Add(Secret(err) and "<protected value>" or tostring(err), stack)
end
local scriptEvents
if not BugGrabber and C_ScriptErrors then
    scriptEvents = CreateFrame("Frame")
    scriptEvents:SetScript("OnEvent", function(_, _, ...) Guard(OnScriptError, ...) end)
    scriptEvents = pcall(scriptEvents.RegisterEvent, scriptEvents, "SCRIPT_ERROR")
end

if not BugGrabber and not scriptEvents then
    local previous = geterrorhandler()
    seterrorhandler(function(err, ...)
        Guard(function() Capture(err, debugstack and debugstack(3) or "") end)
        if previous then return previous(err, ...) end
    end)
end

-- Fehler eines Reiters; fremde Fehler mit Beteiligung eurer Addons stehen auch bei CompassFamily
local function Entries(other)
    local out = {}
    if other then
        for _, e in ipairs(external) do out[#out + 1] = e end
    else
        for _, e in ipairs(errors) do out[#out + 1] = e end
        for _, e in ipairs(external) do
            if e.ours then out[#out + 1] = e end
        end
    end
    return out
end

local function Block(e)
    local conflict = e.also and ("\nPossible conflict: " .. e.addon .. " + " .. e.also) or ""
    local before = (e.before and e.before ~= "") and ("\nBefore: " .. e.before) or ""
    local count = "x" .. e.count .. ((e.total or e.count) > e.count and (" (" .. e.total .. " total)") or "")
    local when = e.time .. (Old(e) and " (earlier session)" or "")
    local text = Cut(("%s [%s %s] %s, %s\n%s%s%s\n%s"):format(e.id or ID(e.addon, e.msg), e.addon, e.version,
        count, when, e.msg, conflict, before, e.stack), 1400)
    return "```\n" .. text .. "\n```\n"
end

-- Bericht für eine Auswahl von Fehlern, in Seiten für Discord.
-- Addon und Version stehen bei jedem Eintrag, eine Liste aller Addons im Kopf braucht es nicht.
local function Report(list)
    if #list == 0 then return { L.EMPTY } end
    local version, build = GetBuildInfo()
    local head = ("**BugCompass** - WoW %s (%s), %s\n"):format(version, build, GetLocale())
    local pages, page = {}, head
    for i = #list, 1, -1 do
        local block = Block(list[i])
        if #page + #block > PAGE_LIMIT then
            pages[#pages + 1] = page
            page = block
        else
            page = page .. block
        end
    end
    pages[#pages + 1] = page
    return pages
end

-- Meldung des Spielers: beschreibt Fehler, bei denen das Spiel keine Lua-Meldung wirft
local function Context()
    local lines = {}
    local class = UnitClass and select(2, UnitClass("player"))
    local getSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
    local info = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
    local index = getSpec and getSpec()
    local spec = index and info and select(2, info(index))
    lines[#lines + 1] = ("Class: %s %s, level %s"):format(tostring(class or "?"), tostring(spec or ""),
        tostring(UnitLevel and UnitLevel("player") or "?"))
    local kind = IsInInstance and select(2, IsInInstance())
    lines[#lines + 1] = ("Zone: %s (%s)"):format(tostring(GetRealZoneText and GetRealZoneText() or "?"),
        tostring(kind or "?"))
    local group = (IsInRaid and IsInRaid() and "raid") or (IsInGroup and IsInGroup() and "party") or "solo"
    lines[#lines + 1] = ("Combat: %s, group: %s"):format((InCombatLockdown and InCombatLockdown()) and "yes" or "no", group)
    return table.concat(lines, "\n")
end

-- Verlinkte Gegenstände, Zauber usw. lesbar machen: [Name] (item:12345)
local function Plain(text)
    text = text:gsub("|H(%a+):(%-?%d+)[^|]*|h%[(.-)%]|h", "[%3] (%1:%2)")
    return (text:gsub("|A.-|a", ""):gsub("|cn[^:|]*:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(" %]", "]"))
end

local function Submit(addon, text, other)
    text = Plain(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return false end
    Guard(function() Add("Report: " .. text, Context(), nil, addon or "General", other and "other" or true) end)
    print("|cff4fc3f7BugCompass:|r " .. (other and L.THANKSOTHER or L.THANKS))
    return true
end

-- Auswahl im Dropdown: nur aktive Addons des Reiters, "false" = kein bestimmtes
local function Choices(other)
    local list = {}
    local count = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    for i = 1, (count and count() or 0) do
        local name = info(i)
        if loaded(i) and not name:find("^Blizzard_") and (not OURS[name]) == (other and true or false) then
            list[#list + 1] = name
        end
    end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    table.insert(list, 1, false)
    return list
end

local reportPage -- zuletzt gezeigter Bericht
local share = {} -- Ansicht "Link kopieren"
local frame, box, pageText, pages, tabOwn, tabOther, content, unmute, hintText
local prevButton, nextButton, picker, menu, input, chosen

-- Shift-Klick auf einen Gegenstand, während man die Meldung tippt: Link ins Eingabefeld
local function InsertLink(link)
    if not (input and input:IsVisible() and input:HasFocus() and type(link) == "string") then return end
    input:Insert(link)
    -- bei Stapeln würde das Spiel zusätzlich "Stapel teilen" öffnen
    if C_Timer then C_Timer.After(0, function() if StackSplitFrame then StackSplitFrame:Hide() end end) end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", InsertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", InsertLink)
end
local current, showOther = 1, false
local picked -- nil = alles, sonst { addon = Name } oder { key = Fehler }
local rows = {}
local checked, delButton = {}, nil -- angehakte Fehler (nach Schlüssel)

-- flacher Stil wie in den anderen CompassFamily-Addons
local COLOR = {
    bg = { 0.051, 0.063, 0.082, 0.97 }, surface = { 0.086, 0.102, 0.129, 1 }, raised = { 0.125, 0.145, 0.176, 1 },
    hover = { 0.165, 0.188, 0.224, 1 }, border = { 0.18, 0.21, 0.25, 1 }, accent = { 0.31, 0.76, 0.97, 1 },
    text = { 0.9, 0.93, 0.95, 1 }, muted = { 0.56, 0.6, 0.65, 1 },
}

local function Paint(target, layer, color)
    local tex = target:CreateTexture(nil, layer)
    tex:SetColorTexture(unpack(color))
    return tex
end

local function Flat(f, color)
    local bg = Paint(f, "BACKGROUND", color)
    bg:SetAllPoints()
    local top, bottom, left, right = Paint(f, "BORDER", COLOR.border), Paint(f, "BORDER", COLOR.border),
        Paint(f, "BORDER", COLOR.border), Paint(f, "BORDER", COLOR.border)
    top:SetPoint("TOPLEFT") top:SetPoint("TOPRIGHT") top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT") bottom:SetPoint("BOTTOMRIGHT") bottom:SetHeight(1)
    left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT") left:SetWidth(1)
    right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT") right:SetWidth(1)
    return bg
end

local function Label(parent, color, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetTextColor(unpack(color))
    return fs
end

-- WoW kann keine Links öffnen: die Adresse kommt markiert ins Textfeld, dann Strg+C.
-- Bei GitHub steckt der Bericht gleich mit drin und das Formular ist schon ausgefüllt.
local GITHUB = "https://github.com/CompassFamilyDev/BugCompass/issues/new?template=bug.yml"
local CURSEFORGE = "https://www.curseforge.com/wow/addons/bugcompass/comments"
local MAX_LINK = 7000 -- längere Adressen nimmt GitHub nicht mehr an

local function Encode(text)
    return (text:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function Readable(page)
    if not page or not page:find("BugCompass", 1, true) then return "" end
    return (page:gsub("```%a*\n?", ""):gsub("%*%*", ""))
end

local function IssueLink(page)
    local report = Readable(page)
    if report == "" then return GITHUB end
    local what = report:match("Report: ([^\n]+)")
    -- Titel aus dem ersten Eintrag: [Addon Version] und die Meldung, sonst die Fehler-ID
    local id, addon = report:match("\n(%u+%-%x%x%x%x) %[([^%]]+)%]")
    local title = id and ("[" .. addon:gsub(" %?$", "") .. "] " .. Cut(what or id, 80))
    local head = GITHUB .. (title and ("&title=" .. Encode(title)) or "")
        .. (what and ("&what=" .. Encode(Cut(what, 300))) or "") .. "&report="
    local max = #report
    local link = head .. Encode(report)
    while #link > MAX_LINK and max > 200 do
        max = max - 200
        link = head .. Encode(Cut(report, max))
    end
    return link
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 24)
    local bg = Flat(b, COLOR.raised)
    b.label = Label(b, COLOR.text)
    b.label:SetPoint("CENTER")
    b.label:SetText(text)
    b:SetScript("OnEnter", function() bg:SetColorTexture(unpack(COLOR.hover)) end)
    b:SetScript("OnLeave", function() bg:SetColorTexture(unpack(COLOR.raised)) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- Bereich mit Mausrad-Scrollen und schmalem Balken
local function Scroller(panel)
    local s = CreateFrame("ScrollFrame", nil, panel)
    s:SetPoint("TOPLEFT", 8, -8)
    s:SetPoint("BOTTOMRIGHT", -10, 8)
    local thumb = Paint(s, "OVERLAY", COLOR.border)
    thumb:SetWidth(3)
    local function Update()
        local range, height = s:GetVerticalScrollRange() or 0, s:GetHeight() or 0
        if range <= 0 or height <= 0 then thumb:Hide() return end
        local size = math.max(20, height * height / (height + range))
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", s, "TOPRIGHT", 7, -(height - size) * (s:GetVerticalScroll() or 0) / range)
        thumb:Show()
    end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 36)))
    end)
    s:SetScript("OnScrollRangeChanged", Update)
    s:SetScript("OnVerticalScroll", function(self, offset) self:SetVerticalScroll(offset) Update() end)
    return s
end

-- Tastaturfokus nur, wenn der Spieler kopieren will (focus) - sonst gehen Enter und Tasten ans Spiel
local function Show(n, focus)
    current = math.max(1, math.min(n, #pages))
    if share.panel then share.panel:Hide() end
    box:SetText(pages[current])
    reportPage = pages[current]
    box:SetCursorPosition(0)
    if focus then box:SetFocus() end
    if box:HasFocus() then box:HighlightText() end
    pageText:SetText(L.PAGE:format(current, #pages))
    local many = #pages > 1
    pageText:SetShown(many)
    -- ohne Seitenknöpfe hat der Hinweis unten die ganze Breite
    hintText:SetPoint("BOTTOMRIGHT", many and -180 or -10, 15)
    prevButton:SetShown(many)
    nextButton:SetShown(many)
end

local Refresh

local function Say(text)
    print("|cff4fc3f7BugCompass:|r " .. text)
end

-- Knopf zum Aufheben nur zeigen, wenn wirklich etwas stumm ist
local function UpdateUnmute()
    local n = 0
    for _ in pairs(muted) do n = n + 1 end
    unmute.label:SetText(L.UNMUTE .. " (" .. n .. ")")
    unmute:SetShown(showOther and n > 0)
end

local function Mute(row)
    if not showOther then Say(L.OWNMUTE) return end -- Fehler eurer Addons werden nie ausgeblendet
    local name = row.addon
    for _, e in ipairs(external) do
        if e.key == row.key then name = e.addon end
    end
    Say(L.MUTED:format(name or "?"))
    if row.addon then muted["a:" .. row.addon] = true else muted["e:" .. row.key] = true end
    for i = #external, 1, -1 do
        local e = external[i]
        if (e.addon == row.addon and not e.ours) or e.key == row.key then table.remove(external, i) end
    end
    picked = nil
    Refresh()
end

-- Häkchen neben jedem Eintrag: Überschriften schalten alle ihre Fehler um
local function CheckedKeys(keys)
    for _, key in ipairs(keys) do
        if not checked[key] then return false end
    end
    return #keys > 0
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, content)
    row:SetSize(212, 20)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.mark = Paint(row, "BACKGROUND", COLOR.raised)
    row.mark:SetAllPoints()
    local glow = Paint(row, "HIGHLIGHT", { 1, 1, 1, 0.06 })
    glow:SetAllPoints()
    row.text = Label(row, COLOR.text)
    row.text:SetPoint("LEFT", 24, 0)
    row.text:SetWidth(186)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self, button)
        if self.unkey then -- Klick auf einen stummen Eintrag hebt ihn auf
            muted[self.unkey] = nil
            Say(L.UNMUTED)
            Refresh()
            return
        end
        if button == "RightButton" then
            if self.addon or self.key then Mute(self) end
            return
        end
        picked = (self.addon and { addon = self.addon }) or (self.key and { key = self.key }) or nil
        Refresh(true)
    end)
    local check = CreateFrame("Button", nil, row)
    check:SetSize(13, 13)
    check:SetPoint("LEFT", 5, 0)
    Flat(check, COLOR.bg)
    check.tick = Paint(check, "ARTWORK", COLOR.accent)
    check.tick:SetPoint("TOPLEFT", 3, -3)
    check.tick:SetPoint("BOTTOMRIGHT", -3, 3)
    check:SetScript("OnClick", function()
        local on = not CheckedKeys(row.keys)
        for _, key in ipairs(row.keys) do checked[key] = on or nil end
        Refresh()
    end)
    row.check = check
    rows[i] = row
    return row
end

-- Liste links: Alles, dann je Addon eine Überschrift mit Anzahl und darunter die Fehler
local function Fill(entries)
    local n = 0
    local function Line(text, addon, key, selected, keys)
        n = n + 1
        local row = Row(n)
        row.addon, row.key, row.keys, row.unkey = addon, key, keys, nil
        row.check.tick:SetShown(CheckedKeys(keys))
        row.check:SetShown(#keys > 0)
        row.text:SetText(text)
        row.mark:SetShown(selected and true or false)
        row:Show()
    end
    local function Keys(list)
        local out = {}
        for _, e in ipairs(list) do out[#out + 1] = e.key end
        return out
    end
    -- nach Addon gruppiert, neueste zuerst
    local order, groups = {}, {}
    for i = #entries, 1, -1 do
        local e = entries[i]
        if not groups[e.addon] then
            groups[e.addon] = {}
            order[#order + 1] = e.addon
        end
        table.insert(groups[e.addon], e)
    end
    Line(("%s (%d)"):format(L.ALL, #entries), nil, nil, picked == nil, Keys(entries))
    for _, addon in ipairs(order) do
        local list = groups[addon]
        Line(("|cff4fc3f7%s|r  |cff8f99a6%d|r"):format(addon, #list), addon, nil, picked and picked.addon == addon, Keys(list))
        for _, e in ipairs(list) do
            local short = e.msg:gsub("^.-%.lua[%]\"']*:%d+:%s*", ""):gsub("|", "||")
            -- unter "Alle" steht bei früheren Sitzungen das Datum davor
            local day = (view == "all" and Old(e)) and (e.time:sub(1, 6) .. " ") or ""
            Line(("   %s|cff8f99a6%s%dx|r %s"):format(e.also and "|cffff9933!|r " or "", day, e.count, short), nil, e.key,
                picked and picked.key == e.key, { e.key })
        end
    end
    -- im Reiter "Andere Addons" steht darunter, was stumm ist
    if showOther and next(muted) then
        local list = {}
        for key in pairs(muted) do list[#list + 1] = key end
        table.sort(list)
        Line("|cff8f99a6" .. L.MUTEDLIST .. "|r", nil, nil, false, {})
        for _, key in ipairs(list) do
            local name = key:sub(3):gsub("|.-%.lua[%]\"']*:%d+:%s*", ": "):gsub("|", ": ")
            Line("   |cff8f99a6x " .. name .. "|r", nil, nil, false, {})
            rows[n].unkey = key
        end
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    local count = 0
    for _, e in ipairs(entries) do
        if checked[e.key] then count = count + 1 end
    end
    delButton.label:SetText(L.DELSEL:format(count))
    content:SetHeight(math.max(n * 20, 1))
end

Refresh = function(focus, keep)
    local all, entries, counts = Entries(showOther), {}, {}
    for _, which in ipairs(VIEWS) do counts[which] = 0 end
    for _, e in ipairs(all) do
        for _, which in ipairs(VIEWS) do
            if InView(e, which) then counts[which] = counts[which] + 1 end
        end
        if InView(e, view) then entries[#entries + 1] = e end
    end
    for _, which in ipairs(VIEWS) do
        local tab = share.views[which]
        tab.label:SetText(("%s (%d)"):format(tab.name, counts[which]))
        tab.line:SetShown(which == view)
        tab.label:SetTextColor(unpack(which == view and COLOR.text or COLOR.muted))
    end
    local chosenEntries = {}
    for _, e in ipairs(entries) do
        if picked and (e.addon == picked.addon or e.key == picked.key) then chosenEntries[#chosenEntries + 1] = e end
    end
    if #chosenEntries == 0 then picked, chosenEntries = nil, entries end
    Fill(entries)
    UpdateUnmute()
    share.github:SetShown(not showOther)
    share.curse:SetShown(not showOther)
    pages = Report(chosenEntries)
    if #entries == 0 and #all > 0 then pages = { view == "prev" and L.EMPTYPREV or L.EMPTYNOW } end
    Show(keep and current or 1, focus)
end

-- neue Fehler bei offenem Fenster kurz gesammelt nachziehen
local waiting = false
local function LiveUpdate()
    if waiting or not frame or not frame:IsShown() or not C_Timer then return end
    waiting = true
    C_Timer.After(0.3, function()
        waiting = false
        if not frame:IsShown() then return end
        -- was gerade zu sehen ist, gilt als gelesen
        if BugCompassDB and view ~= "prev" then BugCompassDB[showOther and "unreadOther" or "unread"] = 0 end
        UpdateBadge()
        if share.panel and share.panel:IsShown() then return end -- Link-Ansicht nicht wegreißen
        Refresh(false, true)
    end)
end

local function Remove(list, keys)
    for i = #list, 1, -1 do
        local e = list[i]
        if keys[e.key] then
            told[e.addon] = nil
            table.remove(list, i)
        end
    end
end

-- nur die angehakten Fehler des sichtbaren Reiters
local function DeleteChecked()
    local keys = {}
    for _, e in ipairs(Entries(showOther)) do
        if checked[e.key] then keys[e.key] = true end
    end
    Remove(external, keys)
    if not showOther then Remove(errors, keys) end
end

local function Clear(other)
    local list = other and external or errors
    for _, e in ipairs(list) do
        told[e.addon] = nil
    end
    wipe(list)
    if not other then
        for i = #external, 1, -1 do
            if external[i].ours then
                table.remove(external, i)
            end
        end
    end
    if BugCompassDB then BugCompassDB[other and "unreadOther" or "unread"] = 0 end
    UpdateBadge()
end

local function Choose(name)
    chosen = name or nil
    picker.label:SetText((name or L.GENERAL) .. "  |cff8f99a6v|r")
    menu:Hide()
end

-- eigenes Dropdown, lange Listen scrollen mit dem Mausrad
local MENU_ROWS = 16
local function BuildMenu()
    menu = CreateFrame("Frame", nil, frame)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetPoint("BOTTOMLEFT", picker, "TOPLEFT", 0, 2)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    Flat(menu, COLOR.surface)
    menu.items, menu.list, menu.offset = {}, {}, 0

    function menu:Draw()
        local shown = math.min(#self.list, MENU_ROWS)
        self:SetSize(220, shown * 20 + 8)
        for i = 1, MENU_ROWS do
            local item = self.items[i]
            if not item then
                item = CreateFrame("Button", nil, self)
                item:SetSize(212, 20)
                item:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
                local glow = Paint(item, "HIGHLIGHT", { 1, 1, 1, 0.08 }) -- durchscheinend, sonst verdeckt er den Namen
                glow:SetAllPoints()
                item.label = Label(item, COLOR.text)
                item.label:SetPoint("LEFT", 6, 0)
                item:SetScript("OnClick", function(btn) Choose(btn.value) end)
                self.items[i] = item
            end
            local value = self.list[self.offset + i]
            if i <= shown then
                item.value = value
                item.label:SetText(value or L.NONE)
                item:Show()
            else
                item:Hide()
            end
        end
    end

    menu:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, math.min(math.max(0, #self.list - MENU_ROWS), self.offset - delta * 3))
        self:Draw()
    end)
    menu:Hide()
end

local function ToggleMenu()
    if menu:IsShown() then menu:Hide() return end
    menu.list, menu.offset = Choices(showOther), 0
    menu:Draw()
    menu:Show()
end

local function TabLook(tab, active)
    tab.line:SetShown(active)
    tab.label:SetTextColor(unpack(active and COLOR.text or COLOR.muted))
end

local function Tab(other)
    showOther = other
    if BugCompassDB then BugCompassDB[other and "unreadOther" or "unread"] = 0 end
    UpdateBadge()
    TabLook(tabOwn, not other)
    TabLook(tabOther, other)
    hintText:SetText(other and (L.HINT .. "  -  " .. L.MUTE) or L.HINT)
    Choose(false)
    picked = nil
    wipe(checked)
    Refresh()
end

local function Build()
    frame = CreateFrame("Frame", "BugCompassFrame", UIParent)
    frame:SetSize(760, 480)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnMouseDown", function()
        if box then box:ClearFocus() end
        if input then input:ClearFocus() end
    end)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    Flat(frame, COLOR.bg)
    tinsert(UISpecialFrames, "BugCompassFrame")
    Changed = LiveUpdate

    local title = Label(frame, COLOR.text, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Bug|cff4fc3f7Compass|r  |cff8f99a6" .. (Meta(ADDON, "Version") or "") .. "|r")
    local close = Button(frame, "x", 24, function() frame:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)

    local function TabButton(text, x, other)
        local b = CreateFrame("Button", nil, frame)
        b:SetSize(130, 26)
        b:SetPoint("TOPLEFT", x, -34)
        b.label = Label(b, COLOR.muted, "GameFontHighlight")
        b.label:SetPoint("CENTER")
        b.label:SetText(text)
        b.line = Paint(b, "ARTWORK", COLOR.accent)
        b.line:SetPoint("BOTTOMLEFT")
        b.line:SetPoint("BOTTOMRIGHT")
        b.line:SetHeight(2)
        b:SetScript("OnClick", function() Tab(other) end)
        return b
    end
    tabOwn = TabButton("CompassFamily", 10, false)
    tabOther = TabButton(L.OTHERS, 144, true)
    share.views = {}
    -- feste Breiten, auch für vierstellige Zahlen; rechts daneben sitzt "Stumm aufheben" (ab 570)
    local spot = { { 288, 94 }, { 384, 108 }, { 494, 74 } }
    for i, which in ipairs(VIEWS) do
        local b = TabButton("", spot[i][1], false)
        b:SetSize(spot[i][2], 26)
        b.name = ({ now = L.VIEWNOW, prev = L.VIEWPREV, all = L.VIEWALL })[which]
        b:SetScript("OnClick", function()
            view, picked = which, nil
            wipe(checked) -- nichts Unsichtbares mitlöschen
            Refresh()
        end)
        share.views[which] = b
    end
    unmute = Button(frame, L.UNMUTE, 180, function()
        wipe(muted)
        Say(L.UNMUTED)
        UpdateUnmute()
    end)
    unmute:SetPoint("TOPRIGHT", -10, -35)
    local function ShowLink(link, title, steps, inside)
        share.url = link
        share.title:SetText(title)
        share.steps:SetText(steps)
        share.inside:SetText(inside ~= "" and L.INSIDE or "")
        share.preview:SetText(inside)
        share.done:SetText("")
        share.panel:Show()
        share.edit:SetText(link)
        share.edit:SetCursorPosition(0)
        share.edit:SetFocus()
        share.edit:HighlightText()
    end
    -- beide Knöpfe gelten nur für CompassFamily, im Reiter "Andere Addons" sind sie weg
    share.github = Button(frame, L.ONGITHUB, 150, function()
        ShowLink(IssueLink(reportPage), L.GITHUBTITLE, L.GITHUBSTEPS, Readable(reportPage))
    end)
    share.github:SetPoint("TOPRIGHT", -136, -6)
    share.curse = Button(frame, "CurseForge", 90, function()
        ShowLink(CURSEFORGE, L.CFTITLE, L.CFSTEPS, "")
    end)
    share.curse:SetPoint("TOPRIGHT", -40, -6)

    local listPanel = CreateFrame("Frame", nil, frame)
    listPanel:SetPoint("TOPLEFT", 10, -66)
    listPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 242, 74)
    Flat(listPanel, COLOR.surface)
    local listScroll = Scroller(listPanel)
    content = CreateFrame("Frame", nil, listScroll)
    content:SetSize(212, 1)
    listScroll:SetScrollChild(content)

    local textPanel = CreateFrame("Frame", nil, frame)
    textPanel:SetPoint("TOPLEFT", 250, -66)
    textPanel:SetPoint("BOTTOMRIGHT", -10, 74)
    Flat(textPanel, COLOR.surface)
    local scroll = Scroller(textPanel)
    box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontSmall")
    box:SetWidth(478)
    box:SetScript("OnEscapePressed", function() frame:Hide() end)
    -- Enter und Strg+C geben die Tastatur wieder frei
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnKeyDown", function(self, key)
        if key == "C" and IsControlKeyDown and IsControlKeyDown() and C_Timer then
            C_Timer.After(0.2, function() self:ClearFocus() end)
        end
    end)
    -- Linksklick markiert die ganze Seite, Tippen ändert den Bericht nicht
    box:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then self:HighlightText() end
    end)
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(pages[current]); self:HighlightText() end
    end)

    local panel = CreateFrame("Frame", nil, textPanel)
    panel:SetAllPoints()
    panel:SetFrameLevel(textPanel:GetFrameLevel() + 10)
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    Flat(panel, COLOR.surface)
    share.panel = panel

    local function Text(color, anchor, gap, template)
        local fs = Label(panel, color, template)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        if anchor then
            fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
        else
            fs:SetPoint("TOPLEFT", 12, -12)
        end
        fs:SetWidth(476)
        return fs
    end
    share.title = Text(COLOR.accent, nil, 0, "GameFontNormal")
    share.title:SetTextColor(unpack(COLOR.accent))
    share.steps = Text(COLOR.text, share.title, 10)
    share.steps:SetSpacing(4)

    local field = CreateFrame("Frame", nil, panel)
    field:SetPoint("TOPLEFT", share.steps, "BOTTOMLEFT", 0, -10)
    field:SetSize(476, 26)
    Flat(field, COLOR.raised)
    local edit = CreateFrame("EditBox", nil, field)
    edit:SetPoint("TOPLEFT", 8, -3)
    edit:SetPoint("BOTTOMRIGHT", -8, 3)
    edit:SetAutoFocus(false)
    edit:SetFontObject("ChatFontSmall")
    share.edit = edit
    edit:SetScript("OnEscapePressed", function() panel:Hide() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnMouseUp", function(self) self:SetFocus() self:HighlightText() end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(share.url)
            self:HighlightText()
        end
    end)
    edit:SetScript("OnKeyDown", function(self, key)
        if key == "C" and IsControlKeyDown and IsControlKeyDown() and C_Timer then
            C_Timer.After(0.2, function()
                share.done:SetText(L.COPIED)
                self:ClearFocus()
            end)
        end
    end)

    share.done = Text(COLOR.accent, field, 6)
    share.done:SetHeight(14)
    share.inside = Text(COLOR.muted, share.done, 8)
    share.preview = Text(COLOR.muted, share.inside, 6)
    share.preview:SetPoint("BOTTOM", panel, "BOTTOM", 0, 40)

    Button(panel, L.BACK, 100, function() panel:Hide() end):SetPoint("BOTTOMRIGHT", -10, 10)
    panel:Hide()
    scroll:SetScrollChild(box)

    -- Zeile zum Melden
    picker = Button(frame, "", 220, ToggleMenu)
    picker:SetPoint("BOTTOMLEFT", 10, 40)
    BuildMenu()

    input = CreateFrame("EditBox", nil, frame)
    input:SetPoint("BOTTOMLEFT", 250, 40)
    input:SetPoint("BOTTOMRIGHT", -118, 40)
    input:SetHeight(24)
    Flat(input, COLOR.surface)
    input:SetFontObject("ChatFontSmall")
    input:SetTextInsets(8, 8, 0, 0)
    input:SetAutoFocus(false)
    input:SetMaxLetters(1000) -- Links sind lang, gekürzt wird erst im Bericht
    local ask = Label(input, COLOR.muted)
    ask:SetPoint("LEFT", 8, 0)
    ask:SetText(L.ASK)
    input:SetScript("OnTextChanged", function(self) ask:SetShown(self:GetText() == "") end)
    local function Send()
        if Submit(chosen, input:GetText(), showOther) then
            view = "now"
            input:SetText("")
            Tab(showOther)
        end
    end
    input:SetScript("OnEnterPressed", function(self) Send() self:ClearFocus() end)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local send = Button(frame, L.SEND, 100, Send)
    send:SetPoint("BOTTOMRIGHT", -10, 40)

    -- Fußzeile
    delButton = Button(frame, "", 150, function() DeleteChecked(); Tab(showOther) end)
    delButton:SetPoint("BOTTOMLEFT", 10, 8)
    local clear = Button(frame, L.CLEAR, 110, function() Clear(showOther); Tab(showOther) end)
    clear:SetPoint("BOTTOMLEFT", 166, 8)
    hintText = Label(frame, COLOR.muted)
    hintText:SetPoint("BOTTOMLEFT", 286, 15)
    hintText:SetPoint("BOTTOMRIGHT", -180, 15)
    hintText:SetJustifyH("LEFT")
    hintText:SetWordWrap(false)
    nextButton = Button(frame, ">", 28, function() Show(current + 1, true) end)
    nextButton:SetPoint("BOTTOMRIGHT", -10, 8)
    pageText = Label(frame, COLOR.text)
    pageText:SetPoint("BOTTOMRIGHT", -46, 15)
    prevButton = Button(frame, "<", 28, function() Show(current - 1, true) end)
    prevButton:SetPoint("BOTTOMRIGHT", -124, 8)
    frame:SetScript("OnHide", function() menu:Hide() end)
    frame:Hide()
end

function BugCompass_Toggle()
    if not frame then Build() end
    if frame:IsShown() then frame:Hide() return end
    view = "now"
    frame:Show()
    -- direkt den Reiter mit neuen Fehlern zeigen
    local db = BugCompassDB or {}
    Tab((db.unread or 0) == 0 and (db.unreadOther or 0) > 0)
end

local mini
local function PlaceMini()
    local angle = math.rad(BugCompassDB.angle or 200)
    local radius = (Minimap:GetWidth() or 140) / 2 + 6
    mini:ClearAllPoints()
    local x, y = math.cos(angle) * radius, math.sin(angle) * radius
    -- eckige Minimaps melden ihre Form über GetMinimapShape
    if GetMinimapShape and GetMinimapShape() ~= "ROUND" then
        local edge = radius - 6
        x = math.max(-edge, math.min(x * 1.414, edge))
        y = math.max(-edge, math.min(y * 1.414, edge))
    end
    mini:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function BuildMini()
    if mini or not Minimap or not BugCompassDB then return end
    mini = CreateFrame("Button", "BugCompassMinimapButton", Minimap)
    mini:SetSize(31, 31)
    mini:SetFrameStrata("MEDIUM")
    mini:SetFrameLevel(8)
    local back = mini:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetSize(24, 24)
    back:SetPoint("CENTER")
    local icon = mini:CreateTexture(nil, "ARTWORK")
    local MEDIA = "Interface\\AddOns\\!BugCompass\\Media\\"
    icon:SetTexture(MEDIA .. "icon")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    local border = mini:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    local count = mini:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    count:SetPoint("TOPRIGHT", 2, 2)
    count:SetTextColor(1, 0.2, 0.2)
    local otherCount = mini:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    otherCount:SetPoint("BOTTOMRIGHT", 2, -2)
    otherCount:SetTextColor(1, 0.82, 0)
    mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    UpdateBadge = function()
        local n, m = BugCompassDB.unread or 0, BugCompassDB.unreadOther or 0
        -- rot = CompassFamily, gelb = andere Addons
        icon:SetTexture(MEDIA .. (n > 0 and "mini_red" or m > 0 and "mini_gold" or "icon"))
        count:SetText(n > 0 and tostring(n) or "")
        otherCount:SetText(m > 0 and tostring(m) or "")
    end
    mini:RegisterForDrag("LeftButton")
    mini:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = Minimap:GetCenter()
            BugCompassDB.angle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
            PlaceMini()
        end)
    end)
    mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mini:SetScript("OnClick", BugCompass_Toggle)
    mini:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("BugCompass")
        GameTooltip:AddLine("CompassFamily - " .. L.NEW:format(BugCompassDB.unread or 0), 1, 0.3, 0.3)
        GameTooltip:AddLine(L.OTHERS .. " - " .. L.NEW:format(BugCompassDB.unreadOther or 0), 1, 0.82, 0)
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceMini()
    mini:SetShown(not BugCompassDB.hideMinimap)
    UpdateBadge()
end

SLASH_BUGCOMPASS1 = "/bugc"
SLASH_BUGCOMPASS2 = "/bugcompass"
SlashCmdList.BUGCOMPASS = function(msg)
    local word, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    msg = word:lower()
    if msg == "melden" or msg == "report" then
        -- erstes Wort darf ein Addon-Name sein
        local first, more = rest:match("^(%S*)%s*(.*)$")
        local addon
        for _, n in ipairs(NAMES) do
            if n:lower() == first:lower() then addon, rest = n, more end
        end
        if not Submit(addon, rest) then print("|cff4fc3f7BugCompass:|r " .. L.HELP) end
    elseif msg == "minimap" and BugCompassDB then
        BugCompassDB.hideMinimap = not BugCompassDB.hideMinimap
        if mini then mini:SetShown(not BugCompassDB.hideMinimap) end
    elseif msg == "" then
        BugCompass_Toggle()
    elseif msg == "clear" then
        Clear(false)
        Clear(true)
        print("|cff4fc3f7BugCompass:|r " .. L.EMPTY)
    else
        print("|cff4fc3f7BugCompass:|r " .. L.HELP)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, name, func)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        BugCompassDB = type(BugCompassDB) == "table" and BugCompassDB or {}
        session = (tonumber(BugCompassDB.session) or 0) + 1
        BugCompassDB.session = session
        -- was schon vor dem Laden gesammelt wurde, gehört zu dieser Sitzung
        local function Merge(saved, early, keep)
            for _, e in ipairs(early) do
                if not keep or keep(e) then
                    e.session = session
                    for i = #saved, 1, -1 do
                        if saved[i].key == e.key then
                            e.total = (saved[i].total or saved[i].count) + e.count
                            table.remove(saved, i)
                        end
                    end
                    saved[#saved + 1] = e
                end
            end
            while #saved > MAX_ERRORS do table.remove(saved, 1) end
            return saved
        end
        local early, earlyOther = errors, external
        muted = type(BugCompassDB.muted) == "table" and BugCompassDB.muted or {}
        BugCompassDB.muted = muted
        errors = Merge(type(BugCompassDB.errors) == "table" and BugCompassDB.errors or {}, early)
        BugCompassDB.errors = errors
        external = Merge(type(BugCompassDB.external) == "table" and BugCompassDB.external or {}, earlyOther, function(e)
            return (e.ours or not muted["a:" .. e.addon]) and not muted["e:" .. e.key]
        end)
        BugCompassDB.external = external
        Expire(errors)
        Expire(external)
        -- früher unter "Andere Addons" abgelegt, obwohl das Spiel eines von euren nennt
        for i = #external, 1, -1 do
            local e = external[i]
            local by = Tainted(e.msg)
            if by and OURS[by] then
                table.remove(external, i)
                e.addon, e.version, e.ours = by, Meta(by, "Version") or "?", nil
                e.id, e.key = ID(by, e.msg), by .. "|" .. e.msg
                errors[#errors + 1] = e
            end
        end
        while #errors > MAX_ERRORS do table.remove(errors, 1) end
        ConnectGrabber()
    elseif event == "PLAYER_LOGIN" then
        BuildMini()
        ConnectGrabber()
    elseif type(name) == "string" and not Secret(name) then
        Guard(function()
            local what = event .. ": " .. (Secret(func) and "<protected value>" or tostring(func))
            Add(what, debugstack and debugstack(2) or "", nil, name)
        end)
    end
end)

-- Klick auf den Link im Chat öffnet den Bericht
if hooksecurefunc and SetItemRef then
    hooksecurefunc("SetItemRef", function(link)
        if link == "addon:BugCompass:open" and not (frame and frame:IsShown()) then BugCompass_Toggle() end
    end)
end

local CRUMBS = {
    PLAYER_ENTERING_WORLD = "loading screen", ZONE_CHANGED_NEW_AREA = "zone changed",
    PLAYER_REGEN_DISABLED = "combat start", PLAYER_REGEN_ENABLED = "combat end",
    ENCOUNTER_START = "boss start", ENCOUNTER_END = "boss end", CHALLENGE_MODE_START = "keystone start",
    BANKFRAME_OPENED = "bank opened", BANKFRAME_CLOSED = "bank closed",
    GUILDBANKFRAME_OPENED = "guild bank opened", MERCHANT_SHOW = "vendor opened", MERCHANT_CLOSED = "vendor closed",
    MAIL_SHOW = "mail opened", AUCTION_HOUSE_SHOW = "auction house opened",
    GROUP_JOINED = "joined group", GROUP_LEFT = "left group", PLAYER_SPECIALIZATION_CHANGED = "spec changed",
    PLAYER_EQUIPMENT_CHANGED = "equipment changed", PLAYER_DEAD = "died",
}
local trail = CreateFrame("Frame")
for event in pairs(CRUMBS) do
    pcall(trail.RegisterEvent, trail, event) -- nicht jedes Ereignis gibt es in jeder Spielversion
end
trail:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_SPECIALIZATION_CHANGED" and unit ~= "player" then return end
    Crumb(CRUMBS[event])
end)
