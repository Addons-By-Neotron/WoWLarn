--[[
**********************************************************************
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
local rnd, rund, idiv = ns.rnd, ns.rund, ns.idiv

-- The player's spells (C: cast(), speldamage() and the direction routines of monster.c).
-- Spells are numbered 1..39 here (C: 0..38), and the spell numbers of the C switch below
-- are shifted by one. The C asks for a direction with dirsub(), which cannot be cancelled;
-- here Escape cancels, and the spell point stays spent.
local Spells = {}
ns.Spells = Spells

local c, iven, ivenarg = G.c, G.iven, G.ivenarg
local item, iarg, know, mon, hitp = G.item, G.iarg, G.know, G.mon, G.hitp
local MAXX, MAXY, VBOTTOM = K.MAXX, K.MAXY, K.VBOTTOM
local SPNUM = K.SPNUM

local function Msg(fmt, ...)
   ns.ui:Message(fmt, ...)
end

-- C: isconfuse(). True if the player is confused.
local function IsConfused()
   if c[K.CONFUSE] ~= 0 then
      Msg(L["You can't aim your magic!"])
      return true
   end
   return false
end

-- C: nospell(). True (with a message) if the spell can't affect the monster.
local function NoSpell(spell, monst)
   if spell > SPNUM or spell < 1 or monst > K.MAXMONST + 8 or monst < 1 then return false end
   local reaction = ns.Tables.spelweird[monst][spell]
   if reaction == 0 then return false end
   ns.Bestiary.immune(monst, spell)
   Msg(ns.Tables.spelmes[reaction], G.monster[monst].name)
   return true
end
Spells.noSpell = NoSpell

-- C: loseint(). The price of the big spells.
local function LoseInt()
   c[K.INTELLIGENCE] = c[K.INTELLIGENCE] - 1
   if c[K.INTELLIGENCE] < 3 then c[K.INTELLIGENCE] = 3 end
end

-- C: dirsub(). Asks for a direction; returns the target tile and the direction, or nil.
local function DirSub()
   local dir = ns.ui:PickDirection(L["In what direction?"])
   if not dir then
      Msg(L["aborted."])
      return nil
   end
   local x, y = ns.vxy(G.playerx + ns.Display.DIROFFX[dir], G.playery + ns.Display.DIROFFY[dir])
   return x, y, dir
end

-- Remembers who was hit, so that the right message is shown (C: ifblind()).
local function IfBlind(x, y)
   ns.Monster.ifBlind(x, y)
end

-- What a spell that hits one tile looks like there (a picture that plays once), if it has one.
local function Strike(x, y, sprite)
   if sprite and c[K.BLINDCOUNT] == 0 then ns.ui:Burst({ { x, y } }, "", 900, nil, sprite) end
end

-- C: direct(). Asks for a direction and hits the monster there. str takes the monster name
-- and then arg.  burst: the picture played where it hits (by default the spell's own).
local function Direct(spell, dam, str, arg, burst)
   if spell < 1 or spell > SPNUM then return end
   burst = burst or ns.Visuals.SPELL_BURST[spell]
   if IsConfused() then return end
   local x, y = DirSub()
   if not x then return end
   local m = mon[x][y]
   if item[x][y] == K.OMIRROR then
      if spell == K.SP_SLEEP or spell == K.SP_WEB then
         if spell == K.SP_SLEEP then
            Msg(L["You fall asleep!"])
         else
            Msg(L["You get stuck in your own web!"])
         end
         for _ = 1, arg + 2 do
            ns.Game.parse2()
            ns.ui:Nap(1000)
            if G.dead then return end
         end
         return
      end
      G.lastnum = 278
      Strike(G.playerx, G.playery, burst)
      if str ~= "" then Msg(str, L["spell caster (that's you)"], arg) end
      ns.Player.losehp(dam)
      return
   end
   if m == 0 then
      Msg(L["There wasn't anything there!"])
      return
   end
   IfBlind(x, y)
   Strike(x, y, burst)
   if NoSpell(spell, m) then
      G.lasthx, G.lasthy = x, y
      return
   end
   if str ~= "" then Msg(str, G.lastmonst, arg) end
   ns.Monster.hitm(x, y, dam)
end
Spells.direct = Direct

-- C: godirect(). A missile that keeps on going in the direction until its power is spent.
-- cshow is the glyph drawn on the way, delay the milliseconds spent on each tile; beam: the picture of a
-- beam to draw instead of the spell's (the scroll of pulverization's ray).
local function GoDirectRun(spell, dam, str, delay, cshow, beam)
   local monster = G.monster
   local ui = ns.ui
   if spell < 1 or spell > SPNUM then return end
   if IsConfused() then return end

   local tx, ty = DirSub()
   if not tx then return end
   local dx, dy = tx - G.playerx, ty - G.playery
   local x, y = G.playerx, G.playery

   while dam > 0 do
      x, y = x + dx, y + dy
      if x > MAXX or y > MAXY or x < 1 or y < 1 then break end  -- out of bounds
      -- if the energy hits the player
      if x == G.playerx and y == G.playery then
         Msg(L["You are hit by your own magic!"])
         G.lastnum = 278
         ns.Player.losehp(dam)
         return
      end
      -- if not blind show the effect
      if c[K.BLINDCOUNT] == 0 then
         beam = beam or ns.Visuals.SPELL_BEAM[spell]
         if beam then
            ui:BeamStep(x, y, dx, dy, beam)
         else
            ui:Missile(x, y, cshow, delay, nil, ns.Visuals.SPELL_SPRITE[spell], dx, dy)
         end
      end
      local m = mon[x][y]
      if m ~= 0 then  -- is there a monster there?
         IfBlind(x, y)
         -- cannot cast a missile spell at lucifer!!
         if m == K.LUCIFER or (m >= K.DEMONLORD and rnd(100) < 10) then
            dx, dy = -dx, -dy
            Msg(L["The %s returns your puny missile!"], monster[m].name)
            ns.Bestiary.special(m, m == K.LUCIFER and ns.Bestiary.RETURNS or ns.Bestiary.SOMETIMES_RETURNS)
         else
            if NoSpell(spell, m) then
               G.lasthx, G.lasthy = x, y
               return
            end
            Msg(str, G.lastmonst)
            dam = dam - ns.Monster.hitm(x, y, dam)
            ui:Refresh("map")
            ui:Nap(1000)
            if G.dead then return end
            x, y = x - dx, y - dy
         end
      else
         local it = item[x][y]
         local broke = false  -- the tile changed, so it is drawn again
         if it == K.OWALL then
            Msg(str, L["wall"])
            -- can't break a wall below V2, nor the border of the level
            if dam >= 50 + c[K.HARDGAME] and G.level < VBOTTOM - 2
               and x < MAXX and y < MAXY and x > 1 and y > 1 then
               Msg(L["The wall crumbles."])
               item[x][y] = 0
               broke = true
            end
            dam = 0
         elseif it == K.OCLOSEDDOOR then
            Msg(str, L["door"])
            if dam >= 40 then
               Msg(L["The door is blasted apart."])
               item[x][y] = 0
               broke = true
            end
            dam = 0
         elseif it == K.OSTATUE then
            Msg(str, L["statue"])
            if dam > 44 and not (c[K.HARDGAME] > 3 and rnd(60) < 30) then
               Msg(L["The statue crumbles."])
               item[x][y] = K.OBOOK
               iarg[x][y] = G.level
               broke = true
            end
            dam = 0
         elseif it == K.OTHRONE then
            Msg(str, L["throne"])
            if dam > 33 then
               mon[x][y] = K.GNOMEKING
               hitp[x][y] = monster[K.GNOMEKING].hitpoints
               item[x][y] = K.OTHRONE2
               broke = true
            end
            dam = 0
         elseif it == K.OMIRROR then
            dx, dy = -dx, -dy
         end
         if broke then
            know[x][y] = 0
            ui:Refresh("map")
         end
      end
      dam = dam - (3 + idiv(c[K.HARDGAME], 2))
   end
end

local function GoDirect(...)
   GoDirectRun(...)
   ns.ui:BeamEnd()  -- (the bolt of lightning, if there was one, dies away)
end
Spells.godirect = GoDirect

-- Not in the C, where the cone of cold is a missile: a cone that widens by half a tile for every
-- tile it goes, CONE_LENGTH tiles long, and hits everything in it (the walls and doors stop
-- it).  What it does falls by 3 (more on the hard games) for every tile, as it does for a
-- missile, but nothing in it soaks up the cold, so what is behind is hit as well.
local CONE_LENGTH = 5
Spells.CONE_LENGTH = CONE_LENGTH

local function ConeBlocked(x, y)
   local it = item[x][y]
   return it == K.OWALL or it == K.OCLOSEDDOOR or it == K.OSTATUE or it == K.OTHRONE
end

-- The tiles of a cone from the player towards (dx, dy), nearest first: { x, y, distance }.
function Spells.coneTiles(dx, dy, length)
   local px, py = G.playerx, G.playery
   local norm = math.sqrt(dx * dx + dy * dy)
   local tiles = {}
   for x = px - length, px + length do
      for y = py - length, py + length do
         local vx, vy = x - px, y - py
         local along = (vx * dx + vy * dy) / norm
         local across = math.abs(vx * dy - vy * dx) / norm
         if x >= 1 and x <= MAXX and y >= 1 and y <= MAXY and along >= 0.9 and along <= length + 0.5
            and across <= 0.5 + 0.5 * along then
            -- (the line to the tile has to be clear)
            local clear = true
            local steps = math.max(math.abs(vx), math.abs(vy)) * 2
            for i = 1, steps - 1 do
               local sx, sy = px + math.floor(vx * i / steps + 0.5), py + math.floor(vy * i / steps + 0.5)
               if (sx ~= px or sy ~= py) and ConeBlocked(sx, sy) then clear = false break end
            end
            if clear and not ConeBlocked(x, y) then
               tiles[#tiles + 1] = { x, y, math.max(math.abs(vx), math.abs(vy)), across }
            end
         end
      end
   end
   table.sort(tiles, function(a, b)
      if a[3] ~= b[3] then return a[3] < b[3] end
      return a[4] < b[4]
   end)
   return tiles
end

local function ConeDirect(spell, dam, str, delay, cshow)
   local ui = ns.ui
   if IsConfused() then return end
   local tx, ty = DirSub()
   if not tx then return end
   local tiles = Spells.coneTiles(tx - G.playerx, ty - G.playery, CONE_LENGTH)
   local fade = 3 + idiv(c[K.HARDGAME], 2)
   local sprite = ns.Visuals.SPELL_BURST[spell]
   if sprite and c[K.BLINDCOUNT] == 0 then  -- (each tile plays its picture when the cone gets there)
      ui:Burst(tiles, cshow, 900, nil, sprite, 0.08)
   elseif c[K.BLINDCOUNT] == 0 then  -- (a ring of the cone at a time)
      local ring, distance = {}, 1
      for _, tile in ipairs(tiles) do
         if tile[3] ~= distance then
            ui:Burst(ring, cshow, delay, { 0.6, 0.9, 1 })
            ring, distance = {}, tile[3]
         end
         ring[#ring + 1] = tile
      end
      if #ring > 0 then ui:Burst(ring, cshow, delay, { 0.6, 0.9, 1 }) end
   end
   for _, tile in ipairs(tiles) do
      local x, y, distance = tile[1], tile[2], tile[3]
      local m = mon[x][y]
      local power = dam - fade * (distance - 1)
      if m ~= 0 and power > 0 then
         IfBlind(x, y)
         if m == K.LUCIFER or m >= K.DEMONLORD and rnd(100) < 10 then
            Msg(L["The %s shrugs off the cold."], G.monster[m].name)
            ns.Bestiary.special(m, m == K.LUCIFER and ns.Bestiary.COLDPROOF or ns.Bestiary.SOMETIMES_RETURNS)
         elseif NoSpell(spell, m) then
            G.lasthx, G.lasthy = x, y
         else
            Msg(str, G.lastmonst)
            ns.Monster.hitm(x, y, power)
            ui:Refresh("map")
            ui:Nap(500)
            if G.dead then return end
         end
      end
   end
end

-- C: omnidirect(). Hits every monster next to the player.
local function OmniDirect(spell, dam, str, glyph, color)
   if spell < 1 or spell > SPNUM then return end
   if glyph and c[K.BLINDCOUNT] == 0 then  -- (what it looks like: the tiles around the player)
      local tiles = {}
      for x = G.playerx - 1, G.playerx + 1 do
         for y = G.playery - 1, G.playery + 1 do
            if (x ~= G.playerx or y ~= G.playery) and x >= 1 and x <= MAXX and y >= 1 and y <= MAXY and item[x][y] ~= K.OWALL then
               tiles[#tiles + 1] = { x, y }
            end
         end
      end
      local sprite = ns.Visuals.SPELL_BURST[spell]
      ns.ui:Burst(tiles, glyph, sprite and 900 or 350, color, sprite)
   end
   for x = G.playerx - 1, G.playerx + 1 do
      for y = G.playery - 1, G.playery + 1 do
         if x >= 1 and x <= MAXX and y >= 1 and y <= MAXY then
            local m = mon[x][y]
            if m ~= 0 then
               if not NoSpell(spell, m) then
                  IfBlind(x, y)
                  Msg(str, G.lastmonst)
                  ns.Monster.hitm(x, y, dam)
                  ns.ui:Nap(800)
                  if G.dead then return end
               else
                  G.lasthx, G.lasthy = x, y
               end
            end
         end
      end
   end
end

-- C: tdirect(). Teleports a monster away.
local function TDirect(spell)
   if spell < 1 or spell > SPNUM then return end
   if IsConfused() then return end
   local x, y = DirSub()
   if not x then return end
   local m = mon[x][y]
   if m == 0 then
      Msg(L["There wasn't anything there!"])
      return
   end
   IfBlind(x, y)
   Strike(x, y, ns.Visuals.SPELL_BURST[spell])
   if NoSpell(spell, m) then
      G.lasthx, G.lasthy = x, y
      return
   end
   ns.Monster.teleportMonst(x, y, m)
   ns.ui:Refresh("map")
end

-- C: makewall().
local function MakeWall(spell)
   if spell < 1 or spell > SPNUM then return end
   if IsConfused() then return end
   local x, y = DirSub()
   if not x then return end
   if item[x][y] == K.OWALL then  -- can't make anything on walls
      Msg(L["There's a wall there already!"])
   elseif item[x][y] ~= 0 then
      Msg(L["There's something there already!"])
   elseif mon[x][y] ~= 0 then
      Msg(L["There's a monster there!"])
   elseif G.level == 1 and x == 34 and y == MAXY then
      Msg(L["You can't make a wall there!"])
   else
      item[x][y] = K.OWALL
      know[x][y] = 1
      ns.ui:Refresh("map")
   end
end

-- C: dirpoly(). Polymorphs a monster.
local function DirPoly(spell)
   if spell < 1 or spell > SPNUM then return end
   if IsConfused() then return end  -- if he is confused, he can't aim his magic
   local x, y = DirSub()
   if not x then return end
   if mon[x][y] == 0 then
      Msg(L["There wasn't anything there!"])
      return
   end
   IfBlind(x, y)
   Strike(x, y, ns.Visuals.SPELL_BURST[spell])
   if NoSpell(spell, mon[x][y]) then
      G.lasthx, G.lasthy = x, y
      return
   end
   local m
   repeat
      m = rnd(K.MAXMONST + 7)
   until not ns.Monster.hasFlag(G.monster[m].flags, K.FL_GENOCIDED)
   mon[x][y] = m
   hitp[x][y] = G.monster[m].hitpoints
   ns.ui:Refresh("map")  -- show the new monster
end

-- C: genmonst(). Wipes a kind of monster out of the game.
local function GenMonst()
   local ui = ns.ui
   ui:Message(L["Genocide which monster?"])
   local key
   repeat
      key = ui:GetKey()
   until key == " " or (#key == 1 and key:match("%a"))
   local glyphs = ns.Tables.monstglyphs
   for j = 0, K.MAXMONST - 1 do  -- search for the monster type
      if glyphs:sub(j + 1, j + 1) == key then  -- have we found it?
         local monster = G.monster[j]
         if not ns.Monster.hasFlag(monster.flags, K.FL_GENOCIDED) or G.wizard then
            if not ns.Monster.hasFlag(monster.flags, K.FL_GENOCIDED) then
               monster.flags = monster.flags + K.FL_GENOCIDED  -- genocided from the game
            end
            Msg(L["There will be no more %ss."], monster.name)
            -- now wipe out the monsters on this level
            ns.Create.newCaveLevel(G.level)
            ui:Refresh("all")
            return
         end
      end
   end
   Msg(L["You sense failure!"])
end

-- C: the vaporize rock spell.
local function Vaporize()
   local xh, yh = math.min(G.playerx + 1, MAXX - 1), math.min(G.playery + 1, MAXY - 1)
   for i = math.max(G.playerx - 1, 2), xh do
      for j = math.max(G.playery - 1, 2), yh do
         local it = item[i][j]
         if it == K.OWALL then
            -- can't vaporize below V2
            if G.level < VBOTTOM - 2 then
               item[i][j], know[i][j] = 0, 0
            end
         elseif it == K.OSTATUE then
            if not (c[K.HARDGAME] > 3 and rnd(60) < 30) then
               item[i][j] = K.OBOOK
               iarg[i][j] = G.level
               know[i][j] = 0
            end
         elseif it == K.OTHRONE then
            mon[i][j] = K.GNOMEKING
            know[i][j] = 0
            item[i][j] = K.OTHRONE2
            hitp[i][j] = G.monster[K.GNOMEKING].hitpoints
         elseif it == K.OALTAR then
            mon[i][j] = K.DEMONPRINCE
            know[i][j] = 0
            hitp[i][j] = G.monster[K.DEMONPRINCE].hitpoints
            for _ = 1, 4 do ns.Monster.createMonster(K.DEMONPRINCE) end
         end
      end
   end
   -- what it looks like: the rock boiling away on the tiles round the caster (drawn once the walls are gone, else
   -- the wall blocks would hide it)
   if c[K.BLINDCOUNT] == 0 then
      local tiles = {}
      for i = math.max(G.playerx - 1, 1), math.min(G.playerx + 1, MAXX) do
         for j = math.max(G.playery - 1, 1), math.min(G.playery + 1, MAXY) do
            if i ~= G.playerx or j ~= G.playery then tiles[#tiles + 1] = { i, j } end
         end
      end
      ns.ui:Refresh("map")
      ns.ui:Burst(tiles, "*", 900, nil, ns.Visuals.SPELL_BURST[K.SP_VAPORIZE_ROCK])
   end
   for i = math.max(G.playerx - 1, 2), xh do
      for j = math.max(G.playery - 1, 2), yh do
         local m = mon[i][j]
         if m == K.XORN or m == K.TROLL then  -- these take damage from vaporize rock
            IfBlind(i, j)
            ns.Monster.hitm(i, j, 200)
         end
      end
   end
   ns.ui:Refresh("map")
end

-- C: the alter reality spell. Rebuilds the level, keeping its objects and monsters.
local function AlterReality()
   local saved = {}  -- {type 0 object / 1 monster, id, arg}
   for j = 1, MAXY do
      for i = 1, MAXX do
         local xl = item[i][j]
         if xl ~= 0 and xl ~= K.OWALL and xl ~= K.OANNIHILATION then
            saved[#saved + 1] = { 0, xl, iarg[i][j] }
         end
         if mon[i][j] ~= 0 then
            saved[#saved + 1] = { 1, mon[i][j], hitp[i][j] }
         end
         item[i][j] = K.OWALL
         mon[i][j] = 0
         know[i][j] = G.wizard and 1 or 0
      end
   end
   ns.Create.eat(2, 2)
   if G.level == 1 then item[34][MAXY] = 0 end
   local row = rnd(MAXY - 2)  -- C: rnd(MAXY - 2) on 0-based rows, so row + 1 here
   for i = 2, MAXX - 1 do
      item[i][row + 1] = 0
   end
   -- put the objects back in the level
   for index = #saved, 1, -1 do
      local entry = saved[index]
      local trys, i, j = 100, 2, 2
      if entry[1] == 0 then
         while true do
            trys = trys - 1
            if not (trys > 0 and item[i][j] ~= 0) then break end
            i, j = rnd(MAXX - 1) + 1, rnd(MAXY - 1) + 1
         end
         if trys ~= 0 then
            item[i][j] = entry[2]
            iarg[i][j] = entry[3]
         end
      else  -- put the monsters back in
         while true do
            trys = trys - 1
            if not (trys > 0 and (item[i][j] == K.OWALL or mon[i][j] ~= 0)) then break end
            i, j = rnd(MAXX - 1) + 1, rnd(MAXY - 1) + 1
         end
         if trys ~= 0 then
            mon[i][j] = entry[2]
            hitp[i][j] = entry[3]
         end
      end
   end
   LoseInt()
   if not G.wizard then G.spelknow[K.SP_ALTER_REALITY] = 0 end
   ns.Player.positionPlayer()
   ns.ui:Refresh("all")
end

-- The level (times 3, plus 2) a spell needs, where it is not its number less one.
Spells.NEED = { [K.SP_MONSTER_LORE] = 14 }  -- (level 4)

-- What each spell does (C: the switch of speldamage()). Each function gets the level of
-- the caster and returns nothing; the spell number shifts to the K.SP_ ids.
local CAST = {}

CAST[K.SP_PROTECTION] = function()
   if c[K.PROTECTIONTIME] == 0 then c[K.MOREDEFENSES] = c[K.MOREDEFENSES] + 2 end  -- protection field +2
   c[K.PROTECTIONTIME] = c[K.PROTECTIONTIME] + 250
end

CAST[K.SP_MAGIC_MISSILE] = function(clev)
   local damage = rnd((clev + 1) * 2) + clev + 3
   GoDirect(K.SP_MAGIC_MISSILE, damage, clev >= 2 and L["Your missiles hit the %s."] or L["Your missile hit the %s."], 40, "+")
end

CAST[K.SP_DEXTERITY] = function()
   if c[K.DEXCOUNT] == 0 then c[K.DEXTERITY] = c[K.DEXTERITY] + 3 end
   c[K.DEXCOUNT] = c[K.DEXCOUNT] + 400
end

CAST[K.SP_SLEEP] = function()
   local hits = rnd(3) + 1
   Direct(K.SP_SLEEP, ns.Monster.fullHit(hits), L["While the %s slept, you smashed it %d times."], hits)
end

CAST[K.SP_CHARM_MONSTER] = function()
   c[K.CHARMCOUNT] = c[K.CHARMCOUNT] + c[K.CHARISMA] * 2
end

CAST[K.SP_SONIC_SPEAR] = function(clev)
   GoDirect(K.SP_SONIC_SPEAR, rnd(10) + 15 + clev, L["The sound damages the %s."], 70, "@")
end

CAST[K.SP_WEB] = function()
   local hits = rnd(3) + 2
   Direct(K.SP_WEB, ns.Monster.fullHit(hits), L["While the %s is entangled, you hit it %d times."], hits)
end

CAST[K.SP_STRENGTH] = function()
   if c[K.STRCOUNT] == 0 then c[K.STREXTRA] = c[K.STREXTRA] + 3 end
   c[K.STRCOUNT] = c[K.STRCOUNT] + 150 + rnd(100)
end

CAST[K.SP_ENLIGHTENMENT] = function()
   local xl, yl = ns.vxy(G.playerx - 15, G.playery - 5)
   local xh, yh = ns.vxy(G.playerx + 16, G.playery + 6)
   for y = yl, yh do
      for x = xl, xh do
         know[x][y] = 1
      end
   end
   ns.ui:Refresh("map")
end

CAST[K.SP_HEALING] = function(clev)
   ns.Player.raiseHP(20 + clev * 2)
end

CAST[K.SP_CURE_BLINDNESS] = function()
   c[K.BLINDCOUNT] = 0
end

CAST[K.SP_CREATE_MONSTER] = function()
   ns.Monster.createMonster(ns.Monster.makeMonst(G.level + 1) + 8)
end

CAST[K.SP_PHANTASMAL_FORCES] = function(clev)
   if rnd(11) + 7 <= c[K.WISDOM] then
      Direct(K.SP_PHANTASMAL_FORCES, rnd(20) + 20 + clev, L["The %s believed!"], 0)
   else
      Msg(L["It didn't believe the illusions!"])
   end
end

-- The amulet of invisibility adds more time.
CAST[K.SP_INVISIBILITY] = function()
   local amulets = 0
   for i = 1, K.IVENSIZE do
      if iven[i] == K.OAMULET then amulets = amulets + 1 + ivenarg[i] end
   end
   c[K.INVISIBILITY] = c[K.INVISIBILITY] + amulets * 128 + 12
   if amulets > 0 then ns.ItemInfo.discover(K.OAMULET) end
end

CAST[K.SP_FIREBALL] = function(clev)
   GoDirect(K.SP_FIREBALL, rnd(25 + clev) + 25 + clev, L["The fireball hits the %s."], 40, "*")
end

CAST[K.SP_COLD] = function(clev)
   -- (a little weaker than the old missile: it hits everything in its reach)
   ConeDirect(K.SP_COLD, rnd(15) + 20 + clev, L["The cone of cold strikes the %s."], 70, "O")
end

CAST[K.SP_POLYMORPH] = function()
   DirPoly(K.SP_POLYMORPH)
end

CAST[K.SP_CANCELLATION] = function(clev)
   c[K.CANCELLATION] = c[K.CANCELLATION] + 5 + clev
end

CAST[K.SP_HASTE_SELF] = function(clev)
   c[K.HASTESELF] = c[K.HASTESELF] + 7 + clev
end

CAST[K.SP_CLOUD_KILL] = function()
   OmniDirect(K.SP_CLOUD_KILL, 30 + rnd(10), L["The %s gasps for air!"], "%", { 0.5, 0.9, 0.4 })
end

CAST[K.SP_VAPORIZE_ROCK] = Vaporize

CAST[K.SP_DEHYDRATION] = function(clev)
   Direct(K.SP_DEHYDRATION, 100 + clev, L["The %s shrivels up."], 0)
end

CAST[K.SP_LIGHTNING] = function(clev)
   GoDirect(K.SP_LIGHTNING, rnd(25) + 20 + clev * 2, L["A lightning bolt hits the %s."], 1, "~")
end

CAST[K.SP_DRAIN_LIFE] = function()
   local drain = math.min(c[K.HP] - 1, idiv(c[K.HPMAX], 2))
   Direct(K.SP_DRAIN_LIFE, drain + drain, "", 0)
   c[K.HP] = c[K.HP] - drain
end

CAST[K.SP_INVULNERABILITY] = function()
   if c[K.GLOBE] == 0 then c[K.MOREDEFENSES] = c[K.MOREDEFENSES] + 10 end
   c[K.GLOBE] = c[K.GLOBE] + 200
   LoseInt()
end

CAST[K.SP_FLOOD] = function(clev)
   OmniDirect(K.SP_FLOOD, 32 + clev, L["The %s struggles for air in your flood!"], "~", { 0.4, 0.6, 1 })
end

CAST[K.SP_FINGER_OF_DEATH] = function()
   if rnd(151) == 63 then
      Msg(L["Your heart stopped!"])
      ns.ui:Nap(4000)
      ns.Player.died(270)
      return
   end
   if c[K.WISDOM] > rnd(10) + 10 then
      Direct(K.SP_FINGER_OF_DEATH, 2000, L["The %s's heart stopped."], 0)
   else
      Msg(L["It didn't work."])
   end
end

CAST[K.SP_SCARE_MONSTER] = function(clev)
   c[K.SCAREMONST] = c[K.SCAREMONST] + rnd(10) + clev
   -- the hand of fear makes it last longer
   for i = 1, K.IVENSIZE do
      if iven[i] == K.OHANDofFEAR then
         c[K.SCAREMONST] = c[K.SCAREMONST] * 3
         break
      end
   end
end

CAST[K.SP_HOLD_MONSTER] = function(clev)
   c[K.HOLDMONST] = c[K.HOLDMONST] + rnd(10) + clev
end

CAST[K.SP_TIME_STOP] = function(clev)
   c[K.TIMESTOP] = c[K.TIMESTOP] + rnd(20) + clev * 2
end

CAST[K.SP_TELEPORT_AWAY] = function()
   TDirect(K.SP_TELEPORT_AWAY)
end

CAST[K.SP_MAGIC_FIRE] = function(clev)
   OmniDirect(K.SP_MAGIC_FIRE, 35 + rnd(10) + clev, L["The %s cringes from the flame."], "^", { 1, 0.5, 0.2 })
end

CAST[K.SP_MAKE_A_WALL] = function()
   MakeWall(K.SP_MAKE_A_WALL)
end

CAST[K.SP_SPHERE_OF_ANNIHILATION] = function()
   if rnd(23) == 5 and not G.wizard then
      Msg(L["You have been enveloped by the zone of nothingness!"])
      ns.ui:Nap(4000)
      ns.Player.died(258)
      return
   end
   LoseInt()
   local x, y, dir = DirSub()  -- get the direction of the sphere
   if x then
      ns.Sphere.newsphere(x, y, dir, rnd(20) + 11)  -- make a sphere
   end
end

CAST[K.SP_GENOCIDE] = function()
   GenMonst()
   G.spelknow[K.SP_GENOCIDE] = 0
   LoseInt()
end

-- The C asks for the direction of the genocide spell here (a quirk), so does this.
CAST[K.SP_SUMMON_DEMON] = function()
   local claws = ns.Visuals.SPELL_BURST[K.SP_SUMMON_DEMON]
   if rnd(100) > 30 then
      Direct(K.SP_GENOCIDE, 150, L["The demon strikes at the %s."], 0, claws)
      return
   end
   if rnd(100) > 15 then
      Msg(L["Nothing seems to have happened."])
      return
   end
   Strike(G.playerx, G.playery, claws)
   Msg(L["The demon turned on you and then vanished!"])
   G.lastnum = 277
   ns.Player.losehp(rnd(40) + 30)  -- must say killed by a demon
end

CAST[K.SP_WALK_THROUGH_WALLS] = function()
   c[K.WTW] = c[K.WTW] + rnd(10) + 5
end

CAST[K.SP_ALTER_REALITY] = AlterReality

-- Monster lore (not in the original): studies the monster next to you and tells all of it,
-- exactly.  The bestiary keeps what it learned.
CAST[K.SP_MONSTER_LORE] = function()
   if IsConfused() then return end
   local x, y = DirSub()
   if not x then return end
   local m = ns.Display.visibleMonster(x, y)
   if m == 0 then
      Msg(L["There is nothing there to study."])
      return
   end
   IfBlind(x, y)
   local B = ns.Bestiary
   B.see(m)
   B.lore(m)
   local data = G.monster[m]
   local function Range(low, high) return low == high and tostring(low) or string.format("%d-%d", low, high) end
   Msg(L["The %s: level %d, armor class %d, hit points %d of %d."], G.lastmonst, data.level, data.armorclass, hitp[x][y], data.hitpoints)
   local low, high = B.damage(m, 0)
   local armored_low, armored_high = B.damage(m, c[K.AC])
   Msg(L["It hits for %s, or %s through your armor, and is worth %d experience."], Range(low, high), Range(armored_low, armored_high), data.experience)
   local specials = B.specials(m)
   if #specials > 0 then Msg(L["Special attacks: %s."], table.concat(specials, ", ")) end
   local resists = B.resists(m)
   if #resists > 0 then Msg(L["Not affected by: %s."], table.concat(resists, ", ")) end
   ns.ui:Refresh("all")
end

CAST[K.SP_PERMANENCE] = function()
   ns.Magic.adjustTime(-99999)
   G.spelknow[K.SP_PERMANENCE] = 0  -- forget
   LoseInt()
end

-- C: speldamage(). Performs the spell the player cast.
function Spells.speldamage(spell)
   local cast = CAST[spell]
   if not cast then return end  -- no such spell

   if c[K.TIMESTOP] ~= 0 then  -- not if time stopped
      Msg(L["It didn't seem to work."])
      return
   end
   if rnd(23) == 7 or rnd(18) > c[K.INTELLIGENCE] then
      Msg(L["It didn't work!"])
      return
   end
   local clev = c[K.LEVEL]
   if clev * 3 + 2 < (Spells.NEED[spell] or spell - 1) then
      Msg(L["Nothing happens. You seem inexperienced."])
      return
   end
   cast(clev)
   -- (what the spells on the caster look like: after it, so a cure for blindness is seen)
   Strike(G.playerx, G.playery, ns.Visuals.SPELL_SELF[spell])
end

-- C: cast(). Asks for the three letter code of a spell and casts it.
function Spells.cast()
   local ui = ns.ui
   if c[K.SPELLS] <= 0 then
      Msg(L["You don't have any mana!"])
      return
   end
   local T = ns.Tables
   local found
   repeat
      local code = ui:PickSpell()
      if not code then
         Msg(L["aborted."])
         return
      end
      c[K.SPELLS] = c[K.SPELLS] - 1
      -- (the C searches in order)
      for i = 1, SPNUM do
         if T.spelcode[i] == code and G.spelknow[i] ~= 0 then
            Msg(L["Casting %s (%s)."], code, T.spelname[i])
            ui:Sound("cast")
            G.castName = T.spelname[i]  -- (the lance of death says which spell it amplifies)
            Spells.speldamage(i)
            G.castName = nil
            found = true
            break
         end
      end
      ui:Refresh("all")
   until found or G.dead
end
