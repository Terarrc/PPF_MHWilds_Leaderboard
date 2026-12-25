# How to install
Simply put the all the files in MHWilds' root folder : "Steam/steamapps/common/MonsterHunterWilds/"

# Mod function
This mod uses one regular LUA script mod to create a Json after the last monster of a quest is defeated.
Most of this code is directly adapted from Wesslen's Record Keeper mod : https://www.nexusmods.com/monsterhunterwilds/mods/1921

On a second part it uses the C# API of ReFramework to send the Json post quest completion to the server configured in "sender.cs"
The information is then processed on the leaderboards of our site.
