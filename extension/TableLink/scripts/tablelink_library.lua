--
-- TableLink library: read-only lookups of records the players are allowed
-- to see (shared campaign records, and records from modules the GM allows
-- players to open), plus adding a shared item or spell to a character.
--
-- The host can see everything, so every command here checks visibility
-- itself; the companion checks again.
--
-- Big replies don't go in the event journal (it's rewritten on every flush):
--   TableLink_library.json          the index (last one only)
--   TableLink_library_records.json  the last few records asked for
-- and a small event points at them.
--

local INDEX_FILE = "TableLink_library.json";
local RECORDS_FILE = "TableLink_library_records.json";
local MAX_RECORDS_KEPT = 12;

-- Like CoreRPG's own library, every record type the ruleset shows in its
-- sidebar is listed (each record is still checked: shared, or from a module
-- players may open). These come first, in this order, when the ruleset has
-- them; the rest follow by name.
FIRST_TYPES = { "item", "spell", "feat", "class", "class_specialization", "race", "race_subrace", "background", "skill" };

-- Never listed: characters have their own screens; images need a viewer.
EXCLUDED_TYPES = { charsheet = true, image = true };

-- Used when the ruleset can't list its record types.
FALLBACK_TYPES = FIRST_TYPES;

local _nIndexSeq = 0;
local _nRecordSeq = 0;
local _tRecent = {};   -- ordered list of { rec = n, path = s, v = t }

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------

local function moduleInfo(sModule)
	if not (Module and Module.getModuleInfo) then
		return nil;
	end
	local bOK, t = pcall(Module.getModuleInfo, sModule);
	return bOK and type(t) == "table" and t or nil;
end

-- True if a player could open this record in FGU's own library.
function isPlayerVisible(node)
	if not node then
		return false;
	end
	local sModule = DB.getModule(node) or "";
	if sModule ~= "" then
		local t = moduleInfo(sModule);
		return t ~= nil and (t.permission == "allow" or t.permission == "autoload");
	end
	return DB.isPublic(node) == true;
end

local function isIdentified(node)
	return DB.getValue(node, "isidentified", 1) ~= 0;
end

-- The record's name as a player sees it.
function playerName(node)
	if not isIdentified(node) then
		local s = DB.getValue(node, "nonid_name", "");
		return s ~= "" and s or "Unidentified item";
	end
	return DB.getValue(node, "name", "");
end

local function typeLabel(sType)
	local s = "";
	if Interface and Interface.getString then
		local bOK, v = pcall(Interface.getString, "library_recordtype_label_" .. sType);
		s = (bOK and type(v) == "string") and v or "";
	end
	if s == "" then
		s = sType:sub(1, 1):upper() .. sType:sub(2);
	end
	return s;
end

local function isRecordType(sType)
	if not (LibraryData and LibraryData.getMappings) then
		return sType == "item";
	end
	local bOK, t = pcall(LibraryData.getMappings, sType);
	return bOK and type(t) == "table" and #t > 0;
end

local function isHiddenType(sType)
	if LibraryData and LibraryData.isHidden then
		local bOK, b = pcall(LibraryData.isHidden, sType);
		return bOK and b == true;
	end
	return false;
end

-- The record types a player's library would show, in display order.
function getPlayerTypes()
	local tAll = nil;
	if LibraryData and LibraryData.getRecordTypes then
		local bOK, t = pcall(LibraryData.getRecordTypes);
		if bOK and type(t) == "table" and #t > 0 then
			tAll = t;
		end
	end
	local tOut, tSeen = {}, {};
	local function add(sType)
		sType = tostring(sType);
		if not tSeen[sType] and not EXCLUDED_TYPES[sType] and sType:match("^[%w_]+$")
				and not isHiddenType(sType) and isRecordType(sType) then
			tSeen[sType] = true;
			table.insert(tOut, sType);
		end
	end
	if not tAll then
		for _, s in ipairs(FALLBACK_TYPES) do add(s); end
		return tOut;
	end
	local tPresent = {};
	for _, s in ipairs(tAll) do tPresent[tostring(s)] = true; end
	for _, s in ipairs(FIRST_TYPES) do
		if tPresent[s] then add(s); end
	end
	local tRest = {};
	for _, s in ipairs(tAll) do
		s = tostring(s);
		if not tSeen[s] then table.insert(tRest, s); end
	end
	table.sort(tRest, function(a, b) return typeLabel(a):lower() < typeLabel(b):lower(); end);
	for _, s in ipairs(tRest) do add(s); end
	return tOut;
end

-- What can be added to a character: items in any ruleset (CoreRPG's
-- ItemManager), spells in 5E (PowerManager.addPower).
function isAddable(sType)
	if sType == "item" then
		return ItemManager ~= nil and ItemManager.addItemToList ~= nil;
	end
	if sType == "spell" then
		return TableLink.getRuleset() == "5E" and PowerManager ~= nil and PowerManager.addPower ~= nil;
	end
	return false;
end

local function mappings(sType)
	if LibraryData and LibraryData.getMappings then
		local bOK, t = pcall(LibraryData.getMappings, sType);
		if bOK and type(t) == "table" and #t > 0 then
			return t;
		end
	end
	return { sType };
end

-- The record type a path belongs to (only the types we list).
function recordTypeOf(sPath, tTypes)
	local sRoot = (sPath:gsub("@.*$", "")):match("^(.*)%.[^%.]+$") or "";
	for _, sType in ipairs(tTypes or TableLinkLibrary.getPlayerTypes()) do
		for _, sMap in ipairs(mappings(sType)) do
			if sRoot == sMap then
				return sType;
			end
		end
	end
	return nil;
end

-- All player types, or only those asked for (still only player types).
local function wantedTypes(tCmd)
	local tAll = TableLinkLibrary.getPlayerTypes();
	if type(tCmd.types) ~= "table" then
		return tAll;
	end
	local tWant = {};
	for _, s in ipairs(tCmd.types) do tWant[tostring(s)] = true; end
	local tTypes = {};
	for _, s in ipairs(tAll) do
		if tWant[s] then table.insert(tTypes, s); end
	end
	return tTypes;
end

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

local function writeFile(sFile, tDoc)
	local bOK, sJSON = pcall(Utility.encodeJSON, tDoc);
	if not bOK or type(sJSON) ~= "string" then
		return false, "encode failed: " .. tostring(sJSON);
	end
	local bSaved, sErr = pcall(File.saveTextFile, File.getDataFolder() .. sFile, sJSON);
	if not bSaved then
		return false, "write failed: " .. tostring(sErr);
	end
	return true;
end

-- library_index {types[]?}: everything players can see, by type.
function cmdIndex(tCmd)
	local tTypes = wantedTypes(tCmd);
	local tOutTypes, tRecords = {}, {};
	local tModuleNames = {};
	for _, sType in ipairs(tTypes) do
		local nFound = 0;
		local tSeen = {};
		for _, sMap in ipairs(mappings(sType)) do
			for _, node in ipairs(DB.getChildrenGlobal(sMap) or {}) do
				local sPath = DB.getPath(node);
				if not tSeen[sPath] and TableLinkLibrary.isPlayerVisible(node) then
					tSeen[sPath] = true;
					local sModule = DB.getModule(node) or "";
					if sModule ~= "" and tModuleNames[sModule] == nil then
						local t = moduleInfo(sModule);
						tModuleNames[sModule] = (t and (t.displayname or t.name)) or sModule;
					end
					local tEntry = { p = sPath, t = sType, n = TableLinkLibrary.playerName(node), m = tModuleNames[sModule] or "" };
					-- A few fields for sorting/filtering in the list.
					if sType == "spell" then
						tEntry.lvl = DB.getValue(node, "level", 0);
					elseif sType == "item" and isIdentified(node) then
						tEntry.sub = DB.getValue(node, "type", "");
					end
					table.insert(tRecords, tEntry);
					nFound = nFound + 1;
				end
			end
		end
		if nFound > 0 then
			table.insert(tOutTypes, { type = sType, label = typeLabel(sType), add = TableLinkLibrary.isAddable(sType) });
		end
	end
	_nIndexSeq = _nIndexSeq + 1;
	local bOK, sErr = writeFile(INDEX_FILE, {
		lib = _nIndexSeq, session = TableLink.getSession(), types = tOutTypes, records = tRecords,
	});
	if not bOK then
		return false, sErr;
	end
	TableLink.emit({ type = "library", lib = _nIndexSeq, count = #tRecords });
	return true;
end

-- What a player may see of a record: unidentified items only show their
-- unidentified name and notes.
function playerRecord(node)
	if not isIdentified(node) then
		return {
			name = { "string", TableLinkLibrary.playerName(node) },
			notes = { "formattedtext", DB.getValue(node, "nonid_notes", "") },
			isidentified = { "number", 0 },
		};
	end
	local t = TableLinkExport.serialize(node) or {};
	-- GM-only fields
	t.gmnotes = nil;
	t.nonid_name = nil;
	t.nonid_notes = nil;
	return t;
end

-- library_record {path}: one record, written to the records file.
-- The library record a path is, or is inside of (a link on a character
-- sheet can point into a record, e.g. a class feature inside a class).
-- Returns the record type and the record's path, or nil.
function libraryRootOf(sPath)
	local sBase, sModule = sPath:match("^([^@]*)(@?.*)$");
	local sCandidate = sBase;
	while sCandidate and sCandidate:find("%.") do
		local sType = TableLinkLibrary.recordTypeOf(sCandidate .. sModule);
		if sType then
			return sType, sCandidate .. sModule;
		end
		sCandidate = sCandidate:match("^(.*)%.[^%.]+$");
	end
	return nil;
end

-- Never served as library records: the live campaign data.
local LIVE_ROOTS = { charsheet = true, combattracker = true, partysheet = true, options = true, calendar = true };

-- Whether a player could open this node in FGU, for records of any type
-- (including types the sidebar hides, like Starfinder class features, which
-- players reach through links): from a module players may open, or inside a
-- campaign record that is shared.
function isPlayerVisiblePath(sPath)
	local node = DB.findNode(sPath);
	if not node then
		return false;
	end
	local sTop = (sPath:gsub("@.*$", "")):match("^([^%.]+)") or "";
	if LIVE_ROOTS[sTop] then
		return false;
	end
	if (DB.getModule(node) or "") ~= "" then
		return TableLinkLibrary.isPlayerVisible(node);
	end
	-- Campaign data: the node or one of the records it is inside is shared.
	local n = node;
	while n do
		if DB.isPublic(n) then
			return true;
		end
		local bOK, p = pcall(DB.getParent, n);
		n = bOK and p or nil;
	end
	return false;
end

function cmdRecord(tCmd)
	local sPath = tostring(tCmd.path or "");
	local sType, sRoot = TableLinkLibrary.libraryRootOf(sPath);
	local node = DB.findNode(sPath);
	local bVisible;
	if sRoot then
		-- Sharing is per record: a part of a record is visible if the record is.
		local nodeRoot = DB.findNode(sRoot);
		bVisible = node ~= nil and nodeRoot ~= nil and TableLinkLibrary.isPlayerVisible(nodeRoot);
	else
		bVisible = TableLinkLibrary.isPlayerVisiblePath(sPath);
	end
	if not node or not bVisible then
		return false, "record not available";
	end
	sType = sType or "";
	_nRecordSeq = _nRecordSeq + 1;
	table.insert(_tRecent, { rec = _nRecordSeq, path = sPath, rtype = sType, v = TableLinkLibrary.playerRecord(node) });
	while #_tRecent > MAX_RECORDS_KEPT do
		table.remove(_tRecent, 1);
	end
	local bOK, sErr = writeFile(RECORDS_FILE, { session = TableLink.getSession(), records = _tRecent });
	if not bOK then
		return false, sErr;
	end
	TableLink.emit({ type = "library_record", rec = _nRecordSeq, path = sPath });
	return true;
end

-- library_add {actor, source, group?}: copy a shared item into the
-- character's inventory, or a shared spell into its powers (5E).
function cmdAdd(tCmd)
	local sSource = tostring(tCmd.source or "");
	local sType = TableLinkLibrary.recordTypeOf(sSource);
	local nodeSource = sType and DB.findNode(sSource);
	if not nodeSource or not TableLinkLibrary.isPlayerVisible(nodeSource) then
		return false, "record not available";
	end
	if not TableLinkLibrary.isAddable(sType) then
		return false, "only items (and spells in 5E) can be added";
	end
	local rActor = ActorManager.resolveActor(tCmd.actor or "");
	local nodeActor = rActor and ActorManager.getCreatureNode(rActor);
	if not nodeActor or not DB.getPath(nodeActor):match("^charsheet%.") then
		return false, "only characters can take library records";
	end
	if sType == "item" then
		if not (ItemManager and ItemManager.addItemToList) then
			return false, "adding items is not supported in this ruleset";
		end
		local sList = "inventorylist";
		if ItemManager.getTargetInventoryListPath then
			sList = ItemManager.getTargetInventoryListPath(nodeActor, "item") or sList;
		end
		ItemManager.addItemToList(DB.getPath(nodeActor, sList), "item", nodeSource, false, 1);
		return true;
	end
	-- spell
	if not (PowerManager and PowerManager.addPower) then
		return false, "adding spells is not supported in this ruleset";
	end
	local sGroup = tostring(tCmd.group or "");
	PowerManager.addPower("reference_spell", nodeSource, nodeActor, sGroup ~= "" and sGroup or nil);
	return true;
end

-------------------------------------------------------------------------------
-- Handouts: records and pictures the GM shares with players
-------------------------------------------------------------------------------

local _fnOrigMenuShare = nil;
local _fnOrigPictureShare = nil;

function start()
	-- The share button on a record window (CoreRPG WindowMenuManager).
	if WindowMenuManager and WindowMenuManager.performMenuShare and not _fnOrigMenuShare then
		_fnOrigMenuShare = WindowMenuManager.performMenuShare;
		WindowMenuManager.performMenuShare = TableLinkLibrary.performMenuShareOverride;
	end
	-- Sharing a picture (CoreRPG PictureManager).
	if PictureManager and PictureManager.sendPictureShare and not _fnOrigPictureShare then
		_fnOrigPictureShare = PictureManager.sendPictureShare;
		PictureManager.sendPictureShare = TableLinkLibrary.sendPictureShareOverride;
	end
end

local function windowNode(c)
	if not (WindowManager and WindowManager.getOuterWindowDatabaseNode and c and c.window) then
		return nil;
	end
	local bOK, node = pcall(WindowManager.getOuterWindowDatabaseNode, c.window);
	return bOK and node or nil;
end

function performMenuShareOverride(c, ...)
	local node = windowNode(c);
	local bWasPublic = node and DB.isPublic(node);
	local vResult = _fnOrigMenuShare(c, ...);
	-- The same button unshares; only announce a record that just became shared.
	if node and not bWasPublic and DB.isPublic(node) then
		pcall(TableLinkLibrary.announceHandout, node, "");
	end
	return vResult;
end

function sendPictureShareOverride(nodePicture, ...)
	local vResult = _fnOrigPictureShare(nodePicture, ...);
	if nodePicture then
		local sAsset = DB.getValue(nodePicture, "picture", "");
		pcall(TableLinkLibrary.announceHandout, nodePicture, type(sAsset) == "string" and sAsset or "");
	end
	return vResult;
end

-- Journals a "handout" event { path, name, rtype, picture }.
function announceHandout(node, sPicture)
	local sPath = DB.getPath(node);
	local sType = TableLinkLibrary.libraryRootOf(sPath) or "";
	if sPicture == "" then
		local s = DB.getValue(node, "picture", "");
		sPicture = type(s) == "string" and s or "";
	end
	TableLink.emit({
		type = "handout", path = sPath, name = TableLinkLibrary.playerName(node),
		rtype = sType, picture = sPicture,
	});
end

