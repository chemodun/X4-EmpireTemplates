-- Empire Templates: an own page in the Player Info sidebar to save the player's rules and load them in another game.

---@diagnostic disable-next-line: unresolved-require
local ffi = require("ffi")
local C = ffi.C

pcall(ffi.cdef, "typedef uint64_t UniverseID;")
pcall(ffi.cdef, "UniverseID GetPlayerID(void);")
pcall(ffi.cdef, "const char* GetPlayerName(void);")
pcall(ffi.cdef, "const char* GetGameStartUIName();")
pcall(ffi.cdef, "bool FindMacro(const char* macroname);")
pcall(ffi.cdef, "const char* GetMacroClass(const char* macroname);")
pcall(ffi.cdef, "uint32_t GetNumAllFactions(bool includehidden);")
pcall(ffi.cdef, "uint32_t GetAllFactions(const char** result, uint32_t resultlen, bool includehidden);")

local et = {
  mode = "empire_templates",
  callbackId = "empire_templates",
  textPage = 1972092454,
  icon = "et_templates",
  configBlackboard = "$EmpireTemplatesConfig",
  gameIdBlackboard = "$EmpireTemplatesGalaxy",
  storeVersion = 1,
  debugLevel = "none",
  autosaveKeep = 5,
  manualLimit = 5,
  -- page state, kept across the page's own refreshes
  selected = nil,
  preview = nil,
  confirm = nil,
  message = nil,
  expanded = {},
  focus = "left",
  tables = {},
  rows = {},
  rowKeys = {},
}

et.kinds = {
  { key = "traderule", field = "traderules", title = 11010 },
  { key = "blacklist", field = "blacklists", title = 9143 },
  { key = "fightrule", field = "fightrules", title = 7753 },
}

et.blacklistTypes = { sectortravel = 9165, sectoractivity = 9166, objectactivity = 9167 }

local function write(logFn, message, ...)
  if select("#", ...) > 0 then
    message = string.format(message, ...)
  end
  logFn("EmpireTemplates: " .. message)
end

function et.Error(message, ...) write(UIError, message, ...) end
function et.Debug(message, ...) if et.debugLevel ~= "none" then write(UIDebug, message, ...) end end
function et.Trace(message, ...) if et.debugLevel == "trace" then write(UITrace, message, ...) end end

-- the transmute (Allographyne) default of trade rules came with 9.00
function et.HasTransmute()
  if et.hasTransmute == nil then
    local ok, major = pcall(function() return C.GetGameVersion().major end)
    if not ok then
      et.Error("game version not read, transmute default assumed: %s", tostring(major))
    end
    et.hasTransmute = not ok or major >= 9
  end
  return et.hasTransmute
end

function et.PlayerId()
  return ConvertStringTo64Bit(tostring(C.GetPlayerID()))
end

function et.ReadConfig()
  local pid = et.PlayerId()
  local cfg = pid ~= 0 and GetNPCBlackboard(pid, et.configBlackboard) or nil
  cfg = type(cfg) == "table" and cfg or {}
  et.debugLevel = tostring(cfg.debugLevel or "none")
  et.autosaveKeep = tonumber(cfg.autosaveKeep) or 5
  et.manualLimit = tonumber(cfg.manualLimit) or 5
end

-- the galaxy's debug name as MD stored it, without the object pointer: "macro (ABC-123)", one per playthrough
function et.GameId()
  local name = GetNPCBlackboard(et.PlayerId(), et.gameIdBlackboard)
  if type(name) ~= "string" then
    return nil
  end
  name = name:gsub("%s*%[[^%]]*%]%s*$", "")
  return name ~= "" and name or nil
end

function et.Text(id)
  return tostring(ReadText(et.textPage, id))
end

-- default slots: a trade rule per use, a blacklist per type and ship group, one fight rule
function et.Slots(kind)
  local slots = {}
  if kind == "traderule" then
    for _, use in ipairs({ { "trade", 11017 }, { "supply", 11018 }, { "build", 11019 }, { "transmute", 11045 } }) do
      if use[1] ~= "transmute" or et.HasTransmute() then
        table.insert(slots, { key = use[1], label = string.format(et.Text(115), ReadText(1001, use[2])) })
      end
    end
  elseif kind == "blacklist" then
    for _, listType in ipairs({ "sectortravel", "sectoractivity", "objectactivity" }) do
      for _, group in ipairs({ { key = "civilian", text = 9151 }, { key = "military", text = 9150 } }) do
        local use = ReadText(1001, et.blacklistTypes[listType]) .. " - " .. ReadText(1001, group.text)
        table.insert(slots, { key = listType .. ":" .. group.key, type = listType, group = group.key, label = string.format(et.Text(115), use) })
      end
    end
  else
    table.insert(slots, { key = "attack", label = et.Text(118) })
  end
  return slots
end

-- *** Rules of this game ***

local function stringList(array, count)
  local list = {}
  for i = 0, count - 1 do
    list[#list + 1] = ffi.string(array[i])
  end
  table.sort(list)
  return list
end

local function byId(a, b)
  return a.id < b.id
end

function et.ReadTradeRules()
  local ids, rules = {}, {}
  Helper.ffiVLA(ids, "TradeRuleID", C.GetNumAllTradeRules, C.GetAllTradeRules)
  for _, id in ipairs(ids) do
    local counts = C.GetTradeRuleInfoCounts(id)
    local buf = ffi.new("TradeRuleInfo")
    buf.numfactions = counts.numfactions
    buf.factions = Helper.ffiNewHelper("const char*[?]", counts.numfactions)
    if C.GetTradeRuleInfo(buf, id) then
      local defaults = {}
      if C.IsPlayerTradeRuleDefault(id, "buy") and C.IsPlayerTradeRuleDefault(id, "sell") then
        defaults.trade = true
      end
      for _, use in ipairs({ "supply", "build", "transmute" }) do
        if (use ~= "transmute" or et.HasTransmute()) and C.IsPlayerTradeRuleDefault(id, use) then
          defaults[use] = true
        end
      end
      table.insert(rules, { id = id, name = ffi.string(buf.name), iswhitelist = buf.iswhitelist or nil, factions = stringList(buf.factions, buf.numfactions), defaults = defaults })
    end
  end
  table.sort(rules, byId)
  return rules
end

-- macros are kept raw: sector ids differ between games, sector macros do not
function et.ReadBlacklists()
  local ids, rules = {}, {}
  Helper.ffiVLA(ids, "BlacklistID", C.GetNumAllBlacklists, C.GetAllBlacklists)
  for _, id in ipairs(ids) do
    local counts = C.GetBlacklistInfoCounts(id)
    local buf = ffi.new("BlacklistInfo2")
    buf.nummacros = counts.nummacros
    buf.macros = Helper.ffiNewHelper("const char*[?]", counts.nummacros)
    buf.numfactions = counts.numfactions
    buf.factions = Helper.ffiNewHelper("const char*[?]", counts.numfactions)
    if C.GetBlacklistInfo2(buf, id) then
      local listType = ffi.string(buf.type)
      local defaults = {}
      for _, group in ipairs({ "civilian", "military" }) do
        if C.IsPlayerBlacklistDefault(id, listType, group) then
          defaults[group] = true
        end
      end
      table.insert(rules, {
        id = id,
        name = ffi.string(buf.name),
        type = listType,
        macros = stringList(buf.macros, buf.nummacros),
        usemacrowhitelist = buf.usemacrowhitelist or nil,
        factions = stringList(buf.factions, buf.numfactions),
        usefactionwhitelist = buf.usefactionwhitelist or nil,
        relation = ffi.string(buf.relation),
        hazardous = buf.hazardous or nil,
        defaults = defaults,
      })
    end
  end
  table.sort(rules, byId)
  return rules
end

-- an empty setting is the faction default and is written back as such
local function fightSetting(value)
  value = tostring(value or "")
  return (value == "default") and "" or value
end

function et.ReadFightRules()
  local ids, rules = {}, {}
  Helper.ffiVLA(ids, "FightRuleID", C.GetNumAllFightRules, C.GetAllFightRules)
  for _, id in ipairs(ids) do
    local counts = C.GetFightRuleInfoCounts(id)
    local buf = ffi.new("FightRuleInfo")
    buf.numfactions = counts.numfactions
    buf.factions = Helper.ffiNewHelper("UIFightRuleSetting[?]", counts.numfactions)
    if C.GetFightRuleInfo(buf, id) then
      local settings = {}
      for i = 0, buf.numfactions - 1 do
        table.insert(settings, { faction = ffi.string(buf.factions[i].factionid), civilian = fightSetting(ffi.string(buf.factions[i].civiliansetting)), military = fightSetting(ffi.string(buf.factions[i].militarysetting)) })
      end
      table.sort(settings, function(a, b) return a.faction < b.faction end)
      table.insert(rules, { id = id, name = ffi.string(buf.name), settings = settings, defaults = C.IsPlayerFightRuleDefault(id, "attack") and { attack = true } or {} })
    end
  end
  table.sort(rules, byId)
  return rules
end

function et.ReadGame()
  return { traderule = et.ReadTradeRules(), blacklist = et.ReadBlacklists(), fightrule = et.ReadFightRules() }
end

local function cStrings(list)
  local array = Helper.ffiNewHelper("const char*[?]", #list)
  for i, value in ipairs(list) do
    array[i - 1] = Helper.ffiNewString(value)
  end
  return array
end

-- entries this game does not know are left out; counted when a load passes its ctx
local function keepKnown(list, isKnown, ctx)
  local result = {}
  for _, value in ipairs(list) do
    if isKnown(value) then
      result[#result + 1] = value
    elseif ctx then
      ctx.dropped = ctx.dropped + 1
      et.Debug("left out, unknown in this game: %s", type(value) == "table" and tostring(value.faction) or tostring(value))
    end
  end
  return result
end

-- every faction of this game, met or not; the factions library holds only the met ones
function et.KnownFactions()
  local known = {}
  local count = C.GetNumAllFactions(true)
  local buf = ffi.new("const char*[?]", count)
  count = C.GetAllFactions(buf, count, true)
  for i = 0, count - 1 do
    known[ffi.string(buf[i])] = true
  end
  return known
end

-- FindMacro is the only check that does not log an error for a missing macro
local function isSectorMacro(macro)
  return C.FindMacro(macro) and ffi.string(C.GetMacroClass(macro)) == "sector"
end

-- the template rule as this game can hold it: what a load would leave out is not there
function et.Loadable(kind, rule, knownFactions)
  local function isFaction(faction) return knownFactions[faction] end
  local copy = {}
  for key, value in pairs(rule) do
    copy[key] = value
  end
  if kind == "traderule" then
    copy.factions = keepKnown(rule.factions, isFaction)
  elseif kind == "blacklist" then
    copy.macros = keepKnown(rule.macros, isSectorMacro)
    copy.factions = keepKnown(rule.factions, isFaction)
  else
    copy.settings = keepKnown(rule.settings, function(setting) return knownFactions[setting.faction] end)
  end
  return copy
end

-- returns the rule id; an id given updates that rule, none creates one
function et.WriteRule(kind, rule, id, name, ctx)
  local function isFaction(faction) return ctx.factions[faction] end
  name = Helper.ffiNewString(name or rule.name)
  if kind == "traderule" then
    local factions = keepKnown(rule.factions, isFaction, ctx)
    local info = ffi.new("TradeRuleInfo")
    info.name = name
    info.iswhitelist = rule.iswhitelist == true
    info.numfactions = #factions
    info.factions = cStrings(factions)
    if id then
      info.id = id
      C.UpdateTradeRule(info)
      return id
    end
    return C.CreateTradeRule(info)
  elseif kind == "blacklist" then
    local macros = keepKnown(rule.macros, isSectorMacro, ctx)
    local factions = keepKnown(rule.factions, isFaction, ctx)
    local info = ffi.new("BlacklistInfo2")
    info.type = Helper.ffiNewString(rule.type)
    info.name = name
    info.relation = Helper.ffiNewString(rule.relation)
    info.hazardous = rule.hazardous == true
    info.nummacros = #macros
    info.macros = cStrings(macros)
    info.usemacrowhitelist = rule.usemacrowhitelist == true
    info.numfactions = #factions
    info.factions = cStrings(factions)
    info.usefactionwhitelist = rule.usefactionwhitelist == true
    if id then
      info.id = id
      C.UpdateBlacklist2(info)
      return id
    end
    return C.CreateBlacklist2(info)
  end
  local settings = keepKnown(rule.settings, function(setting) return ctx.factions[setting.faction] end, ctx)
  local info = ffi.new("FightRuleInfo")
  info.name = name
  info.numfactions = #settings
  info.factions = Helper.ffiNewHelper("UIFightRuleSetting[?]", #settings)
  for i, setting in ipairs(settings) do
    info.factions[i - 1].factionid = Helper.ffiNewString(setting.faction)
    info.factions[i - 1].civiliansetting = Helper.ffiNewString(setting.civilian)
    info.factions[i - 1].militarysetting = Helper.ffiNewString(setting.military)
  end
  if id then
    info.id = id
    C.UpdateFightRule(info)
    return id
  end
  return C.CreateFightRule(info)
end

-- value false clears the default the rule holds
function et.SetDefault(kind, slot, id, value)
  value = value ~= false
  if kind == "traderule" then
    if slot.key == "trade" then
      C.SetPlayerTradeRuleDefault(id, "buy", value)
      C.SetPlayerTradeRuleDefault(id, "sell", value)
    else
      C.SetPlayerTradeRuleDefault(id, slot.key, value)
    end
  elseif kind == "blacklist" then
    C.SetPlayerBlacklistDefault(id, slot.type, slot.group, value)
  else
    C.SetPlayerFightRuleDefault(id, "attack", value)
  end
end

-- *** Templates: stored across games in uidata.xml ***

function et.Store()
  ---@diagnostic disable-next-line: undefined-global
  if type(__EMPIRE_TEMPLATES_STORE) ~= "table" then
    ---@diagnostic disable-next-line: global-in-non-module
    __EMPIRE_TEMPLATES_STORE = {}
  end
  local store = __EMPIRE_TEMPLATES_STORE
  if type(store.sets) ~= "table" then
    store.sets = {}
  end
  store.version = et.storeVersion
  return store
end

local function deepCopy(value)
  if type(value) ~= "table" then
    return value
  end
  local result = {}
  for k, v in pairs(value) do
    result[k] = deepCopy(v)
  end
  return result
end

-- the rules of this game as a set
function et.Capture()
  local game = et.ReadGame()
  local set = {
    gamestart = ffi.string(C.GetGameStartName()),
    gamestartName = ffi.string(C.GetGameStartUIName()),
    pilot = ffi.string(C.GetPlayerName()),
    savedAt = tonumber(C.GetCurrentUTCDataTime()),
    gameTime = C.GetCurrentGameTime(),
  }
  local counts, defaults = {}, 0
  for _, kind in ipairs(et.kinds) do
    set[kind.field] = {}
    for _, rule in ipairs(game[kind.key]) do
      local copy = deepCopy(rule)
      copy.id = nil
      for _ in pairs(copy.defaults) do
        defaults = defaults + 1
      end
      if next(copy.defaults) == nil then
        copy.defaults = nil
      end
      table.insert(set[kind.field], copy)
    end
    table.insert(counts, #set[kind.field])
  end
  return set, counts, defaults
end

-- the stored sets of one game, newest first
function et.GameSets(gameId)
  local list = {}
  for key, stored in pairs(et.Store().sets) do
    if type(stored) == "table" then
      local set = et.SetHeader(tostring(key), stored)
      if set.gameId == gameId then
        table.insert(list, set)
      end
    end
  end
  table.sort(list, function(a, b)
    if a.savedAt ~= b.savedAt then
      return a.savedAt > b.savedAt
    end
    return a.key > b.key
  end)
  return list
end

-- the newest set of this kind when it was saved in the same minute: the list could not tell the two apart
function et.SameMinuteSet(gameId, set, auto)
  local minute = et.DateText(set.savedAt)
  for _, stored in ipairs(et.GameSets(gameId)) do
    if (stored.auto or false) == (auto or false) then
      return et.DateText(stored.savedAt) == minute and stored or nil
    end
  end
  return nil
end

-- an autosave never removes a manual set: only the oldest autosaves go; a set of the same minute is replaced
function et.AddSet(gameId, set, auto)
  local sets = et.Store().sets
  local replaced = et.SameMinuteSet(gameId, set, auto)
  if replaced then
    sets[replaced.key] = nil
  end
  local key, n = gameId .. " @ " .. set.savedAt, 1
  while sets[key] do
    n = n + 1
    key = gameId .. " @ " .. set.savedAt .. "." .. n
  end
  set.gameId = gameId
  set.auto = auto or nil
  sets[key] = set
  if auto then
    local kept = 0
    for _, old in ipairs(et.GameSets(gameId)) do
      if old.auto then
        kept = kept + 1
        if kept > et.autosaveKeep then
          sets[old.key] = nil
          et.Debug("autosave %s removed, %d are kept", old.key, et.autosaveKeep)
        end
      end
    end
  end
  if replaced then
    et.Debug("%s replaces %s, saved in the same minute", key, replaced.key)
    if et.selected == replaced.key then
      et.selected = key
      et.preview = et.BuildPreview(key)
    end
  end
  C.SaveUIUserData()
  return key
end

local function ruleCount(set)
  local count = 0
  for _, kind in ipairs(et.kinds) do
    count = count + #set[kind.field]
  end
  return count
end

-- why a manual save is refused: an "empty" game, "same" as the latest manual set, or "limit" reached; nil when it is allowed
function et.SaveBlock(gameId, set)
  set = set or et.Capture()
  if ruleCount(set) == 0 then
    return "empty"
  end
  local count, latest = 0, nil
  for _, stored in ipairs(et.GameSets(gameId)) do
    if not stored.auto then
      count = count + 1
      latest = latest or stored
    end
  end
  if latest and et.SameAsStored(set, latest.key) then
    return "same"
  end
  return (count >= et.manualLimit and not et.SameMinuteSet(gameId, set, false)) and "limit" or nil
end

-- nil when the save is refused
function et.SaveManual()
  local gameId = et.GameId()
  if not gameId then
    et.Error("no galaxy name on the player blackboard, nothing saved")
    return nil
  end
  local set, counts, defaults = et.Capture()
  if et.SaveBlock(gameId, set) then
    return nil
  end
  local key = et.AddSet(gameId, set, false)
  et.message = { side = "left", text = string.format(et.Text(1003), counts[1], counts[2], counts[3], defaults) }
  et.Debug("saved %s as %s: %d trade rules, %d blacklists, %d fight rules, %d defaults", set.gamestartName .. " - " .. set.pilot, key, counts[1], counts[2], counts[3], defaults)
  return key
end

local function sameKeys(a, b)
  for key in pairs(a) do
    if not b[key] then
      return false
    end
  end
  for key in pairs(b) do
    if not a[key] then
      return false
    end
  end
  return true
end

-- the same rules with the same content and defaults, whatever their order
function et.SameContent(a, b)
  for _, kind in ipairs(et.kinds) do
    local rules, others = a[kind.field], b[kind.field]
    if #rules ~= #others then
      return false
    end
    local matches = et.Match(kind.key, rules, others)
    for i, rule in ipairs(rules) do
      local other = matches[i]
      if not (other and et.SameRule(kind.key, rule, other) and sameKeys(rule.defaults, other.defaults)) then
        return false
      end
    end
  end
  return true
end

-- a captured set against a stored one
function et.SameAsStored(set, key)
  local current = {}
  for _, kind in ipairs(et.kinds) do
    current[kind.field] = {}
    for _, rule in ipairs(set[kind.field] --[[@as table[] ]]) do
      table.insert(current[kind.field], et.NormalizeRule(kind.key, rule))
    end
  end
  return et.SameContent(et.GetSet(key), current)
end

-- saves only what differs from the newest set of this game, manual or automatic
function et.Autosave(reason)
  local gameId = et.GameId()
  if not gameId then
    et.Debug("autosave (%s): no galaxy name on the player blackboard yet", reason)
    return
  end
  local set, counts, defaults = et.Capture()
  if ruleCount(set) == 0 then
    et.Trace("autosave (%s): no rules, nothing to save", reason)
    return
  end
  local newest = et.GameSets(gameId)[1]
  if newest and et.SameAsStored(set, newest.key) then
    et.Trace("autosave (%s): nothing changed since %s", reason, newest.key)
    return
  end
  local key = et.AddSet(gameId, set, true)
  et.Debug("autosave (%s): saved %s: %d trade rules, %d blacklists, %d fight rules, %d defaults", reason, key, counts[1], counts[2], counts[3], defaults)
  local menu = Helper.getMenu("PlayerInfoMenu")
  if menu and menu.shown and menu.mode == et.mode and not et.confirm then
    et.Refresh(menu)
  end
end

function et.OnAutosaveEvent(_, reason)
  et.Autosave(tostring(reason))
end

function et.DeleteSet(key)
  et.Store().sets[key] = nil
  C.SaveUIUserData()
  et.Debug("deleted %s", key)
end

-- uidata.xml returns numeric-looking strings as numbers and may return flags as numbers or strings
local function flag(value)
  return (value == true or value == 1 or value == "true") or nil
end

local function strings(value)
  local result = {}
  if type(value) == "table" then
    for _, s in ipairs(value) do
      result[#result + 1] = tostring(s)
    end
  end
  table.sort(result)
  return result
end

local function flags(value)
  local result = {}
  if type(value) == "table" then
    for k, v in pairs(value) do
      if flag(v) then
        result[tostring(k)] = true
      end
    end
  end
  return result
end

function et.NormalizeRule(kind, stored)
  local rule = { name = tostring(stored.name or ""), defaults = flags(stored.defaults) }
  if kind == "traderule" then
    rule.iswhitelist = flag(stored.iswhitelist)
    rule.factions = strings(stored.factions)
  elseif kind == "blacklist" then
    rule.type = tostring(stored.type or "")
    rule.macros = strings(stored.macros)
    rule.usemacrowhitelist = flag(stored.usemacrowhitelist)
    rule.factions = strings(stored.factions)
    rule.usefactionwhitelist = flag(stored.usefactionwhitelist)
    rule.relation = tostring(stored.relation or "")
    rule.hazardous = flag(stored.hazardous)
  else
    rule.settings = {}
    for _, s in ipairs(type(stored.settings) == "table" and stored.settings or {}) do
      table.insert(rule.settings, { faction = tostring(s.faction or ""), civilian = fightSetting(s.civilian), military = fightSetting(s.military) })
    end
    table.sort(rule.settings, function(a, b) return a.faction < b.faction end)
  end
  return rule
end

-- a set saved before the keys carried a time has its game id as its key
function et.SetHeader(key, stored)
  local set = {
    key = key,
    gameId = tostring(stored.gameId or key),
    auto = flag(stored.auto),
    gamestartName = tostring(stored.gamestartName or ""),
    pilot = tostring(stored.pilot or ""),
    savedAt = tonumber(stored.savedAt) or 0,
    gameTime = tonumber(stored.gameTime) or 0,
  }
  set.name = set.gamestartName .. " - " .. set.pilot
  return set
end

function et.GetSet(key)
  local stored = et.Store().sets[key]
  if type(stored) ~= "table" then
    return nil
  end
  local set = et.SetHeader(key, stored)
  for _, kind in ipairs(et.kinds) do
    set[kind.field] = {}
    for _, rule in ipairs(type(stored[kind.field]) == "table" and stored[kind.field] or {}) do
      if type(rule) == "table" then
        table.insert(set[kind.field], et.NormalizeRule(kind.key, rule))
      end
    end
  end
  return set
end

-- this game first, then the newest
function et.SetList()
  local current = et.GameId()
  local list = {}
  for key, stored in pairs(et.Store().sets) do
    if type(stored) == "table" then
      local set = et.SetHeader(tostring(key), stored)
      set.isCurrent = set.gameId == current
      table.insert(list, set)
    end
  end
  table.sort(list, function(a, b)
    if a.isCurrent ~= b.isCurrent then
      return a.isCurrent
    end
    return a.savedAt > b.savedAt
  end)
  return list
end

-- "(this game, autosave)" after the name, as far as it applies
function et.DisplayName(set)
  local marks = {}
  if set.gameId == et.GameId() then
    table.insert(marks, et.Text(124))
  end
  if set.auto then
    table.insert(marks, et.Text(112))
  end
  return #marks > 0 and (set.name .. " (" .. table.concat(marks, ", ") .. ")") or set.name
end

function et.GameTimeText(seconds)
  return ConvertTimeString(seconds, "%d" .. ReadText(1001, 104) .. " %H" .. ReadText(1001, 102) .. " %M" .. ReadText(1001, 103))
end

function et.DateText(utc)
  return GetDate("%Y-%m-%d %H:%M", utc)
end

-- *** Comparing a template with this game ***

local function ruleKey(kind, rule)
  return (kind == "blacklist" and (rule.type .. "|") or "") .. rule.name
end

-- same name (and type) pairs up in order, so duplicate names match one to one
function et.Match(kind, templateRules, gameRules)
  local pool, seen, matches = {}, {}, {}
  for _, rule in ipairs(gameRules) do
    local key = ruleKey(kind, rule)
    pool[key] = pool[key] or {}
    table.insert(pool[key], rule)
  end
  for i, rule in ipairs(templateRules) do
    local key = ruleKey(kind, rule)
    seen[key] = (seen[key] or 0) + 1
    matches[i] = pool[key] and pool[key][seen[key]]
  end
  return matches
end

local function sameList(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

function et.SameRule(kind, a, b)
  if kind == "traderule" then
    return a.iswhitelist == b.iswhitelist and sameList(a.factions, b.factions)
  elseif kind == "blacklist" then
    local sameFlags = a.relation == b.relation and a.hazardous == b.hazardous and a.usemacrowhitelist == b.usemacrowhitelist and a.usefactionwhitelist == b.usefactionwhitelist
    return sameFlags and sameList(a.macros, b.macros) and sameList(a.factions, b.factions)
  end
  if #a.settings ~= #b.settings then
    return false
  end
  for i, s in ipairs(a.settings) do
    local t = b.settings[i]
    if s.faction ~= t.faction or s.civilian ~= t.civilian or s.military ~= t.military then
      return false
    end
  end
  return true
end

---@param rules table[]
function et.DefaultIndex(kind, rules)
  local index = {}
  for i, rule in ipairs(rules) do
    for key in pairs(rule.defaults) do
      index[kind == "blacklist" and (rule.type .. ":" .. key) or key] = i
    end
  end
  return index
end

local fightSettingTexts = { ["engage/default"] = 7759, ["default/engage"] = 7760, ["hold/engage"] = 7761, ["default/default"] = 7762, ["hold/default"] = 7763, ["default/hold"] = 7764, ["hold/hold"] = 7765 }

local function fightSettingText(setting)
  local key = (setting.civilian ~= "" and setting.civilian or "default") .. "/" .. (setting.military ~= "" and setting.military or "default")
  return fightSettingTexts[key] and ReadText(1001, fightSettingTexts[key]) or key
end

-- the macro name, as the sector component reads "Unknown Sector" until explored
local function sectorName(macro)
  local name = isSectorMacro(macro) and GetMacroData(macro, "name")
  return (type(name) == "string" and name ~= "") and name or macro
end

local function missing(list, have)
  local present, result = {}, {}
  for _, value in ipairs(have) do
    present[value] = true
  end
  for _, value in ipairs(list) do
    if not present[value] then
      result[#result + 1] = value
    end
  end
  return result
end

local function addOnce(list, value)
  for _, existing in ipairs(list) do
    if existing == value then
      return
    end
  end
  table.insert(list, value)
end

local function yesNo(value)
  return ReadText(1001, value and 2617 or 2618)
end

local function labelled(label, value)
  return label .. ReadText(1001, 120) .. " " .. value
end

-- names of ids for a mouseover, cut after the first dozen
local function nameList(ids, nameOf)
  local names = {}
  for i = 1, math.min(#ids, 12) do
    names[i] = nameOf(ids[i])
  end
  if #ids > 12 then
    names[#names + 1] = "+" .. (#ids - 12)
  end
  return table.concat(names, ", ")
end

local function factionNamer(knownFactions)
  return function(faction)
    local name = knownFactions[faction] and GetFactionData(faction, "name")
    return (type(name) == "string" and name ~= "") and name or faction
  end
end

local function fullNameList(ids, nameOf)
  local names = {}
  for i, id in ipairs(ids) do
    names[i] = nameOf(id)
  end
  return #names > 0 and table.concat(names, ", ") or "-"
end

-- each setting either rule holds, in display order: label, template value, this game's value (match nil = a new rule)
function et.Fields(kind, rule, match, knownFactions)
  local fields = {}
  local factionName = factionNamer(knownFactions)
  local function list(textId, key, nameOf)
    local ours, theirs = rule[key], match and match[key] or {}
    if #ours > 0 or #theirs > 0 then
      table.insert(fields, { label = et.Text(textId), ours = fullNameList(ours, nameOf), theirs = match and fullNameList(theirs, nameOf), differs = match and not sameList(ours, theirs), ids = { ours, theirs }, nameOf = nameOf })
    end
  end
  local function switch(textId, read)
    local ours, theirs = read(rule) == true, match and read(match) == true
    if ours or theirs then
      table.insert(fields, { label = ReadText(1001, textId), ours = yesNo(ours), theirs = match and yesNo(theirs), differs = match and ours ~= theirs })
    end
  end

  if kind == "traderule" then
    switch(11020, function(r) return r.iswhitelist end)
    list(160, "factions", factionName)
  elseif kind == "blacklist" then
    switch(11043, function(r) return r.usemacrowhitelist end)
    list(161, "macros", sectorName)
    switch(9153, function(r) return r.relation == "enemy" end)
    switch(9152, function(r) return r.hazardous end)
    switch(11020, function(r) return r.usefactionwhitelist end)
    list(160, "factions", factionName)
  else
    local ours, theirs, order = {}, {}, {}
    for _, setting in ipairs(rule.settings) do
      ours[setting.faction] = fightSettingText(setting)
      order[#order + 1] = setting.faction
    end
    for _, setting in ipairs(match and match.settings or {}) do
      theirs[setting.faction] = fightSettingText(setting)
      if not ours[setting.faction] then
        order[#order + 1] = setting.faction
      end
    end
    local default = ReadText(1001, 7762)
    for _, faction in ipairs(order) do
      table.insert(fields, { label = factionName(faction), ours = ours[faction] or default, theirs = match and (theirs[faction] or default), differs = match and ours[faction] ~= theirs[faction] })
    end
  end
  return fields
end

-- what a rule holds, shown on its name
function et.Describe(kind, rule, knownFactions)
  local lines = {}
  for _, field in ipairs(et.Fields(kind, rule, nil, knownFactions)) do
    lines[#lines + 1] = labelled(field.label, field.ids and nameList(field.ids[1], field.nameOf) or field.ours)
  end
  return #lines > 0 and table.concat(lines, "\n") or et.Text(166)
end

-- how a template rule and the rule of this game it is aimed at differ
function et.Differences(kind, rule, match, knownFactions)
  local lines = {}
  for _, field in ipairs(et.Fields(kind, rule, match, knownFactions)) do
    if field.differs and field.ids then
      for _, side in ipairs({ { missing(field.ids[1], field.ids[2]), 162 }, { missing(field.ids[2], field.ids[1]), 163 } }) do
        if #side[1] > 0 then
          lines[#lines + 1] = string.format(et.Text(side[2]), field.label, nameList(side[1], field.nameOf))
        end
      end
    elseif field.differs then
      lines[#lines + 1] = string.format(et.Text(164), field.label, field.ours, field.theirs)
    end
  end
  return table.concat(lines, "\n")
end

-- the status mouseover: a new rule's values; for a changed one both rules' values, then how they differ
function et.StatusDetails(kind, item, knownFactions)
  if item.status == "new" then
    return et.Describe(kind, item.rule, knownFactions)
  elseif item.status == "differs" then
    local colon = ReadText(1001, 120)
    return table.concat({
      et.Text(117) .. colon, et.Describe(kind, item.rule, knownFactions), "",
      et.Text(116) .. colon, et.Describe(kind, item.match, knownFactions), "",
      et.Differences(kind, item.rule, item.match, knownFactions),
    }, "\n")
  end
  return ""
end

-- what the template adds to or changes in the rule of this game; its own entries start ticked, changed switches do not
function et.MergeEntries(kind, rule, match, knownFactions)
  local entries = {}
  local factionName = factionNamer(knownFactions)
  local function add(label, checked, apply)
    table.insert(entries, { label = label, checked = checked, apply = apply })
  end
  local function addFaction(faction)
    add(string.format(et.Text(140), factionName(faction)), true, function(target) addOnce(target.factions, faction) end)
  end
  local function switch(textId, value)
    return string.format(et.Text(142), ReadText(1001, textId), yesNo(value))
  end

  if kind == "traderule" then
    for _, faction in ipairs(missing(rule.factions, match.factions)) do
      addFaction(faction)
    end
    if rule.iswhitelist ~= match.iswhitelist then
      add(switch(11020, rule.iswhitelist), false, function(target) target.iswhitelist = rule.iswhitelist end)
    end
  elseif kind == "blacklist" then
    for _, macro in ipairs(missing(rule.macros, match.macros)) do
      add(string.format(et.Text(141), sectorName(macro)), true, function(target) addOnce(target.macros, macro) end)
    end
    for _, faction in ipairs(missing(rule.factions, match.factions)) do
      addFaction(faction)
    end
    if rule.usemacrowhitelist ~= match.usemacrowhitelist then
      add(switch(11043, rule.usemacrowhitelist), false, function(target) target.usemacrowhitelist = rule.usemacrowhitelist end)
    end
    if rule.usefactionwhitelist ~= match.usefactionwhitelist then
      add(switch(11020, rule.usefactionwhitelist), false, function(target) target.usefactionwhitelist = rule.usefactionwhitelist end)
    end
    if rule.relation ~= match.relation then
      add(switch(9153, rule.relation == "enemy"), false, function(target) target.relation = rule.relation end)
    end
    if rule.hazardous ~= match.hazardous then
      add(switch(9152, rule.hazardous), false, function(target) target.hazardous = rule.hazardous end)
    end
  else
    local have = {}
    for _, setting in ipairs(match.settings) do
      have[setting.faction] = setting
    end
    for _, setting in ipairs(rule.settings) do
      local current = have[setting.faction]
      if not current or current.civilian ~= setting.civilian or current.military ~= setting.military then
        add(string.format(et.Text(current and 144 or 143), labelled(factionName(setting.faction), fightSettingText(setting))), not current, function(target)
          for i, entry in ipairs(target.settings) do
            if entry.faction == setting.faction then
              target.settings[i] = setting
              return
            end
          end
          table.insert(target.settings, setting)
        end)
      end
    end
  end
  return entries
end

-- status, merge entries and tick follow the rule of this game a template rule is aimed at; changed rows start ticked
function et.SetTarget(group, item, match)
  local kind = group.kind.key
  local rule = et.Loadable(kind, item.rule, group.knownFactions)
  item.match = match
  item.status = (not match and "new") or (et.SameRule(kind, rule, match) and "same") or "differs"
  item.checked = item.status ~= "same"
  item.merge = (item.status == "differs") and et.MergeEntries(kind, rule, match, group.knownFactions) or nil
end

-- a default is unchanged when this game's default for the slot already is the template rule's target
function et.UpdateDefaults(group)
  for _, default in ipairs(group.defaults) do
    local status = (default.item.match and group.haveDefaults[default.slot.key] == default.item.match) and "same" or "differs"
    if status ~= default.status then
      default.status = status
      default.checked = status ~= "same"
    end
  end
end

-- rules of this game no template rule is aimed at; Replace deletes the ticked ones
function et.Extras(group)
  local aimed, extras = {}, {}
  for _, item in ipairs(group.items) do
    if item.match then
      aimed[tostring(item.match.id)] = true
    end
  end
  for _, rule in ipairs(group.current) do
    if not aimed[tostring(rule.id)] then
      extras[#extras + 1] = rule
    end
  end
  return extras
end

local function extraChecked(group, rule)
  return not group.keep[tostring(rule.id)]
end

-- defaults of this game the template does not set; Replace clears the ticked ones
function et.OwnDefaults(group)
  local wanted, own = {}, {}
  for _, default in ipairs(group.defaults) do
    wanted[default.slot.key] = true
  end
  for _, slot in ipairs(et.Slots(group.kind.key)) do
    local holder = group.haveDefaults[slot.key]
    if holder and not wanted[slot.key] then
      own[#own + 1] = { slot = slot, holder = holder }
    end
  end
  return own
end

local function clearChecked(group, slot)
  return not group.keepDefaults[slot.key]
end

-- rules start paired by name; the player can aim each at any rule of this game of the same kind
function et.BuildPreview(gameId)
  local set = gameId and et.GetSet(gameId)
  if not set then
    return nil
  end
  local game = et.ReadGame()
  local knownFactions = et.KnownFactions()
  local preview = { set = set, groups = {} }
  for _, kind in ipairs(et.kinds) do
    local rules = set[kind.field] --[[@as table[] ]]
    local current = game[kind.key]
    local group = { kind = kind, items = {}, defaults = {}, current = current, haveDefaults = {}, knownFactions = knownFactions, keep = {}, keepDefaults = {} }
    for key, index in pairs(et.DefaultIndex(kind.key, current)) do
      group.haveDefaults[key] = current[index]
    end
    local matches = et.Match(kind.key, rules, current)
    for i, rule in ipairs(rules) do
      group.items[i] = { rule = rule, action = "overwrite", defaults = {} }
      et.SetTarget(group, group.items[i], matches[i])
    end
    local wanted = et.DefaultIndex(kind.key, rules)
    for _, slot in ipairs(et.Slots(kind.key)) do
      if wanted[slot.key] then
        local item = group.items[wanted[slot.key]] --[[@as table]]
        local default = { slot = slot, item = item }
        table.insert(group.defaults, default)
        table.insert(item.defaults, default)
      end
    end
    et.UpdateDefaults(group)
    table.insert(preview.groups, group)
    et.Trace("%s: %d rules, %d defaults in the template", kind.key, #group.items, #group.defaults)
  end
  return preview
end

local function itemActive(item)
  return item.status ~= "same"
end

-- a default needs its rule in this game after the load
local function defaultActive(default)
  return default.status ~= "same" and (default.item.checked or default.item.match ~= nil)
end

-- the action every changed rule of the group shares, or "rule" when they differ
local function groupMode(group)
  local mode
  for _, item in ipairs(group.items) do
    if item.status == "differs" then
      if mode and mode ~= item.action then
        return "rule"
      end
      mode = item.action
    end
  end
  return mode or "overwrite"
end

-- what a load would do with the ticks and choices as they are; changes = rows that differ from this game at all;
-- deleted, cleared and orphans (defaults left without their deleted rule) = Replace only
function et.Plan(preview)
  local plan = { created = 0, updated = 0, merged = 0, defaults = 0, total = 0, changes = 0, deleted = 0, cleared = 0, orphans = {}, held = 0 }
  for _, group in ipairs(preview.groups) do
    plan.held = plan.held + #group.items
    local deleted = {}
    for _, rule in ipairs(et.Extras(group)) do
      if extraChecked(group, rule) then
        plan.deleted = plan.deleted + 1
        deleted[tostring(rule.id)] = true
      end
    end
    for _, own in ipairs(et.OwnDefaults(group)) do
      if clearChecked(group, own.slot) then
        plan.cleared = plan.cleared + 1
      elseif deleted[tostring(own.holder.id)] then
        table.insert(plan.orphans, own.slot.label)
      end
    end
    for _, default in ipairs(group.defaults) do
      local holder = group.haveDefaults[default.slot.key]
      if holder and deleted[tostring(holder.id)] and not (default.checked and defaultActive(default)) then
        table.insert(plan.orphans, default.slot.label)
      end
    end
    for _, item in ipairs(group.items) do
      if itemActive(item) then
        plan.changes = plan.changes + 1
        if item.checked then
          ---@type "updated"|"created"|"merged", integer
          local result, count = "updated", 1
          if item.status == "new" or item.action == "copy" then
            result = "created"
          elseif item.action == "merge" then
            result, count = "merged", 0
            for _, entry in ipairs(item.merge) do
              if entry.checked then
                count = 1
              end
            end
          end
          plan[result] = plan[result] + count
          plan.total = plan.total + count
        end
      end
    end
    for _, default in ipairs(group.defaults) do
      if default.status ~= "same" then
        plan.changes = plan.changes + 1
        if default.checked and defaultActive(default) then
          plan.defaults = plan.defaults + 1
          plan.total = plan.total + 1
        end
      end
    end
  end
  return plan
end

local function planText(plan, replace)
  local parts = {}
  for _, part in ipairs({ { plan.created, 106 }, { plan.updated, 107 }, { plan.merged, 108 }, { plan.defaults, 109 }, { replace and plan.deleted or 0, 172 }, { replace and plan.cleared or 0, 179 } }) do
    if part[1] > 0 then
      parts[#parts + 1] = string.format(et.Text(part[2]), part[1])
    end
  end
  return table.concat(parts, ", ")
end

-- a new rule keeps the template's name unless this game already has one by it
local function newName(group, rule)
  for _, existing in ipairs(group.current) do
    if existing.name == rule.name then
      return rule.name .. " " .. et.Text(125)
    end
  end
  return rule.name
end

local removeRule = {
  traderule = function(id) C.RemoveTradeRule(id) end,
  blacklist = function(id) C.RemoveBlacklist(id) end,
  fightrule = function(id) C.RemoveFightRule(id) end,
}

-- replace: after the load, also clear the ticked defaults and delete the ticked rules only this game has
function et.Load(preview, replace)
  local ctx = { factions = et.KnownFactions(), dropped = 0 }
  local n = { created = 0, updated = 0, merged = 0, copied = 0, defaults = 0, deleted = 0, cleared = 0 }
  for _, group in ipairs(preview.groups) do
    local kind = group.kind.key
    local extras = replace and et.Extras(group) or {}
    local owns = replace and et.OwnDefaults(group) or {}
    -- rows aimed at the same rule build on each other
    local written = {}
    for _, item in ipairs(group.items) do
      item.resultId = item.match and item.match.id
      if item.checked and itemActive(item) then
        local action = (item.status == "new") and "create" or item.action
        if action == "overwrite" then
          local rule = deepCopy(item.rule)
          rule.name = item.match.name
          et.WriteRule(kind, rule, item.match.id, nil, ctx)
          written[item.match.id] = rule
          n.updated = n.updated + 1
        elseif action == "merge" then
          local target, applied = written[item.match.id] or deepCopy(item.match), 0
          for _, entry in ipairs(item.merge) do
            if entry.checked then
              entry.apply(target)
              applied = applied + 1
            end
          end
          if applied > 0 then
            et.WriteRule(kind, target, item.match.id, nil, ctx)
            written[item.match.id] = target
            n.merged = n.merged + 1
          end
        else
          local id = et.WriteRule(kind, item.rule, nil, newName(group, item.rule), ctx)
          if id ~= 0 then
            item.resultId = id
            n[action == "copy" and "copied" or "created"] = n[action == "copy" and "copied" or "created"] + 1
          else
            et.Error("%s '%s' was not created", kind, item.rule.name)
          end
        end
      end
    end
    for _, default in ipairs(group.defaults) do
      if default.checked and defaultActive(default) and default.item.resultId then
        et.SetDefault(kind, default.slot, default.item.resultId)
        n.defaults = n.defaults + 1
      end
    end
    for _, own in ipairs(owns) do
      if clearChecked(group, own.slot) then
        et.SetDefault(kind, own.slot, own.holder.id, false)
        n.cleared = n.cleared + 1
        et.Trace("%s default %s cleared", kind, own.slot.key)
      end
    end
    for _, rule in ipairs(extras) do
      if extraChecked(group, rule) then
        removeRule[kind](rule.id)
        n.deleted = n.deleted + 1
        et.Trace("%s '%s' deleted", kind, rule.name)
      end
    end
  end
  et.Debug("%s %s: %d created, %d updated, %d merged, %d copied, %d defaults, %d deleted, %d defaults cleared, %d entries left out", replace and "replaced from" or "loaded", preview.set.key, n.created, n.updated, n.merged, n.copied, n.defaults, n.deleted, n.cleared, ctx.dropped)
  local message = string.format(et.Text(replace and 176 or 1002), planText({ created = n.created + n.copied, updated = n.updated, merged = n.merged, defaults = n.defaults, deleted = n.deleted, cleared = n.cleared }, replace))
  if ctx.dropped > 0 then
    message = message .. " " .. string.format(et.Text(1004), ctx.dropped)
  end
  return message
end

-- *** Page ***

-- keeps both tables' scroll and selection and the page state through vanilla's info frame rebuild
-- rowKey: the list row to select after the rebuild; a click handler runs before its row becomes the current one
function et.Refresh(menu, focus, rowKey)
  et.focus = focus or et.focus
  for side, handle in pairs(et.tables) do
    if handle.id then
      local selected = Helper.currentTableRow[handle.id]
      local keys = et.rowKeys[side]
      et.rows[side] = { top = GetTopRow(handle.id), selected = selected, key = keys and keys[selected] }
    end
  end
  if rowKey and et.rows[et.focus] then
    et.rows[et.focus].key = rowKey
  end
  et.keepState = true
  menu.refreshInfoFrame()
  et.keepState = nil
end

local function restoreRows(ftable, side, keys)
  et.rowKeys[side] = keys
  local rows = et.rows[side]
  if rows then
    if rows.top and rows.top <= #ftable.rows then
      ftable:setTopRow(rows.top)
    end
    local selected = rows.selected
    if keys and rows.key then
      for index, key in pairs(keys) do
        if key == rows.key then
          selected = index
        end
      end
    end
    if selected and selected <= #ftable.rows then
      ftable:setSelectedRow(selected)
    end
  end
end

local function addConfirm(ftable, text, onConfirm, onCancel, fixed)
  local first = math.floor(ftable.numcolumns / 2)
  local row = ftable:addRow(false, { fixed = fixed })
  row[1]:setColSpan(ftable.numcolumns):createText(text, { wordwrap = true, color = Color["text_warning"] })
  row = ftable:addRow(true, { fixed = fixed })
  row[1]:setColSpan(first):createButton({}):setText(ReadText(1001, 2821), { halign = "center" })
  row[1].handlers.onClick = onConfirm
  row[first + 1]:setColSpan(ftable.numcolumns - first):createButton({}):setText(ReadText(1001, 64), { halign = "center" })
  row[first + 1].handlers.onClick = onCancel
end

function et.OnSave(menu)
  et.message = nil
  local key = et.SaveManual()
  if key then
    et.expanded[et.GameId()] = true
    et.selected = et.selected or key
    et.preview = et.BuildPreview(et.selected)
  end
  et.Refresh(menu, "left")
end

-- left: what a template is, Save, the templates grouped per game, Delete for the selected one
function et.CreateList(menu, frame, x, y, width)
  local ftable = frame:addTable(4, { tabOrder = 1, borderEnabled = true, width = width, x = x, y = y, maxVisibleHeight = Helper.viewHeight - y, defaultInteractiveObject = et.focus == "left" })
  -- the two halves of a confirm row stay equal: columns 1-2 and 3-4
  ftable:setColWidth(1, Helper.standardTextHeight)
  ftable:setColWidthPercent(3, 25)
  ftable:setColWidthPercent(4, 25)
  local row = ftable:addRow(false, { fixed = true })
  row[1]:setColSpan(4):createText(et.Text(110), Helper.headerRowCenteredProperties)
  row = ftable:addRow(false, { fixed = true })
  row[1]:setColSpan(4):createText(et.Text(130), { wordwrap = true, color = Color["text_inactive"] })

  local gameId = et.GameId()
  local blocked = gameId ~= nil and et.SaveBlock(gameId) or nil
  row = ftable:addRow(true, { fixed = true })
  row[1]:setColSpan(4):createButton({ active = blocked == nil }):setText(et.Text(100), { halign = "center" })
  row[1].handlers.onClick = function() return et.OnSave(menu) end
  local saved = et.message and et.message.side == "left"
  if blocked == "limit" then
    row = ftable:addRow(false, { fixed = true })
    row[1]:setColSpan(4):createText(string.format(et.Text(101), et.manualLimit), { wordwrap = true, color = Color["text_warning"] })
  elseif blocked and not saved then
    row = ftable:addRow(false, { fixed = true })
    row[1]:setColSpan(4):createText(et.Text(blocked == "empty" and 183 or 139), { wordwrap = true, color = Color["text_inactive"] })
  end
  if saved then
    row = ftable:addRow(false, { fixed = true })
    row[1]:setColSpan(4):createText(et.message.text, { wordwrap = true, color = Color["text_positive"] })
  end

  local sets, selectedName = et.SetList(), nil
  if #sets == 0 then
    row = ftable:addRow(false, {})
    row[1]:setColSpan(4):createText(et.Text(1000), { wordwrap = true })
  end
  local shown, keys = {}, {}
  for _, set in ipairs(sets) do
    local group = set.gameId
    if not shown[group] then
      shown[group] = true
      local count = 0
      for _, other in ipairs(sets) do
        count = count + (other.gameId == group and 1 or 0)
      end
      row = ftable:addRow(true, { bgColor = Color["row_title_background"] })
      keys[#ftable.rows] = "game:" .. group
      row[1]:createButton({}):setText(et.expanded[group] and "-" or "+", { halign = "center" })
      row[1].handlers.onClick = function()
        et.expanded[group] = not et.expanded[group] or nil
        et.Refresh(menu, "left", "game:" .. group)
      end
      row[2]:setColSpan(2):createText(set.isCurrent and (set.name .. " (" .. et.Text(124) .. ")") or set.name)
      row[4]:createText(tostring(count), { halign = "right" })
    end
    local isSelected = set.key == et.selected
    local stamp = et.DateText(set.savedAt) .. (set.auto and ("  (" .. et.Text(112) .. ")") or "")
    selectedName = isSelected and (et.DisplayName(set) .. ", " .. et.DateText(set.savedAt)) or selectedName
    if et.expanded[group] then
      row = ftable:addRow(true, {})
      keys[#ftable.rows] = "set:" .. set.key
      row[2]:setColSpan(3):createButton({ bgColor = isSelected and Color["row_background_selected"] or Color["button_background_default"], mouseOverText = et.DisplayName(set) }):setText(stamp):setText2(et.GameTimeText(set.gameTime), { halign = "right" })
      row[2].handlers.onClick = function()
        et.selected = set.key
        et.confirm = nil
        et.message = nil
        et.preview = et.BuildPreview(set.key)
        et.Refresh(menu, "left", "set:" .. set.key)
      end
    end
  end

  if selectedName then
    row = ftable:addRow(false, {})
    row[1]:setColSpan(4):createText("")
    if et.confirm and et.confirm.kind == "delete" then
      addConfirm(ftable, string.format(et.Text(102), selectedName), function()
        et.confirm = nil
        et.DeleteSet(et.selected)
        et.selected, et.preview, et.message = nil, nil, nil
        et.Refresh(menu, "left")
      end, function()
        et.confirm = nil
        et.Refresh(menu, "left", "delete")
      end)
      keys[#ftable.rows] = "confirm"
    else
      row = ftable:addRow(true, {})
      keys[#ftable.rows] = "delete"
      row[1]:setColSpan(4):createButton({}):setText(et.Text(105), { halign = "center" })
      row[1].handlers.onClick = function()
        et.confirm = { kind = "delete" }
        et.message = nil
        et.Refresh(menu, "left", "confirm")
      end
    end
  end
  restoreRows(ftable, "left", keys)
  return ftable
end

local statusLook = { new = { 120, "text_positive" }, same = { 121, "text_inactive" }, differs = { 122, "text_warning" } }

local function statusCell(cell, status, details)
  cell:createText(et.Text(statusLook[status][1]), { color = Color[statusLook[status][2]], mouseOverText = details or "" })
end

local function modeOptions()
  return {
    { id = "overwrite", text = ReadText(1001, 8968), icon = "", displayremoveoption = false, mouseovertext = et.Text(150) },
    { id = "merge", text = et.Text(127), icon = "", displayremoveoption = false, mouseovertext = et.Text(151) },
    { id = "copy", text = et.Text(123), icon = "", displayremoveoption = false, mouseovertext = et.Text(152) },
  }
end

local function targetOptions(group, item)
  local options = { { id = "new", text = et.Text(128), icon = "", displayremoveoption = false } }
  for _, rule in ipairs(group.current) do
    if group.kind.key ~= "blacklist" or rule.type == item.rule.type then
      table.insert(options, { id = tostring(rule.id), text = rule.name, icon = "", displayremoveoption = false })
    end
  end
  return options
end

local function checkBox(cell, checked, active, onClick)
  cell:createCheckBox(checked, { width = Helper.standardTextHeight, height = Helper.standardTextHeight, active = active })
  cell.handlers.onClick = function(_, value) onClick(value) end
end

local function ruleName(kind, rule)
  if kind == "blacklist" then
    return rule.name .. " (" .. ReadText(1001, et.blacklistTypes[rule.type] or 9165) .. ")"
  end
  return rule.name
end

-- a group: title row, then per template rule its row, its value rows when expanded, its merge entries and the defaults it holds in the template;
-- last the rules and defaults only this game has
function et.AddGroup(menu, ftable, group, keys)
  local kind = group.kind.key
  local inactive = Color["text_inactive"]
  local function refresh(key)
    et.Refresh(menu, "right", key)
  end
  local function keyRow(key)
    keys[#ftable.rows] = key
    return key
  end
  local function tick(target, key)
    return function(checked)
      target.checked = checked
      refresh(key)
    end
  end
  local active, allChecked, differs = 0, true, 0
  for _, item in ipairs(group.items) do
    if itemActive(item) then
      active = active + 1
      allChecked = allChecked and item.checked
      differs = differs + (item.status == "differs" and 1 or 0)
    end
  end
  for _, default in ipairs(group.defaults) do
    if defaultActive(default) then
      active = active + 1
      allChecked = allChecked and default.checked
    end
  end
  local extras, owns = et.Extras(group), et.OwnDefaults(group)
  for _, rule in ipairs(extras) do
    active = active + 1
    allChecked = allChecked and extraChecked(group, rule)
  end
  for _, own in ipairs(owns) do
    active = active + 1
    allChecked = allChecked and clearChecked(group, own.slot)
  end

  local row = ftable:addRow(true, {})
  local groupKey = keyRow("group:" .. kind)
  checkBox(row[1], active > 0 and allChecked, active > 0, function(checked)
    for _, item in ipairs(group.items) do
      if itemActive(item) then
        item.checked = checked
      end
    end
    for _, default in ipairs(group.defaults) do
      default.checked = checked
    end
    for _, rule in ipairs(extras) do
      group.keep[tostring(rule.id)] = (not checked) or nil
    end
    for _, own in ipairs(owns) do
      group.keepDefaults[own.slot.key] = (not checked) or nil
    end
    refresh(groupKey)
  end)
  row[2]:setColSpan(5):createText(ReadText(1001, group.kind.title), Helper.titleTextProperties)
  if differs > 1 then
    local mode, options, label = groupMode(group), modeOptions(), et.Text(126)
    for _, option in ipairs(options) do
      if option.id == mode then
        label = string.format(et.Text(129), option.text)
      end
    end
    row[7]:createDropDown(options, { startOption = (mode ~= "rule") and mode or "", textOverride = label, height = Helper.standardTextHeight })
    row[7].handlers.onDropDownConfirmed = function(_, id)
      for _, item in ipairs(group.items) do
        item.action = id
      end
      refresh(groupKey)
    end
  end

  for index, item in ipairs(group.items) do
    local loadable = itemActive(item)
    row = ftable:addRow(true, {})
    local key = keyRow("rule:" .. kind .. ":" .. index)
    checkBox(row[1], item.checked and loadable, loadable, tick(item, key))
    row[2]:setColSpan(2):createText(ruleName(kind, item.rule), { color = (not loadable) and inactive or nil, mouseOverText = et.Describe(kind, item.rule, group.knownFactions) })
    row[4]:createDropDown(targetOptions(group, item), { startOption = item.match and tostring(item.match.id) or "new", height = Helper.standardTextHeight })
    row[4].handlers.onDropDownConfirmed = function(_, id)
      local match
      for _, rule in ipairs(group.current) do
        if tostring(rule.id) == id then
          match = rule
        end
      end
      et.SetTarget(group, item, match)
      et.UpdateDefaults(group)
      refresh(key)
    end
    local showValues = item.status ~= "same"
    if showValues then
      row[5]:createButton({ height = Helper.standardTextHeight }):setText(item.expanded and "-" or "+", { halign = "center" })
      row[5].handlers.onClick = function()
        item.expanded = not item.expanded
        refresh(key)
      end
    end
    statusCell(row[6], item.status, et.StatusDetails(kind, item, group.knownFactions))
    if item.status == "differs" then
      row[7]:createDropDown(modeOptions(), { startOption = item.action, active = item.checked, height = Helper.standardTextHeight })
      row[7].handlers.onDropDownConfirmed = function(_, id)
        item.action = id
        refresh(key)
      end
    elseif item.status == "new" then
      row[7]:createText(et.Text(item.checked and 132 or 138), { color = (not item.checked) and inactive or nil, mouseOverText = string.format(et.Text(137), newName(group, item.rule)) })
    else
      row[7]:createText(et.Text(133), { color = inactive })
    end

    if showValues and item.expanded then
      local fields = et.Fields(kind, item.rule, item.match, group.knownFactions)
      for _, field in ipairs(fields) do
        local color = field.differs and Color["text_warning"] or nil
        row = ftable:addRow(false, {})
        row[3]:createText(labelled(field.label, field.ours), { wordwrap = true, color = color })
        if field.theirs then
          row[4]:createText(field.theirs, { wordwrap = true, color = color })
        end
      end
      if #fields == 0 then
        row = ftable:addRow(false, {})
        row[3]:createText(et.Text(166), { color = inactive })
      end
    end

    if item.status == "differs" and item.action == "merge" and item.checked then
      for entryIndex, entry in ipairs(item.merge) do
        row = ftable:addRow(true, {})
        checkBox(row[2], entry.checked, true, tick(entry, keyRow(key .. ":merge:" .. entryIndex)))
        row[3]:setColSpan(5):createText(entry.label)
      end
    end

    for defaultIndex, default in ipairs(item.defaults) do
      local settable, same = defaultActive(default), default.status == "same"
      local set = settable and default.checked
      local holder = group.haveDefaults[default.slot.key]
      row = ftable:addRow(true, {})
      checkBox(row[2], set, settable, tick(default, keyRow(key .. ":default:" .. defaultIndex)))
      row[3]:createText(default.slot.label, { color = same and inactive or nil })
      row[4]:createText(holder and string.format(et.Text(119), holder.name) or et.Text(136), { color = inactive })
      row[5]:setColSpan(3):createText(et.Text(same and 135 or (set and 134 or 138)), { color = (not set) and inactive or nil })
    end
  end

  for _, rule in ipairs(extras) do
    local id = tostring(rule.id)
    local delete = extraChecked(group, rule)
    row = ftable:addRow(true, {})
    local key = keyRow("extra:" .. kind .. ":" .. id)
    checkBox(row[1], delete, true, function(checked)
      group.keep[id] = (not checked) or nil
      refresh(key)
    end)
    row[2]:setColSpan(2):createText(ruleName(kind, rule), { mouseOverText = et.Describe(kind, rule, group.knownFactions) })
    row[6]:createText(et.Text(167), { mouseOverText = et.Text(175) })
    row[7]:createText(et.Text(delete and 168 or 169), { color = delete and Color["text_negative"] or inactive })
  end

  for _, own in ipairs(owns) do
    local clear = clearChecked(group, own.slot)
    row = ftable:addRow(true, {})
    local key = keyRow("own:" .. kind .. ":" .. own.slot.key)
    checkBox(row[1], clear, true, function(checked)
      group.keepDefaults[own.slot.key] = (not checked) or nil
      refresh(key)
    end)
    row[2]:setColSpan(2):createText(own.slot.label)
    row[4]:createText(string.format(et.Text(119), own.holder.name), { color = inactive })
    row[6]:createText(et.Text(167), { mouseOverText = et.Text(178) })
    row[7]:createText(et.Text(clear and 177 or 184), { color = clear and Color["text_negative"] or inactive })
  end
end

-- right: the selected template against this game; everything above the rules stays in view
function et.CreatePreview(menu, frame, x, y, width)
  local ftable = frame:addTable(7, { tabOrder = 2, borderEnabled = true, width = width, x = x, y = y, maxVisibleHeight = Helper.viewHeight - y, defaultInteractiveObject = et.focus == "right" })
  ftable:setColWidth(1, Helper.standardTextHeight)
  ftable:setColWidth(2, Helper.standardTextHeight)
  ftable:setColWidthPercent(4, 28)
  ftable:setColWidth(5, Helper.standardTextHeight)
  ftable:setColWidthPercent(6, 10)
  ftable:setColWidthPercent(7, 18)
  local preview = et.preview
  local inactive = Color["text_inactive"]

  local title = preview and et.DisplayName(preview.set) or et.Text(1)
  local row = ftable:addRow(false, { fixed = true })
  row[1]:setColSpan(7):createText(title, Helper.headerRowCenteredProperties)
  if et.message and et.message.side == "right" then
    row = ftable:addRow(false, { fixed = true })
    row[1]:setColSpan(7):createText(et.message.text, { wordwrap = true, color = Color["text_positive"] })
  end
  if not preview then
    if next(et.Store().sets) then
      row = ftable:addRow(false, {})
      row[1]:setColSpan(7):createText(et.Text(1001), { wordwrap = true })
    end
    restoreRows(ftable, "right")
    return ftable
  end

  local set, plan = preview.set, et.Plan(preview)
  row = ftable:addRow(false, { fixed = true })
  row[1]:setColSpan(7):createText(string.format(et.Text(111), et.DateText(set.savedAt), Helper.getPassedUTCTime(set.savedAt), et.GameTimeText(set.gameTime)))
  local replaceCount = plan.total + plan.deleted + plan.cleared
  local intro = 131
  if plan.held == 0 then
    intro = 182
  elseif plan.changes == 0 then
    intro = replaceCount > 0 and 181 or 1005
  end
  row = ftable:addRow(false, { fixed = true })
  row[1]:setColSpan(7):createText(et.Text(intro), { wordwrap = true, color = inactive })
  -- a template without rules offers neither Load nor Replace
  if plan.held == 0 then
    restoreRows(ftable, "right")
    return ftable
  end

  if et.confirm and (et.confirm.kind == "load" or et.confirm.kind == "replace") then
    local replace = et.confirm.kind == "replace"
    local question = string.format(et.Text(replace and 171 or 103), planText(plan, replace))
    if replace and #plan.orphans > 0 then
      question = question .. " " .. string.format(et.Text(180), table.concat(plan.orphans, ", "))
    end
    addConfirm(ftable, question, function()
      et.confirm = nil
      et.message = { side = "right", text = et.Load(preview, replace) }
      et.preview = et.BuildPreview(et.selected)
      et.Refresh(menu, "right")
    end, function()
      et.confirm = nil
      et.Refresh(menu, "right")
    end, true)
  else
    local function ask(kind)
      return function()
        et.confirm = { kind = kind }
        et.message = nil
        et.Refresh(menu, "right")
      end
    end
    row = ftable:addRow(true, { fixed = true })
    row[1]:setColSpan(3):createButton({ active = plan.total > 0, mouseOverText = et.Text(173) }):setText(string.format(et.Text(104), plan.total), { halign = "center" })
    row[1].handlers.onClick = ask("load")
    row[4]:setColSpan(4):createButton({ active = replaceCount > 0, mouseOverText = et.Text(174) }):setText(string.format(et.Text(170), replaceCount), { halign = "center" })
    row[4].handlers.onClick = ask("replace")
  end

  row = ftable:addRow(false, { fixed = true })
  row[2]:setColSpan(2):createText(et.Text(117), { color = inactive })
  row[4]:createText(et.Text(116), { color = inactive })
  row[5]:setColSpan(2):createText(et.Text(113), { color = inactive })
  row[7]:createText(et.Text(114), { color = inactive })
  local keys = {}
  for _, group in ipairs(preview.groups) do
    if #group.items > 0 or #group.current > 0 then
      et.AddGroup(menu, ftable, group, keys)
    end
  end
  restoreRows(ftable, "right", keys)
  return ftable
end

-- a fresh open compares again with this game's rules; the page's own refreshes keep ticks and choices
function et.CreatePage(menu, frame)
  if not et.keepState then
    et.confirm, et.message, et.rows, et.focus = nil, nil, {}, "left"
    if not (et.selected and et.Store().sets[et.selected]) then
      -- another game's template first: this game's own one has nothing to load until the rules change
      local sets = et.SetList()
      et.selected = sets[1] and sets[1].key
      for _, set in ipairs(sets) do
        if not set.isCurrent then
          et.selected = set.key
          break
        end
      end
    end
    et.preview = et.BuildPreview(et.selected)
    -- this game's group and the selected template's group start open
    local gameId = et.GameId()
    if gameId then
      et.expanded[gameId] = true
    end
    if et.preview then
      et.expanded[et.preview.set.gameId] = true
    end
  end
  -- vanilla's own row restore is meant for its pages
  menu.settoprow, menu.setselectedrow = nil, nil

  -- 8.00 has neither field: its own page position
  local x = Helper.playerInfoConfig.offsetX + menu.sideBarWidth + (Helper.minorPanelSpacing or Helper.borderSize)
  local playerInfoHeight = menu.playerInfoHeight or (Helper.playerInfoConfig.offsetY + Helper.playerInfoConfig.height + Helper.borderSize)
  local y = math.max(playerInfoHeight, menu.topLevelHeight)
  local width = menu.playerInfoFullWidth - menu.sideBarWidth - Helper.borderSize
  local listWidth = math.floor(width * 0.35)
  et.tables = {
    left = et.CreateList(menu, frame, x, y, listWidth),
    right = et.CreatePreview(menu, frame, x + listWidth + Helper.borderSize, y, width - listWidth - Helper.borderSize),
  }
  et.rows = {}
  et.Trace("page built, selected %s", tostring(et.selected))
end

-- *** With UIX: the entry goes into vanilla's own sidebar list ***

function et.InstallUix(menu)
  local function addEntry(config)
    for _, entry in ipairs(config.leftBar) do
      if entry.mode == et.mode then
        return
      end
    end
    local pos = #config.leftBar + 1
    for i, entry in ipairs(config.leftBar) do
      if entry.mode == "globalorders" then
        pos = i + 1
        break
      end
    end
    table.insert(config.leftBar, pos, { name = et.Text(1), icon = et.icon, mode = et.mode, active = true })
    et.Debug("sidebar entry added through UIX at %d", pos)
  end
  -- 9.00 builds the sidebar in createLeftBar, 8.00 in createPlayerInfo; only one of them fires
  menu.registerCallback("createLeftBar_on_start", addEntry, et.callbackId)
  menu.registerCallback("createPlayerInfo_on_start", addEntry, et.callbackId)

  menu.registerCallback("createInfoFrame_on_info_frame_mode", function(frame)
    if menu.mode == et.mode then
      et.CreatePage(menu, frame)
    end
  end, et.callbackId)
end

-- *** Without UIX: vanilla's sidebar list is a local, so the entry is put into the built bar ***

-- as vanilla does for its own entries: colour, and keep the row selected when ours opens or closes to nothing
local function markOwnButton(menu, wasOurs)
  if not (et.row and menu.mainTable) then
    return
  end
  local isOurs = menu.mode == et.mode
  Helper.updateButtonColor(menu.mainTable, et.row, 1, isOurs and Color["row_background_selected"] or Color["button_background_default"])
  if isOurs or (wasOurs and menu.mode == nil) then
    SelectRow(menu.mainTable, et.row)
  end
end

-- the sidebar is the last table of the frame: 1 column in 9.00, 2 in 8.00 (player info on top); the entry goes under Global Orders
local function placeEntry(menu, frame, numcolumns)
  et.row = nil
  local ftable = frame.content[#frame.content]
  if not (ftable and ftable.type == "table" and ftable.numcolumns == numcolumns) then
    et.Error("sidebar table not found, no entry added")
    return
  end
  local rows = ftable.rows
  local pos = #rows + 1
  for i, row in ipairs(rows) do
    local cell = row[1]
    if cell.type == "button" and cell.properties.helpOverlayID == "playerinfo_sidebar_globalorders" then
      pos = i + 1
      break
    end
  end
  local width = menu.sideBarWidth
  local row = ftable:addRow(true, { fixed = true, bgColor = Color["row_background_blue"] })
  row[1]:createButton({ active = true, height = width, bgColor = (menu.mode == et.mode) and Color["row_background_selected"] or Color["row_title_background"], mouseOverText = et.Text(1) }):setIcon(et.icon)
  row[1].handlers.onClick = function() return menu.buttonTogglePlayerInfo(et.mode) end
  -- helper keeps the rows in creation order: move ours up and renumber the rest
  table.remove(rows)
  table.insert(rows, pos, row)
  for i = pos, #rows do
    rows[i].index = i
  end
  et.row = pos
  et.Debug("sidebar entry placed at row %d of %d", pos, #rows)
end

local function sameColor(a, b)
  return a.r == b.r and a.g == b.g and a.b == b.b and a.a == b.a
end

-- vanilla colours and selects its sidebar rows by their place in its own list, which lacks ours: the rows under ours sit one lower
local function shiftedCall(menu, fn, ...)
  local pos, tableId = et.row, menu.mainTable
  if not (pos and tableId) then
    return fn(...)
  end
  local updateButtonColor = Helper.updateButtonColor
  local selected, cleared
  Helper.updateButtonColor = function(id, row, col, color, ...)
    if id == tableId and type(row) == "number" and row >= pos then
      row = row + 1
      if sameColor(color, Color["row_background_selected"]) then
        selected = row
      else
        cleared = row
      end
    end
    return updateButtonColor(id, row, col, color, ...)
  end
  local ok, result = pcall(fn, ...)
  Helper.updateButtonColor = updateButtonColor
  if not ok then
    error(result)
  end
  -- vanilla's own SelectRow went one row too high: the opened entry, or the closed one when nothing is open
  local row = (menu.mode == nil) and cleared or ((menu.mode ~= et.mode) and selected or nil)
  if row then
    SelectRow(tableId, row)
  end
  return result
end

function et.InstallWraps(menu)
  local createLeftBar = menu.createLeftBar
  if createLeftBar then
    menu.createLeftBar = function(frame, ...)
      -- vanilla shrinks the buttons to the height left under the player info; reserving our row there makes them fit too
      local playerInfoHeight = menu.playerInfoHeight
      menu.playerInfoHeight = playerInfoHeight + Helper.scaleX(Helper.sidebarWidth) + Helper.borderSize
      local ok, err = pcall(createLeftBar, frame, ...)
      menu.playerInfoHeight = playerInfoHeight
      if not ok then
        error(err)
      end
      placeEntry(menu, frame, 1)
    end
  else
    local createPlayerInfo = menu.createPlayerInfo
    menu.createPlayerInfo = function(frame, ...)
      createPlayerInfo(frame, ...)
      placeEntry(menu, frame, 2)
    end
  end

  local buttonTogglePlayerInfo = menu.buttonTogglePlayerInfo
  menu.buttonTogglePlayerInfo = function(...)
    local wasOurs = menu.mode == et.mode
    local result = shiftedCall(menu, buttonTogglePlayerInfo, ...)
    markOwnButton(menu, wasOurs)
    return result
  end

  local deactivatePlayerInfo = menu.deactivatePlayerInfo
  menu.deactivatePlayerInfo = function(...)
    local wasOurs = menu.mode == et.mode
    local result = shiftedCall(menu, deactivatePlayerInfo, ...)
    markOwnButton(menu, wasOurs)
    return result
  end

  -- vanilla builds the info frame for any mode; the page is added just before that frame is displayed
  local createTopLevel = menu.createTopLevel
  menu.createTopLevel = function(frame, ...)
    local result = createTopLevel(frame, ...)
    if menu.mode == et.mode and frame == menu.infoFrame then
      frame.display = function(self, ...)
        self.display = nil
        et.CreatePage(menu, self)
        return self:display(...)
      end
    end
    return result
  end
end

local function init()
  RegisterEvent("EmpireTemplates.ConfigChanged", et.ReadConfig)
  RegisterEvent("EmpireTemplates.Autosave", et.OnAutosaveEvent)
  et.ReadConfig()

  local menu = Helper.getMenu("PlayerInfoMenu")
  if not menu then
    et.Error("PlayerInfoMenu not found, no sidebar entry")
    return
  end
  if menu.etPatched then
    return
  end
  menu.etPatched = true

  if type(menu.registerCallback) == "function" and type(menu.uix_getConfig) == "function" then
    et.InstallUix(menu)
    et.Debug("installed through UIX callbacks")
  else
    et.InstallWraps(menu)
    et.Debug("installed through menu wraps")
  end
end

Register_OnLoad_Init(init)
