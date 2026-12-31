# Studio Admin Powers

These are Roblox Studio scripts, not executor scripts.

## Install
1. In Roblox Studio, create a **Script** in ServerScriptService named `AdminPowers` and paste `AdminPowers.server.lua`.
2. Create a **LocalScript** in StarterPlayer > StarterPlayerScripts named `AdminPowersClient` and paste `AdminPowers.client.lua`.
3. In the server script, replace the example number in `ADMIN_USER_IDS` with your Roblox numeric UserId.
4. Test in a private Studio session first.

## Chat commands
- `!speed 32` — set your WalkSpeed (default reset is 16)
- `!health 500` — set max health and heal
- `!heal` — restore health
- `!invis` / `!visible` — toggle your character visibility
- `!fly` — toggle flight
- `!clone` — spawn a copy beside you
- `!giant` — spawn a large copy
- `!orbit` — spawn copies orbiting you
- `!earth` — create a harmless ring/formation of rocks around you
- `!stopclones` — remove spawned copies and rock formations

This first version affects only the admin character and spawned NPC-style copies/parts. It does not fling or forcibly reshape other players.
