Death rattle sounds

Every sound is a file named  deathrattle_<name>.mp3  (lowercase), e.g.
  deathrattle_default.mp3     the fallback sound
  deathrattle_sarang.mp3      "sarang"

Shipping a sound for a player (addon maintainer):
  1. put deathrattle_<name>.mp3 in this folder
  2. in ..\Sounds.lua add a line:   <name> = { "Full Character Name" },
     One name per player is enough - their alts get the same sound automatically.
  3. sync the addon; everyone restarts the game (a /reload does not pick up new files)

Testing your own sound before submitting it:
  1. put deathrattle_<name>.mp3 in this folder and restart the game
  2. in Options > AddOns > LAGDeathRattles, type <name> in "Add sound"
     (or /ldr addsound <name>)
  3. pick it in a character's sound dropdown and press Test

"Default (<sound>)" in the dropdown is the sound from Sounds.lua for that character
(or for another character on the same account); "Default" means the fallback sound.
