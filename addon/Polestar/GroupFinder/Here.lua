-- Polestar Group Finder: Players here (an addition of this local build, not
-- in the official Polestar).
--
-- A way round the finder's own channel (when it cannot be joined, or nobody
-- on it is on your quest): the small search icon in the panel's title bar
-- looks for the players in your zone, from the game's own tools, and lists
-- them in a window of its own.
--   * the game's Group Finder: the players listed for your zone (its Quests
--     and zones activity, when the game has one), the ones looking right now;
--   * /who: the players of your faction in your zone, any level (the list
--     puts those nearest yours first), not in your group. The game blocks /who sent by an addon,
--     even from a click (tried in game: ADDON_ACTION_BLOCKED), so the click
--     opens the game's own Who list with the search typed in; your Enter
--     there sends it, and the answer fills this list too. Each player in the list has Ask (whispers the "here" message,
-- Messages.lua: your quest, the zone, "reply yes and I'll invite you") and
-- Invite (the finder's own Invite). When a player you asked answers yes
-- within ASK_TTL, the finder invites them (groupFinder.hereAutoInvite, on by
-- default); no and the row says so. Nothing is ever said without your click.
-- "Open the game's Group Finder" shows the game's own window too.

local ns = select(2, ...).GroupFinder.Private
local P, L = ns.P, ns.L

local Here = {}
ns.Here = Here

ns.P.RegisterDefaults("groupFinder", {
	hereOn = true,
	hereMsg = "Hi! I'm doing {quests} here in {zone}. Want to group up? Reply yes and I'll invite you.",
	hereAutoInvite = true,
})

local GAP = 15        -- seconds between two searches (the server throttles /who)
local LIST_WAIT = 6   -- and for the Group Finder's
local ASK_TTL = 300   -- an answer counts this long after Ask

Here.GAP, Here.ASK_TTL = GAP, ASK_TTL

local list = {}       -- the players found: { name, level, class, listed, size, state }
local byKey = {}
local asked = {}      -- name key -> { at, quests }
local last = -math.huge
local who, listing    -- the searches waiting for an answer: { at, ... }
Here.zone = nil       -- the zone of the last search: name, map

local function readable(v, kind)
	v = ns.Readable(v)
	if kind and type(v) ~= kind then return nil end
	return v
end

local function lower(s) return (tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")) end

---------------------------------------------------------------------------
-- Where and who
---------------------------------------------------------------------------

-- The zone you stand in: its name (the client's language, as /who and the
-- Group Finder write it) and its map; past caves and towns (Compat.GetMapZone).
function Here.Zone()
	local map = C_Map and C_Map.GetBestMapForUnit and readable(C_Map.GetBestMapForUnit("player"), "number")
	if map and P.Compat and P.Compat.GetMapZone then map = P.Compat.GetMapZone(map) or map end
	local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	local name = info and readable(info.name, "string")
	if not name or name == "" then name = GetRealZoneText and readable(GetRealZoneText(), "string") or nil end
	if name == "" then name = nil end
	return name, map
end
-- {zone} in a message (Messages.Fill).
ns.ZoneText = function() return (Here.Zone()) or "" end

-- This game adds surnames: /who and the Group Finder give "Ana Stonebrew",
-- the unit API "Ana" (found in game, 2026-12-17). The first name is the
-- character's own: compared on it.
local function firstKey(name)
	return (ns.NameKey(name):match("^(%S+)")) or ""
end
Here.FirstKey = firstKey

local function isMe(name)
	local me = UnitName and readable(UnitName("player"), "string")
	return me ~= nil and firstKey(me) == firstKey(name)
end

local function inMyGroup(name)
	for _, n in ipairs({ ns.ShortName(name), (ns.ShortName(name):match("^(%S+)")) }) do
		if UnitInParty and readable(UnitInParty(n)) then return true end
		if UnitInRaid and readable(UnitInRaid(n)) then return true end
	end
	return false
end

local function add(e)
	if type(e.name) ~= "string" or e.name == "" then return end
	local k = ns.NameKey(e.name)
	if isMe(e.name) or inMyGroup(e.name) then return end
	local old = byKey[k]
	if old then
		-- Listed in the Group Finder wins: they are looking right now.
		old.listed = old.listed or e.listed
		old.size = math.max(old.size or 0, e.size or 0)
		old.level = old.level or e.level
		old.class = old.class or e.class
		return
	end
	e.key = k
	local a = asked[k]
	if a and ns.Now() - a.at < ASK_TTL then e.state = a.state or "asked" end
	byKey[k] = e
	list[#list + 1] = e
end

-- The level a player needs to take the quest you group for (Polestar's
-- quest data: its minimum level), else nil.
function Here.NeedLevel()
	local ids = ns.Announce and ns.Announce.Quests and ns.Announce.Quests() or {}
	local Q = P and P.QuestDB
	if not (ids[1] and Q and Q.GetQuest) then return nil end
	local ok, q = pcall(Q.GetQuest, ids[1])
	return ok and type(q) == "table" and readable(q.minLevel, "number") or nil
end

-- Listed first, then the players who can take the quest (its level or above:
-- a higher one often helps too), then the lower; nearest your level first,
-- then by name. Without a quest level, your own (less 1) splits them.
local function sort()
	local me = UnitLevel and readable(UnitLevel("player"), "number") or 0
	local need = Here.NeedLevel() or (me - 1)
	for _, e in ipairs(list) do e.low = e.level and e.level < need and need or nil end
	table.sort(list, function(a, b)
		if (a.listed and true or false) ~= (b.listed and true or false) then return a.listed and true or false end
		if (a.low and true or false) ~= (b.low and true or false) then return not a.low end
		local da, db = math.abs((a.level or me) - me), math.abs((b.level or me) - me)
		if da ~= db then return da < db end
		return a.key < b.key
	end)
end

function Here.List() return list end
function Here.Searching()
	local now = ns.Now()
	return (listing and now - listing.at < LIST_WAIT) or (who and who.secure and now - who.at < 8) or false
end
-- The /who search typed in the game's Who list, waiting for your search there.
function Here.WaitingWho()
	return who and not who.secure and who.query or nil
end
function Here.Cooldown() return math.max(0, GAP - (ns.Now() - last)) end

---------------------------------------------------------------------------
-- The game's Group Finder: the players listed for this zone
---------------------------------------------------------------------------

local activityCache = {}

-- The Group Finder's category and activity for zone `name`, or nil (not
-- every client offers a Quests and zones activity per zone).
function Here.Activity(name)
	if not (name and C_LFGList and C_LFGList.GetAvailableCategories and C_LFGList.GetAvailableActivities and C_LFGList.GetActivityInfoTable) then return nil end
	local want = lower(name)
	local hit = activityCache[want]
	if hit ~= nil then return hit and hit[1], hit and hit[2] end
	local found = false
	local ok, cats = pcall(C_LFGList.GetAvailableCategories)
	for _, cat in ipairs(ok and type(cats) == "table" and cats or {}) do
		local okA, acts = pcall(C_LFGList.GetAvailableActivities, cat)
		for _, act in ipairs(okA and type(acts) == "table" and acts or {}) do
			local okI, info = pcall(C_LFGList.GetActivityInfoTable, act)
			if okI and type(info) == "table" and (lower(info.fullName) == want or lower(info.shortName) == want) then
				found = { cat, act }
				break
			end
		end
		if found then break end
	end
	activityCache[want] = found
	if found then return found[1], found[2] end
	return nil
end

local function searchListings(zoneName)
	local cat, act = Here.Activity(zoneName)
	if not (cat and C_LFGList.Search) then return false, "no activity" end
	local ok, res = pcall(C_LFGList.Search, cat, 0, 0, nil, false, nil, { act })
	if not ok or res == false then return false, tostring(res) end
	listing = { at = ns.Now(), activity = act }
	return true
end

local function hasActivity(info, act)
	if readable(info.activityID) == act then return true end
	for _, id in ipairs(type(info.activityIDs) == "table" and info.activityIDs or {}) do
		if readable(id) == act then return true end
	end
	return false
end

-- The leader's level and class, as the client gives them.
local function leaderInfo(id)
	if C_LFGList.GetSearchResultPlayerInfo then
		local ok, p = pcall(C_LFGList.GetSearchResultPlayerInfo, id, 1)
		if ok and type(p) == "table" then return readable(p.level, "number"), readable(p.classFilename or p.className, "string") end
	end
	if C_LFGList.GetSearchResultLeaderInfo then
		local ok, p = pcall(C_LFGList.GetSearchResultLeaderInfo, id)
		if ok and type(p) == "table" then return readable(p.level, "number"), readable(p.classFilename, "string") end
	end
	return nil
end

function Here.ReadListings()
	if not listing then return end
	local act = listing.activity
	listing = nil
	local read = C_LFGList.GetSearchResults or C_LFGList.GetFilteredSearchResults
	if not read then return end
	local ok, _, ids = pcall(read)
	for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
		local okI, info = pcall(C_LFGList.GetSearchResultInfo, id)
		if okI and type(info) == "table" and not readable(info.isDelisted) and hasActivity(info, act) then
			local name = readable(info.leaderName, "string")
			if name then
				local level, class = leaderInfo(id)
				-- A group (more than its leader) can only be asked to invite you (Widgets.CanOnlyAsk).
				local members = readable(info.numMembers, "number") or 1
				add({ name = name, level = level, class = class, listed = true, size = members > 1 and members or 0 })
			end
		end
	end
	sort()
	ns.Fire("HERE")
end

ns.RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED", function() Here.ReadListings() end)
ns.RegisterEvent("LFG_LIST_SEARCH_FAILED", function() listing = nil ns.Fire("HERE") end)

---------------------------------------------------------------------------
-- /who: the players in this zone at your level
---------------------------------------------------------------------------

function Here.WhoQuery(zoneName)
	return string.format('z-"%s"', zoneName)
end

-- The game's own who lists stay quiet while the answer to a /who the
-- secure button sent comes (else they open, or print it in chat), then hear
-- again; the route to them back as it was. As LFG - How It Should Be does.
local MUTE = { "FriendsFrame", "WhoFrame", "LFGWhoListFrame" }
local WHO_QUIET = 8 -- seconds at most

local function unmute(op)
	for _, f in ipairs(op.muted or {}) do pcall(f.RegisterEvent, f, "WHO_LIST_UPDATE") end
	op.muted = {}
	local F = C_FriendList
	if op.route ~= nil and F and F.SetWhoToUi then pcall(F.SetWhoToUi, op.route) end
	op.route = nil
end

local function mute(op)
	op.muted = {}
	for _, n in ipairs(MUTE) do
		local f = _G[n]
		if f and f.IsEventRegistered and f:IsEventRegistered("WHO_LIST_UPDATE") then
			pcall(f.UnregisterEvent, f, "WHO_LIST_UPDATE")
			op.muted[#op.muted + 1] = f
		end
	end
	local F = C_FriendList
	if F and F.SetWhoToUi then
		local okR, route = true, nil
		if F.GetWhoToUi then okR, route = pcall(F.GetWhoToUi) end
		op.route = (okR and type(route) == "boolean") and route or false
		pcall(F.SetWhoToUi, true)
	end
	ns.After(WHO_QUIET, function() if op.muted and #op.muted > 0 or op.route ~= nil then unmute(op) end end)
end

-- The /who half. From the magnifier or Search again (`secure`): their
-- secure macro sends the /who (the game blocks one an addon sends, even on a
-- click), so the answer is only waited for, the game's who lists kept quiet.
-- Else: the search typed in the game's Who list (HereUI.OpenWho), your
-- search there sends it.
local function prepareWho(zoneName, secure)
	local query = Here.WhoQuery(zoneName)
	local op = { at = ns.Now(), zone = zoneName, query = query, secure = secure }
	if secure then
		mute(op)
		ns.After(WHO_QUIET, function() if who == op then who = nil ns.Fire("HERE") end end)
	elseif not (ns.HereUI and ns.HereUI.OpenWho and ns.HereUI.OpenWho(query)) then
		return false, "no Who list"
	end
	who = op
	return true
end

-- The zone a Who search asks for ('z-"Searing Gorge"', 'z-"Searing Gorge" 45-55'), else nil.
local function whoZone(text)
	return text and (text:match('^%s*[zZ]%-"([^"]+)"') or text:match("^%s*[zZ]%-(%S+)")) or nil
end
Here.WhoZone = whoZone

-- Any Who search for the zone you are in fills the list, whenever it comes:
-- the one the magnifier typed, or one you type yourself in the Who list (no
-- time limit: asked in play, 2026-12-17). Another search there ("george") is not
-- read. It replaces the players the last one found; the Group Finder's stay.
function Here.ReadWho()
	local op = who
	local typed = ns.HereUI and ns.HereUI.WhoText and ns.HereUI.WhoText()
	-- The secure button's /who: ours whatever the Who list's box says.
	local asked = (op and op.secure and op.zone) or whoZone(typed) or (not typed and op and op.zone) or nil
	local here = Here.Zone()
	if not (asked and here and lower(asked) == lower(here)) then return end
	who = nil
	-- Our handler ran first; the game's lists hear again after it.
	if op and op.secure then ns.After(0, function() unmute(op) end) end
	if not Here.zone or lower(Here.zone.name) ~= lower(here) then
		wipe(list) wipe(byKey)
		Here.zone = { name = here }
	end
	for i = #list, 1, -1 do
		local e = list[i]
		if not e.listed then byKey[e.key] = nil table.remove(list, i) end
	end
	local ok, count = pcall(C_FriendList.GetNumWhoResults)
	count = ok and readable(count, "number") or 0
	for i = 1, count do
		local okI, info = pcall(C_FriendList.GetWhoInfo, i)
		if okI and type(info) == "table" then
			local name = readable(info.fullName, "string")
			local level = readable(info.level, "number")
			-- The server already kept the zone's players: their area is the
			-- subzone they stand in (Firewatch Ridge), so not checked here.
			if name then
				add({ name = name, level = level, class = readable(info.filename, "string"), area = readable(info.area, "string") })
			end
		end
	end
	sort()
	ns.Fire("HERE")
end

ns.RegisterEvent("WHO_LIST_UPDATE", function() Here.ReadWho() end)

---------------------------------------------------------------------------
-- The search, from the icon's click (or Search again)
---------------------------------------------------------------------------

-- -> true when at least one of the two searches went out. `secure`: the
-- click came through the secure button, whose macro sends the /who.
function Here.Search(secure)
	if not ns.Get("enabled") then ns.Print(L["The group finder is off. Turn it on in its panel or in Polestar's settings."]) return false end
	if ns.InCombat() then ns.Print(L["Not in combat."]) return false end
	if IsInInstance and readable(IsInInstance()) then ns.Print(L["Searching is off inside an instance."]) return false end
	if Here.Cooldown() > 0 then ns.Print(string.format(L["Wait %d s before searching again."], math.ceil(Here.Cooldown()))) return false end
	local zoneName, map = Here.Zone()
	if not zoneName then ns.Print(L["The game does not say which zone you are in."]) return false end
	wipe(list)
	wipe(byKey)
	Here.zone = { name = zoneName, map = map }
	local okL, whyL = searchListings(zoneName)
	local okW, whyW = prepareWho(zoneName, secure)
	ns.Debug("Players here: %s, Group Finder %s, /who %s", zoneName, okL and "asked" or tostring(whyL), okW and (secure and "sent by the button" or "typed in the Who list") or tostring(whyW))
	if not (okL or okW) then
		ns.Print(L["The game refused both searches: try again in a moment."])
		return false
	end
	last = ns.Now()
	Here.searchedAt = last
	ns.Fire("HERE")
	return true
end

---------------------------------------------------------------------------
-- Ask, Invite, and the answer
---------------------------------------------------------------------------

-- The quests a whisper names: the search's, else the step's (and the picked
-- suggestion's).
function Here.Quests()
	return ns.Announce.Quests()
end

function Here.AskText(ids)
	if not ns.Messages.On("here") then return nil end
	return ns.Messages.Expand("here", ids or Here.Quests())
end

-- Can Ask whisper this player? nil when it can, else why not: once per
-- player (until ASK_TTL has passed with no answer), and not to a group's
-- leader, who cannot take the invite the message offers (Invite asks to join).
function Here.AskBlocked(e)
	if e.state == "invited" then return L["Already invited."] end
	if e.state == "requested" then return L["Already asked to join their group."] end
	if e.state == "declined" then return L["They said no."] end
	local a = asked[e.key or ns.NameKey(e.name)]
	if a and a.state == "asked" and ns.Now() - a.at < ASK_TTL then return L["Already asked: waiting for their answer."] end
	if ns.Widgets.CanOnlyAsk(e) then return L["They are in a group: use + to ask to join it."] end
	return nil
end

-- Ask's click: whispers the message once.
function Here.Ask(e)
	if not e then return false end
	local ids = Here.Quests()
	if #ids == 0 then ns.Print(L["No quest to group for on your current step."]) return false end
	if not ns.Messages.On("here") then ns.Print(L["The Players here message is turned off or empty: see Messages."]) return false end
	local why = Here.AskBlocked(e)
	if why then ns.Print(why) return false end
	if not ns.Messages.Whisper("here", e.name, ids) then return false end
	asked[e.key or ns.NameKey(e.name)] = { at = ns.Now(), quests = ids, name = e.name, state = "asked" }
	e.state = "asked"
	ns.Fire("HERE")
	return true
end

-- Invite's click: the finder's own (Widgets.Invite: the invite message too).
function Here.Invite(e)
	if not e then return end
	if e.state == "invited" or e.state == "requested" then return end
	e.quests = Here.Quests()
	if ns.Widgets.InviteBlocked(e) then ns.Widgets.Invite(e) return end
	ns.Widgets.Invite(e)
	-- A group: they were asked to invite you (no answer to wait for here).
	e.state = ns.Widgets.CanOnlyAsk(e) and "requested" or "invited"
	local a = asked[e.key]
	if a then a.state = e.state end
	ns.Fire("HERE")
end

-- Their answer, in a few languages: yes / no / neither. A yes word first
-- counts only with no "no" anywhere after it ("sure, but later" is neither).
local YES = { "yes", "y", "ye", "yea", "yeah", "yep", "yup", "ya", "sure", "ok", "okay", "k", "kk", "inv", "invite", "pls", "please", "plz",
	"si", "sí", "sii", "claro", "dale", "va", "vale", "bueno", "oui", "ja", "sim", "да", "go", "+", "1" }
local NO = { "no", "n", "nope", "nop", "nah", "non", "nein", "não", "nao", "нет", "busy", "later", "luego", "ocupado", "ocupada",
	"not", "don't", "dont", "cant", "can't", "stop", "away" }
-- Words that ask for the invite, anywhere in the answer ("can u inv me").
local INV = { "inv", "invite", "invi", "invita", "invitame", "invítame", "inviteme" }
local YES_SET, NO_SET, INV_SET = {}, {}, {}
for _, w in ipairs(YES) do YES_SET[w] = true end
for _, w in ipairs(NO) do NO_SET[w] = true end
for _, w in ipairs(INV) do INV_SET[w] = true end
-- string.lower knows only A-Z: the capitals these words can start with.
local UPPER = { ["Í"] = "í", ["Á"] = "á", ["É"] = "é", ["Ó"] = "ó", ["Ú"] = "ú", ["Ã"] = "ã",
	["Д"] = "д", ["А"] = "а", ["Н"] = "н", ["Е"] = "е", ["Т"] = "т" }
-- Punctuation, ASCII and the two Spanish marks. Not in a [] class: ¡ and ¿
-- are two bytes each, and a class would cut the letters sharing them (á, п).
local PUNCT = { "¡", "¿" }

function Here.Answer(text)
	local t = lower(text)
	for up, low in pairs(UPPER) do t = t:gsub(up, low) end
	for _, mark in ipairs(PUNCT) do t = t:gsub(mark, " ") end
	t = t:gsub("[%.!,%?:;~%)%(]+", " ")
	local words = {}
	for w in t:gmatch("%S+") do words[#words + 1] = w end
	local first = words[1]
	if not first then return nil end
	if NO_SET[first] then return "no" end
	for i = 2, #words do
		if NO_SET[words[i]] then return nil end
	end
	if YES_SET[first] or first:match("^s[ií]+$") or first:match("^y[ea]+s*$") or first:match("^ok+a*y*$") then return "yes" end
	for _, w in ipairs(words) do
		if INV_SET[w] then return "yes" end
	end
	return nil
end

local function canInviteNow()
	if not ns.InGroup() then return true end
	return ns.Group.CanAdd()
end

ns.RegisterEvent("CHAT_MSG_WHISPER", function(_, text, sender)
	sender = readable(sender, "string")
	text = readable(text, "string")
	if not (sender and text) then return end
	local k = ns.NameKey(sender)
	local a = asked[k]
	if not a or a.state ~= "asked" or ns.Now() - a.at > ASK_TTL then return end
	local answer = Here.Answer(text)
	if not answer then return end
	local e = byKey[k]
	if answer == "no" then
		a.state = "declined"
		if e then e.state = "declined" end
		ns.Fire("HERE")
		return
	end
	if ns.Get("hereAutoInvite") == false then return end
	if not canInviteNow() then ns.Print(string.format(L["%s said yes, but you cannot invite now."], ns.ShortName(sender))) return end
	ns.InviteUnit(sender)
	if ns.Leave and a.quests then ns.Leave.NoteInvite(sender, a.quests) end
	a.state = "invited"
	if e then e.state = "invited" end
	ns.Print(string.format(L["%s said yes: invited."], ns.ShortName(sender)))
	ns.Fire("HERE")
end)

-- Tests.
function Here.Reset()
	wipe(list) wipe(byKey) wipe(asked)
	last, who, listing, Here.zone = -math.huge, nil, nil, nil
	wipe(activityCache)
end
function Here.Asked(name) return asked[ns.NameKey(name)] end
