'use strict';
// Players here (GroupFinder/Here.lua and UI/Here.lua; an addition of this local build, not in the official
// Polestar): the search icon in the finder's title bar looks for the players in your zone, from the game's Group
// Finder (the players listed for the zone's activity) and its Who list (the game blocks /who sent by an addon, so the
// click types the search there and the player's Enter sends it), and lists them, nearest your level first; Ask whispers the "here"
// message once, and a yes within 5 minutes gets an invite (groupFinder.hereAutoInvite).
const test = require('node:test');
const assert = require('node:assert/strict');
const { runAddon } = require('./helpers/lua');

// The game's Who list and Group Finder as the client gives them: /who answers with the zone's players, each in the
// subzone they stand in, any level; the Group Finder has an activity named like the zone with one solo player and one
// group listed.
const SETUP = `
w = stub.world
w.addMap(1427, { name = "Searing Gorge", c = 0, left = 1500, right = -1500, top = 500, bottom = -1500 })
w.moveTo(1427, 40, 50)
w.accept(7701, { { text = "Overseer Maltorius slain: 0/1", required = 1 } }, "WANTED: Overseer Maltorius")
stub.advance(1)
GF = Polestar.GroupFinder
NS = GF.Private
NS.PolestarStepQuests = function() return { 7701 } end
UnitLevel = function(u) if u == "player" then return 50 end return 0 end
said = {}
local send = C_ChatInfo.SendChatMessage
C_ChatInfo.SendChatMessage = function(text, chatType, lang, target)
	said[#said + 1] = { text = text, chatType = chatType, target = target }
	return send(text, chatType, lang, target)
end
-- The game's Group Finder window and its Who list, with the search box deep inside (the game names none of it).
LFGParentFrame = CreateFrame("Frame", "LFGParentFrame", UIParent)
LFGParentFrame:Hide()
LFGParentFrame.WhoListingTab = CreateFrame("Button", nil, LFGParentFrame)
LFGWhoListFrame = CreateFrame("Frame", "LFGWhoListFrame", LFGParentFrame)
whoBox = CreateFrame("EditBox", nil, CreateFrame("Frame", nil, LFGWhoListFrame))
sentWho = 0
C_FriendList = C_FriendList or {}
C_FriendList.SendWho = function() sentWho = sentWho + 1 end
local WHO = {
	{ fullName = "Ana", level = 49, area = "Searing Gorge", filename = "MAGE" },
	{ fullName = "Bo", level = 58, area = "Firewatch Ridge", filename = "WARRIOR" },
	{ fullName = "Cy", level = 44, area = "The Sea of Cinders", filename = "PRIEST" },
	{ fullName = "Dee", level = 52, area = "Blackrock Mountain", filename = "ROGUE" },
}
C_FriendList.GetNumWhoResults = function() return #WHO, #WHO end
C_FriendList.GetWhoInfo = function(i) return WHO[i] end
lfgSearch = nil
C_LFGList = C_LFGList or {}
C_LFGList.GetAvailableCategories = function() return { 2, 116 } end
C_LFGList.GetAvailableActivities = function(cat) if cat == 116 then return { 901, 902 } end return { 10 } end
C_LFGList.GetActivityInfoTable = function(id)
	return ({ [10] = { fullName = "Blackrock Depths" }, [901] = { fullName = "Badlands" }, [902] = { fullName = "Searing Gorge" } })[id]
end
C_LFGList.Search = function(cat, f, p, l, x, adv, acts) lfgSearch = { cat = cat, act = acts and acts[1] } end
local RESULTS = {
	[1] = { leaderName = "Eve", numMembers = 1, activityIDs = { 902 } },
	[2] = { leaderName = "Fin", numMembers = 3, activityIDs = { 902 } },
	[3] = { leaderName = "Gus", numMembers = 1, activityIDs = { 901 } },
	[4] = { leaderName = "Dee", numMembers = 1, activityIDs = { 902 } },
}
C_LFGList.GetSearchResults = function() return 4, { 1, 2, 3, 4 } end
C_LFGList.GetSearchResultInfo = function(id) return RESULTS[id] end
C_LFGList.GetSearchResultPlayerInfo = function(id) return { level = 50, classFilename = "DRUID" } end
`;

const LIST = `
local function names()
	local out = {}
	for _, e in ipairs(NS.Here.List()) do out[#out + 1] = e.name .. ":" .. (e.listed and "L" or "W") .. (e.size or 0) .. ":" .. (e.state or "") end
	return table.concat(out, ",")
end
`;

const run = (script) => runAddon({
	stubs: ['stub_world.lua', 'stub_party.lua', 'stub_groupfinder.lua'], addons: ['Polestar'], login: true,
	script: `${SETUP}${LIST}${script}`,
}).emitted[0];

// Found in game, 2026-12-17: the game blocks C_FriendList.SendWho from an addon even on a click (ADDON_ACTION_BLOCKED),
// and /who gives each player's subzone (Firewatch Ridge), never the zone's name.
test('the icon types the zone\'s /who in the game\'s Who list and asks the Group Finder; both fill the list', () => {
	const out = run(`
NS.HereUI.Open()
local typed, act, shown = whoBox:GetText(), lfgSearch and lfgSearch.act, LFGParentFrame:IsShown()
local waiting = NS.Here.WaitingWho()
NS.Dispatch("LFG_LIST_SEARCH_RESULTS_RECEIVED")
NS.Dispatch("WHO_LIST_UPDATE")
emit({ typed = typed, act = act, game = shown, waiting = waiting or false, after = NS.Here.WaitingWho() or false,
	sent = sentWho, list = names(), shown = NS.HereUI.IsShown() })`);
	assert.equal(out.typed, 'z-"Searing Gorge"', 'the whole zone, any level');
	assert.equal(out.game, true, 'the game\'s Group Finder opened on its Who list');
	assert.equal(out.waiting, 'z-"Searing Gorge"');
	assert.equal(out.after, false, 'the answer came');
	assert.equal(out.sent, 0, 'the addon sends no /who itself');
	assert.equal(out.act, 902, 'the zone\'s own activity, not another zone\'s');
	// Listed first (looking now; Fin's group can only be asked), then those at your level or above, nearest first (a
	// higher level often helps), then the lower; subzones kept; Dee found by both, once, as listed.
	assert.equal(out.list, 'Dee:L0:,Eve:L0:,Fin:L3:,Ana:W0:,Bo:W0:,Cy:W0:');
	assert.equal(out.shown, true);
});

// Asked in play, 2026-12-17: no level limit (a higher level often helps); what counts is the quest's own level.
test('everyone in the zone is listed: those who can take the quest first, the lower last and marked', () => {
	const out = run(`
local Q = NS.P.QuestDB
local minLevel = 45
Q.GetQuest = function(id) if id == 7701 then return { id = id, minLevel = minLevel } end end
local function order()
	NS.Here.Reset()
	NS.HereUI.Open()
	NS.Dispatch("WHO_LIST_UPDATE")
	local low = {}
	for _, e in ipairs(NS.Here.List()) do if e.low then low[#low + 1] = e.name .. "<" .. e.low end end
	return names(), table.concat(low, ",")
end
local a, aLow = order()
minLevel = 40
local b, bLow = order()
local row
NS.HereUI.Refresh()
minLevel = 45
order()
NS.HereUI.Refresh()
for _, r in ipairs(NS.HereUI.Rows()) do if r.entry and r.entry.name == "Cy" then row = r.dist:GetText() end end
emit({ a = a, aLow = aLow, b = b, bLow = bLow, row = row or "" })`);
	assert.equal(out.a, 'Ana:W0:,Dee:W0:,Bo:W0:,Cy:W0:', 'Bo (58) helps; Cy (44) cannot take a level-45 quest: last');
	assert.equal(out.aLow, 'Cy<45');
	assert.equal(out.b, 'Ana:W0:,Dee:W0:,Cy:W0:,Bo:W0:', 'a level-40 quest: everyone can, nearest your level first');
	assert.equal(out.bLow, '');
	assert.match(out.row, /needs level 45/);
});

// Found in game, 2026-12-17: this game adds surnames; /who gives "Ana Stonebrew" while UnitName gives "Ana", and
// the player saw themself in the list.
test('you and your group are left out even with the surname /who adds', () => {
	const out = run(`
UnitName = function(u) if u == "player" then return "Ana" end return nil end
local inParty = UnitInParty
UnitInParty = function(n) if n == "Bo" then return true end return inParty and inParty(n) end
local get = C_FriendList.GetWhoInfo
C_FriendList.GetWhoInfo = function(i)
	local w = get(i)
	if w and (w.fullName == "Ana" or w.fullName == "Bo") then w = { fullName = w.fullName .. " Stonebrew", level = w.level, area = w.area, filename = w.filename } end
	return w
end
NS.HereUI.Open()
NS.Dispatch("WHO_LIST_UPDATE")
emit({ list = names() })`);
	assert.equal(out.list, 'Dee:W0:,Cy:W0:', 'not "Ana Stonebrew" (you) nor "Bo Stonebrew" (in your party)');
});

test('Ask whispers the quest and the zone once; a yes invites, a no is shown', () => {
	const out = run(`
NS.HereUI.Open()
NS.Dispatch("WHO_LIST_UPDATE")
local ana = NS.Here.List()[1]
NS.Here.Ask(ana)
local whisper = said[#said]
NS.Dispatch("CHAT_MSG_WHISPER", "hello there", "Ana")
local before = #stub.groupfinder.invited
NS.Dispatch("CHAT_MSG_WHISPER", "Sí, claro!", "Ana")
NS.Dispatch("CHAT_MSG_WHISPER", "yes", "Stranger")
emit({ to = whisper.target, kind = whisper.chatType, text = whisper.text, before = before,
	invited = table.concat(stub.groupfinder.invited, ","), list = names() })`);
	assert.equal(out.to, 'Ana');
	assert.equal(out.kind, 'WHISPER');
	assert.match(out.text, /WANTED: Overseer Maltorius/);
	assert.match(out.text, /here in Searing Gorge/);
	assert.match(out.text, /Reply yes/);
	assert.equal(out.before, 0, 'a reply that is not an answer changes nothing');
	assert.equal(out.invited, 'Ana', 'only the player who was asked, once they said yes');
	assert.equal(out.list, 'Ana:W0:invited,Dee:W0:,Bo:W0:,Cy:W0:');

	const no = run(`
NS.HereUI.Open()
NS.Dispatch("WHO_LIST_UPDATE")
NS.Here.Ask(NS.Here.List()[1])
NS.Dispatch("CHAT_MSG_WHISPER", "no thanks", "Ana")
emit({ invited = #stub.groupfinder.invited, list = names() })`);
	assert.deepEqual(no, { invited: 0, list: 'Ana:W0:declined,Dee:W0:,Bo:W0:,Cy:W0:' });
});

test('with Invite when they answer yes off, a yes invites nobody; an answer after 5 minutes neither', () => {
	const off = run(`
Polestar.Set("groupFinder.hereAutoInvite", false)
NS.HereUI.Open()
NS.Dispatch("WHO_LIST_UPDATE")
NS.Here.Ask(NS.Here.List()[1])
NS.Dispatch("CHAT_MSG_WHISPER", "yes", "Ana")
emit({ invited = #stub.groupfinder.invited })`);
	assert.deepEqual(off, { invited: 0 });
	const late = run(`
NS.HereUI.Open()
NS.Dispatch("WHO_LIST_UPDATE")
NS.Here.Ask(NS.Here.List()[1])
stub.advance(301)
NS.Dispatch("CHAT_MSG_WHISPER", "yes", "Ana")
emit({ invited = #stub.groupfinder.invited })`);
	assert.deepEqual(late, { invited: 0 });
});

test('searches wait 15 s between them; another search in the Who list is not read as ours', () => {
	const out = run(`
NS.HereUI.Open()
whoBox:SetText("george")
NS.Dispatch("WHO_LIST_UPDATE")
local other = #NS.Here.List()
whoBox:SetText('z-"Searing Gorge"')
NS.Dispatch("WHO_LIST_UPDATE")
local ours = #NS.Here.List()
stub.advance(1)
whoBox:SetText("")
local second = NS.Here.Search()
emit({ other = other, ours = ours, second = second, retyped = whoBox:GetText() })`);
	assert.deepEqual(out, { other: 0, ours: 4, second: false, retyped: '' });
});

// Asked in play, 2026-12-17: no time limit. A zone search in the Who list fills the list whenever it comes, even one typed
// there without the magnifier; it replaces the last search's players, the Group Finder's stay.
test('a Who search for your zone fills the list at any time, even without the magnifier', () => {
	const out = run(`
whoBox:SetText('z-"Searing Gorge"')
NS.Dispatch("WHO_LIST_UPDATE")
local own = names()
stub.advance(600)
NS.HereUI.Open()
NS.Dispatch("LFG_LIST_SEARCH_RESULTS_RECEIVED")
stub.advance(600)
NS.Dispatch("WHO_LIST_UPDATE")
local late = names()
NS.Dispatch("WHO_LIST_UPDATE")
local again = names()
whoBox:SetText('z-"Badlands"')
NS.Dispatch("WHO_LIST_UPDATE")
emit({ own = own, late = late, again = again, other = names(), zone = NS.Here.WhoZone('z-"Searing Gorge" 45-55') })`);
	assert.equal(out.own, 'Ana:W0:,Dee:W0:,Bo:W0:,Cy:W0:', 'typed in the Who list by hand: read');
	assert.equal(out.late, 'Dee:L0:,Eve:L0:,Fin:L3:,Ana:W0:,Bo:W0:,Cy:W0:', 'ten minutes after the magnifier: still read');
	assert.equal(out.again, out.late, 'a search again replaces the last one\'s players, no doubles');
	assert.equal(out.other, out.late, 'a search for another zone is not read');
	assert.equal(out.zone, 'Searing Gorge');
});

// Found in game, 2026-12-17: the game blocks C_FriendList.SendWho from addon code even on a click, so the magnifier
// and Search again are clicked through secure buttons whose macro sends "/who z-\"Zone\"", as typed; the addon only
// waits for the answer, with the game's who lists kept quiet until it came, and reads it whatever the Who box says.
test('the magnifier\'s secure button sends the zone\'s /who as a macro; its answer fills the list', () => {
	const out = run(`
NS.UI.Show()
local s = _G.PSGroupFinderHereWho
WhoFrame = CreateFrame("Frame")
WhoFrame:RegisterEvent("WHO_LIST_UPDATE")
local pre = s and s:GetScript("PreClick")
if pre then pre(s, "LeftButton", false) pre(s, "LeftButton", true) end
local macro = s and s:GetAttribute("macrotext")
local typed, muted = whoBox:GetText(), not WhoFrame:IsEventRegistered("WHO_LIST_UPDATE")
whoBox:SetText("george")
NS.Dispatch("LFG_LIST_SEARCH_RESULTS_RECEIVED")
NS.Dispatch("WHO_LIST_UPDATE")
stub.advance(0.1)
local list, back = names(), WhoFrame:IsEventRegistered("WHO_LIST_UPDATE") and true or false
if pre then pre(s, "LeftButton", false) end
emit({ has = s ~= nil, kind = s and s:GetAttribute("type"), macro = macro or "", typed = typed or "", muted = muted, list = list,
	back = back, again = s and s:GetAttribute("macrotext") or "", sent = sentWho, shown = NS.HereUI.IsShown(), lfgOpen = LFGParentFrame:IsShown() })`);
	assert.equal(out.has, true, 'a secure button over the magnifier');
	assert.equal(out.kind, 'macro');
	assert.equal(out.macro, '/who z-"Searing Gorge"');
	assert.equal(out.sent, 0, 'the addon sends no /who itself');
	assert.equal(out.typed, '', 'the game\'s Group Finder is not needed');
	assert.equal(out.lfgOpen, false);
	assert.equal(out.muted, true, 'the game\'s who lists quiet while it comes');
	assert.equal(out.back, true, 'and given the answer back after');
	assert.equal(out.list, 'Dee:L0:,Eve:L0:,Fin:L3:,Ana:W0:,Bo:W0:,Cy:W0:', 'read though the Who box says something else');
	assert.equal(out.again, '', 'a click within 15 s: no /who');
	assert.equal(out.shown, true);
});

test('answers: yes, no or neither, in a few languages', () => {
	const out = run(`
local t = {}
for _, s in ipairs({ "yes", "Yeah!", "ok", "inv pls", "sí", "siii", "claro", "oui", "no", "nope", "no gracias", "hello", "what quest?" }) do
	t[#t + 1] = s .. "=" .. tostring(NS.Here.Answer(s))
end
emit({ t = table.concat(t, ",") })`);
	assert.equal(out.t, 'yes=yes,Yeah!=yes,ok=yes,inv pls=yes,sí=yes,siii=yes,claro=yes,oui=yes,no=no,nope=no,no gracias=no,hello=nil,what quest?=nil');
});

// Bug hunt, 2026-12-17: a Spanish ¡ or ¿ cut the letters sharing its bytes (á, п); "inventory" read as "inv";
// "sure, but later" or "please don't" read as yes; capitals the game does not lower (SÍ, ДА) read as nothing.
test('answers: punctuation keeps the letters, a no after a yes word is not a yes, inv must be a word', () => {
	const out = run(`
local t = {}
for _, s in ipairs({ "¡Sí!", "¿inv?", "SÍ", "Да", "ya está", "sure, but later", "please don't", "my inventory is full",
	"can u inv me", "no inv", "пока" }) do
	t[#t + 1] = s .. "=" .. tostring(NS.Here.Answer(s))
end
emit({ t = table.concat(t, "|") })`);
	assert.equal(out.t, '¡Sí!=yes|¿inv?=yes|SÍ=yes|Да=yes|ya está=yes|sure, but later=nil|please don\'t=nil|my inventory is full=nil|can u inv me=yes|no inv=no|пока=nil');
});

test('Ask whispers a player once, never a group\'s leader; Invite acts once', () => {
	const out = run(`
NS.HereUI.Open()
NS.Dispatch("LFG_LIST_SEARCH_RESULTS_RECEIVED")
NS.Dispatch("WHO_LIST_UPDATE")
local by = {}
for _, e in ipairs(NS.Here.List()) do by[e.name] = e end
local n0 = #said
local first = NS.Here.Ask(by.Ana)
local again = NS.Here.Ask(by.Ana)
local fin = NS.Here.Ask(by.Fin)
local whispers = #said - n0
NS.Here.Invite(by.Eve)
NS.Here.Invite(by.Eve)
local afterTtl
stub.advance(301)
afterTtl = NS.Here.Ask(by.Ana)
NS.HereUI.Refresh()
local askOff
for _, r in ipairs(NS.HereUI.Rows()) do if r.entry == by.Fin then askOff = not r.whisper:IsEnabled() end end
emit({ first = first, again = again, fin = fin, whispers = whispers, invited = table.concat(stub.groupfinder.invited, ","),
	afterTtl = afterTtl, askOff = askOff })`);
	assert.deepEqual(out, { first: true, again: false, fin: false, whispers: 1, invited: 'Eve', afterTtl: true, askOff: true });
});

test('the icon is in the panel, bolt-marked as this build\'s own', () => {
	const out = run(`
NS.UI.Show()
local b = NS.UI.HereButton()
emit({ has = b ~= nil, tip = b and b.psTip or "", line = b and b.psTipLines and b.psTipLines[2][1] or "" })`);
	assert.equal(out.has, true);
	assert.match(out.tip, /bolt/);
	assert.match(out.line, /not in the official Polestar/);
});
