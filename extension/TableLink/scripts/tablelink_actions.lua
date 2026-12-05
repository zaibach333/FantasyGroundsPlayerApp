--
-- TableLinkActions: performs actions for player devices on the host.
--
-- A device asks for an action by kind ("attack", "skill", "cast"...) plus the
-- actor and the sheet node it came from. We call the ruleset's own perform
-- functions with no drag info, exactly what clicking the sheet button does, so
-- modifiers, effects, advantage, targets, damage and Requested Rolls all work
-- as usual.
--
-- Targets: a device can drop an action on one or more combat tracker entries.
-- While the action runs, those targets replace the actor's CT targets for
-- every targeting lookup (TargetingManager.getFullTargets, used by
-- ActionsManager and by 5E's spell action queue), and are also handed to
-- ActionsManager.actionDirect as pre-targeted groups. The actor's real CT
-- targets are left untouched.
--
-- Impersonation: the roll's source is the character, so chat shows the
-- character's name and portrait. We also tag the description with the device
-- name ("[via Ruven's tablet]") and keep the result visible to everyone even
-- when the host hides GM rolls. 5E runs spell actions as a queue (attack, then
-- damage after the result lands), so we remember the device per actor for a
-- short while and tag those follow-up rolls too.
--
-- Physical dice: a device can ask to enter its own dice results. Its rolls
-- then go to the manual roll window instead of the 3D dice, and TableLinkRR
-- forwards the entry to the device to fill in.
--

local _tCtx = nil;               -- { sActor, sDevice, tTargets, bManual } while performing a device action
local _tRecent = {};             -- actor path -> { sActor, sDevice, bManual, nTime }
local RECENT_SECONDS = 20;
local fOriginalActionDirect = nil;
local fOriginalRoll = nil;
local fOriginalCreateMessage = nil;
local fOriginalGetFullTargets = nil;

-- Is fn available on a ruleset script? Undefined globals are just nil in Lua.
local function has(tScript, sFn)
	if tScript == nil then
		return false;
	end
	local bOK, v = pcall(function() return tScript[sFn]; end);
	return bOK and v ~= nil;
end

local _tKinds = {};              -- kind -> { fn = function(rActor, tCmd), supported = function() }

-- NPC record lists whose entries are parsed into rollable abilities (5E).
local NPC_POWER_LISTS = { "traits", "actions", "bonusactions", "reactions", "legendaryactions", "lairactions", "innatespells", "spells" };

-------------------------------------------------------------------------------
-- Init
-------------------------------------------------------------------------------

function start()
	if ActionsManager and ActionsManager.actionDirect and not fOriginalActionDirect then
		fOriginalActionDirect = ActionsManager.actionDirect;
		ActionsManager.actionDirect = TableLinkActions.actionDirectOverride;
	end
	if ActionsManager and ActionsManager.roll and not fOriginalRoll then
		fOriginalRoll = ActionsManager.roll;
		ActionsManager.roll = TableLinkActions.rollOverride;
	end
	if ActionsManager and ActionsManager.createActionMessage and not fOriginalCreateMessage then
		fOriginalCreateMessage = ActionsManager.createActionMessage;
		ActionsManager.createActionMessage = TableLinkActions.createActionMessageOverride;
	end
	if TargetingManager and TargetingManager.getFullTargets and not fOriginalGetFullTargets then
		fOriginalGetFullTargets = TargetingManager.getFullTargets;
		TargetingManager.getFullTargets = TableLinkActions.getFullTargetsOverride;
	end
	TableLinkActions.registerStandardKinds();
end

function registerKind(sKind, fn, fSupported)
	_tKinds[sKind] = { fn = fn, supported = fSupported or function() return true; end };
end

function isKindSupported(sKind)
	local t = _tKinds[sKind];
	return t ~= nil and t.supported();
end

function getSupportedKinds()
	local tOut = {};
	for sKind, _ in pairs(_tKinds) do
		if TableLinkActions.isKindSupported(sKind) then
			table.insert(tOut, sKind);
		end
	end
	table.sort(tOut);
	return tOut;
end

function describeSupport()
	return table.concat(TableLinkActions.getSupportedKinds(), ", ");
end

-------------------------------------------------------------------------------
-- Hooks
-------------------------------------------------------------------------------

local function now()
	local bOK, n = pcall(function() return os.time(); end);
	return (bOK and type(n) == "number") and n or 0;
end

local function actorPath(rActor)
	if not rActor then
		return "";
	end
	return ActorManager.getCreatureNodeName(rActor) or "";
end

-- The device context for a roll made by rSource: the action being performed
-- right now, or a recent device action by the same actor (queued follow-ups).
function getDeviceContext(rSource)
	local sActor = actorPath(rSource);
	if sActor == "" then
		return nil;
	end
	if _tCtx and _tCtx.sActor == sActor then
		return _tCtx;
	end
	local t = _tRecent[sActor];
	if t and (now() - t.nTime) <= RECENT_SECONDS then
		return t;
	end
	return nil;
end

local function buildTargetGroups(sDragType, tTargets)
	local sTargeting = nil;
	if GameManager and GameManager.getActionProperty then
		sTargeting = GameManager.getActionProperty(sDragType, "sTargeting");
	end
	if not sTargeting then
		return nil; -- this action type doesn't use targets (skills, checks...)
	end
	if sTargeting == "each" and #tTargets > 1 then
		local tGroups = {};
		for _, rTarget in ipairs(tTargets) do
			table.insert(tGroups, { rTarget });
		end
		return tGroups;
	end
	return { tTargets };
end

function actionDirectOverride(rActor, sDragType, rRolls, vPreTargeted)
	if _tCtx and _tCtx.tTargets and not vPreTargeted and rRolls and actorPath(rActor) == _tCtx.sActor then
		local bSelf = (#rRolls == 1) and rRolls[1] and rRolls[1].bSelfTarget;
		if not bSelf then
			vPreTargeted = buildTargetGroups(sDragType, _tCtx.tTargets);
		end
	end
	return fOriginalActionDirect(rActor, sDragType, rRolls, vPreTargeted);
end

function getFullTargetsOverride(rActor, ...)
	if _tCtx and _tCtx.tTargets and actorPath(rActor) == _tCtx.sActor then
		local tCopy = {};
		for _, rTarget in ipairs(_tCtx.tTargets) do
			table.insert(tCopy, rTarget);
		end
		return tCopy;
	end
	return fOriginalGetFullTargets(rActor, ...);
end

function rollOverride(rSource, vTargets, rRoll, bMultiTarget)
	local tDev = rRoll and TableLinkActions.getDeviceContext(rSource);
	if tDev then
		-- Mark the roll; the "[via device]" tag goes on its chat message, never
		-- on rRoll.sDesc: rulesets read data back from the description (5E
		-- effects are encoded there, and a tag would corrupt "DMG: 2d6").
		rRoll.sTableLink = tDev.sDevice;
		if tDev.bManual and TableLinkActions.canEnterManually(rRoll) then
			if DiceManager and DiceManager.onPreEncodeRoll then
				DiceManager.onPreEncodeRoll(rRoll);
			end
			rRoll.sTableLinkManual = tDev.sDevice;
			if bMultiTarget then
				ManualRollManager.addRoll(rRoll, rSource, vTargets);
			else
				ManualRollManager.addRoll(rRoll, rSource, { vTargets });
			end
			return;
		end
	end
	return fOriginalRoll(rSource, vTargets, rRoll, bMultiTarget);
end

-- Rolls with plain dice can be typed in; dice expressions (4d6d1...) and dice
-- tower rolls can't.
function canEnterManually(rRoll)
	if not (ManualRollManager and ManualRollManager.addRoll) then
		return false;
	end
	if rRoll.bTower or not rRoll.aDice or rRoll.aDice.expr or #rRoll.aDice == 0 then
		return false;
	end
	if OptionsManager and OptionsManager.isOption and OptionsManager.isOption("MANUALROLL", "on") then
		return false; -- the ruleset already sends every roll to the manual window
	end
	return true;
end

-- Device rolls stay visible to players even if the host hides GM rolls
-- (option "Show GM rolls" off); explicitly secret rolls stay secret.
function createActionMessageOverride(rSource, rRoll, ...)
	local rMessage = fOriginalCreateMessage(rSource, rRoll, ...);
	if rMessage and rRoll and (rRoll.sTableLink or "") ~= "" then
		local sTag = string.format("[via %s]", rRoll.sTableLink);
		if not tostring(rMessage.text or ""):find(sTag, 1, true) then
			rMessage.text = tostring(rMessage.text or "") .. " " .. sTag;
		end
		if not TableLinkActions.isTrue(rRoll.bSecret) then
			rMessage.secret = false;
		end
	end
	-- FGU strips the dice from the copy of a chat message that receive
	-- callbacks get (only "hasdice" is left), so keep them here for the chat mirror.
	if rMessage and TableLinkExport and TableLinkExport.rememberMessageDice then
		pcall(TableLinkExport.rememberMessageDice, rMessage);
	end
	return rMessage;
end

function isTrue(v)
	return v == true or v == 1 or v == "1" or v == "true";
end

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

local function resolveTargets(tPaths)
	local tTargets = {};
	for _, sPath in ipairs(tPaths or {}) do
		local rTarget = ActorManager.resolveActor(sPath);
		if rTarget then
			table.insert(tTargets, rTarget);
		end
	end
	return tTargets;
end

function cmdPerform(tCmd)
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	if not rActor then
		return false, "unknown actor: " .. tostring(tCmd.actor);
	end
	local tKind = _tKinds[tCmd.kind or ""];
	if not tKind or not tKind.supported() then
		return false, "action not supported in this ruleset: " .. tostring(tCmd.kind);
	end
	local tTargets = resolveTargets(tCmd.targets);
	local sActor = actorPath(rActor);
	_tCtx = {
		sActor = sActor,
		sDevice = TableLinkActions.cleanDeviceName(tCmd.device),
		tTargets = (#tTargets > 0) and tTargets or nil,
		bManual = TableLinkActions.isTrue(tCmd.manual),
	};
	_tRecent[sActor] = { sActor = sActor, sDevice = _tCtx.sDevice, bManual = _tCtx.bManual, nTime = now() };
	-- Desktop modifier buttons the device chose (5E: ADV, DIS, PLUS2, MINUS2,
	-- PLUS5, MINUS5). FGU clears each key when a roll reads it; anything still
	-- set afterwards is cleared so it can't leak into the GM's next roll.
	local tKeys = TableLinkActions.setModifierKeys(tCmd.keys);
	local bOK, vResult, sErr = pcall(tKind.fn, rActor, tCmd);
	TableLinkActions.clearModifierKeys(tKeys);
	_tCtx = nil;
	if not bOK then
		return false, tostring(vResult);
	end
	if vResult == false then
		return false, sErr or "action failed";
	end
	return true;
end

function setModifierKeys(tKeys)
	local tSet = {};
	if type(tKeys) ~= "table" or not (ModifierManager and ModifierManager.setKey) then
		return tSet;
	end
	for _, sKey in ipairs(tKeys) do
		if type(sKey) == "string" and sKey:match("^[A-Z0-9_]+$") and #tSet < 8 then
			ModifierManager.setKey(sKey, true);
			table.insert(tSet, sKey);
		end
	end
	return tSet;
end

function clearModifierKeys(tKeys)
	for _, sKey in ipairs(tKeys or {}) do
		if ModifierManager.getRawKey and ModifierManager.getRawKey(sKey) then
			ModifierManager.setKey(sKey, false);
		end
	end
end

function cleanDeviceName(s)
	s = tostring(s or "device"):gsub("[%[%]\r\n]", ""):sub(1, 40);
	if s == "" then
		s = "device";
	end
	return s;
end

-- The actor's combat tracker entry. While a character is shapeshifted with the
-- Polymorphism extension, its entry is the form's, which points back to the
-- character through "polymorphism_originator".
function getActorCTNode(rActor)
	local nodeCT = ActorManager.getCTNode(rActor);
	if nodeCT then
		return nodeCT;
	end
	local sActor = actorPath(rActor);
	if sActor ~= "" and CombatManager and CombatManager.getCombatantNodes then
		for _, v in pairs(CombatManager.getCombatantNodes()) do
			if DB.getValue(v, "polymorphism_originator", "") == sActor then
				return v;
			end
		end
	end
	return nil;
end

-- Forms a character can take with the Polymorphism extension (only when it's
-- loaded): journals "shape_info" { actor, filters = { "Wild Shape", ... } }.
-- The forms themselves are on the character (polymorphism.* entries), which
-- devices already have.
function cmdShapeInfo(tCmd)
	if not (PolymorphismManager and PolymorphismManager.buildPolyFilterList) then
		return false, "the Polymorphism extension isn't loaded";
	end
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	local nodeChar = rActor and ActorManager.getCreatureNode(rActor);
	if not nodeChar then
		return false, "unknown actor";
	end
	local bOK, tFilters = pcall(PolymorphismManager.buildPolyFilterList, nodeChar, not ActorManager.isPC(rActor));
	TableLink.emit({ type = "shape_info", actor = actorPath(rActor), filters = (bOK and type(tFilters) == "table") and tFilters or {} });
	return true;
end

-- Sets the actor's combat tracker targets (shown on the map like normal targeting).
function cmdSetTargets(tCmd)
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	if not rActor then
		return false, "unknown actor";
	end
	local nodeCT = TableLinkActions.getActorCTNode(rActor);
	if not nodeCT then
		return false, "actor is not in the combat tracker";
	end
	TargetingManager.clearCTTargets(nodeCT);
	for _, sPath in ipairs(tCmd.targets or {}) do
		local nodeTarget = DB.findNode(sPath);
		if nodeTarget then
			TargetingManager.addCTTarget(nodeCT, nodeTarget);
		end
	end
	return true;
end

-- Speak in chat as the character.
function cmdChat(tCmd)
	local sText = tostring(tCmd.text or "");
	if sText == "" then
		return false, "empty message";
	end
	local rActor = nil;
	if (tCmd.actor or "") ~= "" then
		rActor = ActorManager.resolveActor(tCmd.actor);
	end
	local msg;
	if rActor and ChatManager.createBaseMessage then
		msg = ChatManager.createBaseMessage(rActor);
	else
		msg = { sender = TableLinkActions.cleanDeviceName(tCmd.device) };
	end
	msg.font = (tCmd.emote and "emotefont") or "chatfont";
	msg.mode = (tCmd.emote and "emote") or "chat";
	msg.text = sText;
	Comm.deliverChatMessage(msg);
	return true;
end

-- Take an item (or some of a stack) from the party sheet's inventory.
-- CoreRPG's item transfer moves it: the party count goes down or the entry is
-- removed, and a "[Party] -> [Ruven]" line is posted to chat.
function cmdTakeItem(tCmd)
	local sSource = tostring(tCmd.source or "");
	if not sSource:match("^partysheet%.treasureparcelitemlist%.[^%.@]+$") then
		return false, "only party sheet items can be taken";
	end
	local nodeSource = DB.findNode(sSource);
	if not nodeSource then
		return false, "that item is no longer on the party sheet";
	end
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	local nodeActor = rActor and ActorManager.getCreatureNode(rActor);
	if not nodeActor then
		return false, "unknown actor";
	end
	if not (ItemManager and ItemManager.addItemToList) then
		return false, "item transfer not supported in this ruleset";
	end
	local sList = "inventorylist";
	if ItemManager.getTargetInventoryListPath then
		sList = ItemManager.getTargetInventoryListPath(nodeActor, "item") or sList;
	end
	local nHave = DB.getValue(nodeSource, "count", 1);
	if nHave < 1 then
		nHave = 1;
	end
	local nCount = math.floor(tonumber(tCmd.count) or 1);
	nCount = math.max(1, math.min(nCount, nHave));
	ItemManager.addItemToList(DB.getPath(nodeActor, sList), "item", nodeSource, nCount >= nHave, nCount);
	return true;
end

-- The texts FGU's own sheet shows next to action buttons, so devices can
-- label them ("1d8+3", "Melee +5", "Dex DC 13"). Journals an "action_texts"
-- event { actor, texts = { [node path or path#part] = text } }.
function cmdActionTexts(tCmd)
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	local nodeActor = rActor and ActorManager.getCreatureNode(rActor);
	if not nodeActor then
		return false, "unknown actor";
	end
	local tTexts = {};
	local function put(sKey, fn, ...)
		local bOK, s = pcall(fn, ...);
		if bOK and type(s) == "string" and s ~= "" then
			tTexts[sKey] = (s:gsub("[\r\n]+", " + "));
		end
	end
	-- Power/spell/feature actions
	for _, nodePower in ipairs(DB.getChildList(nodeActor, "powers")) do
		for _, nodeAction in ipairs(DB.getChildList(nodePower, "actions")) do
			local sPath = DB.getPath(nodeAction);
			if has(PowerActionManagerCore, "getActionText") then
				put(sPath, PowerActionManagerCore.getActionText, nodeAction, {});
			elseif has(PowerManager, "getActionText") then
				put(sPath, PowerManager.getActionText, nodeAction, { sType = DB.getValue(nodeAction, "type", "") });
			end
			-- Older 5E cast actions with their save on the cast action
			if DB.getValue(nodeAction, "type", "") == "cast" and DB.getValue(nodeAction, "savetype", "") ~= ""
					and has(PowerManager, "getSaveActionData") and has(PowerManager, "evalAction") then
				put(sPath .. "#save", function()
					local rAction = PowerManager.getSaveActionData(nodeAction);
					PowerManager.evalAction(rActor, nodePower, rAction);
					return string.format("%s DC %d", StringManager.capitalize(rAction.save:sub(1, 3)), rAction.savemod or 0);
				end);
			end
		end
	end
	-- Weapons (5E)
	for _, nodeWeapon in ipairs(DB.getChildList(nodeActor, "weaponlist")) do
		local sPath = DB.getPath(nodeWeapon);
		if has(CharWeaponManager, "getAttackBonus") then
			put(sPath .. "#attack", function()
				return string.format("%+d", (CharWeaponManager.getAttackBonus(rActor, nodeWeapon)));
			end);
		end
		if has(CharWeaponManager, "buildDamageString") then
			put(sPath .. "#damage", CharWeaponManager.buildDamageString, rActor, nodeWeapon);
		end
	end
	TableLink.emit({ type = "action_texts", actor = actorPath(rActor), texts = tTexts });
	return true;
end

-- Rollable abilities parsed from an NPC's text (5E): journals an
-- "actor_actions" event { actor, powers = { [power path] = { {type,label}... } } }.
function cmdActorActions(tCmd)
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	local nodeActor = rActor and ActorManager.getCreatureNode(rActor);
	if not nodeActor then
		return false, "unknown actor";
	end
	if not (PowerManager and PowerManager.parseNPCPowerDesc) then
		return false, "NPC abilities not supported in this ruleset";
	end
	local tPowers = {};
	for _, sList in ipairs(NPC_POWER_LISTS) do
		for _, nodePower in ipairs(DB.getChildList(nodeActor, sList)) do
			local bOK, tAbilities = pcall(PowerManager.parseNPCPowerDesc, nodePower);
			if bOK and type(tAbilities) == "table" and #tAbilities > 0 then
				local sDesc = DB.getValue(nodePower, "desc", ""):gsub("’", "'"):gsub("–", "-");
				local tOut = {};
				for _, tAbility in ipairs(tAbilities) do
					local sLabel = "";
					if tAbility.startpos and tAbility.endpos then
						sLabel = sDesc:sub(tAbility.startpos, tAbility.endpos - 1);
					end
					table.insert(tOut, { type = tostring(tAbility.type or ""), label = StringManager.trim(sLabel) });
				end
				tPowers[DB.getPath(nodePower)] = tOut;
			end
		end
	end
	TableLink.emit({ type = "actor_actions", actor = actorPath(rActor), powers = tPowers });
	return true;
end

-------------------------------------------------------------------------------
-- Action kinds. Each is enabled only when the ruleset has the functions it
-- calls, so this stays ruleset-generic: 5E (and rulesets built on it) get
-- everything; plain CoreRPG gets dice, power actions and chat.
-------------------------------------------------------------------------------

local function findNode(tCmd)
	local node = DB.findNode(tCmd.node or "");
	if not node then
		error("record not found: " .. tostring(tCmd.node));
	end
	return node;
end

-- Is this node inside the actor's own record? (A device can only use its own sheet.)
-- 5E's PowerManager.convertParseAbilityToAction gained an actor argument:
-- (rActor, nodePower, tAbility) now, (nodePower, tAbility) in older rulesets.
-- Lua can't ask a function how many arguments it takes, so try the current
-- form, then the older one; a real action has a type.
function npcAbilityToAction(rActor, nodePower, tAbility)
	local function valid(bOK, r)
		return bOK and type(r) == "table" and r.type ~= nil and r or nil;
	end
	return valid(pcall(PowerManager.convertParseAbilityToAction, rActor, nodePower, tAbility))
		or valid(pcall(PowerManager.convertParseAbilityToAction, nodePower, tAbility));
end

local function checkOwnNode(rActor, sNodePath)
	local sActor = ActorManager.getCreatureNodeName(rActor) or "";
	if sActor == "" or sNodePath:sub(1, #sActor + 1) ~= (sActor .. ".") then
		error("record does not belong to the actor: " .. tostring(sNodePath));
	end
end

-- How a skill record is rolled (see the "skill" kind).
function getSkillStyle(nodeSkill)
	if DB.getType(DB.getPath(nodeSkill, "characteristic")) or DB.getType(DB.getPath(nodeSkill, "characteristicDM")) then
		return "named";
	end
	if has(ActionSkill, "performPCRoll") and DB.getValue(nodeSkill, "label", "") ~= "" then
		return "pc";
	end
	return "node";
end

-- Traveller (MGT2) weapons: the attack roll is built by the sheet window, so we
-- rebuild it the same way from the stored "attack" total.
function isTravellerWeapon()
	return has(ActionRange, "addWeaponRangeData") and has(WeaponTraits, "parse") and has(DiceRollManager, "getActorDice");
end

function performTravellerAttack(rActor, node)
	local sName = DB.getValue(node, "name", "");
	local sRange = DB.getValue(node, "range", "");
	local nTotal = DB.getValue(node, "attack", 0);
	local sAttribute = DB.getValue(node, "characteristic", "");
	local nodeChar = ActorManager.getCreatureNode(rActor);
	local nCombatStatDM = 0;
	if sAttribute ~= "" and GameSystem and GameSystem.calculateCharacteristicDM then
		local sShort = sAttribute:sub(1, 3):lower();
		local nStat = DB.getValue(nodeChar, "woundtrack." .. sShort, 0) + DB.getValue(nodeChar, "attributes." .. sShort .. "_equipment", 0);
		nCombatStatDM = GameSystem.calculateCharacteristicDM(nStat);
	end
	local sType = (sRange:lower() ~= "melee") and "R" or sRange:sub(1, 1);
	local _, nStackMod = ModifierStack.getStack(true);
	local sDesc = "[ATTACK (" .. sType .. ")] " .. sName .. " [2D";
	if nTotal > 0 then
		sDesc = sDesc .. "+" .. nTotal .. "]";
	elseif nTotal < 0 then
		sDesc = sDesc .. nTotal .. "]";
	else
		sDesc = sDesc .. "]";
	end
	if nStackMod > 0 then
		sDesc = sDesc .. "\n + [MOD +" .. nStackMod .. "]";
	elseif nStackMod < 0 then
		sDesc = sDesc .. "\n + [MOD " .. nStackMod .. "]";
	end
	local rRoll = {
		sType = "attack",
		sDamage = DB.getValue(node, "damage", ""),
		sDesc = sDesc,
		aDice = DiceRollManager.getActorDice({ "d6", "d6" }, rActor),
		nMod = nStackMod + nTotal,
		nTotal = nTotal,
		sSkillStat = sAttribute,
		nSkillMod = 0,
		nStatMod = nCombatStatDM,
		sWeaponTraits = DB.getValue(node, "traits", ""):lower(),
		sWeaponrateoffire = DB.getValue(node, "rateoffire", ""):lower(),
		node = node,
		sWeaponNode = DB.getPath(node),
		sRangeScale = "personal",
		sRangeUnit = "m",
	};
	ActionRange.addWeaponRangeData(rRoll, node, rRoll.sRangeScale, rRoll.sRangeUnit);
	if ActionsManager2 and ActionsManager2.encodeAdvantage then
		ActionsManager2.encodeAdvantage(rRoll);
	end
	-- Ammo, like the sheet: auto-fire traits can use several rounds.
	local nMagazine = DB.getValue(node, "magazine", 0);
	if nMagazine > 0 then
		local nAmmo = DB.getValue(node, "ammo", 0);
		local nUse = 1;
		if WeaponTraits.getAutoAmmo then
			nUse = WeaponTraits.getAutoAmmo(WeaponTraits.parse(rRoll.sWeaponTraits), rRoll.sWeaponrateoffire) or 1;
		end
		DB.setValue(node, "ammo", "number", math.max(nAmmo - nUse, 0));
	end
	ActionsManager.performAction(nil, rActor, rRoll);
end

-- Attack bonus for the 3.5E family: stored on the weapon (SFRPG "attack0"),
-- otherwise the same sum the 3.5E/PFRPG sheet shows for the first attack.
function getD20AttackBonus(rActor, nodeWeapon, rAttack)
	local nStored = DB.getValue(nodeWeapon, "attack0");
	if type(nStored) == "number" then
		return nStored;
	end
	local nodeChar = ActorManager.getCreatureNode(rActor);
	local nBonus = DB.getValue(nodeChar, "attackbonus.base", 0);
	local sStat = rAttack and rAttack.stat or "";
	if sStat ~= "" then
		nBonus = nBonus + DB.getValue(nodeChar, "abilities." .. sStat .. ".bonus", 0);
	end
	local sGroup = "melee";
	if rAttack and rAttack.cm then
		sGroup = "grapple";
	elseif rAttack and rAttack.range == "R" then
		sGroup = "ranged";
	end
	for _, sField in ipairs({ "size", "misc", "temporary" }) do
		nBonus = nBonus + DB.getValue(nodeChar, "attackbonus." .. sGroup .. "." .. sField, 0);
	end
	nBonus = nBonus + DB.getValue(nodeWeapon, "bonus", 0) + DB.getValue(nodeWeapon, "attack1modifier", 0);
	return nBonus;
end

function registerStandardKinds()
	-- Weapon attack (weaponlist entry). 5E builds the action with
	-- CharWeaponManager; the 3.5E family (3.5E, PFRPG, SFRPG...) with
	-- CharManager.getWeaponAttackRollStructures, where the sheet window adds up
	-- the bonus, so we do the same sum (SFRPG stores it in attack0).
	TableLinkActions.registerKind("attack", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodeWeapon = findNode(tCmd);
		if has(CharWeaponManager, "buildAttackAction") then
			local rAction = CharWeaponManager.buildAttackAction(rActor, nodeWeapon);
			if rAction.range == "R" and CharWeaponManager.decrementAmmo then
				CharWeaponManager.decrementAmmo(ActorManager.getCreatureNode(rActor), nodeWeapon);
			end
			ActionAttack.performRoll(nil, rActor, rAction);
			return;
		end
		if TableLinkActions.isTravellerWeapon() then
			TableLinkActions.performTravellerAttack(rActor, nodeWeapon);
			return;
		end
		local _, rAttack = CharManager.getWeaponAttackRollStructures(nodeWeapon);
		rAttack.order = 1;
		rAttack.modifier = TableLinkActions.getD20AttackBonus(rActor, nodeWeapon, rAttack);
		ActionAttack.performRoll(nil, rActor, rAttack);
	end, function()
		return TableLinkActions.isTravellerWeapon()
			or (has(ActionAttack, "performRoll") and (has(CharWeaponManager, "buildAttackAction") or has(CharManager, "getWeaponAttackRollStructures")));
	end);

	-- Weapon damage.
	TableLinkActions.registerKind("damage", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodeWeapon = findNode(tCmd);
		if has(ActionDamage, "getDamageAction") then
			ActionDamage.performRoll(nil, rActor, ActionDamage.getDamageAction(nodeWeapon));
			return;
		end
		local rAction;
		if has(CharWeaponManager, "buildDamageAction") then
			rAction = CharWeaponManager.buildDamageAction(ActorManager.getCreatureNode(rActor), nodeWeapon);
		else
			local _, rDamage = CharManager.getWeaponDamageRollStructures(nodeWeapon);
			rAction = rDamage;
		end
		if has(ActionDamageD20, "performRoll") then
			ActionDamageD20.performRoll(nil, rActor, rAction);
		else
			ActionDamage.performRoll(nil, rActor, rAction);
		end
	end, function()
		return has(ActionDamage, "getDamageAction")
			or ((has(CharWeaponManager, "buildDamageAction") or has(CharManager, "getWeaponDamageRollStructures"))
				and (has(ActionDamageD20, "performRoll") or has(ActionDamage, "performRoll")));
	end);

	-- A spell action in the 3.5E-style spell list (spellset.*.levels.*.spells.*.actions.*).
	TableLinkActions.registerKind("spell", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		SpellManager.onSpellAction(nil, findNode(tCmd), tCmd.sub);
	end, function() return has(SpellManager, "onSpellAction"); end);

	-- One action of a power/spell/feature (powers.*.actions.*): cast, attack, save, damage, heal, effect.
	TableLinkActions.registerKind("power", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodeAction = findNode(tCmd);
		-- Older 5E cast actions carry their saving throw ("savetype") on the cast
		-- action itself; "sub = save" rolls it as a power save against the targets.
		if tCmd.sub == "save" and has(PowerManager, "getSaveActionData") and has(PowerManager, "performAction") then
			local rAction = PowerManager.getSaveActionData(nodeAction);
			if not rAction then
				return false, "this action has no saving throw";
			end
			PowerManager.performAction(nil, rActor, rAction, DB.getChild(nodeAction, "..."));
			return;
		end
		if has(PowerManager, "performPCPowerAction") then
			PowerManager.performPCPowerAction(nil, nodeAction, tCmd.sub);
		else
			PowerActionManagerCore.performAction(nil, nodeAction, { sSubRoll = tCmd.sub });
		end
	end, function() return has(PowerManager, "performPCPowerAction") or has(PowerActionManagerCore, "performAction"); end);

	-- Cast/use a whole power (5E): spends a spell slot of the chosen level
	-- (`level`; `ritual` casts without a slot), then runs all its actions.
	-- Choosing the level on the device avoids FGU's slot dialog on the host.
	TableLinkActions.registerKind("cast", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodePower = findNode(tCmd);
		PowerManager5E.resetPower(rActor, nodePower);
		local tPowerData = PowerManager5E.buildPerformPowerData(rActor, nodePower, "default", true);
		if not tPowerData then
			-- Powers in the older action format have no cast sequence. FGU's own
			-- Use button then just posts the power to chat; we do the same, and
			-- spend the slot the player picked. They roll each action from its chips.
			local nLevel = tonumber(tCmd.level) or 0;
			if nLevel > 0 and not TableLinkActions.isTrue(tCmd.ritual) and has(PowerManager5E, "consumeSpellSlot") then
				if not PowerManager5E.consumeSpellSlot(rActor, nLevel) then
					return false, "no level " .. nLevel .. " spell slots left";
				end
			end
			if has(PowerManagerCore, "performDefaultPowerUse") then
				PowerManagerCore.performDefaultPowerUse(nodePower);
			end
			return;
		end
		if TableLinkActions.isTrue(tCmd.ritual) then
			PowerManager5E.setSpellUpcast(nodePower, -1);
			tPowerData.bSlotSelected = true;
		elseif tonumber(tCmd.level) and tPowerData.nPowerLevel > 0 then
			PowerManager5E.setSpellUpcast(nodePower, math.max(tonumber(tCmd.level) - tPowerData.nPowerLevel, 0));
			tPowerData.bSlotSelected = true;
		end
		PowerManager5E.performPowerInternal(rActor, tPowerData);
	end, function()
		return has(PowerManager5E, "buildPerformPowerData") and has(PowerManager5E, "performPowerInternal")
			and has(PowerManager5E, "setSpellUpcast") and has(PowerManager5E, "resetPower");
	end);

	-- One rollable ability parsed from an NPC's trait/action text (5E), by its
	-- position in the "actor_actions" list. Used by NPC companions and by
	-- shapeshifted forms.
	TableLinkActions.registerKind("npcpower", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodePower = findNode(tCmd);
		local tAbilities = PowerManager.parseNPCPowerDesc(nodePower) or {};
		local tAbility = tAbilities[tonumber(tCmd.index) or 0];
		if not tAbility then
			return false, "that ability changed; refresh the sheet";
		end
		local rAction = TableLinkActions.npcAbilityToAction(rActor, nodePower, tAbility);
		if not rAction then
			return false, "FGU couldn't turn that ability into a roll";
		end
		PowerManager.performAction(nil, rActor, rAction, nodePower);
	end, function() return has(PowerManager, "parseNPCPowerDesc") and has(PowerManager, "convertParseAbilityToAction"); end);

	-- Shapeshift with the Polymorphism extension (only when it's loaded): does
	-- what its "Active" button does, so the extension handles the CT swap, HP and
	-- reverting. op = "on" (with optional form = DisplayText, filter = spell/feature) or "off".
	TableLinkActions.registerKind("shapeshift", function(rActor, tCmd)
		local nodeChar = ActorManager.getCreatureNode(rActor);
		local nodeCT = TableLinkActions.getActorCTNode(rActor);
		if not nodeChar or not nodeCT then
			return false, "add the character to the combat tracker first";
		end
		local bOn = tCmd.op ~= "off";
		if bOn then
			if (tCmd.filter or "") ~= "" then
				DB.setValue(nodeChar, "polymorphism_filter", "string", tostring(tCmd.filter));
			end
			if (tCmd.form or "") ~= "" then
				DB.setValue(nodeChar, "polymorphism_selected", "string", tostring(tCmd.form));
			end
			if DB.getValue(nodeChar, "polymorphism_selected", "") == "" then
				return false, "pick a form first";
			end
		end
		PolymorphismManager.ClearInternalFlags();
		DB.setValue(nodeChar, "polymorphism.active", "number", bOn and 1 or 0);
		PolymorphismManager.NotifyHostPolymorphismActivated(nodeCT, false, 0, not bOn);
	end, function()
		return has(PolymorphismManager, "NotifyHostPolymorphismActivated") and has(PolymorphismManager, "ClearInternalFlags");
	end);

	-- NPC skill by name and bonus ("Stealth", 6).
	TableLinkActions.registerKind("npcskill", function(rActor, tCmd)
		ActionSkill.performNPCRoll(nil, rActor, tostring(tCmd.skill or ""), tonumber(tCmd.bonus) or 0);
	end, function() return has(ActionSkill, "performNPCRoll"); end);

	-- Skill (skilllist entry). Rulesets roll skills three different ways:
	--   3.5E family (3.5E, PFRPG, SFRPG): ActionSkill.performPCRoll(draginfo, rActor, nodeSkill); skills have "label"
	--   Traveller (MGT2) style: ActionSkill.performRoll(draginfo, rActor, sName, nTotal, sCharacteristic, nCharDM)
	--   5E style: ActionSkill.performRoll(draginfo, rActor, nodeSkill)
	TableLinkActions.registerKind("skill", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local nodeSkill = findNode(tCmd);
		local sStyle = TableLinkActions.getSkillStyle(nodeSkill);
		if sStyle == "pc" then
			ActionSkill.performPCRoll(nil, rActor, nodeSkill);
		elseif sStyle == "named" then
			local sName = DB.getValue(nodeSkill, "name", "");
			if sName == "" then
				sName = DB.getValue(nodeSkill, "label", "");
			end
			local sSub = DB.getValue(nodeSkill, "sublabel", "");
			if sSub ~= "" then
				sName = sName .. " (" .. sSub .. ")";
			end
			ActionSkill.performRoll(nil, rActor, sName, DB.getValue(nodeSkill, "total", 0),
				DB.getValue(nodeSkill, "characteristic", ""), DB.getValue(nodeSkill, "characteristicDM", 0));
		else
			ActionSkill.performRoll(nil, rActor, nodeSkill);
		end
	end, function() return has(ActionSkill, "performPCRoll") or has(ActionSkill, "performRoll"); end);

	-- Traveller (MGT2) "Misc Actions": a named roll of type Skill, Heal or Tactics.
	TableLinkActions.registerKind("miscaction", function(rActor, tCmd)
		checkOwnNode(rActor, tCmd.node or "");
		local node = findNode(tCmd);
		local sName = DB.getValue(node, "name", "");
		local nTotal = DB.getValue(node, "total", 0);
		local sType = DB.getValue(node, "action", "skill"):lower();
		if sType == "heal" and has(ActionHeal, "performRoll") then
			ActionHeal.performRoll(nil, rActor, sName, nTotal, nil, nil, false);
		elseif sType == "tactics" and has(ActionTactics, "performRoll") then
			ActionTactics.performRoll(nil, rActor, sName, nTotal, nil, nil, false);
		else
			ActionSkill.performRoll(nil, rActor, sName, nTotal, nil, nil, false);
		end
	end, function() return has(ActionTactics, "performRoll") and has(ActionSkill, "performRoll"); end);

	-- Saving throw by ability name ("dexterity").
	TableLinkActions.registerKind("save", function(rActor, tCmd)
		ActionSave.performRoll(nil, rActor, tostring(tCmd.stat or ""));
	end, function() return has(ActionSave, "performRoll"); end);

	-- Ability check by ability name (ActionCheck in 5E, ActionAbility in the 3.5E
	-- family, ActionCharacteristics in Traveller: 2D + the characteristic DM).
	TableLinkActions.registerKind("check", function(rActor, tCmd)
		local sStat = tostring(tCmd.stat or "");
		if has(ActionCheck, "performRoll") then
			ActionCheck.performRoll(nil, rActor, sStat);
		elseif has(ActionAbility, "performRoll") then
			ActionAbility.performRoll(nil, rActor, sStat);
		else
			local nodeActor = ActorManager.getCreatureNode(rActor);
			local sShort = sStat:sub(1, 3):lower();
			local nDM = DB.getValue(nodeActor, "attributes." .. sShort .. "_mod", 0);
			ActionCharacteristics.performRoll(nil, rActor, 2, sStat, nDM, 0);
		end
	end, function() return has(ActionCheck, "performRoll") or has(ActionAbility, "performRoll") or has(ActionCharacteristics, "performRoll"); end);

	-- Initiative.
	TableLinkActions.registerKind("init", function(rActor, _)
		ActionInit.performRoll(nil, rActor);
	end, function() return has(ActionInit, "performRoll"); end);

	-- Death saving throw.
	TableLinkActions.registerKind("death", function(rActor, _)
		ActionSave.performDeathRoll(nil, rActor);
	end, function() return has(ActionSave, "performDeathRoll"); end);

	-- Any dice expression ("2d6+3"), e.g. a generic sheet field or a dice tray.
	TableLinkActions.registerKind("dice", function(rActor, tCmd)
		local aDice, nMod = DiceManager.convertStringToDice(tostring(tCmd.expr or ""), true);
		if not aDice or #aDice == 0 then
			return false, "no dice in: " .. tostring(tCmd.expr);
		end
		local rRoll = { sType = "dice", sDesc = tostring(tCmd.desc or ""), aDice = aDice, nMod = nMod or 0 };
		ActionsManager.performAction(nil, rActor, rRoll);
	end, function() return has(DiceManager, "convertStringToDice") and has(ActionsManager, "performAction"); end);
end
