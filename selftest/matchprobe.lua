#@ SimpleGraphic
-- Standalone check of translate() as it is in translate/LaunchZh.lua, run by the stock launcher so
-- that lua-utf8 is in effect: PoB loads it, and it replaces string.match, string.find and the rest.
--   runtime\<launcher>.exe <the absolute path of this file>   (a relative path crashes the launcher)
-- Writes matchprobe.txt next to this file and exits. Every line of the report is one input and what
-- translate() made of it, so a change to the lookup shows its effect at a glance.
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local overlayDir = dir:match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/matchprobe.txt", "w"))
local function log(fmt, ...)
	out:write(string.format(fmt .. "\n", ...))
	out:flush()
end
local ok, err = pcall(function()
	local file = assert(io.open(overlayDir .. "/LaunchZh.lua", "r"))
	local source = file:read("*a")
	file:close()
	local block = assert(source:match("(local zh = dofile.-)\nlocal hostDrawString"), "translate() not found in LaunchZh.lua")
	local translate = assert(loadstring("local overlayDir, zhDir = ...\n" .. block .. "\nreturn translate"))(overlayDir, overlayDir .. "/build/zh")
	for _, text in ipairs({
		"Items", "^7Main Skill:", "^xFF8080Items ^7and ^9Skills",       -- zh.lua, codes around and inside
		"Ground Slam", "Ground Slam 20/0", "^x8888FFGround Slam ^720/0", -- names from the game's tables
		"Temporalis, Silk Robe", "Ground Slam\nTemporalis, Silk Robe",   -- put together, several lines
		"Main Skill: Both", "^xE05030Strength:",                         -- a caption and a stat label of the side panel
		"^7Average Damage:", "^xFF3030Fire Resistance: ^7-69%",         -- a label on its own, a label with its value
		"Average Damage: 0.2", "http://example.org/a: b",                 -- not labels: left alone
		"^7Player modifiers^7:", "^7Player modifiers:", "^7: x",         -- a row and a section label of the calcs tab
		"Hatred, Determination, Wrath", "No such, text",                 -- a list of skill names, a comma without translations
		"No such text", "  ", "^7", "1/2", "x 1/2/3", "中 1/2",          -- left alone
		-- a line a tooltip indents with a tab and a word coloured inside it; lines PoB fills in
		"\t20% increased ^xB97123Fire ^7Damage taken", "(Grants 30% of Physical Damage as Extra ^xD02090Chaos ^7Damage)",
		"^7Active Skill #1's Main Minion Skill:", "   +15% Quality from Global Modifiers",
		"Glorious Vanity 12345 was successfully added to your build.", "Couldn't move 'a' to 'b' : nope",
		"Tip: Press Ctrl+D in the Items tab to disable the display of stat differences.",
		"Are you sure you want to delete 'Mine' from the shared item set list?",
		-- lines of a breakdown: the reason in grey brackets, the numbers PoB fills in
		"x 1.50 ^8(increased/reduced)", "= ((1.00 + 0.50) x 1.20) ^8((base + extra) x more)",
		"0.1500 ^8(level 82 enemy leech resistance: 15.2%)", "(20 / 10) ^8(Power / per = base)",
		"20% increased", "+10 base", "3 Frenzy Charges", "Enemy Fire Resistance: 30% ^8(from config)",
		"^8(43.2% leech uptime; non-overlapping instances use average roll)", "^8Hit damage is capped at 150 for leech",
		-- the defence side: a frame PoB glues a word of its own into, keyed finished; a bracket PoB left
		-- unclosed, or closed on an inner one only; a number in front of the reason of a line
		"Enemy level: 82 ^8(overridden from the Configuration tab)", "Enemy level: 82 ^8(can be overridden in the Configuration tab)",
		"Enemy level: 82 ^8(overridden from the Configuration tab", "/ 4.00 ^8(total time of the recoup (survival time + 4 seconds)",
		"= 50.0% ^8(of damage taken from an Average hit)", "= 80% ^8(chance to be hit by a Melee hit)",
		"( 123 ^8(total damage prevented by Grasping Wounds / Sacrifice of Flesh)", "+ 45 ^8(20% of 2500 Energy Shield, rounded down)",
		"\t123 ^4Frost Shield Life ^7(456 remaining)", "\t123 ^4Fire Aegis charge ^7(456 remaining)", "\t^8(1234 total)",
		"Energy Shield: 1234 ^8 (ES takes double damage from chaos)", "= 1234 ^8maximum survivable enemy damage (approximate)",
		"\t123 ^2Life ^7Loss Prevented", "^8=^7 500^8 (Base Damage)^7 * 0.7500^8 (Damage taken as Fire)",
		"Unaffected by Life Regen", "Mana through MoM: 500", "20% percent of Armour applies", "Fire To Cold Max Resistance Conversion",
		"x Taken: 1.200", "= 12.34 per second ^8", " M is the multiplier and E is the exponent", "(M= 1.5 for ele)(E= 0.20 for ele)",
		"Energy Shield", "Energy Shield:", "Energy Shield: 1234", "Life: 1234", "Total Pool: 1234", "Shared Guard charge",
		-- the offence side, first half: the cost of a skill, its resource glued into the frame and keyed
		-- finished; a reason after its code without brackets; a word PoB fills in (a hand, a name); the
		-- words between the codes of a line
		"0.35 ^8(base mana/s cost)", "x 0.95 ^8(increased/reduced life cost)", "/ 1.10 ^8(runic ward cost efficiency)",
		"+ 15 ^8(additional ES cost)", "= 50 ^8(total soul cost)", "x 0.50 ^8(30% paid for with life)",
		"= 5 ^8trauma", "= 2.50 ^8trauma per second",
		"Totems Summoned: 3 ^8(overridden from the Configuration tab)", "Enemy evasion: 5000",
		"Max Damage comes from Main Hand", "All ailment stacks comes from Off Hand",
		"Rain of Arrows: 100% attack time per add. projectile", "50% to Lightning",
		"12.5% ^8chance of^7 2.0m ^8base radius resulting in^7 2.5m ^8final radius", "On average, the radius is 2.50m",
		"25 ^8(base Physical damage)^7 * 10.00 ^8(current trauma)^7 = 250.00 Physical damage",
		"^8Note: modifiers to attack speed also affect reload speed", "Cannot chain", "All targets", "Trauma", "ES/s",
		"  2m:    85% ^8(current config)", "Heartbound Loop base damage: 100",
		-- the offence side, second half: a line whose colour codes split it, matched whole with the codes
		-- dropped; a reason with numbers put into it; a frame PoB fills a skill's name, a hand or a
		-- resource into, keyed finished; a bracket that spans two lines
		"^8(Raw ailment DPS is ^xFF0000overcapped ^8by^7 1234 ^8:^7 56.7%^8)",
		"Resulting ailment effect ^8(with a ^720% ^8Bleed on the enemy)^7",
		"x 1.30 ^8(30% Surpassing chance to cause an Aftershock)", "1 + (0.50 ^8(fist of war damage multiplier)",
		"x 0.60) ^8(ancestral empowerment uptime ratio)", "100% ^8(Ancestral Uptime)", "x 1.20 ^8(cast rate)",
		"/ 0.50, 1) ^8(fist of war cooldown)", "(5 + 5) ^8(base from main weapon)",
		"max(0.50, 4.00s / 5) ^8max(attack time, detonation time / limit)", "1 / (0.50 + 4.00) ^8(hit time + cooldown)",
		"^8(This is the lowest movement speed you will reach while using this skill,",
		"^8subject to acceleration and deceleration)", "50% ^8(movement speed penalty from using skill)",
		"You can't deal Chaos damage", "Total base DPS per Poison:", "Average DPS for all Ignites:",
		"Regular Hit Chill buildup", "Crit Shock buildup", "Average Bleed buildup",
		"If hitting constantly, your average strongest ailment currently achieves ^750.00%^7 of its max damage",
		"x 0.35 ^8(mine laying speed)", "x 2.00 ^8(full unleash speed)", "10.00% more damage taken ^8(base magnitude)",
		"= 12.00% more damage taken", "(minimum: 0.35s, maximum: 1.20s)",
		"= 0.35s (note that for effects that care about duration this is ignored)",
		"x 1.50 ^8(cull against rare enemy)", "100 ^8(critical cull against Unique enemy)", "Both weapons:",
		"80.00% ^8(main hand)", "75.00% ^8(off hand)", "78.50% ^8(average)", "x 1.20 ^8(MH impale damage multiplier)",
		"min( (1 / 2.00) ^8(second per attack)", "x 2.00 ^8(1 + 0.50 + 0.25 multiplier from 30% chance to deal double damage and 10% chance to deal triple damage)",
		"= 100.00% ^8(override)", "50% (averaging <= 5 applications)",
		-- triggered skills: a frame keyed finished for the event a meta gem gains Energy from; what
		-- PoB puts into a frame looked up as a piece, a list joined with commas piece by piece; the
		-- message of a meta gem, with the name of the skill that triggers it
		"^81.50 Shocks per second, 30.00 base Energy each (Monster Power)",
		"^8(frozen for 0.30s, each Freeze adds 30% to the Freeze threshold for 0.3s, stacking)",
		"^8(3 whole metres of a 3.20m roll, 1.50 rolls per second)",
		"x 2.50 ^8(Critical Hits per second)", "100.00 ^8(base Energy per Critical Hit from Spark)",
		"= 100.00 ^8(Energy per Critical Hit, rounded down to 0.01)",
		"/ 3 ^8(Critical Hits to reach 100 maximum Energy)",
		"/ 3.50 ^8(average Critical Hits to reach 100 maximum Energy, 30% chance per skill to consume half its cost, 20% chance per skill to refund half of the Energy spent)",
		"/ 2.00 ^8(Elemental Ailments to reach 100 Energy per trigger, keeping unspent Energy)",
		"1 / 0.500s ^8(cooldown, rounded up to nearest server tick)",
		"/ 4.000s ^8(Elemental Invocation cooldown)",
		"0.20 ^8(hard override of cooldown of Cast on Critical)",
		"Cast on Critical has no base cooldown or cooldown override",
		"^8(extra ICDR of 25% would reach next breakpoint)",
		"1 / (0.500 * 0.80) ^8(20% chance to not consume cooldown)",
		"2.50 ^8(Spark cast rate)", "1 / (0.50 + 0.20) ^8(Flammability cast time, then Hexblast once the curse applies)",
		"x 50.00% ^8(Fiery Explosion chance, Str / total attributes)",
		"^xFFC470Cast on Shock's Trigger: Spark", "Cast on Block Trigger",
		"x 1.20 ^8(Sunder effective hit chance for skills that hit with both weapons)",
		"x 85.00% ^8(Sunder hit chance)", "x 25.00% ^8(Sunder crit chance)",
		"No Cast on Critical Triggering Skill Found",
		-- a line with a colour code behind every number, keyed whole: each number gets its colour back;
		-- what follows a label through a key with a number; a piece PoB puts a colour code into
		-- itself; lines PoB joins from its literals and a name
		"^8Life recovered: ^71000 ^8(^7500^8 instantly, plus ^7250 ^8over^7 3.00s^8, and an additional ^7250 ^8over subsequent ^76.00s^8)",
		"^8Mana recovered: ^7700 ^8instantly", "^x7F7F7FRecovers ^x50AE30123 ^x7F7F7FLife instantly",
		"^7Requires: Level 45", "^x7F7F7FCan Store ^73 ^x7F7F7FUse (150 Souls)",
		"^x7F7F7FPhysical Damage: ^xFF7700100-150 (12.3 DPS)",
		"Tip: Press Ctrl+D in the Items tab to disable the display of stat differences.",
		"^8You can switch attributes quicker by holding hotkeys while allocating:\n^xFF7755\"1\" or \"I\" for Intelligence, ^xBBBBBB\"2\" or \"S\" for Strength, ^x77AAFF\"3\" or \"D\" for Dexterity\n\n^x88AA88Right-click ^8an allocated node to toggle attribute types or to set an\nunallocated node to your last used attribute",
		"Set 1:", "^x88AA88Fireball (and 2 socketed supports)", "^7Sorting... (37%)",
		"^x7F7F7FLevel: 1 to 5", "^7Allocating Chaos Inoculation changes nothing.", "^7Average Damage only:",
		-- the notes a breakdown table makes of a modifier's tags
		"^7Condition: Low Life, +2 per 10 Str, Skill type: Melee", "Enemy Condition: Not Poisoned",
		"per 5 Frenzy Charge", "+1 + 2 per Frenzy Charge", "10% + 5 per 10 Str", "25% of Life", "10% + 25% of Armour",
		"If Devotion >= 150", "If enemy Distance <= 20", "Skill: Summon Skeletons / Raise Zombie", "Skill type: Not Melee / Ranged Attack",
		"When in slot #1", "Buff, Debuff, Global", "Limited to -90%", "per Strategic Embankments", "If Frenzy Charges >= Frenzy Charges Max",
		"If Affinity Itemattack >= 2",
		"+25% of enemy Life", "per 10 parent Tribute", "Base flag: duration", "Gem tag: Lightning / Cold",
		"Condition: Effective, per 10 Str", "Skill type: Channel, Condition: Combat, per 5 Power Charge",
		-- lines of the boss type tooltip, a jewel socket's line, a boss skill's note
		"Bosses' damage is monster damage scaled to an average damage of their attacks",
		"This is divided by 4.40 to represent 4 damage types + some (40% as much) ^xD02090chaos",
		"\t+50% to enemy Elemental Resistances", "\t^7142% of monster Armour", "\t64% of monster ^x33FF77Evasion", "\t30% penetration",
		"Guardian / Pinnacle Boss adds the following modifiers:", "\t^770% less to enemy Damage taken",
		"^x7F7F7FSocketed Jewel Effect:    +10%", "The Uber variant has 10 ^xB97123Fire^7 penetration (Applied on Pinnacle And Uber)",
		-- texts drawn straight to the screen: the title bar, a message box line by line, the compare tab
		"Current build:  Unnamed build", "\n^xFF7700Warning: ^7Developer Mode active!\nThe program is currently running in developer\nmode, which is not intended for normal use.",
		"No update available\nYou are running the latest version.", "^7Click ^x33FF77Import...^7 above to import a build to compare against.",
		"^7-- Jewels --", "^7Compare Power Report", "^7Metric:", "^xBBBBBBMissing slot", "Sorting 37", "500\nEnemy Hit", "^7No configuration options to display.",
		-- the base and the affix of a magic item's name, which PoB's item bases let translate() put
		-- together at run time (data.itemBases, which this probe does not load: the self-test checks it)
		"Grand Life Flask", "of the Chemist",
		-- the compare tab: a gem only one of the builds has, a gem both have with its level and
		-- quality, the lines of an item shown in full, a modifier only one of the items has
		"^xFF3030- Spark^7", "^x33FF77+ ^x8888FFSpark^7 20/0", "^x33FF77+ ^x8888FFCast on Critical^7 1", "^x8888FFSpark^7 20/0",
		"^x33FF77+ +10 to Strength", "^x33FF77> Adds 5 to 10 Physical Damage to Attacks", "^xFF3030< +25% to Cold Resistance",
		"^x33FF77+ 12% increased Attack Speed",
		"^x7F7F7FArmour: ^x8888FF123", "^x7F7F7FPhys DPS: ^x8888FF12.3", "^x7F7F7FLife: ^x8888FF260 ^x7F7F7F(5.0s)", "^x7F7F7FCharges: ^x8888FF10/75",
		"^8(empty)", "^xFF3030Corrupted", "^7Hypnotic Silk Robe", "^7Mace Strike (Weapon 1)", "Weapon 1 Swap:", "Calc Mode:", "Minion Skill Stat Set:",
		-- the sidebar names the main skill's weapon set, and a flask's rows without their codes
		"^7Main Skill: Set 1", "^7Main Skill: Sets 1, 2", "Life: 260 (5.0s)", "Mana: 700 (3.5s)", "Charges: 10/75", "Evasion: 1234", "Runic Ward: 88",
		-- the anoint popup of the items tab: its button, the enchantment the amulet gets, the header
		-- and the two "changes nothing" reasons of its tooltip, the power report's cell, and the
		-- emotion filters and sort entries of its list of notables
		"Anoint Maximum Block", "Remove Maximum Block", "No Anoint", "Anoint", "Allocates Maximum Block",
		"^7Anointing Maximum Block will give you: ", "Anointing Maximum Block changes nothing.",
		"^7Anointing Maximum Block changes nothing because this node is already allocated on the tree.",
		"Anointing Maximum Block changes nothing because this node is already anointed.",
		"Anointing nothing will give you: ", "Allocating Maximum Block will give you: ", "Allocating Maximum Block changes nothing.",
		"Emotions: ", "Distilled Ire", "Distilled Contempt", "Distilled Ferocity", "Distilled Melancholy", "Sort by Name", "Sort by Full DPS", "Sort by Stat",
		"Contempt", "Ferocity", "Melancholy",  -- the bare emotion names of a node's anoints
		"One Handed Melee", "Two Handed Melee", "No league",  -- the item DB's field-kept drop-downs
		"Sort by Name",
		"Sort by Full DPS",
		"Sort by Combined DPS",
		"Sort by Hit DPS",
		"Sort by Impale + Hit DPS",
		"Sort by Average Hit",
		"Sort by Attack/Cast Speed",
		"Sort by DoT DPS",
		"Sort by Bleed DPS",
		"Sort by Ignite DPS",
		"Sort by Poison DPS",
		"Sort by Life",
		"Sort by Life regen",
		"Sort by Life leech",
		"Sort by Armour",
		"Sort by Evasion",
		"Sort by Energy Shield",
		"Sort by Recoverable ES",
		"Sort by Energy Shield regen",
		"Sort by Energy Shield leech",
		"Sort by Mana",
		"Sort by Mana regen",
		"Sort by Mana leech",
		"Sort by Runic Ward",
		"Sort by Spirit",
		"Sort by Strength",
		"Sort by Dexterity",
		"Sort by Intelligence",
		"Sort by Total Attributes",
		"Sort by Melee avoid chance",
		"Sort by Spell avoid chance",
		"Sort by Projectile avoid chance",
		"Sort by Effective Hit Pool",
		"Sort by Eff. Maximum Hit Taken",
		"Sort by Physical Max Hit",
		"Sort by Lightning Max Hit",
		"Sort by Cold Max Hit",
		"Sort by Fire Max Hit",
		"Sort by Chaos Max Hit",
		"Sort by Taken Phys dmg",
		"Sort by Taken Lightning dmg",
		"Sort by Taken Cold dmg",
		"Sort by Taken Fire dmg",
		"Sort by Taken Chaos dmg",
		"Sort by Crit Chance",
		"Sort by Crit Multiplier",
		"Sort by Bleed Chance",
		"Sort by Freeze Chance",
		"Sort by Ignite Chance",
		"Sort by Shock Chance",
		"Sort by Move speed",
		"Sort by Light Radius",
		"Sort by Block Chance",
		"Sort by Spell Block Chance",
		"Sort by Spell Suppression Chance",
		"Sort by Rarity of Items found",
		"Standard", "Dawn of the Hunt", "Rise of the Abyssal", "Fate of the Vaal", "Runes of Aldur", "Conquerors of Wraeclast",  -- the league names of the item DB and the trade query
		"(Highest) Stat Value", "Stat Value / Price", "(Lowest) Price", "(Highest) Weighted Sum",  -- the trade query's item sort entries
		"Sort by Minion Physical Max Hit", "Sort by Minion Taken Phys dmg", "Sort by Minion Crit Chance", "Sort by Minion Move speed",  -- the generated Minion sort entries
		"Body Armour: Armour/Evasion", "Body Armour: Armour/Evasion/Energy Shield", "Boots: Evasion/Energy Shield", "Jewel: Radius", "Jewel: Timeless",  -- the craft popup type entries
		"Shrouded Mail (+(20-25)% to Cold Resistance)", "Two-Stone Ring (+(12-16)% to Fire and Cold Resistances)", "Ornate Buckler (Grants Skill: Parry)", "Montante (Bejewelled)", "Runeforged Grasping Mail (Can roll Ring Modifiers)", "Runeforged Kalguuran Forgehammer (Has 3 Sockets)", "Montante ((15-20)% increased Area of Effect for Attacks)", "Runeforged Sacrificial Regalia (+1 to Level of all Corrupted Skill Gems)",  -- the base drop-down distinction labels
		"New Item", "-1 Prefix Modifier allowed", "+1 Suffix Modifier allowed", "Grants Skill: Level (1-20) Cast on Elemental Ailment", "Tip: Hold Shift to display a tooltip for the granted skill.",  -- the craft popup preview
		"Temporary Minion Skills have +(1-2) to Limit of Minions summoned",  -- the runemastered body armour implicit
		"Adonia rose with eyes afire, emanating a ghastly aura, and", "broke off a carving from the wall of the Throne Room.", "\"You think me powerless without my wand? Insult me again!\"", "+(1-11) to Maximum Power Charges", "Ezomyte Wand",  -- the Adonia flavours, its power-charge mod and base
		"Drops from Zarokh, the Temporal", "Drops from Arbiter of Ash in The Burning Monolith", "No longer obtainable",
		"Source: Drops from ^xAF6025Arbiter of Ash^x88FFFF in ^xD0D0D0The Burning Monolith^x88FFFF",  -- the drawn source line with its codes "After the fires, in the depths of the Winter of the World, all life in the Vastiri banded together. Whether serpent, hyena, human, or golem, hated enemies clasped hand to claw, built refuge, and fought side by side against the Abyssals. Thus, the Third Pact was born.",  -- the source lines and a flavour text
		"Add a note for this item slot",  -- the item slot note placeholder
		-- a sentence that only begins with a verb of the anoint popup must stay English
		"Remove a random Ailment when you start Sprinting",
	}) do
		log("%q\n  -> %q", text, translate(text))
	end
end)
log(ok and "done" or ("ERROR: " .. tostring(err)))
out:close()
Exit()
