-- LAGDeathRattles: death rattle sounds shipped with the addon, and who they belong to.
--
-- Every sound <name> is the file  Sounds\deathrattle_<name>.mp3  (lowercase).
-- "default" always exists and doesn't need to be listed.
--
-- Each sound lists the characters it belongs to: full names exactly as the game shows
-- them (upper/lower case doesn't matter, the realm is ignored). One name per player is
-- enough: alts on the same WoW account get the same sound automatically, once a client
-- has seen a hello from both the listed character and the alt (LAGDeathRattles 0.4.0+).
-- A name may only appear under one sound. A sound may also list no names yet: {}.
--
-- In the options panel this shows as "Default (<sound>)". Players can still pick another
-- sound in their panel - for linked characters that pick applies to all of that player's
-- characters - and their pick wins on their own client.
--
-- Sounds can also be added in-game for testing (/ldr addsound <name>) without editing
-- this file; those have no names attached and are only assignable in the options panel.
-- After adding a new mp3, restart the game - /reload does not pick up new sound files.
-- (Addons can't look inside a folder to see which files exist, hence this list.)
local _, LDR = ...

LDR.SOUNDS = {
    grenford = { "Grenford Crowley" },
    hyroks   = { "Hyroks Bramblehide" },
    sarang   = { "Sarang Ashmoore" },
    illasei = { "Illasei Duskstalker" },
    deacon = { "Deacon Struct" }
}
