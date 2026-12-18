'use strict';
// The group finder and a While you're here suggestion the player clicked (GroupFinder/Step.lua,
// ns.PickedSuggestionQuest; an addition of this local build, groupFinder.pickedSuggestion, on by default):
// its quest wants a group (an elite goal), so near it the panel opens as for the live step (Nearby.lua,
// with Open the finder near my quest on) and Find a group searches it (Quests.Relevant). The live step
// here has no quest worth a group; the arrow's distance is a fixed 50 yd.
const test = require('node:test');
const assert = require('node:assert/strict');
const { runAddon } = require('./helpers/lua');

const SETUP = `
w = stub.world
w.addMap(1429, { name = "Elwynn Forest", c = 0, left = 1500, right = -1500, top = 500, bottom = -1500 })
w.moveTo(1429, 48.5, 42.5)
w.accept(7, { { text = "Kobold Vermin slain: 0/10", required = 10 } }, "Kobold Camp Cleanup")
stub.advance(1)
GF = Polestar.GroupFinder
GF.Private.PolestarStepQuests = function() return {} end
Polestar.Nav.GetDistance = function() return 50 end
Polestar.Set("groupFinder.openNear", true)
`;

const run = (party, setup) => runAddon({
	stubs: ['stub_world.lua', 'stub_party.lua', 'stub_groupfinder.lua'], addons: ['Polestar'], login: true,
	script: `${SETUP}
Polestar.Engine.AimedWhileHere = function() return { quest = 7 }, ${party} end
${setup}
stub.advance(5)
local rel = {}
for _, q in ipairs(GF.Private.Quests.Relevant()) do rel[#rel + 1] = q.id end
emit({ open = GF.Private.UI.IsShown() and true or false, relevant = table.concat(rel, ",") })`,
}).emitted[0];

test('a picked suggestion for an elite opens the finder near it and is searched', () => {
	assert.deepEqual(run('{ party = { kind = "elite" } }', ''), { open: true, relevant: '7' });
});

test('Free mode\'s line: an item from an elite enemy (its source\'s rank) opens it too', () => {
	assert.deepEqual(run('{ t = "collect", source = { name = "Overseer Maltorius", enemy = true, rank = 1 } }', ''), { open: true, relevant: '7' });
	assert.deepEqual(run('{ t = "collect", source = { name = "Kobold Vermin", enemy = true } }', ''), { open: false, relevant: '' }, 'a plain enemy');
	// As Free mode's goal really is (quest 7701, WANTED: Overseer Maltorius): the dropper's rank as fromRank.
	assert.deepEqual(run('{ t = "collect", quest = 7701, from = "Overseer Maltorius", fromKind = "npc", fromRank = 1 }', ''), { open: true, relevant: '7' });
});

test('with the switch off, or a suggestion that wants no group, nothing changes', () => {
	assert.deepEqual(run('{ party = { kind = "elite" } }', 'Polestar.Set("groupFinder.pickedSuggestion", false)'), { open: false, relevant: '' });
	assert.deepEqual(run('{}', ''), { open: false, relevant: '' });
	assert.deepEqual(run('{ party = { kind = "elite", near = true } }', ''), { open: false, relevant: '' }, 'elites merely nearby');
});
