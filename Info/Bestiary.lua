--[[
WoWLarn - the bestiary: the monsters seen so far, what they do and roughly how tough they are.
WoWLarn - a port of Ularn 1.5 to World of Warcraft
**********************************************************************
This file is part of WoWLarn, a World of Warcraft addon.

WoWLarn is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, version 2 of the
License.

WoWLarn is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with WoWLarn. If
not, see <http://www.gnu.org/licenses/>.
**********************************************************************
]]
local L = LibStub("AceLocale-3.0"):GetLocale("WoWLarn")
local _, ns = ...
local K = ns.K
local G = ns.G

-- The bestiary: every monster the player has seen, in any game, with the level it was first
-- met on, the special attacks seen so far and rough figures for its hit points and damage.
-- It is kept in the saved variables (global.bestiary) and so builds up over the games.
-- [monster id] = { level = first dungeon level, kills = number killed, specials = { [attack] = true },
--    hurt = true once it has damaged the player, blocked = the highest armor class it did nothing against }
local Bestiary = {}
ns.Bestiary = Bestiary

local session = {}
local function Entries()
   return ns.mod and ns.mod.db and ns.mod.db.global.bestiary or session
end

-- What a special attack is called, by the number of the C (spattack).
local SPECIAL = {
   [1] = L["Corrodes armor"],
   [2] = L["Breathes fire"],
   [3] = L["Breathes fire"],
   [4] = L["Curses your strength"],
   [5] = L["Breathes cold"],
   [6] = L["Drains your levels"],
   [7] = L["Drenches you with a gusher"],
   [8] = L["Steals gold"],
   [9] = L["Disenchants your gear"],
   [10] = L["Hits with a barbed tail"],
   [11] = L["Confuses you"],
   [12] = L["Casts spells"],
   [13] = L["Blasts you with psionics"],
   [14] = L["Steals your things"],
   [15] = L["Bites hard"],
   [16] = L["Steals your gear"],
   -- what a monster does without attacking: numbers of the addon, found out when it happens
   [101] = L["Dulls the weapon that hits it"],
   [102] = L["Turns into a dragon when badly hurt"],
   [103] = L["Multiplies"],
   [104] = L["Turns back every directed spell"],
   [105] = L["Shrugs off cone of cold"],
   [106] = L["Sometimes turns back directed spells and cold"],
}
Bestiary.DULLS, Bestiary.METAMORPHS, Bestiary.MULTIPLIES = 101, 102, 103
Bestiary.RETURNS, Bestiary.COLDPROOF, Bestiary.SOMETIMES_RETURNS = 104, 105, 106
local PASSIVE = {
   [K.RUSTMONSTER] = { 101 }, [K.DISENCHANTRESS] = { 101 }, [K.CUBE] = { 101 }, [K.METAMORPH] = { 102 }, [K.LEMMING] = { 103 },
   [K.LUCIFER] = { 104, 105 },
}
for id = K.DEMONLORD, K.LUCIFER - 1 do PASSIVE[id] = { 106 } end  -- (see Spells: one time in ten)

-- The monster as it is in this game (the difficulty changes it), or as it is by default.
local function Stats(id)
   return (G.monster and G.monster[id]) or ns.MonsterData[id]
end

-- The window shows it as it is: something has changed.
local function Changed()
   local window = ns.bestiaryWindow
   if window and window.frame and window.frame:IsShown() then window:Update() end
end

-- A game that has had cheats on does not add to it.
local function Counts()
   return not (G.wizard or G.cheated)
end

function Bestiary.entry(id)
   return Entries()[id]
end

-- A monster is in view.
function Bestiary.see(id)
   local entries = Entries()
   local entry = entries[id]
   if entry then  -- (the shallowest level it has been seen on)
      if G.level and G.level < entry.level and Counts() then
         entry.level = G.level
         Changed()
      end
      return
   end
   if not Counts() or not G.level then return end
   entries[id] = { level = G.level, kills = 0, specials = {} }
   Changed()
end

-- A special attack of the monster has happened.
function Bestiary.special(id, attack)
   Bestiary.see(id)  -- (a monster that is not seen, like a demon without the Eye of Larn, still counts once it has fought you)
   local entry = Entries()[id]
   if entry and Counts() and attack and SPECIAL[attack] and not entry.specials[attack] then
      entry.specials[attack] = true
      Changed()
   end
end

-- The monster has hit the player, for damage (after the armor class ac took its share).  Its
-- damage is only known to the bestiary once it has hurt: before that, all it knows is that the
-- armor stopped it, so it did less than that.
function Bestiary.hit(id, damage, ac)
   Bestiary.see(id)  -- (a monster that is not seen, like a demon without the Eye of Larn, still counts once it has fought you)
   local entry = Entries()[id]
   if not entry or not Counts() then return end
   if damage > 0 then
      entry.hurt = true
   else
      entry.blocked = math.max(entry.blocked or 0, ac)
   end
   Changed()
end

-- The player has swung at the monster.
function Bestiary.swing(id)
   Bestiary.see(id)  -- (a monster that is not seen, like a demon without the Eye of Larn, still counts once it has fought you)
   local entry = Entries()[id]
   if entry and Counts() then
      entry.swings = (entry.swings or 0) + 1
      Changed()
   end
end

-- How well the player's blows land, as a word, once enough have been swung at the monster to
-- tell (the armor class of the monster is never shown).  From the chance Monster.hitmonster has.
local SWINGS_TO_KNOW = 3
function Bestiary.toHit(id)
   local entry = Entries()[id]
   if not entry or ((entry.swings or 0) < SWINGS_TO_KNOW and not entry.lore) then return nil end
   local c = G.c
   local need = Stats(id).armorclass + c[K.LEVEL] + c[K.DEXTERITY] + math.floor(c[K.WCLASS] / 4) - 12 - c[K.HARDGAME]
   local chance = math.min(19, math.max(0, need - 1)) / 20  -- rnd(20) < need
   chance = chance + (1 - chance) * 4 / 71  -- (and the slim chance that always is)
   if chance >= 0.9 then return L["You hit it almost every time"] end
   if chance >= 0.7 then return L["You hit it most of the time"] end
   if chance >= 0.45 then return L["You hit it about half of the time"] end
   if chance >= 0.2 then return L["You often miss it"] end
   return L["You hardly ever hit it"]
end

-- The monster has shrugged off a spell (see Spells.noSpell).
function Bestiary.immune(id, spell)
   Bestiary.see(id)
   local entry = Entries()[id]
   if not entry or not Counts() then return end
   entry.immune = entry.immune or {}
   entry.immune[spell] = true
   Changed()
end

-- The spells the monster is known to shrug off, as names: the ones seen, or all of them once
-- the monster has been studied.
function Bestiary.resists(id)
   local entry, T, names = Entries()[id], ns.Tables, {}
   if not entry then return names end
   for spell = 1, K.SPNUM do
      local weird = T.spelweird[id][spell]
      if weird and weird ~= 0 and (entry.lore or (entry.immune and entry.immune[spell])) then
         names[#names + 1] = T.spelname[spell]
      end
   end
   return names
end

-- The monster has been studied (the spell of monster lore): all of it is known, exactly.
function Bestiary.lore(id)
   local entry = Entries()[id]
   if entry and Counts() then
      entry.lore = true
      Changed()
   end
end

function Bestiary.isKnown(id)
   local entry = Entries()[id]
   return entry and entry.lore or false
end

function Bestiary.kill(id)
   Bestiary.see(id)  -- (a monster that is not seen, like a demon without the Eye of Larn, still counts once it has fought you)
   local entry = Entries()[id]
   if entry and Counts() then
      entry.kills = entry.kills + 1
      Changed()
   end
end

-- The special attacks seen, as a list of names; and whether the monster has others to find.
function Bestiary.specials(id)
   local entry, names, listed = Entries()[id], {}, {}
   local seenAttacks = entry and entry.specials or {}
   if entry and entry.lore then
      seenAttacks = {}
      if ns.MonsterData[id].attack > 0 then seenAttacks[ns.MonsterData[id].attack] = true end
      for _, passive in ipairs(PASSIVE[id] or {}) do seenAttacks[passive] = true end
   end
   for attack in pairs(seenAttacks) do
      if not listed[SPECIAL[attack]] then  -- (two attacks can have the same name)
         listed[SPECIAL[attack]] = true
         names[#names + 1] = SPECIAL[attack]
      end
   end
   table.sort(names)
   local data = ns.MonsterData[id]
   return names, (data.attack > 0 or PASSIVE[id] ~= nil) and #names == 0 and not (entry and entry.lore)
end

-- The monsters seen: by the shallowest level they were seen on ("level", the default, and then
-- by name) or by name ("name").
function Bestiary.list(sort)
   local entries, list = Entries(), {}
   for id in pairs(entries) do
      if ns.MonsterData[id] then list[#list + 1] = id end
   end
   local function Name(id) return ns.MonsterData[id].name end
   table.sort(list, function(a, b)
      if sort ~= "name" and entries[a].level ~= entries[b].level then return entries[a].level < entries[b].level end
      if Name(a) ~= Name(b) then return Name(a) < Name(b) end
      return a < b
   end)
   return list
end

function Bestiary.count()
   return #Bestiary.list()
end

-- A range around a value, not exact: the more of its kind have been killed, the closer it
-- is.  The range is moved a little, by the monster, so the middle of it gives nothing away.
local function Estimate(value, id, kills)
   if value <= 0 then return 0, 0 end
   local spread = math.max(0.1, 0.5 - 0.05 * kills)
   local shift = ((id * 7919) % 100 / 100 - 0.5) * spread
   local low, high = value * (1 - spread + shift), value * (1 + spread + shift)
   local step = high >= 100 and 10 or high >= 20 and 5 or 1
   low = math.max(1, math.floor(low / step) * step)
   high = math.max(low, math.ceil(high / step) * step)
   return low, high
end

-- About how many hit points the monster has: low, high.
function Bestiary.health(id)
   local entry = Entries()[id]
   if entry and entry.lore then return Stats(id).hitpoints, Stats(id).hitpoints end
   return Estimate(Stats(id).hitpoints, id, entry and entry.kills or 0)
end

-- About how much one hit does to the player with the armor class worn now (the damage of
-- Monster.hitplayer, less the armor class): low, high; 0, 0 if it can not hurt.  What the
-- special attacks do is not in it.
function Bestiary.damage(id, ac)
   local data = Stats(id)
   local low = math.max(0, data.damage + 1 + data.level - ac)
   local high = math.max(0, data.damage + math.max(data.damage, 1) + data.level - ac)
   if high == 0 then return 0, 0 end
   local entry = Entries()[id]
   if entry and entry.lore then return low, high end
   local kills = entry and entry.kills or 0
   local lowest = Estimate(math.max(low, 1), id, kills)
   local _, highest = Estimate(high, id, kills)
   return low == 0 and 0 or lowest, highest
end

-- A range of numbers as text.
local function Range(low, high)
   return low == high and tostring(low) or string.format("%d-%d", low, high)
end

-- What the bestiary knows of the monster, as lines of text (the bestiary window and the tooltip
-- of the map).  hp: the hit points of one in view, shown when the monster has been studied;
-- brief leaves out the level it was first seen on and the kills.  Empty if it is not in it.
function Bestiary.details(id, hp, brief)
   local entry, data, lines = Entries()[id], ns.MonsterData[id], {}
   if not entry or not data then return lines end
   local format = string.format
   if entry.lore then lines[#lines + 1] = "|cff40ff40" .. L["Lore complete"] .. "|r" end
   if not brief then
      lines[#lines + 1] = format(L["Lowest level seen: %d"], entry.level)
      if entry.kills > 0 then lines[#lines + 1] = format(L["Killed: %d"], entry.kills) end
   end
   local low, high = Bestiary.health(id)
   if entry.lore and hp then
      lines[#lines + 1] = format(L["Health: %d of %d.  Armor class: %d"], math.max(0, hp), high, Stats(id).armorclass)
   elseif entry.lore then
      lines[#lines + 1] = format(L["Health: %s.  Armor class: %d"], Range(low, high), Stats(id).armorclass)
   else
      lines[#lines + 1] = format(L["Health: about %s"], Range(low, high))
   end
   local toHit = Bestiary.toHit(id)
   if toHit then lines[#lines + 1] = toHit end
   if entry.hurt or entry.lore then
      local nlow, nhigh = Bestiary.damage(id, 0)
      lines[#lines + 1] = format(entry.lore and L["Damage: %s per hit without armor"] or L["Damage: about %s per hit without armor"], Range(nlow, nhigh))
      local ac = G.c and G.c[K.AC] or 0
      if ac > 0 then
         local alow, ahigh = Bestiary.damage(id, ac)
         if ahigh == 0 then
            lines[#lines + 1] = L["Your armor stops it (unless it has tricks)"]
         else
            lines[#lines + 1] = format(L["With your armor: about %s"], Range(alow, ahigh))
         end
      end
   elseif entry.blocked then
      lines[#lines + 1] = format(L["Damage: less than %d, what your armor stopped"], entry.blocked)
   else
      lines[#lines + 1] = L["Damage: not known yet"]
   end
   local specials, hidden = Bestiary.specials(id)
   if #specials > 0 then
      lines[#lines + 1] = "|cffffd100" .. L["Special attacks"] .. "|r"
      for _, name in ipairs(specials) do lines[#lines + 1] = "  " .. name end
   end
   local resists = Bestiary.resists(id)
   if #resists > 0 then
      lines[#lines + 1] = "|cffffd100" .. L["Not affected by"] .. "|r"
      for _, name in ipairs(resists) do lines[#lines + 1] = "  " .. name end
   end
   if hidden or (#specials > 0 and data.attack == 12 and not entry.lore) then
      lines[#lines + 1] = "|cff999999" .. L["It may have tricks you have yet to see."] .. "|r"
   end
   return lines
end
