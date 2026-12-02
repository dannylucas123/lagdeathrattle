Death rattle sounds

Every sound is a file named  deathrattle_<name>.mp3  (lowercase), e.g.
  deathrattle_default.mp3     the fallback sound
  deathrattle_sarang.mp3      "sarang"

To add your own sound:
  1. put deathrattle_<name>.mp3 in this folder
  2. restart the game (a /reload does not pick up new sound files)
  3. in Options > AddOns > LAGDeathRattles, type <name> in "Add sound"
     (or /ldr addsound <name>)
  4. pick it in a character's sound dropdown

Sounds listed in ..\Sounds.lua ship with the addon for everyone.
"Automatic" uses the sound whose name the character's name starts with
(e.g. "sarang" for Sarangbow), otherwise "default".
