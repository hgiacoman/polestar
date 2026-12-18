-- The other-tab card (#2783): while another open tab's live step is close
-- by, the guide window says so above the step, in a look of its own so it is
-- never read as a step of the guide on screen: a sky stripe and border on a
-- light sky wash, "Other tab · 25 yd", that tab's icon and guide title, its
-- step. A click switches to that tab (Engine.SelectTab). It shows once the
-- step is within guideWindow.otherTabRange yards (SHOW, 30, by default) and
-- stays until it is past HIDE (or half as far again as the range, when that
-- is more), so walking about the spot never blinks it. With
-- guideWindow.otherTabDetour above 0, a step further off shows too when going
-- by it on the way to where the arrow points costs at most that many seconds
-- more along the planned route (Nav.EstimateTravel: mount, paths, flights and
-- boats; guideWindow.otherTabWayRoute, on by default) or, with that off or the
-- planner not known yet, of walking in a straight line (Engine.DetourSeconds,
-- counted as a hand-in's detour), up to FAR
-- yards; it stays while that is at most twice the seconds. With
-- guideWindow.otherTabSameZone on, a step in the zone the player stands in
-- shows at any distance (Compat.GetMapZone, past caves and towns), so it is
-- done there rather than on a trip back: "before you leave" when the active
-- tab's waypoint is in another zone, "in this zone" otherwise. With
-- guideWindow.otherTabTrip above 0, while the active tab's waypoint is a long
-- trip off (TRIP_MIN seconds or more, as the route planner counts it:
-- Nav.EstimateTravel, walks, flights and boats, no Hearthstone), a step whose
-- stop on that trip costs at most that many seconds more (you to it, it to the
-- waypoint, against you to the waypoint) shows, "+40 s on your trip"; it stays
-- while that is at most twice the seconds. Those estimates are asked again
-- every TRIP_EVERY seconds at most, never on a taxi, and a planner busy this
-- frame is asked again at the next tick. Checked every EVERY
-- seconds while two tabs or more are open (Engine.OtherTabPlaces), never per
-- frame. guideWindow.otherTabNear (on by default; Settings > Guide window >
-- Parts > Other tabs) turns it off; the range, the seconds, the zone and the
-- trip are its children. The card's row says why it shows: close, on your
-- way, in this zone or a stop on your trip.
--
-- The window places it under the alerts, over the class quest card and the
-- step (UI/GuideFrameLayout.lua), unless a layout takes it (guidePlace
-- "otherTab", as Atlas stacks it above the window). A layout that dresses
-- it its own way sets F.psPlain: no wash, stripe or border of the card's.
--
--   UI.OtherTabCard.Check(), .Layout(width, y) -> height, .Frame(),
--   .Shown() -> the entry shown or nil, .Dismiss(), .SHOW, .HIDE, .FAR,
--   .Range() -> yards, .Detour() -> seconds (0: off), .SameZone() -> bool,
--   .Trip() -> seconds (0: off), .TRIP_MIN, .TRIP_EVERY

local ADDON, ns = ...
local UI, Theme, W, L = ns.UI, ns.Theme, ns.Widgets, ns.L

local O = {}
UI.OtherTabCard = O

O.SHOW, O.HIDE = 30, 300
O.FAR = 1000 -- yards: never further for a step shown by its detour
O.TRIP_MIN = 90 -- seconds: a trip at least this long looks for stops on it
O.TRIP_EVERY = 10 -- seconds between two estimates of one step on one trip
local EVERY = 1
local INSET, STRIPE, ICON = 8, 3, 14
local DIST = { round = 5 }

ns.RegisterDefaults("guideWindow", { otherTabNear = true, otherTabRange = O.SHOW, otherTabDetour = 0, otherTabWayRoute = true, otherTabSameZone = false, otherTabTrip = 0 })

local F, ticker
local near -- { e = Engine.OtherTabPlaces entry, key, yards, detour, zone, trip, close, away, extra, rough } shown, else nil
local dismissed -- the key put away by a layout's ×, until it is out of range

local paint -- (): the card's colours; defined with SKY
local function GF() return UI.GuideFrame end
-- On by its setting, and not hidden in super compact (the eye on its line in Settings > Order).
local function on()
	if ns.Get("guideWindow.otherTabNear") == false then return false end
	local G = GF()
	return not (G and G.MiniHidden and G.MiniHidden("otherTab"))
end
local function keyOf(e) return e.guideId .. ":" .. e.step end

-- The yards a step shows within (30-400), and the seconds of detour that show
-- one further off (0: off, at most 60).
function O.Range()
	local v = tonumber(ns.Get("guideWindow.otherTabRange")) or O.SHOW
	return math.max(O.SHOW, math.min(400, v))
end
function O.Detour()
	local v = tonumber(ns.Get("guideWindow.otherTabDetour")) or 0
	return math.max(0, math.min(60, v))
end
function O.SameZone() return ns.Get("guideWindow.otherTabSameZone") == true end
function O.Trip()
	local v = tonumber(ns.Get("guideWindow.otherTabTrip")) or 0
	return math.max(0, math.min(300, v))
end
-- On the way counted along the planned route (mount, paths, flights, boats), else a straight line on foot.
function O.WayRoute() return ns.Get("guideWindow.otherTabWayRoute") ~= false end

-- What a stop at another tab's step adds to the way to the active tab's
-- waypoint, as the route planner counts it, that way's own seconds, and the
-- seconds to the step: cost, direct, there (nil while not known yet). One set of estimates serves
-- both On the way and the trip; kept per step and waypoint for TRIP_EVERY
-- seconds; `tripBusy` asks the tick to look again while the planner had no
-- time this frame.
local tripCache, tripBusy = {}, false
local function estimate(from, to)
	local N = ns.Nav
	if not (N and N.EstimateTravel) then return nil end
	local ok, s, why = pcall(N.EstimateTravel, from, to, true, true)
	if not ok then return nil end
	if not s and why == "busy" then tripBusy = true end
	return s
end
local function plannedCost(k, e, wp)
	local wkey = wp.map .. ":" .. wp.x .. ":" .. wp.y
	local now = GetTime()
	local hit = tripCache[k]
	local same = hit and hit.wkey == wkey
	if same and now - hit.at < O.TRIP_EVERY then return hit.cost, hit.direct, hit.there end
	local stop, target = { map = e.map, x = e.x, y = e.y, f = e.f }, { map = wp.map, x = wp.x, y = wp.y, f = wp.f }
	local direct = estimate(nil, target)
	local there = direct and estimate(nil, stop)
	local on = there and estimate(stop, target)
	if not on then
		if same then return hit.cost, hit.direct, hit.there end
		return nil, nil, nil
	end
	local cost = math.max(0, there + on - direct)
	tripCache[k] = { wkey = wkey, at = now, cost = cost, direct = direct, there = there }
	return cost, direct, there
end

local function relayout()
	local G = GF()
	if G and G.Layout and G.frame then G.Layout() end
end

local function text(parent, role, color)
	local G = GF()
	if G and G.Text then return G.Text(parent, role, color) end
	return W.Text(parent, role, color)
end

local function build()
	local G = GF()
	local card = G and G.parts and G.parts.card
	if F or not card then return F end
	F = CreateFrame("Button", nil, card)
	F:Hide()
	F:RegisterForClicks("LeftButtonUp")
	F.Wash = F:CreateTexture(nil, "BACKGROUND", nil, 1)
	F.Wash:SetTexture(Theme.Media("white"))
	F.Wash:SetAllPoints(F)
	F.Stripe = F:CreateTexture(nil, "BORDER", nil, 2)
	F.Stripe:SetTexture(Theme.Media("white"))
	F.Stripe:SetWidth(STRIPE)
	F.Stripe:SetPoint("TOPLEFT", F, "TOPLEFT", 0, 0)
	F.Stripe:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 0, 0)
	F.Head = text(F, "caption", "textMuted")
	-- Two lines at most (this local build): with the seconds, "in this zone ·
	-- 41 s away · +62 s detour" no longer fits one line (cut in game,
	-- 2026-12-18); each piece keeps together (headText).
	F.Head:SetWordWrap(true)
	if F.Head.SetMaxLines then F.Head:SetMaxLines(2) end
	F.Icon = F:CreateTexture(nil, "ARTWORK")
	F.Icon:SetSize(ICON, ICON)
	F.Title = text(F, "label", "text")
	F.Title:SetWordWrap(true)
	F.Go = F:CreateTexture(nil, "ARTWORK")
	F.Go:SetTexture(Theme.Media("chevron-right"))
	F.Go:SetSize(12, 12)
	F.Go:SetPoint("RIGHT", F, "RIGHT", -10, 0)
	F:SetScript("OnClick", ns.Hook("click OtherTab F", function()
		local E = ns.Engine
		if near and E and E.SelectTab then E.SelectTab(near.e.index) end
	end))
	-- Hover deepens the wash through its vertex colour, never SetAlpha: in
	-- the client a texture's alpha IS its vertex colour's alpha, so
	-- SetAlpha(1.6) drew it solid sky, and the stripe, icon and chevron, the
	-- same sky, vanished into it (#1684 was the same for the text shades).
	F:SetScript("OnEnter", function(self) self.psHover = true; paint() end)
	F:SetScript("OnLeave", function(self) self.psHover = nil; paint() end)
	return F
end

-- The card's own sky blue, not the accent the guide's own parts wear (the
-- house look's link blue): the same in every look, since a look's own blue is
-- its ground ("sky" is the dark header band) or its gold (a game look's
-- link). A look may give its own as the palette's `otherTab`.
local SKY = { 0x8C / 255, 0xCB / 255, 1 }
local WASH, WASH_HOVER = 0.12, 0.2
function paint()
	local pal = Theme.Palette and Theme.Palette()
	local c = type(pal) == "table" and rawget(pal, "otherTab") or SKY
	local r, g, b = c[1], c[2], c[3]
	F.Wash:SetVertexColor(r, g, b, F.psHover and WASH_HOVER or WASH)
	F.Stripe:SetVertexColor(r, g, b, 1)
	F.Wash:SetShown(not F.psPlain)
	F.Stripe:SetShown(not F.psPlain)
	F.Icon:SetVertexColor(r, g, b, 1)
	F.Go:SetVertexColor(r, g, b, 1)
	F.Head:SetTextColor(r, g, b, 1)
	local e = Theme.Border(F, r, g, b, 0.6)
	if F.psPlain and e then for i = 1, 4 do e[i]:Hide() end end
end

-- The seconds of a card shown for being close or in this zone (this local
-- build): to get there, and what it adds to your way to the arrow; "~" when
-- counted on foot in a straight line (the route planner had no answer yet).
local function secondsText()
	local parts = {}
	local mark = near.rough and "~" or ""
	if near.away then parts[#parts + 1] = mark .. L["%d s away"]:format(math.max(1, math.floor(near.away + 0.5))) end
	if near.extra then
		local x = math.floor(near.extra + 0.5)
		parts[#parts + 1] = x < 1 and L["on your way"] or (mark .. L["+%d s detour"]:format(x))
	end
	if #parts == 0 then return "" end
	return "  \194\183  " .. table.concat(parts, "  \194\183  ")
end

local headParts
-- The head line, each piece between the dots kept whole (non-breaking spaces
-- inside it), so a second line starts at a dot, never in "41 s away".
local SEP, NBSP = "  \194\183  ", "\194\160"
local function headText()
	local raw, out, at = headParts(), {}, 1
	while true do
		local i, j = raw:find(SEP, at, true)
		local piece = raw:sub(at, i and i - 1 or -1)
		out[#out + 1] = (piece:gsub(" ", NBSP))
		if not i then break end
		at = j + 1
	end
	return table.concat(out, SEP)
end
function headParts()
	local head = L["Other tab"] .. "  \194\183  " .. ns.FormatDistance(near.yards, DIST)
	-- Shown for its detour, not its distance: what going by it costs.
	if near.detour then head = head .. "  \194\183  " .. L["+%d s on the way"]:format(math.max(1, math.floor(near.detour + 0.5)))
	-- Shown for its zone: before the active guide leads out of it, or while it stays.
	elseif near.zone then head = head .. "  \194\183  " .. (near.zone == "leave" and L["before you leave"] or L["in this zone"]) .. secondsText()
	-- Shown as a stop on a long trip: what it adds to it.
	elseif near.trip then head = head .. "  \194\183  " .. L["+%d s on your trip"]:format(math.max(1, math.floor(near.trip + 0.5)))
	else head = head .. secondsText() end
	return head
end

-- The card's row: the tab and its step, and why it shows (the head says how far).
local function titleText()
	local e = near.e
	local what = near.detour and L["%s: step %s is on your way. Click to switch to it."]
		or near.zone and L["%s: step %s is in this zone. Click to switch to it."]
		or near.trip and L["%s: step %s is a stop on your trip. Click to switch to it."]
		or L["%s: step %s is close. Click to switch to it."]
	return string.format(what, e.title or e.guideId, tostring(e.stepNumber or e.step))
end

local function fill()
	if not build() then return end
	local e = near.e
	paint()
	local G = GF()
	F.Icon:SetTexture(Theme.Media(G and G.TabIcon and G.TabIcon(e, e) or "icon-level"))
	F.Head:SetText(headText())
	F.Title:SetText(titleText())
	F:Show()
end

-- What the last look stood on: the player's place, the Engine's evaluation
-- (the other tabs' steps and their places change only with one: KindAccess's
-- count of them), the setting, Polestar hidden or not, and the card put
-- away. The tick looks again only once one of them changed, or the card does
-- not show what the look found yet (no window to put it on): a player
-- standing still finds what the last look found.
local seen = {}
local function gen()
	local E = ns.Engine
	local A = E and E.KindAccess
	return A and A.generation and A.generation()
end

-- Look again where the other tabs' steps are. Shows, keeps or hides the card,
-- laying the window out again only when what it shows changes.
function O.Check()
	local E, C = ns.Engine, ns.Compat
	local pick, yards, detour, zone, trip, close
	local away, extra, rough
	local c, px, py
	if on() and E and E.OtherTabPlaces and C and C.GetPlayerWorldPosition and not ns.Hidden() then
		c, px, py = C.GetPlayerWorldPosition()
		local inRange = {}
		local range, budget = O.Range(), O.Detour()
		local hide = math.max(O.HIDE, range * 1.5)
		-- The zone the player stands in, and whether the active tab's waypoint leads out of it.
		local here, leaving
		if O.SameZone() and C.GetUnitZone and C.GetMapZone then
			here = C.GetUnitZone("player")
			local wp = E.GetWaypoint and E.GetWaypoint()
			leaving = here and wp and wp.map and C.GetMapZone(wp.map) ~= here or false
		end
		-- The way ahead to the active tab's waypoint, for the planner (On the way along
		-- the route, the trip), never while on a taxi.
		local tripBudget, planWp = O.Trip(), nil
		local wayRoute = budget > 0 and O.WayRoute()
		tripBusy = false
		if (tripBudget > 0 or wayRoute) and not (UnitOnTaxi and C.Readable and C.Readable(UnitOnTaxi("player"))) then
			local wp = E.GetWaypoint and E.GetWaypoint()
			if wp and wp.map and wp.x and wp.y then planWp = wp end
		end
		if c then
			for _, e in ipairs(E.OtherTabPlaces()) do
				local gc, gx, gy = C.MapToWorld(e.map, e.x, e.y, e.f)
				if gc == c then
					local d = math.sqrt((gx - px) ^ 2 + (gy - py) ^ 2)
					local k = keyOf(e)
					local kept = near and near.key == k
					-- Held to HIDE only when it came up for being close; one that came up for
					-- its detour, zone or trip stays while that rule holds (its setting off: gone).
					local byDistance = d <= ((kept and near.close) and hide or range)
					local ok, cost = byDistance, nil
					-- Further off: on the way, when stopping there costs few seconds: along the
					-- planned route, or a straight line on foot (the setting off, or the planner
					-- not known yet).
					if not ok and budget > 0 and d <= O.FAR then
						if wayRoute and planWp then cost = plannedCost(k, e, planWp) end
						if cost == nil and E.DetourSeconds then cost = E.DetourSeconds(c, px, py, gx, gy) end
						ok = cost ~= nil and cost <= (kept and budget * 2 or budget)
						if not ok then cost = nil end
					end
					-- In the zone the player stands in: do it here, not on a trip back.
					local inZone
					if not ok and here and C.GetMapZone(e.map) == here then
						ok, inZone = true, leaving and "leave" or "here"
					end
					-- A stop on a long trip the active tab leads on.
					local onTrip
					if not ok and tripBudget > 0 and planWp then
						local added, direct = plannedCost(k, e, planWp)
						ok = added ~= nil and direct >= O.TRIP_MIN and added <= (kept and tripBudget * 2 or tripBudget)
						onTrip = ok and added or nil
					end
					if d <= hide or ok then inRange[k] = true end
					if ok and k ~= dismissed and (not yards or d < yards) then pick, yards, detour, zone, trip, close = e, d, cost, inZone, onTrip, byDistance end
				end
			end
		end
		if dismissed and not inRange[dismissed] then dismissed = nil end
		-- A card shown for being close or in this zone says its seconds too: to
		-- get there and what it adds to the way to the arrow (the planner's, else
		-- a straight line on foot), never on a taxi.
		if pick and not detour and not trip then
			local onTaxi = UnitOnTaxi and C.Readable and C.Readable(UnitOnTaxi("player"))
			local wp = planWp or (not onTaxi and E.GetWaypoint and E.GetWaypoint()) or nil
			if wp and not (wp.map and wp.x and wp.y) then wp = nil end
			if wp then
				local _direct
				extra, _direct, away = plannedCost(keyOf(pick), pick, wp)
			end
			if away == nil or extra == nil then
				rough = true
				local gc, gx, gy = C.MapToWorld(pick.map, pick.x, pick.y, pick.f)
				if away == nil and E.WalkSeconds then away = E.WalkSeconds(yards) end
				if extra == nil and gc == c and E.DetourSeconds then extra = E.DetourSeconds(c, px, py, gx, gy) end
			end
		end
	end
	seen.c, seen.x, seen.y, seen.gen, seen.dismissed = c, px, py, gen(), dismissed
	local was = near and near.key
	if pick then
		near = { e = pick, key = keyOf(pick), yards = yards, detour = detour, zone = zone, trip = trip, close = close,
			away = away, extra = extra, rough = rough }
		if was ~= near.key or near.e.index ~= (F and F.psIndex) then
			fill()
			if F then F.psIndex = pick.index end
			relayout()
		elseif F then
			F.Head:SetText(headText())
			-- Its reason may change (close now, on the way before); the height with it.
			local title = titleText()
			if F.Title:GetText() ~= title then
				F.Title:SetText(title)
				relayout()
			end
		end
	elseif near then
		near = nil
		if F then F:Hide() end
		relayout()
	end
end

-- Each tick: a look again, unless nothing it stands on changed (seen).
local function tick()
	local C = ns.Compat
	if on() and not ns.Hidden() and (not near or (F and F.psIndex == near.e.index)) and C and C.GetPlayerWorldPosition then
		local c, px, py = C.GetPlayerWorldPosition()
		if not tripBusy and c and c == seen.c and px == seen.x and py == seen.y and gen() == seen.gen and dismissed == seen.dismissed then return end
	end
	O.Check()
end

-- The tick runs while two tabs or more are open and the card is on.
local function watch(n)
	local want = on() and (n or 0) >= 2
	if want and not ticker and C_Timer and C_Timer.NewTicker then
		ticker = ns.NewTicker(EVERY, tick)
	elseif not want and ticker then
		ticker:Cancel()
		ticker = nil
	end
	O.Check()
end

function O.Shown() return near and near.e or nil end
function O.Frame() return F end
-- A layout's × on the card: away until that step is out of range.
function O.Dismiss()
	if near then dismissed = near.key end
	O.Check()
end

-- Place the card `y` down the guide window's card, `width` wide. -> its
-- height with its margins (0 while hidden).
function O.Layout(width, y)
	if not (F and near and F:IsShown()) then return 0 end
	-- Its own look until a layout takes it again (guidePlace "otherTab"),
	-- which may give its strings other faces; plain text in super compact, as the window's other lines are.
	local G = GF()
	F.psPlain = G and G.Minimal and G.Minimal() or nil
	Theme.Font(F.Head, "caption")
	Theme.Font(F.Title, "label")
	-- Again on each layout: a look's repaint gives the strings back their
	-- theme colours (the head's textMuted) and leaves the wash in the old look's.
	paint()
	local w = width - INSET * 2
	local x = STRIPE + 10
	F.Head:ClearAllPoints()
	F.Head:SetPoint("TOPLEFT", F, "TOPLEFT", x, -7)
	F.Head:SetWidth(math.max(40, w - x - 28))
	F.Icon:ClearAllPoints()
	F.Icon:SetPoint("TOPLEFT", F.Head, "BOTTOMLEFT", 0, -5)
	F.Title:ClearAllPoints()
	F.Title:SetPoint("TOPLEFT", F.Icon, "TOPRIGHT", 6, 1)
	F.Title:SetWidth(math.max(40, w - x - ICON - 6 - 28))
	local h = math.floor(7 + F.Head:GetStringHeight() + 5 + math.max(ICON, F.Title:GetStringHeight()) + 8 + 0.5)
	F:SetSize(w, h)
	F:ClearAllPoints()
	-- On the guide window's card (its home), though a layout held it last time.
	F:SetPoint("TOPLEFT", F.psHome or F:GetParent(), "TOPLEFT", INSET, -((y or 0) + INSET))
	return h + INSET
end

ns.On("TABS_CHANGED", function(list) watch(type(list) == "table" and #list or 0) end)
ns.On("SETTING_CHANGED", function(path)
	if path == "guideWindow.otherTabRange" or path == "guideWindow.otherTabDetour" or path == "guideWindow.otherTabSameZone" or path == "guideWindow.otherTabTrip" or path == "guideWindow.otherTabWayRoute" then
		-- A rule changed: the card shown is not held by the old one (a smaller range,
		-- a rule off): it must qualify again from scratch.
		if near then
			near = nil
			if F then F:Hide() end
			relayout()
		end
		O.Check()
	elseif path == "guideWindow.otherTabNear" or path == "ui.minimalOrder" or path == "ui.minimal" then
		local E = ns.Engine
		local ids, n = E and E.TabIds and E.TabIds() or {}, 0
		for _ in pairs(ids) do n = n + 1 end
		watch(n)
	end
end)
