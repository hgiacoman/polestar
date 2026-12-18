'use strict';
// Settings this local build adds (not in the official Polestar) wear a mark in
// the settings window: an orange bolt before the name (mine) and a line at the
// end of the help (mineHelp), Polestar_Options/UI/Looks/GuideWindow.lua.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const SRC = fs.readFileSync(path.join(__dirname, '..', 'addon', 'Polestar_Options', 'UI', 'Looks', 'GuideWindow.lua'), 'utf8');
const OWN = ['guideWindow.otherTabRange', 'guideWindow.otherTabDetour', 'guideWindow.otherTabSameZone', 'guideWindow.otherTabTrip', 'guideWindow.otherTabWayRoute'];

test('every setting this build adds is marked in its name and its help', () => {
	for (const key of OWN) {
		const at = SRC.indexOf(`key = "${key}"`);
		assert.ok(at > 0, `${key} is in the settings window`);
		const row = SRC.slice(at, SRC.indexOf('search =', at));
		assert.match(row, /label = mine\(/, `${key}: the bolt before its name`);
		assert.match(row, /help = mineHelp\(/, `${key}: the line in its help`);
	}
	assert.match(SRC, /section = mine\(L\["Other tabs"\]\)/, 'the section of its own is marked too');
	assert.match(SRC, /bolt:14:14:0:0:32:32:0:32:0:32:255:140:26\|t /, 'an orange bolt');
});

test('the group finder setting this build adds is marked too', () => {
	const gf = fs.readFileSync(path.join(__dirname, '..', 'addon', 'Polestar_Options', 'Quests', 'GroupFinder.lua'), 'utf8');
	assert.match(gf, /toggle\("pickedSuggestion", mine\(L\[/, 'the bolt before its name');
	assert.match(gf, /mineHelp\(L\["When you click a While you're here suggestion/, 'the line in its help');
});

test('the Players here settings this build adds are marked too', () => {
	const gf = fs.readFileSync(path.join(__dirname, '..', 'addon', 'Polestar_Options', 'Quests', 'GroupFinder.lua'), 'utf8');
	assert.match(gf, /section = mine\(L\["Players here"\]\), on = "hereOn"/, 'its section');
	assert.match(gf, /label = mine\(L\["Whisper when I click Ask"\]\)/, 'its message switch');
	assert.match(gf, /textLabel = mine\(L\["Players here message"\]\)/, 'its text');
	assert.match(gf, /help = mineHelp\(L\["The Players here window/, 'the line in its help');
	assert.match(gf, /toggle\("hereAutoInvite", mine\(L\["Invite when they answer yes"\]\), mineHelp\(/, 'the auto-invite switch');
});
