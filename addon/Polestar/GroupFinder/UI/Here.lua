-- Polestar Group Finder: the Players here window (Here.lua; an addition of
-- this local build, not in the official Polestar).
--
-- Opened by the search icon in the panel's title bar: one line says where
-- and which levels were searched, Search again and Open the game's Group
-- Finder under it, then the players found, each with Ask (whispers your
-- quest and "reply yes and I'll invite you") and Invite. The row's right
-- side says what happened: listed (in the game's Group Finder now), asked,
-- said no, invited. It sits at the panel's right (left when no room).

local ns = select(2, ...).GroupFinder.Private
local L = ns.L
local W = ns.Widgets

local HereUI = {}
ns.HereUI = HereUI

local ROWS = 10
local MINE_ICON = "|TInterface\\AddOns\\Polestar\\Media\\UI\\bolt:14:14:0:0:32:32:0:32:0:32:255:140:26|t "
HereUI.MINE_ICON = MINE_ICON

local frame
local rows = {}
local widgets = {}

local function at(f, y, x)
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", frame, "TOPLEFT", x or W.PAD, -y)
end

local function classColor(class)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	return c and c.colorStr or "ffffffff"
end

local function stateText(e)
	if e.state == "invited" then return W.Hex("success", "ff6bd999") .. L["invited"] .. "|r" end
	if e.state == "asked" then return W.Hex("warning", "fffabf4d") .. L["asked"] .. "|r" end
	if e.state == "declined" then return W.Dim() .. L["said no"] .. "|r" end
	if e.state == "requested" then return W.Hex("warning", "fffabf4d") .. L["pending"] .. "|r" end
	if e.listed then return W.Hex("accent", "ffe6ba66") .. ((e.size or 0) > 1 and string.format(L["listed, group of %d"], e.size) or L["listed"]) .. "|r" end
	if e.low then return W.Dim() .. string.format(L["needs level %d"], e.low) .. "|r" end
	return W.Dim() .. L["in your zone"] .. "|r"
end

local function fill(r, e)
	r.entry = e
	local level = e.level and e.level > 0 and ("  " .. W.Dim() .. e.level .. "|r") or ""
	r.name:SetText(string.format("|c%s%s|r%s", classColor(e.class), ns.ShortName(e.name), level))
	r.dist:SetText(stateText(e))
	local ids = ns.Here.Quests()
	r.info:SetText(W.Soft() .. (ids[1] and ns.Quests.Title(ids[1]) or "") .. "|r")
	local why = ns.Widgets.InviteBlocked(e)
	if e.state == "invited" then why = L["Already invited."]
	elseif e.state == "requested" then why = L["Already asked to join their group."] end
	r.invite.psWhy = why
	r.invite:SetEnabled(why == nil)
	r.invite:SetAlpha(why and 0.35 or 1)
	local askWhy = ns.Here.AskBlocked(e)
	r.whisper.psWhy = askWhy
	r.whisper:SetEnabled(askWhy == nil)
	r.whisper:SetAlpha(askWhy and 0.35 or 1)
end

local function makeRow()
	local r = W.PlayerRow(frame)
	-- Ask, not the chat box: the whisper goes in one click.
	r.whisper.psTip = function()
		local why = rawget(r.whisper, "psWhy")
		if why then return why end
		local text = ns.Here.AskText()
		return text and (L["Ask: whispers"] .. "\n|cffffffff" .. text .. "|r") or L["The Players here message is turned off or empty: see Messages."]
	end
	r.whisper:SetScript("OnClick", function() if r.entry then ns.Here.Ask(r.entry) end end)
	r.invite.psTip = function()
		local why = rawget(r.invite, "psWhy")
		if why then return why end
		return r.entry and ns.Widgets.CanOnlyAsk(r.entry) and L["Ask to join (they are in a group: you cannot invite them, so this whispers a request)"] or L["Invite"]
	end
	r.invite:SetScript("OnClick", function() if r.entry then ns.Here.Invite(r.entry) end end)
	r:SetScript("OnEnter", function(self)
		local e = self.entry
		if not e then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(ns.ShortName(e.name), 1, 1, 1)
		if e.listed then GameTooltip:AddLine(L["Listed in the game's Group Finder for this zone: looking for a group now."], nil, nil, nil, true)
		else GameTooltip:AddLine(L["Found with /who in your zone. They may be busy or in a group: Ask first."], nil, nil, nil, true) end
		if e.area then GameTooltip:AddLine(e.area, 0.7, 0.7, 0.7) end
		if Polestar and Polestar.Theme then Polestar.Theme.TipDots(GameTooltip) end
		GameTooltip:Show()
	end)
	return r
end

local function layout()
	local y = 34
	local inner = frame:GetWidth() - 2 * W.PAD
	local z = ns.Here.zone
	local found = ns.Here.List()
	local searching = ns.Here.Searching()
	widgets.where:SetWidth(inner - 4)
	if z then
		widgets.where:SetText(W.Dim() .. string.format(L["%s: %d found"], "|cffffd100" .. z.name .. "|r", #found) .. "|r")
		if ns.Here.WaitingWho() then
			widgets.where:SetText(W.Hex("warning", "fffabf4d") .. L["Open Who in the game's Group Finder and press search."] .. "|r")
		end
	else
		widgets.where:SetText(W.Dim() .. L["Not searched yet."] .. "|r")
	end
	at(widgets.where, y, W.PAD + 2)
	y = y + 18
	local cd = ns.Here.Cooldown()
	widgets.again:SetEnabled(cd == 0 and not searching)
	widgets.again:SetText(searching and L["Searching…"] or L["Search again"])
	widgets.again:SetWidth(math.floor((inner - 6) / 2))
	widgets.game:SetWidth(inner - 6 - widgets.again:GetWidth())
	at(widgets.again, y)
	y = y + 28
	local ids = ns.Here.Quests()
	widgets.quest:SetWidth(inner - 4)
	widgets.quest:SetText(W.Dim() .. (ids[1] and string.format(L["Ask names %s"], "|cffffd100" .. ns.Quests.Title(ids[1]) .. "|r") or L["No quest to group for on your current step."]) .. "|r")
	at(widgets.quest, y, W.PAD + 2)
	y = y + 18
	widgets.empty:SetShown(#found == 0)
	if #found == 0 then
		widgets.empty:SetWidth(inner - 4)
		local waiting = ns.Here.WaitingWho()
		widgets.empty:SetText(waiting and string.format(L["Waiting for your search in the game's Who list (%s)."], waiting)
			or searching and L["Searching…"] or L["Nobody found here. Try again later, or Announce."])
		at(widgets.empty, y + 4, W.PAD + 2)
		y = y + 30
	end
	for i = 1, ROWS do
		local r, e = rows[i], found[i]
		if e then
			fill(r, e)
			r:SetWidth(inner)
			at(r, y + 2)
			r:Show()
			y = y + W.ROW_H
		else
			r.entry = nil
			r:Hide()
		end
	end
	widgets.more:SetShown(#found > ROWS)
	if #found > ROWS then
		widgets.more:SetText(W.Dim() .. string.format(L["+%d more"], #found - ROWS) .. "|r")
		at(widgets.more, y + 2, W.PAD + 2)
		y = y + 16
	end
	return y + W.PAD
end

local place
-- A window's whole drawn area in screen pixels (left, right, top, bottom):
-- its frame, grown by what it draws past its own edges (the guide window's
-- list and cards hang below it, the game's Group Finder has a side bar:
-- found in game, 2026-12-17).
local function hostRect(host)
	local l, r, t, b = ns.UI.ScreenRect(host)
	if not l then return nil end
	-- Its children shown (two levels down), not GetBoundsRect: that counts
	-- hidden parts too and made the guide window cover the whole screen.
	local function grow(f, depth)
		if depth > 2 or not f.GetChildren then return end
		for _, c in ipairs({ f:GetChildren() }) do
			if c.IsVisible and c:IsVisible() and (c.GetAlpha == nil or c:GetAlpha() > 0.05) then
				local cl, cr, ct, cb = ns.UI.ScreenRect(c)
				if cl and cr - cl > 1 and ct - cb > 1 then
					l, r, t, b = math.min(l, cl), math.max(r, cr), math.max(t, ct), math.min(b, cb)
				end
				grow(c, depth + 1)
			end
		end
	end
	grow(host, 1)
	-- Never past the screen (a part parked off it would block every side).
	local s = UIParent:GetEffectiveScale()
	l, r = math.max(l, 0), math.min(r, UIParent:GetRight() * s)
	b, t = math.max(b, 0), math.min(t, UIParent:GetTop() * s)
	return l, r, t, b
end

local function hits(f, l2, r2, t2, b2)
	local l, r, t, b = ns.UI.ScreenRect(f)
	if not (l and l2) then return false end
	return l < r2 and l2 < r and b < t2 and b2 < t
end

local function theHost()
	local host = ns.UI.Host and ns.UI.Host()
	return host and host:IsShown() and host:GetRight() and host or nil
end

-- What the window covers: the guide window, the panel, the game's Group
-- Finder (its Who icon is the next click) or Polestar's target list; nil
-- when nothing. (Not `x and hits(f, rect())`: `and` keeps one value only.)
local function collides()
	if not ns.UI.ScreenRect then return nil end
	local panel, host, game = _G.PSGroupFinderPanel, theHost(), _G.LFGParentFrame
	if host and hits(frame, hostRect(host)) then return "guide" end
	if panel and panel:IsShown() and hits(frame, ns.UI.ScreenRect(panel)) then return "panel" end
	if game and game:IsShown() and hits(frame, hostRect(game)) then return "game" end
	if ns.UI.TargetRect and hits(frame, ns.UI.TargetRect()) then return "targets" end
	return nil
end

-- Laid out again; and placed again when it now covers the guide window or
-- the panel (the guide window grows with another tab, the panel moves),
-- unless you dragged it yourself.
function HereUI.Refresh()
	if not (frame and frame:IsShown()) then return end
	frame:SetHeight(layout())
	if not HereUI.userMoved and collides() then place() end
end

-- Where the window stands: beside the finder panel, on the first side
-- (right, left, under, above) that is on the screen and covers neither the
-- guide window nor the panel; when every side covers one, the first on the
-- screen. Then let go of the panel (anchored to the screen), so moving the
-- panel later never drags it over something.
local function onScreen(f)
	local l, r, t, b = ns.UI.ScreenRect(f)
	if not l then return false end
	local s = UIParent:GetEffectiveScale()
	return l >= 0 and b >= 0 and r <= UIParent:GetRight() * s and t <= UIParent:GetTop() * s
end

function place()
	frame:ClearAllPoints()
	local panel = _G.PSGroupFinderPanel
	if not (panel and panel:IsShown() and panel:GetRight() and ns.UI.ScreenRect) then
		frame:SetPoint("CENTER", UIParent, "CENTER", 260, 60)
		return
	end
	local host = theHost()
	local right = { "TOPLEFT", panel, "TOPRIGHT", 6, 0 }
	local left = { "TOPRIGHT", panel, "TOPLEFT", -6, 0 }
	-- The side away from the guide window first (the panel sits beside it).
	local spots = { right, left }
	if host then
		local pl, pr = ns.UI.ScreenRect(panel)
		local hl, hr = ns.UI.ScreenRect(host)
		if pl and hl and (hl + hr) / 2 > (pl + pr) / 2 then spots = { left, right } end
	end
	spots[3] = { "TOPLEFT", panel, "BOTTOMLEFT", 0, -6 }
	spots[4] = { "BOTTOMLEFT", panel, "TOPLEFT", 0, 6 }
	local pick, first
	local why = {}
	for _, spot in ipairs(spots) do
		frame:ClearAllPoints()
		frame:SetPoint(unpack(spot))
		local hit = not onScreen(frame) and "off screen" or collides()
		why[#why + 1] = spot[1] .. ">" .. spot[3] .. ": " .. (hit or "free")
		if onScreen(frame) then
			first = first or spot
			if not hit then pick = spot spot.free = true break end
		end
	end
	pick = pick or first or spots[1]
	frame:ClearAllPoints()
	frame:SetPoint(unpack(pick))
	HereUI.spot = pick[1] .. ">" .. pick[3]
	if ns.Debug then ns.Debug("Players here window: %s (%s)", HereUI.spot, table.concat(why, ", ")) end
	local left, top = frame:GetLeft(), frame:GetTop()
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
end

-- The search box of the game's Who list (LFGWhoListFrame): its first edit
-- box, found once (the game names none of its parts).
local whoBox
local function findBox(f, depth)
	if not f or depth > 4 then return nil end
	for _, c in ipairs({ f:GetChildren() }) do
		if c.GetObjectType and c:GetObjectType() == "EditBox" then return c end
		local hit = findBox(c, depth + 1)
		if hit then return hit end
	end
	return nil
end
function HereUI.WhoBox()
	if whoBox then return whoBox end
	local list = _G.LFGWhoListFrame
	whoBox = list and list.GetChildren and findBox(list, 1) or nil
	return whoBox
end
function HereUI.WhoText()
	local box = HereUI.WhoBox()
	return box and box.GetText and box:GetText() or nil
end

-- The game's Group Finder with `query` typed in its Who list's box: you open
-- the Who page (its side bar's people icon) and press search there (the game
-- blocks /who sent by an addon, and its Who tab breaks when an addon clicks
-- it: "attempt to call a nil value", found in game, 2026-12-17). Without that
-- window: the chat box, "/who query" typed in.
function HereUI.OpenWho(query)
	local f = _G.LFGParentFrame
	if f then
		if not f:IsShown() then
			if ShowUIPanel then pcall(ShowUIPanel, f) else f:Show() end
		end
		local box = HereUI.WhoBox()
		if box then
			-- No focus: the box stays hidden until you open Who, and a hidden box
			-- with the focus would take your keys.
			box:SetText(query)
			ns.Print(L["In the game's Group Finder, open Who (the people icon) and press search: Players here lists who it finds."])
			return true
		end
	end
	if ChatFrame_OpenChat then
		ChatFrame_OpenChat("/who " .. query)
		ns.Print(L["Press Enter to send /who: Players here lists who it finds."])
		return true
	end
	return false
end

-- A secure button laid over `button` (the magnifier, Search again): its
-- macro sends "/who z-\"Zone\"" the way a typed /who goes (the game blocks
-- one an addon sends, even on a click: found in game, 2026-12-17), and the
-- same click runs `onClick` (the Group Finder half, and the wait for the
-- answer). Its macro is set out of combat only, and emptied when the search
-- is refused (combat, the 15 s wait, ...): no /who then. The button's
-- tooltip and look still show through it.
function HereUI.SecureOver(button, onClick, name)
	if not (CreateFrame and button) then return nil end
	local ok, s = pcall(CreateFrame, "Button", name, button, "SecureActionButtonTemplate")
	if not ok or not s then return nil end
	s:SetAllPoints(button)
	s:SetFrameLevel(button:GetFrameLevel() + 5)
	s:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
	s:SetAttribute("type", "macro")
	s:SetAttribute("macrotext", "")
	s:SetScript("PreClick", function(self, _, down)
		-- The secure action runs on the press or the release, as the game's
		-- setting says; ours on the same one, once.
		local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
		if (down and true or false) ~= (useDown and true or false) then return end
		local went = onClick()
		if InCombatLockdown and InCombatLockdown() then return end
		local zone = went and ns.Here.zone and ns.Here.zone.name
		self:SetAttribute("macrotext", zone and ("/who " .. ns.Here.WhoQuery(zone)) or "")
	end)
	s:SetScript("OnEnter", function() local f = button:GetScript("OnEnter") if f then f(button) end end)
	s:SetScript("OnLeave", function() local f = button:GetScript("OnLeave") if f then f(button) end end)
	s:SetScript("OnMouseDown", function() local f = button:GetScript("OnMouseDown") if f then f(button) end end)
	s:SetScript("OnMouseUp", function() local f = button:GetScript("OnMouseUp") if f then f(button) end end)
	return s
end

-- The magnifier's click through its secure button: both searches, then the list.
function HereUI.SecureOpen()
	local went = ns.Here.Search(true)
	HereUI.Show()
	return went
end

-- The game's own Group Finder window, on its browse tab.
function HereUI.OpenGame()
	local f = _G.LFGParentFrame
	if not f then
		if ToggleLFGParentFrame then pcall(ToggleLFGParentFrame) return end
		ns.Print(L["This game has no Group Finder window."])
		return
	end
	if not f:IsShown() then
		if ShowUIPanel then pcall(ShowUIPanel, f) else f:Show() end
	end
	local tab = f.BrowsingTab or f.Tab2
	if tab and tab.Click then pcall(tab.Click, tab) end
end

local function build()
	-- Above the guide window it may sit on (to the panel's right).
	frame = W.Window("PSGroupFinderHere", { width = W.WIDTH, height = 200, movable = true, strata = "HIGH",
		onMoved = function() HereUI.userMoved = true end })
	W.Title(frame, MINE_ICON .. L["Players here"])
	W.CloseButton(frame)
	widgets.where = W.Text(frame, "small", GameFontHighlightSmall)
	widgets.where:SetJustifyH("LEFT")
	widgets.where:SetWordWrap(false)
	widgets.again = W.Button(frame, L["Search again"], 150, function() ns.Here.Search() HereUI.Refresh() end)
	widgets.againSecure = HereUI.SecureOver(widgets.again, function()
		local went = ns.Here.Search(true)
		HereUI.Refresh()
		return went
	end, "PSGroupFinderHereAgainWho")
	W.Drain(widgets.again, function() return ns.Here.Cooldown() / ns.Here.GAP end)
	W.Tip(widgets.again, L["Search again"], L["Asks the game's Group Finder and /who again for the players in your zone (at most every 15 s)."])
	widgets.game = W.Button(frame, L["Game's Group Finder"], 150, HereUI.OpenGame)
	widgets.game:SetPoint("LEFT", widgets.again, "RIGHT", 6, 0)
	W.Tip(widgets.game, L["Game's Group Finder"], L["Opens the game's own Group Finder window on its browse tab."])
	widgets.quest = W.Text(frame, "small", GameFontHighlightSmall)
	widgets.quest:SetJustifyH("LEFT")
	widgets.quest:SetWordWrap(false)
	widgets.empty = W.Text(frame, "note", GameFontDisableSmall)
	widgets.empty:SetJustifyH("LEFT")
	widgets.more = W.Text(frame, "small", GameFontHighlightSmall)
	widgets.more:SetJustifyH("LEFT")
	for i = 1, ROWS do rows[i] = makeRow() end
	W.EverySecond(frame, HereUI.Refresh)
	frame:SetScript("OnShow", HereUI.Refresh)
	frame:Hide()
end

-- Shown, laid out (its height), then placed: the free side depends on its size.
function HereUI.Show()
	if not frame then build() end
	frame:Show()
	HereUI.Refresh()
	place()
	frame:Raise()
end

function HereUI.IsShown() return frame ~= nil and frame:IsShown() end
function HereUI.Hide() if frame then frame:Hide() end end

-- The icon's click: search, then show the list.
function HereUI.Open()
	ns.Here.Search()
	HereUI.Show()
end

-- Tests.
function HereUI.Rows() return rows end
function HereUI.Widgets() return widgets end

ns.On("HERE", HereUI.Refresh)
ns.On("SETTING", HereUI.Refresh)
