--
-- TableLinkRR: pushes pending manual-roll prompts to player devices.
--
-- When the GM uses Requested Rolls (or anything else that opens CoreRPG's
-- manual roll window) for a character whose owner isn't connected as an FGU
-- client, the prompt opens on the host. That is the case for every character
-- played from a TableLink device. We wrap ManualRollManager.addRoll, give each
-- new entry an id and journal an "rr" event; the companion forwards it to the
-- device(s) controlling that actor. When the player taps Roll, the device sends
-- rr_roll and we roll the entry with the host's dice. Whoever answers first
-- (device or GM) wins; closing the entry journals a "close" event.
--

local fOriginalAddRoll = nil;
local _tIds = {};        -- entry window -> id
local _tById = {};       -- id -> { w = window, actor = path }
local _nNext = 0;

function start()
	if ManualRollManager and ManualRollManager.addRoll and not fOriginalAddRoll then
		fOriginalAddRoll = ManualRollManager.addRoll;
		ManualRollManager.addRoll = TableLinkRR.addRollOverride;
	end
end

local function getEntries()
	local wMain = Interface.findWindow("manualrolls", "");
	if not wMain or not wMain.list then
		return {};
	end
	return wMain.list.getWindows();
end

local function describeEntry(id, tInfo)
	return {
		type = "rr", op = "open", id = id, actor = tInfo.actor,
		desc = tInfo.desc, dice = tInfo.dice, rolltype = tInfo.rolltype,
		slots = tInfo.slots, manual = tInfo.manual,
	};
end

-- The entry's die slots in order ("d20", "d20", "d6"...), so a device can
-- type in physical dice results. Empty when the entry hides its dice list
-- (dice expressions such as 4d6d1 can only be rolled).
local function getSlots(w)
	local tSlots = {};
	if not (w.list and w.list.getWindows) then
		return tSlots;
	end
	if w.list.isVisible and not w.list.isVisible() then
		return tSlots;
	end
	local tDice = w.list.getWindows();
	table.sort(tDice, function(a, b)
		local na = a.sort and a.sort.getValue() or 0;
		local nb = b.sort and b.sort.getValue() or 0;
		return na < nb;
	end);
	for _, wDie in ipairs(tDice) do
		table.insert(tSlots, (tostring(wDie.label.getValue() or ""):lower():gsub("^%-", "")));
	end
	return tSlots, tDice;
end

function addRollOverride(rRoll, rSource, vTargets)
	fOriginalAddRoll(rRoll, rSource, vTargets);
	local sActor = "";
	if rSource then
		sActor = ActorManager.getCreatureNodeName(rSource) or "";
	end
	for _, w in ipairs(getEntries()) do
		if not _tIds[w] then
			_nNext = _nNext + 1;
			local id = "rr-" .. _nNext;
			_tIds[w] = id;
			local sDice = "";
			if DiceManager and DiceManager.convertDiceToString and rRoll and rRoll.aDice then
				local bOK, s = pcall(DiceManager.convertDiceToString, rRoll.aDice, rRoll.nMod);
				if bOK and type(s) == "string" then sDice = s; end
			end
			local tInfo = {
				w = w, actor = sActor,
				desc = tostring((rRoll and rRoll.sDesc) or ""),
				dice = sDice,
				rolltype = tostring((rRoll and rRoll.sType) or ""),
				slots = getSlots(w),
				manual = (rRoll and (rRoll.sTableLinkManual or "") ~= "") and true or nil,
			};
			_tById[id] = tInfo;
			if sActor ~= "" then
				TableLink.emit(describeEntry(id, tInfo));
			end
		end
	end
end

function onEntryClosed(w)
	local id = _tIds[w];
	if not id then
		return;
	end
	_tIds[w] = nil;
	local tInfo = _tById[id];
	_tById[id] = nil;
	if tInfo and tInfo.actor ~= "" then
		TableLink.emit({ type = "rr", op = "close", id = id, actor = tInfo.actor });
	end
end

-- Roll a pending prompt with the host's dice (3D dice, or instant if the
-- entry supports it). Falls back to filling random values and submitting.
function cmdRoll(tCmd)
	local tInfo = _tById[tCmd.rr or ""];
	if not tInfo then
		return false, "that roll is no longer pending";
	end
	if (tCmd.actor or "") ~= "" and tCmd.actor ~= tInfo.actor then
		return false, "that roll belongs to another character";
	end
	local w = tInfo.w;
	if w.processRoll then
		w.processRoll();
		return true;
	end
	if w.list and w.processOK then
		for _, wDie in ipairs(w.list.getWindows()) do
			local nSides = tonumber(tostring(wDie.label.getValue() or ""):match("d(%d+)"));
			if nSides and nSides > 0 and wDie.value.getValue() == 0 then
				wDie.value.setValue(math.random(1, nSides));
			end
		end
		w.processOK();
		return true;
	end
	return false, "cannot roll this entry";
end

-- Re-announce every open prompt (e.g. after the companion restarts).
function cmdList(_)
	for id, tInfo in pairs(_tById) do
		if tInfo.actor ~= "" then
			TableLink.emit(describeEntry(id, tInfo));
		end
	end
	return true;
end

-- Submit physical dice results typed on the device: one value per slot, in
-- the order of the "slots" list. Values are checked against each die's sides.
function cmdFill(tCmd)
	local tInfo = _tById[tCmd.rr or ""];
	if not tInfo then
		return false, "that roll is no longer pending";
	end
	if (tCmd.actor or "") ~= "" and tCmd.actor ~= tInfo.actor then
		return false, "that roll belongs to another character";
	end
	local w = tInfo.w;
	local tSlots, tDice = getSlots(w);
	local tValues = tCmd.values or {};
	if not tDice or #tSlots == 0 or #tValues ~= #tSlots then
		return false, "expected " .. #tSlots .. " dice results";
	end
	for i, sDie in ipairs(tSlots) do
		local nSides = tonumber(sDie:match("^d(%d+)$")) or 0;
		local n = math.floor(tonumber(tValues[i]) or 0);
		if n < 1 or (nSides > 0 and n > nSides) then
			return false, string.format("result %d isn't possible on a %s", n, sDie);
		end
	end
	for i, wDie in ipairs(tDice) do
		wDie.value.setValue(math.floor(tonumber(tValues[i])));
	end
	if not w.processOK then
		return false, "cannot submit this entry";
	end
	w.processOK();
	return true;
end
