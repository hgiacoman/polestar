'use strict';
// The other-tab card (#2783, UI/OtherTab.lua): with two tabs open, the
// active tab's window shows a card once the other tab's next step is within
// 30 yd, keeps it until that step is past 300 yd, switches to that tab on a
// click, and shows nothing with guideWindow.otherTabNear off.
// guideWindow.otherTabRange widens the 30 yd; guideWindow.otherTabDetour
// shows a step further off when going by it on the way costs few seconds.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { runAddon } = require('./helpers/lua');
// The card's head keeps each piece whole with non-breaking spaces (UI/OtherTab.lua headText): read as plain spaces.
const norm = (v) => (typeof v === 'string' ? v.replace(/\u00a0/g, ' ')
	: v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, norm(x)])) : v);

// Map 1429 is 3000 yd wide: 1 of x is 30 yd. The other tab's step is at
// 50, 50; the active one's far off.
const SCRIPT = `
w = stub.world
w.addMap(1429, { name = "Elwynn Forest", c = 0, left = 1500, right = -1500, top = 500, bottom = -1500 })
local function at(yd) w.moveTo(1429, 50 + yd / 30, 50) end
at(400)
Polestar.RegisterPack({ addon = "Polestar_Test", id = "test", format = 1, title = "Test", author = "Test", version = "1", license = "MIT" })
Polestar.Set("behavior.suggestFrom", "test")
Polestar.RegisterGuide({ id = "test/main", pack = "test", title = "Main", minLevel = 1, maxLevel = 20,
	steps = { { goals = { { t = "goto", map = 1429, x = 10, y = 90, r = 5 } } } } })
Polestar.RegisterGuide({ id = "test/side", pack = "test", title = "Side Trip", minLevel = 1, maxLevel = 20,
	steps = { { goals = { { t = "goto", map = 1429, x = 50, y = 50, r = 5 } } } } })
stub.login()
stub.fire("QUEST_LOG_UPDATE"); stub.advance(0.6)
Polestar.Set("ui.shown", true)
local E, GF, OT = Polestar.Engine, Polestar.UI.GuideFrame, Polestar.UI.OtherTabCard
E.OpenTab("test/main", true)
E.OpenTab("test/side", false)
local function active() local _, a = E.GetTabs() return E.GetTabs()[a].guideId end
local function draw() GF.Layout(); if GF.Render then GF.Render() end; stub.advance(1.1); GF.Layout() end
local function shown()
	local f = OT.Frame()
	return (OT.Shown() and f and f:IsVisible()) and true or false
end
draw()
`;

const run = (script, addons = ['Polestar']) => norm(runAddon({ stubs: ['stub_world.lua'], addons, script: `${SCRIPT}\n${script}` }).emitted[0]);

test('shown within 30 yd, kept to 300 yd, hidden past it', () => {
	const out = run(`
local r = { active = active() }
r.far = shown()
at(25) draw() r.near = shown()
r.title = OT.Frame().Title:GetText()
local _, _, _, _, py = GF.parts.person:GetPoint(1)
r.under = -(py or 0) >= OT.Frame():GetHeight()
at(100) draw() r.mid = shown()
at(350) draw() r.gone = shown()
at(100) draw() r.back = shown()
emit(r)`);
	assert.equal(out.active, 'test/main');
	assert.equal(out.far, false, 'not at 400 yd');
	assert.equal(out.near, true, 'shown at 25 yd');
	assert.match(out.title, /Side Trip/, 'names the other tab');
	assert.equal(out.under, true, 'the step\'s header sits under the card');
	assert.equal(out.mid, true, 'kept at 100 yd');
	assert.equal(out.gone, false, 'hidden at 350 yd');
	assert.equal(out.back, false, 'not again at 100 yd until within 30');
});

// Asked in play, 2026-12-17 (this local build): every card says its seconds, not only On the way and the trip. A card
// shown for being close says how long it takes to get there and what it adds to the way to the arrow, as the route
// planner counts them (here: 25 yd is 4 s, and the step lies almost on the way west, so +1 s); without its answer,
// counted on foot in a straight line and marked "~".
test('a close card says the seconds to get there and what it adds to your way', () => {
	const out = run(`
at(25) draw()
local head = OT.Frame() and OT.Frame().Head:GetText() or ""
emit({ head = head })`);
	assert.match(out.head, /25 yd/);
	assert.match(out.head, /·  4 s away/);
	assert.match(out.head, /·  \+1 s detour/);
	const rough = run(`
Polestar.Nav = Polestar.Nav or {}
local N = Polestar.Nav
N.EstimateTravel = function() return nil, "busy" end
at(25) draw()
emit({ head = OT.Frame() and OT.Frame().Head:GetText() or "" })`);
	assert.match(rough.head, /~4 s away/, 'no planner answer: on foot, marked');
	assert.match(rough.head, /~\+1 s detour/);
});

// Found in game, 2026-12-18: "Other tab · 370 yd · in this zone · 41 s away · +60 s detour" was cut off at the
// window's edge. The head wraps to two lines, breaking only at a dot: each piece keeps its own spaces unbreakable.
test('the head wraps at the dots only, each piece kept whole', () => {
	const raw = runAddon({ stubs: ['stub_world.lua'], addons: ['Polestar'], script: `${SCRIPT}
at(25) draw()
local f = OT.Frame()
emit({ head = f and f.Head:GetText() or "" })` }).emitted[0];
	assert.match(raw.head, /4\u00a0s\u00a0away/, 'no break inside "4 s away"');
	assert.match(raw.head, /yd  ·  4/, 'a break may come at a dot');
});

test('a click switches to the other tab', () => {
	const out = run(`
at(25) draw()
local before = shown()
stub.RunScript(OT.Frame(), "OnClick", "LeftButton")
draw()
emit({ before = before, active = active() })`);
	assert.equal(out.before, true);
	assert.equal(out.active, 'test/side');
});

test('the setting off hides it', () => {
	const out = run(`
at(25) draw()
local before = shown()
Polestar.Set("guideWindow.otherTabNear", false) draw()
local off = shown()
Polestar.Set("guideWindow.otherTabNear", true) draw()
emit({ before = before, off = off, on = shown() })`);
	assert.deepEqual(out, { before: true, off: false, on: true });
});

// A player standing still is not looked for again each second: the card stands
// on where they are and the Engine's evaluation, and with neither changed the
// other tabs' places are as the last look found them. A step or a move looks
// again.
test('standing still looks no more; a move or a step looks again', () => {
	const out = run(`
local looks = 0
local places = E.OtherTabPlaces
E.OtherTabPlaces = function(...) looks = looks + 1 return places(...) end
at(100) draw()
local r = { shown = shown(), head = OT.Frame() and OT.Frame().Head:GetText() }
at(25) draw()
r.near = shown()
r.nearHead = OT.Frame().Head:GetText()
looks = 0
stub.advance(10)
r.still = looks
at(60) stub.advance(1.1)
r.moved = looks > 0
r.movedHead = OT.Frame().Head:GetText()
looks = 0
E.RequestUpdate() stub.advance(1.1)
r.evaluated = looks > 0
emit(r)`);
	assert.equal(out.near, true, 'shown at 25 yd');
	assert.match(out.nearHead, /25 yd/);
	assert.equal(out.still, 0, 'ten seconds standing still: no look');
	assert.equal(out.moved, true, 'a move looks again');
	assert.match(out.movedHead, /60 yd/, 'and the distance follows');
	assert.equal(out.evaluated, true, 'an evaluation looks again');
});

// The card wears its own sky blue in every look: a look's "sky" is its dark
// header ground (Classic's is brown, so the card read olive with a dark
// title), and a game look's link is its gold. Its title stays blue and
// readable on the window's ground.
test('in every bundled look the card is sky blue and its title reads on the window', () => {
	const out = run(`
at(10); draw()
local looks = { "polestar", "halo", "hearth", "forever", "blizzard", "classic" }
local res = {}
local function lum(r, g, b)
	local function ch(c) return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)
end
for _, id in ipairs(looks) do
	Polestar.Set("ui.skin", id); stub.advance(0.5); draw()
	local f = OT.Frame()
	local r, g, b = f.Head:GetTextColor()
	local br, bg, bb = Polestar.Theme.Color("bg")
	local a, z = lum(r, g, b), lum(br, bg, bb)
	res[id] = { blue = b > r and b > g, contrast = (math.max(a, z) + 0.05) / (math.min(a, z) + 0.05), skin = Polestar.Theme.SkinKey() }
end
emit(res)`, ['Polestar']);
	for (const [id, r] of Object.entries(out)) {
		assert.equal(r.blue, true, `${id}: the title is blue ${JSON.stringify(r)}`);
		assert.ok(r.contrast >= 3, `${id}: the title reads on the window ${JSON.stringify(r)}`);
	}
});

// In the client a texture's SetAlpha sets its vertex colour's alpha, so the
// hover must change the wash's vertex colour only: SetAlpha(1.6) drew the
// wash solid sky, hiding the sky stripe, icon and chevron (#1684 alike).
test('hovering deepens the wash through its colour and leaving gives it back, never SetAlpha', () => {
	const out = run(`
at(25) draw()
local f = OT.Frame()
local function wash() local _, _, _, a = f.Wash:GetVertexColor() return { a = math.floor(a * 100 + 0.5), alpha = f.Wash:GetAlpha() } end
local r = { before = wash() }
stub.RunScript(f, "OnEnter")
r.hover = wash()
stub.RunScript(f, "OnLeave")
r.after = wash()
stub.RunScript(f, "OnEnter") stub.RunScript(f, "OnLeave")
draw()
r.again = wash()
emit(r)`);
	assert.deepEqual(out.before, { a: 12, alpha: 1 });
	assert.deepEqual(out.hover, { a: 20, alpha: 1 }, 'a little deeper, still a wash: ' + JSON.stringify(out));
	assert.deepEqual(out.after, { a: 12, alpha: 1 });
	assert.deepEqual(out.again, { a: 12, alpha: 1 });
});

// Under Atlas the card stands above the window with its other cards
// (guidePlace "otherTab"): on the window's ground, without its own wash,
// stripe or border, its × putting it away; back in the window under
// Polestar's own layout, in its own look again.
test('Atlas stacks it above the window with its cards; the default layout keeps it in the window', () => {
	const out = run(`
at(25)
local T = Polestar.Theme
T.SetLayout("atlas")
draw()
local f = OT.Frame()
local card = GF.parts.card
local function under(x, top) local p = x for _ = 1, 12 do if not p then return false end if p == top then return true end p = p:GetParent() end return false end
local stack
for _, c in ipairs({ GF.frame:GetChildren() }) do if rawget(c, "cards") then stack = c end end
local r = { shown = f:IsVisible(), inCard = under(f, card), inStack = stack ~= nil and under(f, stack),
	wash = f.Wash:IsShown(), stripe = f.Stripe:IsShown(), border = f.psBorder and f.psBorder[1]:IsShown() or false, h = f:GetHeight() }
local _, _, _, _, py = GF.parts.person:GetPoint(1)
r.personY = py
stub.RunScript(f, "OnEnter") stub.RunScript(f, "OnLeave")
r.washHover = f.Wash:IsShown()
T.SetLayout(nil)
draw()
r.back = { shown = f:IsVisible(), inCard = under(f, card), wash = f.Wash:IsShown(), stripe = f.Stripe:IsShown() }
T.SetLayout("atlas")
draw()
local b = f:GetParent()
if b and b.Close then b.Close:GetScript("OnClick")(b.Close) end
draw()
r.closed = f:IsVisible()
emit(r)`, ['Polestar', { name: 'Polestar_Skins', files: ['Skins/Atlas/Atlas.lua', 'Layouts/Atlas/Atlas.lua'] }]);
	assert.equal(out.shown, true, JSON.stringify(out));
	assert.equal(out.inStack, true, 'above the window, in the cards\' stack: ' + JSON.stringify(out));
	assert.equal(out.inCard, false);
	assert.deepEqual([out.wash, out.stripe, out.border, out.washHover], [false, false, false, false], 'the window\'s ground, none of its own');
	assert.ok(out.h > 30, 'heading and a wrapped row: ' + out.h);
	assert.deepEqual(out.back, { shown: true, inCard: true, wash: true, stripe: true }, 'Polestar\'s own layout: in the window, its own look');
	assert.equal(out.closed, false, 'its × puts it away');
});

// guideWindow.otherTabRange: the card shows within that many yards, not 30,
// and goes past half as far again (or 300 yd, when that is more).
test('a wider range shows the step from further off', () => {
	const out = run(`
local r = {}
at(100) draw() r.default = shown()
Polestar.Set("guideWindow.otherTabRange", 150) draw() r.wide = shown()
at(280) draw() r.kept = shown()
at(320) draw() r.gone = shown()
at(140) draw() r.back = shown()
Polestar.Set("guideWindow.otherTabRange", 5) draw() r.clamped = OT.Range()
r.lowered = shown()
emit(r)`);
	// Back to 30 yd at 140 yd: gone at once, not held to 300 yd as a card that came up within the range is.
	assert.deepEqual(out, { default: false, wide: true, kept: true, gone: false, back: true, clamped: 30, lowered: false });
});

// guideWindow.otherTabDetour: a step 400 yd off shows when it lies on the
// way to where the arrow points (the active tab's goal at x 10, the player
// east of the step), with what going by it costs; not with the setting off,
// and not when it lies behind the player (the active goal east of them).
const onTheWay = (goalX, script) => norm(runAddon({ stubs: ['stub_world.lua'], addons: ['Polestar'],
	script: `${SCRIPT.replace('x = 10, y = 90', `x = ${goalX}, y = 50`)}\n${script}` }).emitted[0]);

test('a step on the way shows by its detour; behind the player it does not', () => {
	const ahead = onTheWay(10, `
Polestar.Set("guideWindow.otherTabWayRoute", false)
local r = {}
at(400) draw() r.off = shown()
Polestar.Set("guideWindow.otherTabDetour", 10) draw() r.on = shown()
r.head = OT.Frame() and OT.Frame().Head:GetText()
r.title = OT.Frame() and OT.Frame().Title:GetText()
r.cost = E.DetourSeconds and math.floor(E.DetourSeconds(Polestar.Compat.GetPlayerWorldPosition()) or -1) or -1
emit(r)`);
	assert.equal(ahead.off, false, 'off by default at 400 yd');
	assert.equal(ahead.on, true, 'on the way: shown');
	assert.match(ahead.head, /400 yd/);
	assert.match(ahead.head, /on the way/);
	assert.match(ahead.title, /step 1 is on your way/, 'the row says why');
	const behind = onTheWay(90, `
Polestar.Set("guideWindow.otherTabWayRoute", false)
at(400)
Polestar.Set("guideWindow.otherTabDetour", 60) draw()
emit({ shown = shown() })`);
	assert.equal(behind.shown, false, 'behind the player: there and back costs too much');
});

// guideWindow.otherTabSameZone: another tab's step anywhere in the zone the
// player stands in shows (here 400 yd off, past the 30 yd), "in this zone"
// while the active tab stays in it, "before you leave" when the active tab's
// waypoint is in another zone (Duskwood); a step in another zone does not.
const zones = (edit, script) => norm(runAddon({ stubs: ['stub_world.lua'], addons: ['Polestar'],
	script: `${edit(SCRIPT.replace('at(400)\n', 'w.addMap(1431, { name = "Duskwood", c = 0, left = 1500, right = -1500, top = -1600, bottom = -3600 })\nat(400)\n'))}\n${script}` }).emitted[0]);
const ZONE_RUN = `
local r = {}
at(400) draw() r.off = shown()
Polestar.Set("guideWindow.otherTabSameZone", true) draw() r.on = shown()
r.head = OT.Frame() and OT.Frame().Head:GetText() or ""
r.title = OT.Frame() and OT.Frame().Title:GetText() or ""
at(20) draw() r.closeTitle = OT.Frame() and OT.Frame().Title:GetText() or ""
emit(r)`;

test('a step anywhere in your zone shows, saying whether your guide leaves the zone', () => {
	const stay = zones((s) => s, ZONE_RUN);
	assert.equal(stay.off, false, 'off by default at 400 yd');
	assert.equal(stay.on, true, 'on: shown anywhere in the zone');
	assert.match(stay.head, /in this zone/);
	assert.match(stay.title, /step 1 is in this zone/, 'the row says why');
	assert.match(stay.closeTitle, /step 1 is close/, 'within How close it says close');
	const leave = zones((s) => s.replace('map = 1429, x = 10, y = 90', 'map = 1431, x = 50, y = 50'), ZONE_RUN);
	assert.equal(leave.on, true);
	assert.match(leave.head, /before you leave/, 'the active guide heads to Duskwood');
	const other = zones((s) => s.replace('map = 1429, x = 50, y = 50, r = 5', 'map = 1431, x = 50, y = 50, r = 5'), ZONE_RUN);
	// Turned off, a card that came up for the zone goes at once, though within
	// the 300 yd a card that came up for being close is held to.
	const offAgain = zones((s) => s, `
at(200) Polestar.Set("guideWindow.otherTabSameZone", true) draw()
local r = { on = shown() }
Polestar.Set("guideWindow.otherTabSameZone", false) draw()
r.off = shown()
emit(r)`);
	assert.deepEqual(offAgain, { on: true, off: false }, 'the setting off hides it at once');
	assert.equal(other.on, false, 'a step in another zone does not show');
});

// guideWindow.otherTabTrip: while the active tab's waypoint is a long trip
// off (Duskwood, 300 s as the planner counts it), another tab's step whose
// stop adds at most that many seconds shows ("+30 s on your trip": 100 s to
// it and 230 s on, against 300 s straight). The planner is a fixed fake here.
const tripRun = (times, setup) => zones((s) => s.replace('map = 1429, x = 10, y = 90', 'map = 1431, x = 50, y = 50'), `
local T = ${times}
Polestar.Nav.EstimateTravel = function(from, to)
	if from == nil and to.map == 1431 then return T.direct end
	if from == nil then return T.there end
	return T.on
end
at(400)
${setup}
draw()
emit({ shown = shown(), head = OT.Frame() and OT.Frame().Head:GetText() or "", title = OT.Frame() and OT.Frame().Title:GetText() or "" })`);

test('on a long trip, a stop that adds few seconds shows; off, too costly or a short trip does not', () => {
	const T = '{ direct = 300, there = 100, on = 230 }';
	assert.equal(tripRun(T, '').shown, false, 'off by default');
	const on = tripRun(T, 'Polestar.Set("guideWindow.otherTabTrip", 60)');
	assert.equal(on.shown, true, 'adds 30 s, within 60');
	assert.match(on.head, /\+30 s on your trip/);
	assert.match(on.title, /step 1 is a stop on your trip/, 'the row says why');
	assert.equal(tripRun(T, 'Polestar.Set("guideWindow.otherTabTrip", 20)').shown, false, 'adds 30 s, over 20');
	assert.equal(tripRun('{ direct = 60, there = 10, on = 55 }', 'Polestar.Set("guideWindow.otherTabTrip", 60)').shown, false,
		'a 60 s trip is not a long one');
});

// guideWindow.otherTabWayRoute (on by default): On the way is counted along the
// planned route (a fixed fake planner here): a step behind the player, which a
// straight line on foot prices at about 2 minutes, shows when the route says it
// adds 8 s (a road loops past it); off, the straight line decides again. With
// no planner answer yet, the straight line stands in.
const wayRun = (planner, setup) => norm(runAddon({ stubs: ['stub_world.lua'], addons: ['Polestar'],
	script: `${SCRIPT.replace('x = 10, y = 90', 'x = 90, y = 50')}
${planner}
at(400)
Polestar.Set("guideWindow.otherTabDetour", 20)
${setup}
draw()
emit({ shown = shown(), head = OT.Frame() and OT.Frame().Head:GetText() or "", title = OT.Frame() and OT.Frame().Title:GetText() or "" })` }).emitted[0]);
const FAKE = `Polestar.Nav.EstimateTravel = function(from, to)
	if from == nil and to.x == 90 then return 100 end
	if from == nil then return 50 end
	return 58
end`;

test('on the way counts along the route by default, a straight line with the switch off or no planner answer', () => {
	const route = wayRun(FAKE, '');
	assert.equal(route.shown, true, 'the route says +8 s');
	assert.match(route.head, /\+8 s on the way/);
	assert.match(route.title, /is on your way/);
	assert.equal(wayRun(FAKE, 'Polestar.Set("guideWindow.otherTabWayRoute", false)').shown, false, 'on foot, behind you: too far');
	assert.equal(wayRun('Polestar.Nav.EstimateTravel = function() return nil, "busy" end', '').shown, false,
		'no planner answer: the straight line stands in');
});
