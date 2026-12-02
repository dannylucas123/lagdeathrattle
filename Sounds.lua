-- LAGDeathRattles: death rattle sounds shipped with the addon.
--
-- Every sound <name> is the file  Sounds\deathrattle_<name>.mp3  (lowercase).
-- In the options panel each character can be given any of these sounds.
--
-- "Automatic" (the default for every character): a sound whose name the character's
-- name starts with is used automatically - "sarang" plays for Sarang, Sarangbow, ... -
-- otherwise "default". The longest matching name wins.
--
-- You can also add sounds in-game without editing this file: put the mp3 in Sounds\
-- and type its name in "Add sound" in the options panel (or /ldr addsound <name>).
-- After adding a new file, restart the game - /reload does not pick up new sound files.
-- (Addons can't look inside a folder to see which files exist, hence this list.)
local _, LDR = ...

LDR.SOUNDS = {
    "default",
    "grenford",
    "hyroks",
    "sarang",
}
