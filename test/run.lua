-- Behavioural tests for PB's CyrodiilAlert.
--
-- The add-on runs on a console, where one real test costs a whole session: build, upload, boot
-- the PS5, log in, ride into Cyrodiil -- and then wait for somebody to attack the right keep.
-- The interesting cases (a siege that lasts past the repeat time, a keep that flips while it is
-- being hit) cannot be arranged on demand at all. harness.lua stubs the part of the client the
-- add-on actually touches -- the keep list, the alliances, the update timer and the clock --
-- so every one of those endings can be played out here in a few milliseconds.
--
--   lua test/run.lua        (from the add-on folder; any Lua 5.1+)

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/") or ".")
ADDON_DIR = HERE .. "/.."

local failures = 0
local function check(label, got, want)
	local ok = got == want
	if not ok then failures = failures + 1 end
	print(string.format("%s %-58s got=%s want=%s", ok and "PASS" or "FAIL", label, tostring(got), tostring(want)))
end

-- Collect the keys a lang file defines without disturbing the live string table.
local function CollectStringKeys(path)
	local collected = {}
	local realCreate = ZO_CreateStringId
	local realVersion = SafeAddVersion
	ZO_CreateStringId = function(id) collected[id] = true end
	SafeAddVersion = function() end
	dofile(path)
	ZO_CreateStringId = realCreate
	SafeAddVersion = realVersion
	return collected
end

dofile(HERE .. "/harness.lua")

local CHALMAN, ARRIUS, VLASTARUS, MINE, BRIDGE = 11, 12, 20, 31, 40
local EP, AD, DC = ALLIANCE_EBONHEART_PACT, ALLIANCE_ALDMERI_DOMINION, ALLIANCE_DAGGERFALL_COVENANT

-- Deliberately shuffled, and Chalman appears twice: once in the campaign the player is standing
-- in and once in the campaign they are homed to, which is what the client really reports.
local function FreshWorld()
	return {
		{ id = ARRIUS, bg = BGQUERY_LOCAL, keepType = KEEPTYPE_KEEP, name = "Arrius Keep", alliance = AD, attacked = false },
		{ id = CHALMAN, bg = BGQUERY_ASSIGNED_CAMPAIGN, keepType = KEEPTYPE_KEEP, name = "Chalman Keep", alliance = EP, attacked = false },
		{ id = BRIDGE, bg = BGQUERY_LOCAL, keepType = KEEPTYPE_BRIDGE, name = "Alessia Bridge", alliance = EP, attacked = false },
		{ id = CHALMAN, bg = BGQUERY_LOCAL, keepType = KEEPTYPE_KEEP, name = "Chalman Keep", alliance = EP, attacked = false },
		{ id = MINE, bg = BGQUERY_LOCAL, keepType = KEEPTYPE_RESOURCE, name = "Chalman Mine", alliance = EP, attacked = false },
		{ id = VLASTARUS, bg = BGQUERY_LOCAL, keepType = KEEPTYPE_TOWN, name = "Vlastarus", alliance = EP, attacked = false },
	}
end

local addon

local function WatchCount()
	local count = 0
	for _ in pairs(addon.watch) do count = count + 1 end
	return count
end

-- Back to a world nobody is attacking, with the settings as they shipped.
local function ResetWorld()
	SetWorld(FreshWorld())
	SetPlayerAlliance(EP)
	SetInAvA(true)
	Slash("reset")
	Advance(5)
	ClearOutput()
end

print("\n== 1. load ==")
Fire(EVENT_ADD_ON_LOADED, "PBsCyrodiilAlert")
addon = PBS_CYRODIIL_ALERT
check("version read from manifest", addon.version, "2.8.3")
check("slash command registered", type(SLASH_COMMANDS["/pbalert"]), "function")
check("short slash registered", type(SLASH_COMMANDS["/pbca"]), "function")
check("no timer before the world exists", TimerRunning(), false)
check("nothing said at load", Lines(), 0)

print("\n== 2. the world comes up ==")
SetWorld(FreshWorld())
Fire(EVENT_PLAYER_ACTIVATED)
check("timer running", TimerRunning(), true)
check("timer period is the default 5 s", TimerInterval(), 5)
check("no login banner by default", Lines(), 0)
check("panel rows built", #PanelRows, 97)
check("interval slider is on the panel", PanelRow("Check every").max, 60)
check("quiet world says nothing", (Advance(20) or Lines()), 0)

print("\n== 3. a keep of ours comes under attack ==")
ClearOutput()
SetKeep(CHALMAN, { attacked = true })
Advance(5)
check("one line, not one per campaign row", Lines(), 1)
check("names the keep", Said("Chalman Keep"), true)
check("says what kind of holding it is", Said("[Keep]"), true)
check("in red", Colour("Chalman Keep"), "FF4040")
check("one holding being watched", WatchCount(), 1)

print("\n== 4. a siege that goes on ==")
ClearOutput()
Advance(55)
check("silent inside the repeat window", Lines(), 0)
Advance(5)
check("said again once the minute is up", Lines(), 1)
check("still-under-attack wording", Said("still under attack"), true)
check("with how long it has been going", Said("1:00"), true)
check("still red", Colour("still under attack"), "FF4040")

print("\n== 5. the attack is beaten off ==")
ClearOutput()
SetKeep(CHALMAN, { attacked = false })
Advance(5)
check("one line", Lines(), 1)
check("held wording", Said("still ours"), true)
check("in blue", Colour("still ours"), "66B0FF")
check("nothing left to watch", WatchCount(), 0)
ClearOutput()
Advance(30)
check("and it stays quiet afterwards", Lines(), 0)

print("\n== 6. the keep is lost ==")
ClearOutput()
SetKeep(CHALMAN, { attacked = true })
Advance(5)
check("attack alerted", Said("is under attack"), true)
ClearOutput()
-- Flipped, and still under attack -- our side is already hitting it back. The ending has to be
-- read off the owner, not off the attack flag.
SetKeep(CHALMAN, { alliance = AD })
Advance(5)
check("one line", Lines(), 1)
check("lost wording", Said("has been taken"), true)
check("names who took it", Said("Aldmeri Dominion"), true)
check("in yellow", Colour("has been taken"), "FFC820")
check("nothing left to watch", WatchCount(), 0)
ClearOutput()
Advance(120)
check("an enemy keep under attack is not our business", Lines(), 0)

print("\n== 7. only our own holdings ==")
ResetWorld()
SetKeep(ARRIUS, { attacked = true })
Advance(10)
check("an enemy keep under attack says nothing", Lines(), 0)
SetKeep(BRIDGE, { attacked = true })
Advance(10)
check("a bridge says nothing, ours or not", Lines(), 0)

print("\n== 8. which kinds are watched ==")
ResetWorld()
SetKeep(MINE, { attacked = true })
Advance(10)
check("resources are off by default", Lines(), 0)
Slash("resources on")
ClearOutput()
Advance(10)
check("and alert once switched on", Said("Chalman Mine"), true)
check("named as a resource", Said("[Resource]"), true)
ResetWorld()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("towns are on by default", Said("Vlastarus"), true)
check("named as a town", Said("[Town]"), true)

print("\n== 9. leaving and re-entering the campaign ==")
ResetWorld()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("attack alerted", Said("Vlastarus"), true)
ClearOutput()
SetInAvA(false)
Advance(10)
check("no ending is invented on the way out", Lines(), 0)
check("and nothing is left being watched", WatchCount(), 0)
SetInAvA(true)
Advance(10)
check("coming back re-reads the fight that is still on", Said("Vlastarus"), true)

print("\n== 10. attacks already in progress when you arrive ==")
ResetWorld()
Slash("existing off")
Slash("forget")
SetKeep(VLASTARUS, { attacked = true })
ClearOutput()
Advance(10)
check("the first pass records it silently", Lines(), 0)
check("but it is being watched", WatchCount(), 1)
Advance(55)
check("and the repeat still reports it", Said("still under attack"), true)

print("\n== 11. the settings that change the timer ==")
ResetWorld()
Slash("every 10")
check("interval taken", addon.sv.intervalSeconds, 10)
check("timer re-registered with it", TimerInterval(), 10)
ClearOutput()
Slash("every 999")
check("out-of-range interval refused", Said("between 1 and 60"), true)
check("and the old one kept", TimerInterval(), 10)
Slash("repeat 120")
check("repeat taken", addon.sv.repeatSeconds, 120)
ClearOutput()
Slash("repeat 3")
check("out-of-range repeat refused", Said("between 15 and 600"), true)
check("and the old one kept", addon:RepeatSeconds(), 120)

print("\n== 12. the master switch ==")
ResetWorld()
Slash("off")
check("timer stopped", TimerRunning(), false)
SetKeep(VLASTARUS, { attacked = true })
ClearOutput()
Advance(60)
check("and nothing is said while it is off", Lines(), 0)
ClearOutput()
Slash("on")
check("timer running again", TimerRunning(), true)
-- Switching back on prints the status, and the status is produced by running a real pass --
-- so the attack that was going on unwatched is reported there and then, before the next tick.
check("and the standing attack is picked up at once", Said("Vlastarus"), true)

print("\n== 13. the list, which is the instrument ==")
ResetWorld()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
ClearOutput()
Slash("list")
check("counts what the client reported", Said("6 holdings reported"), true)
check("counts this campaign only", Said("5 in this campaign"), true)
check("lists a watched holding with its owner", Said("Ebonheart Pact"), true)
check("and marks the one under attack", Said("UNDER ATTACK"), true)
check("a resource is not listed while it is switched off", Said("Chalman Mine"), false)

print("\n== 14. status ==")
ClearOutput()
Slash("")
check("says the build", Said("PB\u{2019}s CyrodiilAlert 2.8.3"), true)
check("says the period", Said("watching every 5 s"), true)
check("says what it watches", Said("Keeps and outposts, Towns"), true)
check("says your alliance", Said("your alliance: Ebonheart Pact"), true)
check("counts the alerts it has given", Said("alerts this session"), true)
check("says whether enemy holdings are reported", Said("fights at enemy holdings: off"), true)

print("\n== 15. fights at enemy holdings ==")
ResetWorld()
SetKeep(ARRIUS, { attacked = true })
Advance(10)
check("an enemy keep says nothing by default", Lines(), 0)
Slash("offense on")
-- Switched on, fights are still filtered to the ones our own siege is at. Section 17 is that
-- filter; this section is what it filters, so it is taken off here.
check("the siege filter is on out of the box", addon.sv.offenseOursOnly, true)
Slash("offense ours off")
ClearOutput()
Advance(10)
check("one line once switched on", Lines(), 1)
check("names the enemy keep", Said("Arrius Keep"), true)
check("and who holds it", Said("Aldmeri Dominion"), true)
-- The client never says who is attacking, so neither does the line.
check("says a fight started, not that we started it", Said("a fight has started"), true)
check("in green", Colour("a fight has started"), "5CD65C")
ClearOutput()
Advance(60)
check("a long fight is said again", Said("the fight is still going"), true)
ClearOutput()
SetKeep(ARRIUS, { attacked = false })
Advance(10)
check("a fight that ends with nothing changing is not news", Lines(), 0)
check("and nothing is left being watched", WatchCount(), 0)
SetKeep(ARRIUS, { attacked = true })
Advance(10)
ClearOutput()
SetKeep(ARRIUS, { alliance = EP })
Advance(10)
-- Two lines, and both are wanted: we took it, and the side that lost it is already hitting it
-- back -- which makes it a holding of ours under attack, on the very next pass.
check("but taking it is", Lines(), 2)
check("taken wording", Said("is ours"), true)
check("in blue, like any good ending", Colour("is ours"), "66B0FF")
check("and it is immediately a keep of ours under attack", Said("is under attack"), true)
check("in red", Colour("is under attack"), "FF4040")
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("our own holdings still alert while offense is on", Colour("Vlastarus"), "FF4040")
SetKeep(ARRIUS, { alliance = AD, attacked = true })
Advance(10)
ClearOutput()
Slash("offense off")
ClearOutput()
SetKeep(ARRIUS, { alliance = EP })
Advance(10)
-- The entry made while offense was on must not survive to produce a "taken" line after it was
-- switched off. Arrius is named all the same -- it is ours now, and it is being attacked.
check("no taken line from an entry made before it was switched off", Said("is ours"), false)
check("it is simply one of ours under attack now", Colour("Arrius Keep"), "FF4040")

print("\n== 16. the siege count, which is the only hint about who ==")
ResetWorld()
Slash("offense on")
SetKeep(ARRIUS, { attacked = true, sieges = { [EP] = 2 } })
ClearOutput()
Advance(10)
check("our own siege at an enemy keep is reported", Said("your alliance has 2 siege"), true)
ClearOutput()
Slash("list")
check("and the list prints it too", Said("your siege: 2"), true)
ResetWorld()
Slash("offense on")
Slash("offense ours off")
Slash("resources on")
-- A resource has no siege limit, so the client has no count to give. The add-on must not
-- print one even when a stub offers it.
SetKeep(MINE, { alliance = AD, attacked = true, sieges = { [EP] = 3 } })
ClearOutput()
Advance(10)
check("a resource still alerts", Said("Chalman Mine"), true)
check("but carries no siege count", Said("siege"), false)

print("\n== 17. only where our own siege is standing ==")
ResetWorld()
Slash("offense on")
check("on by default", addon.sv.offenseOursOnly, true)
SetKeep(ARRIUS, { attacked = true })
ClearOutput()
Advance(10)
-- Nobody of ours is sieging it: this is somebody else's fight, and it is not reported.
check("a fight with no siege of ours is not ours", Lines(), 0)
check("but it is being watched", WatchCount(), 1)

-- Our siege goes up while the fight is already running. That is the moment it becomes a push
-- of ours, and it is said then -- as a beginning, because for us it is one.
SetKeep(ARRIUS, { sieges = { [EP] = 3 } })
Advance(10)
-- With our siege up, the line that goes out is the one that carries the count -- which is the
-- whole reason the filter let it through.
check("said the moment our siege is up", Said("Arrius Keep"), true)
check("with the count", Said("your alliance has 3 siege"), true)
check("in green", Colour("your alliance has 3 siege"), "5CD65C")
ClearOutput()
Advance(60)
check("and it repeats like any other", Said("the fight is still going"), true)

-- Taking it is reported whether or not the fight was ever ours to report.
ResetWorld()
Slash("offense on")
SetKeep(ARRIUS, { attacked = true })
Advance(10)
ClearOutput()
check("nothing said about the fight", Lines(), 0)
SetKeep(ARRIUS, { alliance = EP })
Advance(10)
check("but taking it still is", Said("is ours"), true)

-- A resource has no siege limit, so the client has no count for it and the filter can never be
-- satisfied there. That is a real cost of the setting, and it is a tested one.
ResetWorld()
Slash("offense on")
Slash("resources on")
SetKeep(MINE, { alliance = AD, attacked = true, sieges = { [EP] = 3 } })
ClearOutput()
Advance(10)
check("a holding with no siege count never passes the filter", Lines(), 0)
Slash("offense ours off")
Slash("forget")
ClearOutput()
Advance(10)
check("and reports again once the filter is off", Said("Chalman Mine"), true)

-- Our own holdings are not affected by any of this.
ResetWorld()
Slash("offense on")
SetKeep(VLASTARUS, { attacked = true })
ClearOutput()
Advance(10)
check("our own keeps alert with no siege of ours anywhere", Colour("Vlastarus"), "FF4040")

print("\n== 18. a client with no window manager ==")
-- Everything on screen is optional, and none of it may take the chat side down with it.
ResetWorld()
WindowManagerBroken = true
Slash("hud on")
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("chat still gets the alert", Said("Vlastarus"), true)
check("nothing is drawn", HudLines(), 0)
check("and the status says so", addon.hud:Available(), false)
ClearOutput()
Slash("")
check("out loud", Said("could not be created"), true)
WindowManagerBroken = false
addon.hud.failed = false

print("\n== 19. the on-screen display ==")
ResetWorld()
check("off by default", addon.sv.hud.enabled, false)
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("so nothing is drawn", HudLines(), 0)

ResetWorld()
Slash("hud on")
SetKeep(VLASTARUS, { attacked = true })
ClearOutput()
Advance(10)
check("the alert is drawn", HudLines(), 1)
check("shortened for a glance", HudText(), "UNDER ATTACK: [Town] Vlastarus")
check("chat still gets the long form", Said("is under attack!"), true)
check("the window is showing", HudHidden(), false)
check("in the attack colour", HudColour("Vlastarus"), "FF4040")

-- held is not on the screen list by default, so the ending is chat-only.
ClearOutput()
SetKeep(VLASTARUS, { attacked = false })
Advance(10)
check("an alert not on the screen list stays in chat", Said("still ours"), true)
check("and is not drawn", HudText():find("HELD", 1, true), nil)
Slash("hud held on")
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
SetKeep(VLASTARUS, { attacked = false })
Advance(10)
check("until it is switched on", HudText():find("HELD", 1, true) ~= nil, true)

print("\n== 20. lines expire, and no more than three are up ==")
ResetWorld()
Slash("hud on")
Slash("hud lost on")
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("one line", HudLines(), 1)
Advance(6)
check("gone once its time is up", HudLines(), 0)
check("and the window is hidden again", HudHidden(), true)
check("the expiry timer stops with it", UpdateRunning("PBsCyrodiilAlertHUDUpdate"), false)
ResetWorld()
Slash("hud on")
addon.hud:Push("attack", "one")
addon.hud:Push("attack", "two")
addon.hud:Push("attack", "three")
addon.hud:Push("attack", "four")
check("never more than three at once", HudLines(), 3)
check("and it is the oldest that goes", HudText():find("one", 1, true), nil)
check("newest kept", HudText():find("four", 1, true) ~= nil, true)

print("\n== 21. the look is settable ==")
ResetWorld()
Slash("hud on")
addon.hud:Push("attack", "sample")
check("default font descriptor", addon.hud.label.font, "$(BOLD_FONT)|32|soft-shadow-thick")
check("anchored below the compass", addon.hud.window.anchors[1].point, "TOP")
check("by the default offset", addon.hud.window.anchors[1].y, 220)
PanelRow("Typeface").setFunction(nil, nil, { data = "$(GAMEPAD_BOLD_FONT)" })
PanelRow("Size").setFunction(48)
PanelRow("Outline").setFunction(nil, nil, { data = "thick-outline" })
check("the panel rebuilds the descriptor", addon.hud.label.font, "$(GAMEPAD_BOLD_FONT)|48|thick-outline")
PanelRow("Position").setFunction(nil, nil, { data = "BOTTOM" })
PanelRow("Move sideways").setFunction(-120)
PanelRow("Move up or down").setFunction(-60)
check("and the position", addon.hud.window.anchors[1].point, "BOTTOM")
check("with both offsets", addon.hud.window.anchors[1].x, -120)
check("applied", addon.hud.window.anchors[1].y, -60)
check("the dropdown reads the stored face back", PanelRow("Typeface").getFunction(), "Gamepad bold")
-- Nonsense in the saved variables must not reach SetFont.
addon.sv.hud.face = "$(HANDWRITTEN_FONT)"
addon.sv.hud.size = 9999
check("an unknown face falls back", addon.hud:Face(), "$(BOLD_FONT)")
check("an absurd size is clamped", addon.hud:Size(), 64)

print("\n== 22. colours, per alert and per surface ==")
ResetWorld()
Slash("hud on")
-- Out of the box there is one set of colours: recolour it for chat and the screen follows.
check("the screen follows chat to begin with", addon.sv.hudFollowsChatColours, true)
Slash("colour attack chat gold")
SetKeep(VLASTARUS, { attacked = true })
ClearOutput()
Advance(10)
check("chat takes the new colour", Colour("Vlastarus"), "FFC820")
check("and the screen follows it", HudColour("Vlastarus"), "FFC820")
check("the screen row shows what is really drawn",
	PanelRowUnder("Colours on screen", "Under attack").getFunction(), "Gold")

-- Choosing a colour for the screen is how you ask for the two to differ.
ClearOutput()
Slash("colour attack hud green")
check("which is said out loud", Said("the screen now has its own colours"), true)
check("and recorded", addon.sv.hudFollowsChatColours, false)
Slash("forget")
ClearOutput()
Advance(10)
check("the screen takes the new colour", HudColour("Vlastarus"), "5CD65C")
check("and chat keeps its own", Colour("Vlastarus"), "FFC820")

-- Back to one set, and the screen goes back to chat's.
Slash("colour follow on")
Slash("forget")
ClearOutput()
Advance(10)
check("following again", HudColour("Vlastarus"), "FFC820")
check("without forgetting the screen's own choice",
	addon.sv.colours.hud.attack, "5CD65C")
Slash("colour follow off")
Slash("forget")
ClearOutput()
Advance(10)
check("which comes back when it is asked for", HudColour("Vlastarus"), "5CD65C")
Slash("colour attack chat red")
Slash("colour attack chat FF00FF")
Slash("forget")
ClearOutput()
Advance(10)
check("chat can be recoloured separately", Colour("Vlastarus"), "FF00FF")
check("with a raw hex code", addon:Colour("chat", "attack"), "FF00FF")
ClearOutput()
Slash("colour attack chat mauve")
check("a colour that is not one is refused", Said("say a colour name"), true)
check("and nothing is changed", addon:Colour("chat", "attack"), "FF00FF")
ClearOutput()
Slash("colour bogus chat red")
check("so is an alert that is not one", Said("no such alert"), true)
ClearOutput()
Slash("colour attack elsewhere red")
check("and a surface that is not one", Said("say chat or hud"), true)
check("the screen colour dropdown names its shade",
	PanelRowUnder("Colours on screen", "Under attack").getFunction(), "Green")
check("the chat one shows the raw hex it was given",
	PanelRowUnder("Colours in chat", "Under attack").getFunction(), "FF00FF")
check("the follow switch reads back", PanelRow("Use the chat colours on screen too").getFunction(), false)
check("and the screen switch of the same name is untouched",
	PanelRowUnder("On screen", "Under attack").getFunction(), true)
Slash("reset")
check("reset puts the colours back", addon:Colour("chat", "attack"), "FF4040")
check("on both surfaces", addon:Colour("hud", "attack"), "FF4040")
check("and the screen follows chat again", addon.sv.hudFollowsChatColours, true)

print("\n== 23. the test display ==")
ResetWorld()
Slash("hud on")
ClearOutput()
local beforeTest = addon.alerted.attack
Slash("test")
check("one chat line per alert, plus the note", Lines(), 7)
check("named so it cannot be mistaken for a real one", Said("Test Keep"), true)
-- attack and lost are the two on the screen list by default.
check("only the alerts on the screen list are drawn", HudLines(), 2)
check("and it does not count as a real alert", addon.alerted.attack, beforeTest)

print("\n== 24. the campaign summary ==")
ResetWorld()
check("off by default", addon.sv.board.enabled, false)
Advance(10)
check("so nothing is drawn", BoardHidden(), true)

Slash("board on")
Advance(10)
check("the summary is up", BoardHidden(), false)
check("named after the campaign", BoardSaid("Chalman"), true)
-- 6 keeps + 2 outposts, from the client's own holdings count rather than our own tally.
check("holdings from the campaign", BoardSaid("Ebonheart Pact  keeps 8"), true)
check("with the score", BoardSaid("score 12,345"), true)
check("your own alliance is marked", BoardSaid("> Ebonheart Pact"), true)
check("and the others are not", BoardSaid("> Aldmeri"), false)
-- Normalised to upper case on the way in, like every other colour the add-on stores.
check("each line in its alliance's colour", BoardColour("Ebonheart Pact"), "E2352D")
-- The campaign selection screen's own order, whatever the scores: Aldmeri, Ebonheart,
-- Daggerfall. Ebonheart has the highest score here, and is still second.
local text = BoardText()
check("Aldmeri first, though Ebonheart leads on score", text:find("Aldmeri") < text:find("Ebonheart"), true)
check("then Ebonheart, then Daggerfall", text:find("Ebonheart") < text:find("Daggerfall"), true)
SetCampaign({ scores = { [AD] = 100, [EP] = 200, [DC] = 99999 } })
Advance(10)
text = BoardText()
check("and the order does not move when the scores do", text:find("Aldmeri") < text:find("Ebonheart")
	and text:find("Ebonheart") < text:find("Daggerfall"), true)
SetCampaign({ scores = { [AD] = 9000, [EP] = 12345, [DC] = 3000 } })

-- The under-attack column is ours: no API answers it, so it comes off the same pass.
SetKeep(ARRIUS, { attacked = true })
Advance(10)
check("counts what is being fought over", BoardSaid("Aldmeri Dominion  keeps 5  score 9,000  under attack 1"), true)
SetKeep(ARRIUS, { attacked = false })
Advance(10)
-- The column stays, at zero. A number that disappears has to be read before it can be counted.
check("and goes back to zero when the fighting stops",
	BoardSaid("Aldmeri Dominion  keeps 5  score 9,000  under attack 0"), true)
check("on every line, always", BoardSaid("Daggerfall Covenant  keeps 2  score 3,000  under attack 0"), true)

-- By account name (the PSN ID on a console) unless asked otherwise.
SetCampaign({ emperor = { alliance = AD, name = "Sir Someone", account = "@someone_psn" } })
Advance(10)
check("the emperor by account name by default", BoardSaid("Emperor: someone_psn (Aldmeri Dominion)"), true)
check("not by character name", BoardSaid("Sir Someone"), false)
Slash("board emperor character")
check("or by character name when asked", BoardSaid("Emperor: Sir Someone (Aldmeri Dominion)"), true)
check("the panel agrees", PanelRow("Emperor shown by").getFunction(), "Character name")
PanelRow("Emperor shown by").setFunction(nil, nil, { data = "account" })
check("and the panel sets it back", BoardSaid("Emperor: someone_psn"), true)
ClearOutput()
Slash("board emperor sideways")
check("a choice that is not one is refused", Said("say account or character"), true)
-- An empty account name falls back to the character name rather than an empty line.
SetCampaign({ emperor = { alliance = AD, name = "Sir Someone", account = "" } })
Advance(10)
check("no account name: the character name", BoardSaid("Emperor: Sir Someone"), true)
SetCampaign({ emperor = nil })

print("\n== 25. the summary when the campaign is not there ==")
SetCampaign({ id = 0 })
Advance(10)
-- No campaign: holdings fall back to the add-on's own count of the keep list, score to a dash.
check("still drawn from our own count", BoardSaid("keeps"), true)
check("with no score to show", BoardSaid("score -"), true)
SetCampaign({ id = 7 })

SetInAvA(false)
Advance(10)
check("out of Cyrodiil it takes itself down", BoardHidden(), true)
SetInAvA(true)
Advance(10)
check("and comes back", BoardHidden(), false)

Slash("off")
check("the master switch takes it with it", BoardHidden(), true)
Slash("on")
Advance(10)
check("and brings it back", BoardHidden(), false)

-- Switching every kind of holding off silences the alerts; it must not blank the summary,
-- which is a different question.
Slash("keeps off")
Slash("towns off")
Advance(10)
check("no alert kinds left, summary still counted", BoardSaid("Chalman"), true)

print("\n== 26. how busy each alliance is ==")
ResetWorld()
Slash("board on")
-- A fresh session, so far as the population data is concerned.
SetSelectionData({})
PopulationQueries = 0
addon.lastPopulationQuery = nil

Advance(10)
check("unknown reads as a dash", BoardSaid("pop -"), true)
check("and the server is asked", PopulationQueries, 1)
Advance(240)
check("but not again for a good while", PopulationQueries, 1)
Advance(120)
check("and only then a second time", PopulationQueries, 2)

-- The answer. It is indexed by selection index, not campaign id, so the right campaign has to
-- be picked out of the list -- and there is more than one in it.
SetSelectionData({
	{ id = 3, population = { [AD] = CAMPAIGN_POP_LOW, [EP] = CAMPAIGN_POP_LOW, [DC] = CAMPAIGN_POP_LOW } },
	{ id = 7, population = { [AD] = CAMPAIGN_POP_HIGH, [EP] = CAMPAIGN_POP_MEDIUM, [DC] = CAMPAIGN_POP_FULL } },
})
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
-- Drawn as the game's own campaign-browser icon, not as a word.
check("the answer redraws the summary at once", BoardSaid("campaignBrowser_medPop.dds"), true)
check("as an icon, per alliance",
	BoardSaid("Aldmeri Dominion  keeps 5  score 9,000  under attack 0  pop |t100%:100%:EsoUI/Art/Campaign/campaignBrowser_hiPop.dds|t"), true)
check("all three of them", BoardSaid("campaignBrowser_fullPop.dds"), true)
check("and it is this campaign's row, not the other one", BoardSaid("campaignBrowser_lowPop.dds"), false)

-- The word is one setting away, for anyone who would rather read it. Every level is named
-- here: the enum's numbers do not line up with the string suffixes, so each one is a chance to
-- be off by one, and off by one is what a live client showed.
Slash("board pop text")
check("Medium reads as Medium", BoardSaid("Ebonheart Pact  keeps 8  score 12,345  under attack 0  pop Medium"), true)
check("High as High", BoardSaid("Aldmeri Dominion  keeps 5  score 9,000  under attack 0  pop High"), true)
check("Full as Full", BoardSaid("Daggerfall Covenant  keeps 2  score 3,000  under attack 0  pop Full"), true)
Slash("board pop icon")
check("and back to the icon", BoardSaid("campaignBrowser_medPop.dds"), true)

-- The client's getter is asked first, but the add-on knows the paths itself, so a client that
-- has dropped the getter still gets an icon.
IconsBroken = true
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
check("a missing getter still draws the icon", BoardSaid("campaignBrowser_medPop.dds"), true)
IconsBroken = false

-- With no way to build the markup at all, the word rather than a blank column.
local realIconFormat = zo_iconFormat
zo_iconFormat = nil
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
check("and no markup at all falls back to the word", BoardSaid("pop Medium"), true)
zo_iconFormat = realIconFormat
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
ClearOutput()
Slash("board pop sideways")
check("a word that is neither is refused", Said("say icon or text"), true)
-- On a console the campaign screen the player came through is the gamepad one, and it uses a
-- different set of art. The summary should match what they saw.
local realMode = IsInGamepadPreferredMode
IsInGamepadPreferredMode = function() return true end
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
check("gamepad art in gamepad mode", BoardSaid("EsoUI/Art/AvA/Gamepad/Server_One.dds"), true)
IsInGamepadPreferredMode = realMode
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
check("and the keyboard art otherwise", BoardSaid("campaignBrowser_medPop.dds"), true)

-- Known is not the same as current. It is asked for again every five minutes, so the summary
-- does not go on showing the population from the moment the player rode in -- and no oftener.
local answered = PopulationQueries
Advance(600)
check("asked again every five minutes while it is up", PopulationQueries, answered + 2)
Advance(60)
check("and no oftener", PopulationQueries, answered + 2)

-- Status says how old the last answer is, which is the measurement for whether it refreshes.
Advance(130)
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
Advance(125)
ClearOutput()
Slash("")
check("the status says how old the population is", Said("population last updated 2:05 ago"), true)
addon.lastPopulationUpdate = nil
ClearOutput()
Slash("")
check("and says so when nothing has come in yet", Said("population not updated yet this session"), true)

-- Nothing is asked for on behalf of a summary nobody is looking at.
Slash("board off")
local quiet = PopulationQueries
Advance(900)
check("the summary off, nothing is asked for", PopulationQueries, quiet)
-- Printing it is a direct question, and may ask -- once, not on every line.
addon.lastPopulationUpdate = nil
addon.lastPopulationQuery = nil
Slash("board")
check("printing it asks, even with it off", PopulationQueries, quiet + 1)
Slash("board")
check("but not again straight away", PopulationQueries, quiet + 1)
Slash("board on")
SetSelectionData({})

print("\n== 27. the summary is placed like the alerts ==")
ResetWorld()
Slash("board on")
Advance(10)
check("its own default corner", addon.board.window.anchors[1].point, "TOPLEFT")
check("its own default size", addon.board.label.font, "$(BOLD_FONT)|22|soft-shadow-thick")
PanelRow("Summary position").setFunction(nil, nil, { data = "TOPRIGHT" })
PanelRow("Move the summary sideways").setFunction(-40)
PanelRow("Move the summary up or down").setFunction(200)
PanelRow("Summary size").setFunction(18)
check("position follows the panel", addon.board.window.anchors[1].point, "TOPRIGHT")
check("with its offsets", addon.board.window.anchors[1].x, -40)
check("both of them", addon.board.window.anchors[1].y, 200)
check("and its own size", addon.board.label.font, "$(BOLD_FONT)|18|soft-shadow-thick")
-- The typeface is shared with the alerts on purpose.
PanelRow("Typeface").setFunction(nil, nil, { data = "$(MEDIUM_FONT)" })
check("typeface follows the alert display", addon.board.label.font, "$(MEDIUM_FONT)|18|soft-shadow-thick")
-- The draw order, which is what decides who covers whom when the corner is contested.
check("in front of everything to begin with", addon.board.window.drawLayer, "overlay")
check("on the top tier", addon.board.window.drawTier, "high")
Slash("board back")
check("moved behind everything", addon.board.window.drawLayer, "background")
check("and to the bottom tier", addon.board.window.drawTier, "low")
Slash("board normal")
check("or to an ordinary control's place", addon.board.window.drawLayer, "controls")
check("in the middle tier", addon.board.window.drawTier, "medium")
check("the panel dropdown agrees", PanelRow("Summary draw order").getFunction(), "Normal")
PanelRow("Summary draw order").setFunction(nil, nil, { data = "FRONT" })
check("and can set it back", addon.board.window.drawLayer, "overlay")
-- The alerts are not moved by any of this; only the summary has the setting.
check("the alert display stays in front", addon.hud.window == nil or addon.hud.window.drawLayer, "overlay")
ClearOutput()
Slash("board sideways")
check("a word that is neither says so", Said("say front, normal or back"), true)

-- A client that refuses the call must leave a working summary and say what happened.
DrawOrderRefused = true
ClearOutput()
Slash("board back")
check("the refusal is reported", Said("refused the draw order"), true)
check("and the summary still draws", BoardHidden(), false)
DrawOrderRefused = false
Slash("board front")

Slash("reset")
check("reset puts the summary back", addon.board:Position(), "TOPLEFT")
check("including the draw order", addon.board:Draw(), "FRONT")

print("\n== 28. the summary in chat ==")
ResetWorld()
Advance(10)
ClearOutput()
Slash("board")
check("printed on demand", Said("Ebonheart Pact  keeps 8"), true)
check("without switching the screen one on", addon.sv.board.enabled, false)

print("\n== 29. Elder Scrolls, the one thing that comes with a name ==")
ResetWorld()
check("on by default", addon.sv.scrolls, true)
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD)
check("one line", Lines(), 1)
check("names the player", Said("Someone"), true)
check("their alliance", Said("Aldmeri Dominion"), true)
check("the scroll", Said("Ghartok"), true)
check("and where it was taken from", Said("Chalman Keep"), true)
check("in the scroll colour", Colour("Ghartok"), "C08CFF")

-- keepId 0 is how the client says "off the ground", not "out of a keep".
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", 0, "Someone", AD)
check("picked up off the ground reads differently", Said("has picked up"), true)
check("and names no keep", Said("from"), false)

ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_CAPTURED, "Ghartok", VLASTARUS, "Someone", EP)
check("captured", Said("has captured"), true)
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_RETURNED, "Ghartok", VLASTARUS, "Someone", EP)
check("returned", Said("has returned"), true)
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_DROPPED, "Ghartok", 0, "Someone", EP)
check("dropped", Said("has dropped"), true)

-- Returned by the timer: nobody did it, so nobody is named.
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_RETURNED_BY_TIMER, "Ghartok", VLASTARUS, "", ALLIANCE_NONE)
check("the timer returning it names no one", Said("on its own"), true)
check("and no player", Said("Someone"), false)

-- An event the add-on has no wording for is not given one.
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_LOST, "Ghartok", VLASTARUS, "Someone", EP)
check("an event with no wording says nothing", Lines(), 0)

-- Console shows the display name; the desktop client shows the character name. The add-on
-- follows the client rather than choosing.
local realMode = IsInGamepadPreferredMode
IsInGamepadPreferredMode = function() return true end
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD, "@Somebody")
-- Formatted the client's way for display, which on console drops the "@".
check("gamepad mode uses the display name", Said("Somebody (Aldmeri"), true)
IsInGamepadPreferredMode = realMode

ClearOutput()
Slash("scrolls off")
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD)
check("switched off, nothing is said", Said("Ghartok"), false)
Slash("scrolls on")
Slash("off")
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD)
check("the master switch silences it too", Lines(), 0)
Slash("on")

-- The screen list is per alert kind, and scrolls are a kind like any other.
ResetWorld()
Slash("hud on")
ClearOutput()
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD)
check("not on the screen list by default", HudLines(), 0)
Slash("hud scroll on")
EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD)
check("drawn once it is", HudText(), "SCROLL TAKEN: Ghartok (Aldmeri Dominion)")

print("\n== 30. the Daedric artifact on the summary ==")
ResetWorld()
Slash("board on")
Advance(10)
check("nothing about it while it has not spawned", BoardSaid("Volendrung"), false)

-- Revealed and carried by an alliance. There is no name to be had -- the client is never told
-- who has it -- so the line says the alliance and stops there. The alliance comes from the
-- state-changed event itself, not from the map.
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_ALDMERI },
})
EmitArtifactState(OBJECTIVE_CONTROL_STATE_UNKNOWN, OBJECTIVE_CONTROL_STATE_FLAG_HELD, nil, AD)
Advance(10)
check("named on the summary", BoardSaid("Volendrung: Aldmeri Dominion"), true)
check("in that alliance's colour", BoardColour("Volendrung"), "FFD700")

SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_AT_BASE,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_NEUTRAL },
})
EmitArtifactState(OBJECTIVE_CONTROL_STATE_FLAG_HELD, OBJECTIVE_CONTROL_STATE_FLAG_AT_BASE, nil, ALLIANCE_NONE)
Advance(10)
check("nobody holding it says so", BoardSaid("Volendrung: unclaimed"), true)

SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD, mine = true,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_EBONHEART },
})
Advance(10)
check("and carrying it yourself is worth saying", BoardSaid("Volendrung: you are carrying it"), true)

-- Not spawned, and another campaign's copy: neither is ours to draw.
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_UNKNOWN,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_NEUTRAL },
	{ keepId = 901, objectiveId = 1, bg = BGQUERY_ASSIGNED_CAMPAIGN, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_DAGGERFALL },
})
Advance(10)
check("unspawned, and another campaign's, are both left out", BoardSaid("Volendrung"), false)
SetObjectives({})

print("\n== 31. the artifact's clock ==")
-- Nothing in the API says when the artifact comes or goes. The add-on times the three
-- announcements itself and adds the community's figures -- revealed 10-15 minutes after it
-- spawns, gone about 30 minutes after that -- as a forecast marked "about".
local UNKNOWN, HELD = OBJECTIVE_CONTROL_STATE_UNKNOWN, OBJECTIVE_CONTROL_STATE_FLAG_HELD
ResetWorld()
Slash("board on")
SetObjectives({})
addon.artifactClock = nil
Advance(10)
check("no clock, no line", BoardSaid("Volendrung"), false)

EmitArtifactSpawned()
check("seeking a wielder the moment it spawns", BoardSaid("Volendrung: seeking a wielder"), true)
check("with its elapsed time and the reveal window", BoardSaid("(0:00 ago / revealed in about 10-15 min)"), true)
Advance(360)
check("which counts down", BoardSaid("(6:00 ago / revealed in about 4-9 min)"), true)
Advance(600)
check("and says any moment once the window has passed", BoardSaid("revealed in about any moment"), true)

-- Revealed: the objective now exists, and the clock restarts on the reveal.
EmitArtifactState(UNKNOWN, HELD, nil, AD)
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = HELD, pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_ALDMERI },
})
Advance(10)
check("the seeking line gives way to the holder", BoardSaid("seeking"), false)
check("timed from the reveal", BoardSaid("Volendrung: Aldmeri Dominion (revealed 0:10 ago / gone in about 30 min)"), true)
Advance(1320)
check("the stay counts down", BoardSaid("(revealed 22:10 ago / gone in about 8 min)"), true)
Advance(600)
check("and runs out to any moment, not a negative", BoardSaid("gone in about any moment"), true)

-- Carried by us: the carrier's hunger meter is the one lifetime number the client gives.
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = HELD, mine = true, pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_EBONHEART },
})
Advance(10)
check("carrying it shows what is left of the meter", BoardSaid("you are carrying it (energy 62%)"), true)

-- Gone: timed from the moment it left, with hours once there are hours.
EmitArtifactState(HELD, UNKNOWN)
SetObjectives({})
Advance(10)
check("returned to Oblivion", BoardSaid("Volendrung: returned to Oblivion (0:10 ago)"), true)
Advance(3600)
check("hours when there are hours", BoardSaid("(1:00:10 ago)"), true)

-- The clock only knows what it saw. Out already when we arrived: time unknown, not a guess --
-- and with no event yet and the overview map off, the holder is not known either, rather than
-- asked of a map that might be showing all of Tamriel.
addon.artifactClock = nil
addon.artifactHolders = {}
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = HELD, pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_DAGGERFALL },
})
Advance(10)
check("an artifact that was out before we came is untimed", BoardSaid("Volendrung: holder not known yet (time unknown)"), true)
addon.artifactHolders = {}

-- Another campaign's announcement does not start this campaign's clock.
addon.artifactClock = nil
SetObjectives({})
EmitArtifactState(UNKNOWN, HELD, BGQUERY_ASSIGNED_CAMPAIGN)
check("the home campaign's reveal is ignored", addon.artifactClock, nil)
-- And a clock started in a different campaign is not read in this one.
EmitArtifactSpawned()
SetCampaign({ id = 8 })
Advance(10)
check("a clock from another campaign is not shown", BoardSaid("seeking"), false)
SetCampaign({ id = 7 })
addon.artifactClock = nil
SetObjectives({})

print("\n== 32. the Imperial City is a different campaign ==")
ResetWorld()
Slash("board on")
SetSelectionData({
	{ id = 7, population = { [AD] = CAMPAIGN_POP_HIGH, [EP] = CAMPAIGN_POP_MEDIUM, [DC] = CAMPAIGN_POP_FULL } },
})
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
SetKeep(ARRIUS, { attacked = true })
Advance(10)
check("in Cyrodiil the keep columns are there", BoardSaid("keeps 8"), true)
check("with the score", BoardSaid("score 12,345"), true)
check("and what is being fought over", BoardSaid("under attack"), true)

-- The same campaign id, now an Imperial City one. Districts are what is fought over there;
-- keeps, keep score and the keep watch's attack count are all about something else.
SetCampaign({ imperialCity = true })
Advance(10)
check("in the Imperial City the keeps are gone", BoardSaid("keeps"), false)
check("so is the score", BoardSaid("score"), false)
check("and so is under attack", BoardSaid("under attack"), false)
check("the alliances are still named", BoardSaid("Ebonheart Pact"), true)
check("yours still marked", BoardSaid("> Ebonheart Pact"), true)
check("and how busy each one is is still the point", BoardSaid("campaignBrowser_medPop.dds"), true)
-- Nothing left to sort on, so they keep their own order rather than shuffling every refresh.
check("in alliance order", BoardText():find("Aldmeri") < BoardText():find("Ebonheart"), true)

SetCampaign({ imperialCity = false })
Advance(10)
check("and Cyrodiil gets them back", BoardSaid("keeps 8"), true)
SetSelectionData({})

print("\n== 33. nothing runs outside Cyrodiil ==")
ResetWorld()
check("the timer runs in an AvA zone", TimerRunning(), true)

-- Zoning out. EVENT_PLAYER_ACTIVATED is what the client fires on every zone change, and it is
-- where the timer is decided.
SetInAvA(false)
Fire(EVENT_PLAYER_ACTIVATED)
check("and is stopped on leaving", TimerRunning(), false)
check("with nothing left being watched", WatchCount(), 0)
check("and no summary drawn from stale counts", addon.tally, nil)
ClearOutput()
Slash("")
check("the status says the timer is stopped", Said("the timer is stopped"), true)

-- Nothing at all should happen out here, however long we stand around.
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(120)
check("two minutes outside, and not a line", Lines(), 0)

SetInAvA(true)
Fire(EVENT_PLAYER_ACTIVATED)
check("running again on the way back in", TimerRunning(), true)
ClearOutput()
Advance(10)
check("and the fight that started meanwhile is picked up", Said("Vlastarus"), true)

-- The switch itself decides whether the zone matters, so it has to start and stop the timer.
SetInAvA(false)
Slash("ava on")
check("switching it on outside stops the timer", TimerRunning(), false)
Slash("ava off")
check("switching it off starts it anywhere", TimerRunning(), true)
Slash("ava on")
SetInAvA(true)
Fire(EVENT_PLAYER_ACTIVATED)

-- A pass asked for directly still answers, and still costs nothing when it cannot see.
SetInAvA(false)
local total, watched, attacked = addon:Scan()
check("a direct pass outside reads no keeps at all", total, 0)
check("and watches none", watched, 0)
SetInAvA(true)

print("\n== 34. the output window ==")
ResetWorld()
addon.log:Clear()
check("its own window by default", addon.sv.log.destination, "window")

ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("the alert was said", Said("Vlastarus"), true)
check("but not into the chat window", ChatLines(), 0)
check("it is in the output window", LogText():find("Vlastarus", 1, true) ~= nil, true)
check("which is showing", LogHidden(), false)

-- Newest at the top: the one arrangement a wrapped line cannot push out of the window.
addon.log:Clear()
addon.log:Push("first")
addon.log:Push("second")
check("newest line first", LogText(), "second\nfirst")

-- Held to the line count, oldest off the end.
Slash("log clear")
PanelRow("Lines kept").setFunction(3)
for index = 1, 5 do addon.log:Push("line " .. index) end
check("no more lines than asked for", LogLines(), 3)
check("and it is the oldest that goes", LogText():find("line 1", 1, true), nil)
check("the label is bounded too", addon.log.label.maxLineCount, 3)
PanelRow("Lines kept").setFunction(12)

-- Chat, when chat is what you want.
Slash("log chat")
addon.log:Clear()
ClearOutput()
SetKeep(VLASTARUS, { attacked = false })
Advance(10)
check("chat gets it again", ChatSaid("still ours"), true)
check("and the window does not", LogLines(), 0)
check("which is hidden", LogHidden(), true)

-- Both, for the belt-and-braces case.
Slash("log both")
addon.log:Clear()
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("chat has it", ChatSaid("Vlastarus"), true)
check("and so does the window", LogText():find("Vlastarus", 1, true) ~= nil, true)
Slash("log window")

ClearOutput()
Slash("log sideways")
check("a destination that is not one is refused", Said("say window, chat or both"), true)

print("\n== 35. the output window is placed and sized ==")
ResetWorld()
addon.log:Clear()
addon.log:Push("something")
check("its own default corner", LogWindow().anchors[1].point, "BOTTOMLEFT")
check("its default size", LogWindow().width, 620)
check("and its own font size", addon.log.label.font, "$(BOLD_FONT)|20|soft-shadow-thick")
PanelRow("Window width").setFunction(800)
PanelRow("Window height").setFunction(300)
PanelRow("Text size").setFunction(26)
check("width follows the panel", LogWindow().width, 800)
check("height too", LogWindow().height, 300)
check("and the text size", addon.log.label.font, "$(BOLD_FONT)|26|soft-shadow-thick")
PanelRow("Window position").setFunction(nil, nil, { data = "TOPRIGHT" })
PanelRow("Move the window sideways").setFunction(-30)
PanelRow("Move the window up or down").setFunction(90)
check("position follows it", LogWindow().anchors[1].point, "TOPRIGHT")
check("with both offsets", LogWindow().anchors[1].x, -30)
check("applied", LogWindow().anchors[1].y, 90)
PanelRow("Background").setFunction(80)
check("the panel behind the text darkens", LogBackdrop().colour[4], 0.8)
PanelRow("Background").setFunction(0)
check("and nothing at all is a panel you can see through", LogBackdrop().hidden, true)

-- The draw order, the same three the summary has.
check("in front of everything to begin with", LogWindow().drawLayer, "overlay")
check("on the top tier", LogWindow().drawTier, "high")
Slash("log back")
check("moved behind everything", LogWindow().drawLayer, "background")
check("and to the bottom tier", LogWindow().drawTier, "low")
Slash("log normal")
check("or to an ordinary control's place", LogWindow().drawLayer, "controls")
check("the panel dropdown agrees", PanelRow("Window draw order").getFunction(), "Normal")
PanelRow("Window draw order").setFunction(nil, nil, { data = "FRONT" })
check("and can set it back", LogWindow().drawLayer, "overlay")
-- The summary has its own, and moving one must not move the other. It has to be drawing for
-- the change to reach the window at all, which is the same rule as its position and size.
Slash("board on")
Advance(10)
Slash("board back")
check("the summary's is its own", addon.board.window.drawLayer, "background")
check("and the output window is where it was", LogWindow().drawLayer, "overlay")
Slash("board front")
Slash("board off")

DrawOrderRefused = true
ClearOutput()
Slash("log back")
check("a refusal is reported", Said("refused the draw order"), true)
check("and the window still draws", LogHidden(), false)
DrawOrderRefused = false
Slash("log front")

-- A client with no window manager puts everything back in chat rather than losing it.
ResetWorld()
addon.log.window = nil
addon.log.failed = false
WindowManagerBroken = true
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("no window, so chat gets it", ChatSaid("Vlastarus"), true)
ClearOutput()
Slash("")
check("and the status says why", Said("could not be created"), true)
WindowManagerBroken = false
addon.log.failed = false

print("\n== 36. the window belongs to Cyrodiil ==")
ResetWorld()
addon.log:Clear()
Slash("log window")
addon.log:Push("something from Cyrodiil")
check("up while we are in an AvA zone", LogHidden(), false)

-- Riding out. The window is not merely empty out there, it is not there.
SetInAvA(false)
Fire(EVENT_PLAYER_ACTIVATED)
check("gone on the way out", LogHidden(), true)
check("and empty, so nothing old comes back with us", LogLines(), 0)

-- Output does not stop, it goes where it would have gone anyway.
ClearOutput()
Slash("")
check("the status still answers", Said("watching every"), true)
check("in chat", ChatSaid("watching every"), true)
check("and not into the window", LogLines(), 0)
check("which says why", Said("outside Cyrodiil"), true)

-- The Imperial City counts as home too: IsInAvAZone covers both.
SetInAvA(true)
SetCampaign({ imperialCity = true })
Fire(EVENT_PLAYER_ACTIVATED)
ClearOutput()
addon.log:Push("something from the Imperial City")
check("the Imperial City is home as well", LogHidden(), false)
SetCampaign({ imperialCity = false })

-- Alerts, not just command replies.
SetInAvA(false)
Fire(EVENT_PLAYER_ACTIVATED)
Slash("ava off")
addon.log:Clear()
ClearOutput()
SetKeep(VLASTARUS, { attacked = true })
Advance(10)
check("an alert raised outside still reaches chat", ChatSaid("Vlastarus"), true)
check("and not the window", LogLines(), 0)
Slash("ava on")
SetInAvA(true)
Fire(EVENT_PLAYER_ACTIVATED)

print("\n== 37. the overview map ==")
-- Positions go through the shared space and back, so they are compared to within a hair.
local function near(value) return math.floor((value or -999) * 1000 + 0.5) / 1000 end
ResetWorld()
SetObjectives({})
check("off by default", addon.sv.map.enabled, false)
check("and nothing is built", addon.map.window, nil)

Slash("map on")
local window = addon.map.window
check("built when switched on", window ~= nil, true)
check("and showing", window.hidden, false)
check("the tick runs while it is up", UpdateRunning("PBsCyrodiilAlertMapTick"), true)
check("Cyrodiil's own tiles, all nine", #addon.map.tiles, 9)
check("by map id, without touching the world map", addon.map.tiles[5].texture, "Art/maps/cyrodiil/ava_whole_4.dds")
-- Row-major, as the world map lays them out: tile 4 starts the second row.
check("tile 4 opens the second row", near(addon.map.tiles[4].anchors[1].x), 0)
check("a third of the way down", near(addon.map.tiles[4].anchors[1].y), 100)
check("square, at the default size", window.width, 300)

-- Nothing about the current map is read until the HUD has been up for a few ticks.
check("no keep read before the HUD has settled", addon.map.keepPins[11], nil)
Advance(3)

-- Keeps land where they are on Cyrodiil, in their owner's art.
local chalman = addon.map.keepPins[11]
check("a keep is pinned", chalman ~= nil, true)
check("at its place on the map", near(chalman.icon.anchors[1].x), 75)
check("both ways", near(chalman.icon.anchors[1].y), 150)
check("in its owner's art", chalman.icon.texture, "EsoUI/Art/MapPins/AvA_largeKeep_Ebonheart.dds")
check("no burst while it is quiet", chalman.burst.hidden, true)
-- Resources, around their keep: at the world map's own proportion, and under the keeps.
local mine = addon.map.keepPins[31]
check("resources are drawn", mine ~= nil and mine.icon.hidden, false)
check("at their place", near(mine.icon.anchors[1].x), 90)
check("at half a keep, as the world map has them", near(mine.icon.width), near(18 * 27 / 53))
check("under the keeps, so a keep is never hidden by its farm", mine.icon.drawLevel < chalman.icon.drawLevel, true)
check("over the transitus lines", mine.icon.drawLevel > 2, true)
Slash("map resources off")
check("and they can be switched off", mine.icon.hidden, true)
check("leaving the keeps", chalman.icon.hidden, false)
Slash("map resources on")
check("and back on", mine.icon.hidden, false)
check("and bridges", addon.map.keepPins[40], nil)

SetKeep(CHALMAN, { attacked = true })
Advance(5)
check("a burst behind a keep under attack", chalman.burst.hidden, false)
check("drawn under the keep", chalman.burst.drawLevel < chalman.icon.drawLevel, true)
SetKeep(CHALMAN, { alliance = AD })
Advance(5)
check("a keep that changes hands changes colour", chalman.icon.texture, "EsoUI/Art/MapPins/AvA_largeKeep_Aldmeri.dds")
SetKeep(CHALMAN, { alliance = EP, attacked = false })
Advance(5)

-- The player, and the way they face.
Advance(1)
check("the player is on it", addon.map.player.hidden, false)
check("where they stand", near(addon.map.player.anchors[1].x), 120)
check("both ways", near(addon.map.player.anchors[1].y), 180)
check("facing where the camera faces", addon.map.player.rotation, 1.25)
-- Smaller than a keep, and on its own size.
check("the arrow is smaller than a keep", addon.map.player.width < chalman.icon.width, true)
check("at its own default size", addon.map.player.width, 10)
PanelRow("Your arrow's size").setFunction(6)
check("and resizes on its own", addon.map.player.width, 6)
check("without touching the keeps", chalman.icon.width, 18)
PanelRow("Your arrow's size").setFunction(10)
Slash("map player off")
Advance(1)
check("and can be switched off", addon.map.player.hidden, true)
Slash("map player on")
Advance(4)
check("and on again", addon.map.player.hidden, false)

-- The rest of the group, as the world map pins them: not us, not offline, not off the map.
SetGroup({
	{ tag = "group1", me = true },
	{ tag = "group2", place = { 0.6, 0.3 }, leader = true },
	{ tag = "group3", place = { 0.2, 0.8 } },
	{ tag = "group4", place = { 0.5, 0.5 }, online = false },
	{ tag = "group5", place = { 0.5, 0.5 }, inMap = false },
})
Advance(1)
local function ShownGroup()
	local shown = {}
	for _, pin in ipairs(addon.map.groupPins) do
		if not pin.hidden then shown[#shown + 1] = pin end
	end
	return shown
end
local members = ShownGroup()
check("two members drawn: not us, not offline, not off the map", #members, 2)
check("the leader with the crown", members[1].texture, "EsoUI/Art/Compass/groupLeader.dds")
check("where the leader is", near(members[1].anchors[1].x), 180)
check("both ways", near(members[1].anchors[1].y), 90)
check("a member with the group pip", members[2].texture, "EsoUI/Art/MapPins/UI-WorldMapGroupPip.dds")
check("under our own arrow", members[1].drawLevel < addon.map.player.drawLevel, true)
check("at the group size", members[1].width, 10)
PanelRow("Group pin size").setFunction(7)
check("which has its own setting", members[1].width, 7)
PanelRow("Group pin size").setFunction(10)
-- A member who walks off moves with them; one who leaves goes.
GroupMembers[3].place = { 0.25, 0.75 }
Advance(1)
check("a member is followed", near(ShownGroup()[2].anchors[1].x), 75)
table.remove(GroupMembers, 3)
Advance(1)
check("and one who leaves is dropped", #ShownGroup(), 1)
Slash("map group off")
Advance(1)
check("the group can be switched off", #ShownGroup(), 0)
Slash("map group on")
Advance(4)
check("and on again", #ShownGroup(), 1)
-- No group: nothing asked.
SetGroup({})
Advance(1)
check("no group, no pins", #ShownGroup(), 0)

-- The world map showing a city instead. Every pin function now answers in the city's
-- coordinates; converted, they must land exactly where they did.
CurrentMapId = CITY_MAP_ID
Advance(5)
check("the world map on a city moves no keep", near(chalman.icon.anchors[1].x), 75)
check("not even a little", math.abs(chalman.icon.anchors[1].y - 150) < 0.001, true)
check("nor the player", math.abs(addon.map.player.anchors[1].x - 120) < 0.001, true)
-- A map whose place in the shared space is unknown: nothing to convert with, so the keeps stay
-- where they were last seen rather than going somewhere invented.
CurrentMapId = 500
Advance(5)
check("an unknown map leaves keeps where they were", near(chalman.icon.anchors[1].x), 75)
check("and hides the player rather than guess", addon.map.player.hidden, true)
CurrentMapId = CYRODIIL_MAP_ID

-- The transitus network, as the world map draws it away from a shrine.
local road = addon.map.links[1]
check("a link is drawn", road ~= nil and road.hidden, false)
check("from one keep", near(road.anchors[1].x), 75)
check("at its place", near(road.anchors[1].y), 150)
check("to the other", near(road.anchors[2].x), 150)
check("both ways", near(road.anchors[2].y), 225)
check("laid TOPLEFT to BOTTOMRIGHT, as the world map lays a line", road.anchors[2].point, BOTTOMRIGHT)
-- Ours and active: the shrine's green, as the world map colours a route you can take.
check("a route of ours you can take is green", table.concat({ road.colour[1], road.colour[2], road.colour[3], road.colour[4] }, ","), "0,1,0,0.4")
check("solid while it can be used", road.texture, "EsoUI/Art/AvA/AvA_transitLine.dds")
-- Another alliance's link keeps its owner's colour.
check("an enemy route keeps its owner's colour", string.format("%.3f", addon.map.links[2].colour[1]), string.format("%.3f", 0xFF / 255))
-- Ours but not usable: the shrine's faint white.
TransitLinks[1].type = FAST_TRAVEL_LINK_INACTIVE
Advance(5)
check("a route of ours you cannot take is faint white", table.concat({ road.colour[1], road.colour[2], road.colour[3], road.colour[4] }, ","), "1,1,1,0.2")
TransitLinks[1].type = FAST_TRAVEL_LINK_IN_COMBAT
Advance(5)
check("and so is one cut by fighting", road.colour[4], 0.2)
check("dashed as well", road.texture, "EsoUI/Art/AvA/AvA_transitLine_dashed.dds")
TransitLinks[1].type = FAST_TRAVEL_LINK_ACTIVE
-- Off: every link in its owner's colour, as before.
Slash("map ready off")
check("off, ours in our colour", string.format("%.3f", road.colour[1]), string.format("%.3f", 0xE2 / 255))
check("at the owned alpha", road.colour[4], 0.8)
Slash("map ready on")
check("dashed while fighting cuts it", addon.map.links[2].texture, "EsoUI/Art/AvA/AvA_transitLine_dashed.dds")
check("faint when nobody holds it", addon.map.links[3].colour[4], 0.2)
check("under the keeps", road.drawLevel < chalman.icon.drawLevel, true)
check("over the tiles", road.drawLevel > addon.map.tiles[1].drawLevel, true)
check("read for the campaign in front of us", TransitLastQueried, BGQUERY_LOCAL)
check("thin at this size, not the world map's ribbon", road.thickness < 8, true)
-- The world map on a city: the links stay put, like the keeps.
CurrentMapId = CITY_MAP_ID
Advance(5)
check("a city on the world map moves no link", near(road.anchors[2].y), 225)
CurrentMapId = CYRODIIL_MAP_ID
Slash("map links off")
check("and they can be switched off", road.hidden, true)
Slash("map links on")
check("and on again", road.hidden, false)

-- A pin type whose art is a function is not called and not substituted.
ZO_MapPin.PIN_DATA[202].texture = function() error("client code was called") end
Advance(5)
check("art that is a function is never called", chalman.icon.hidden, true)
ZO_MapPin.PIN_DATA[202].texture = "EsoUI/Art/MapPins/AvA_largeKeep_Ebonheart.dds"
Advance(5)

-- The scrolls and the hammer, where they are.
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD, pinType = 202 },
})
GetObjectivePinInfo = (function(real)
	return function(keepId, objectiveId, bg)
		local x, y = GetMapPlayerPosition("player")
		return real(keepId, objectiveId, bg), 0.5 * x, 0.5 * y
	end
end)(GetObjectivePinInfo)
Advance(5)
check("the artifact is pinned", addon.map.objectivePins[1] and addon.map.objectivePins[1].hidden, false)
SetObjectives({})
Advance(5)
check("and gone when it is", addon.map.objectivePins[1].hidden, true)

-- What a live client actually reports: every place the artifact CAN spawn is an objective of
-- its own, twenty-three of them, each with a perfectly good neutral pin -- and at most one of
-- them is in play. Drawing every objective with a pin is what put two dozen hammers on the map.
ZO_MapPin.PIN_DATA[MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_NEUTRAL] =
	{ texture = "EsoUI/Art/MapPins/AvA_daedricArtifact_volendrung_neutral.dds" }
local spawnPoints = {}
for point = 1, 23 do
	spawnPoints[point] = {
		keepId = 1000 + point, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
		name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_UNKNOWN,
		pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_NEUTRAL,
		enabled = false,
	}
end
local function DrawnObjectives()
	local drawn = 0
	for _, pin in pairs(addon.map.objectivePins) do
		if not pin.hidden then drawn = drawn + 1 end
	end
	return drawn
end
SetObjectives(spawnPoints)
Advance(5)
check("twenty-three spawn points, none in play: no hammer", DrawnObjectives(), 0)
Slash("board on")
Advance(5)
check("and none on the summary either", BoardSaid("Volendrung"), false)

-- One of them spawns and is revealed. One hammer, not twenty-three.
spawnPoints[7].enabled = true
spawnPoints[7].state = OBJECTIVE_CONTROL_STATE_FLAG_AT_BASE
SetObjectives(spawnPoints)
Advance(5)
check("one spawn point in play: one hammer", DrawnObjectives(), 1)
check("and one line on the summary", select(2, BoardText():gsub("Volendrung:", "")), 1)

-- In play but the object not there to see (carried out of sight, say): the client puts no
-- current-location pin down, and neither does this.
spawnPoints[7].visible = false
SetObjectives(spawnPoints)
Advance(5)
check("in play but not visible: not drawn", DrawnObjectives(), 0)
Slash("board off")
SetObjectives({})
Advance(5)

-- Over the game only. A menu up: hidden; back to the game: shown.
CurrentScene = INVENTORY_SCENE
Advance(1)
check("hidden under a menu", window.hidden, true)
CurrentScene = HUD_UI_SCENE
Advance(1)
check("back over the game", window.hidden, false)
CurrentScene = HUD_SCENE

-- The settings move and size it.
PanelRow("Map size").setFunction(400)
check("bigger", window.width, 400)
check("and the keeps go with it", near(chalman.icon.anchors[1].x), 100)
PanelRow("Pin size").setFunction(30)
check("pins resize", chalman.icon.width, 30)
PanelRow("Map position").setFunction(nil, nil, { data = "BOTTOMLEFT" })
check("anchored where it was put", window.anchors[1].point, "BOTTOMLEFT")
PanelRow("Map opacity").setFunction(50)
check("see-through when asked", window.alpha, 0.5)
PanelRow("Map draw order").setFunction(nil, nil, { data = "BACK" })
check("its own draw order", window.drawLayer, "background")

-- Cyrodiil only. The Imperial City is a different map, and outside nothing runs.
SetCampaign({ imperialCity = true })
Fire(EVENT_PLAYER_ACTIVATED)
check("not in the Imperial City", window.hidden, true)
check("and nothing ticking there", UpdateRunning("PBsCyrodiilAlertMapTick"), false)
SetCampaign({ imperialCity = false })
SetInAvA(false)
Fire(EVENT_PLAYER_ACTIVATED)
check("not outside Cyrodiil", window.hidden, true)
check("nothing ticking", UpdateRunning("PBsCyrodiilAlertMapTick"), false)
SetInAvA(true)
Fire(EVENT_PLAYER_ACTIVATED)
check("back on the way in", window.hidden, false)

ClearOutput()
Slash("map probe")
check("the probe says what it is working with", Said("cyrodiil=16"), true)
check("and whether it may read the current map", Said("map reads allowed: false"), true)
Advance(3)
ClearOutput()
Slash("map probe")
check("once settled, where it thinks the player is", Said("player:"), true)
check("and the add-on memory pool", Said("add-on memory pool:"), true)

Slash("map off")
check("off is off", window.hidden, true)
check("and nothing ticking", UpdateRunning("PBsCyrodiilAlertMapTick"), false)

print("\n== 38. the overview map never reads Tamriel ==")
-- On a console, what the client allocates while an add-on's function is on the stack is billed
-- to the shared add-on pool, and the world map pulled back to all of Tamriel fills it in a
-- frame. The map must make no call that answers in terms of the current map unless that map
-- is Cyrodiil or inside it, the HUD is up, and the HUD has settled.
ResetWorld()
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD, pinType = 202 },
})
-- A group, so their positions are among the reads that must not happen on Tamriel.
SetGroup({ { tag = "group1", me = true }, { tag = "group2", place = { 0.6, 0.3 }, leader = true } })
CountMapReads()
Slash("map on")
Advance(4)
local keep = addon.map.keepPins[11]
check("on Cyrodiil it reads", MapReads > 0, true)

-- A shrine, or the map, opened and pulled back to Tamriel.
CurrentScene = INVENTORY_SCENE
CurrentMapId = TAMRIEL_MAP_ID
MapReads, StaticMapLookups = 0, 0
Advance(30)
check("with the world map up: not one read in thirty seconds", MapReads, 0)
check("and not even a lookup by map id", StaticMapLookups, 0)

-- The world map closed, but still on Tamriel: the HUD is up and settled, and still nothing.
CurrentScene = HUD_SCENE
MapReads, StaticMapLookups = 0, 0
Advance(30)
check("the HUD back but the map still on Tamriel: not one read", MapReads, 0)
-- Deciding that Tamriel is not inside Cyrodiil takes one look at where each sits, once, cached.
check("one look at where Tamriel and Cyrodiil sit, and no more", StaticMapLookups, 2)
check("the arrow hidden rather than guessed", addon.map.player.hidden, true)
check("the keeps stay where they were", keep.icon.hidden, false)
-- The bursts depend on no map, so they stay live.
SetKeep(CHALMAN, { attacked = true })
Advance(5)
check("an attack still shows", keep.burst.hidden, false)
SetKeep(CHALMAN, { attacked = false })
Advance(5)
check("and clears", keep.burst.hidden, true)

-- Another zone's map is no better.
CurrentMapId = OTHER_ZONE_MAP_ID
MapReads, StaticMapLookups = 0, 0
Advance(10)
check("another zone's map: not one read", MapReads, 0)
check("and one look at where it sits, once", StaticMapLookups <= 2, true)
Advance(10)
local looked = StaticMapLookups
Advance(10)
check("never again for the same map", StaticMapLookups, looked)

-- Back on Cyrodiil: reads resume, but only after the HUD has settled.
CurrentMapId = CYRODIIL_MAP_ID
CurrentScene = INVENTORY_SCENE
Advance(1)
CurrentScene = HUD_SCENE
MapReads = 0
Advance(2)
check("not in the first ticks back", MapReads, 0)
Advance(2)
check("then it reads again", MapReads > 0, true)
check("and the arrow comes back", addon.map.player.hidden, false)

-- A city inside Cyrodiil is Cyrodiil enough.
CurrentMapId = CITY_MAP_ID
MapReads = 0
Advance(2)
check("a map inside Cyrodiil is read", MapReads > 0, true)
CurrentMapId = CYRODIIL_MAP_ID

-- The summary's Volendrung line, the case 2.6.1 missed: it lived in Main.lua, not the map, and
-- asked GetObjectivePinInfo for the holder on every five-second pass -- with no regard for the
-- world map. With the artifact out and the standard map on Tamriel, that is a Tamriel read from
-- an add-on frame. The holder comes from the event now, and nothing at all is read.
Slash("map off")
Slash("board on")
addon.artifactHolders = {}
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD, pinType = 202 },
})
CurrentScene = INVENTORY_SCENE
CurrentMapId = TAMRIEL_MAP_ID
MapReads = 0
EmitArtifactState(OBJECTIVE_CONTROL_STATE_UNKNOWN, OBJECTIVE_CONTROL_STATE_FLAG_HELD, nil, EP)
Advance(30)
Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED)
Slash("board")
check("the summary with Volendrung out reads nothing on Tamriel", MapReads, 0)
check("and still names the holder, from the event", BoardSaid("Volendrung: Ebonheart Pact"), true)
-- Back on Cyrodiil with the overview map up and settled, the pin is safe to read again, and an
-- artifact that was out before any event arrived gets its holder from it.
CurrentScene = HUD_SCENE
CurrentMapId = CYRODIIL_MAP_ID
addon.artifactHolders = {}
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD,
	  pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_DAGGERFALL },
})
Slash("map on")
Advance(6)
check("with the map's gate open, the pin supplies the holder", BoardSaid("Volendrung: Daggerfall Covenant"), true)
Slash("board off")

-- Everything on at once -- map, summary, screen alerts, enemy fights, a group, Volendrung out --
-- for a full minute on Tamriel, with every kind of event arriving in the middle of it. This is
-- the audit that found the summary's read; kept, so the next one is found the same way.
Slash("board on")
Slash("hud on")
Slash("offense on")
SetGroup({ { tag = "group1", me = true }, { tag = "group2", place = { 0.6, 0.3 }, leader = true } })
SetKeep(CHALMAN, { attacked = true })
CurrentScene = INVENTORY_SCENE
CurrentMapId = TAMRIEL_MAP_ID
MapReads, StaticMapLookups = 0, 0
for second = 1, 60 do
	Advance(1)
	if second == 10 then EmitArtifactSpawned() end
	if second == 20 then EmitArtifactState(OBJECTIVE_CONTROL_STATE_UNKNOWN, OBJECTIVE_CONTROL_STATE_FLAG_HELD, nil, AD) end
	if second == 30 then Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED) end
	if second == 40 then EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD) end
	if second == 50 then EmitArtifactState(OBJECTIVE_CONTROL_STATE_FLAG_HELD, OBJECTIVE_CONTROL_STATE_FLAG_AT_BASE, nil, ALLIANCE_NONE) end
end
check("a minute on Tamriel with everything on: not one map read", MapReads, 0)
check("and not one lookup by map id", StaticMapLookups, 0)
CurrentScene = HUD_SCENE
CurrentMapId = CYRODIIL_MAP_ID
SetKeep(CHALMAN, { attacked = false })
SetGroup({})
Slash("board off")
Slash("hud off")
Slash("offense off")
Advance(4)

-- The watch's own pass must not slip a read in while the map is up either: it runs on its
-- own timer and does not wait for the map's tick to notice the scene.
CurrentScene = INVENTORY_SCENE
CurrentMapId = TAMRIEL_MAP_ID
MapReads = 0
addon:Scan()
check("a pass during the map reads nothing", MapReads, 0)
CurrentScene = HUD_SCENE
CurrentMapId = CYRODIIL_MAP_ID
SetObjectives({})
SetGroup({})
Slash("map off")

print("\n== 39. every surface can reach the whole screen ==")
-- The movement range used to be a fixed 900 by 500, which left most of a wide screen out of
-- reach from any one anchor. It is the screen's own size now, in both directions.
check("the range is the screen's width", addon.MAX_OFFSET_X, 2560)
check("and its height", addon.MAX_OFFSET_Y, 1440)
local short = {}
for _, row in ipairs(PanelRows) do
	if row.type == LibHarvensAddonSettings.ST_SLIDER and row.label and row.label:find("sideways", 1, true) then
		if row.min ~= -2560 or row.max ~= 2560 then short[#short + 1] = row.label end
	elseif row.type == LibHarvensAddonSettings.ST_SLIDER and row.label and row.label:find("up or down", 1, true) then
		if row.min ~= -1440 or row.max ~= 1440 then short[#short + 1] = row.label end
	end
end
check("every position slider spans the whole screen", table.concat(short, ", "), "")
local counted = 0
for _, row in ipairs(PanelRows) do
	if row.label and (row.label:find("sideways", 1, true) or row.label:find("up or down", 1, true)) then
		counted = counted + 1
	end
end
check("all eight of them, two per surface", counted, 8)

-- And the value is honoured, not cut back to the old limit: top right, then most of the way to
-- the left edge.
ResetWorld()
addon.log:Clear()
addon.log:Push("far left")
PanelRow("Window position").setFunction(nil, nil, { data = "TOPRIGHT" })
PanelRow("Move the window sideways").setFunction(-2300)
PanelRow("Move the window up or down").setFunction(1200)
check("2300 left of the right edge is where it goes", LogWindow().anchors[1].x, -2300)
check("and 1200 down", LogWindow().anchors[1].y, 1200)

-- A client that will not say how big the screen is gets the usual size, not nothing.
local realDimensions = GuiRoot.GetDimensions
GuiRoot.GetDimensions = nil
local fallbackWidth, fallbackHeight = addon:ScreenSize()
check("no screen size falls back to 1920 wide", fallbackWidth, 1920)
check("by 1080", fallbackHeight, 1080)
GuiRoot.GetDimensions = realDimensions
Slash("reset")

print("\n== 40. a long session keeps nothing it does not need ==")
-- Everything on, a busy campaign churning for two simulated hours: attacks, owners changing,
-- the group moving, the world map going up to Tamriel and back, zoning in and out, the
-- artifact and scrolls, population answers, status prints. What the add-on holds after the
-- second hour must be what it held after the first: the same controls, the same timers, the
-- same amount of state. A table that grows with time fails here before it reaches a console.
ResetWorld()
SetGroup({ { tag = "group1", me = true }, { tag = "group2", place = { 0.6, 0.3 }, leader = true } })
SetSelectionData({ { id = 7, population = { [AD] = CAMPAIGN_POP_HIGH, [EP] = CAMPAIGN_POP_MEDIUM, [DC] = CAMPAIGN_POP_LOW } } })
SetObjectives({
	{ keepId = 900, objectiveId = 1, bg = BGQUERY_LOCAL, objectiveType = OBJECTIVE_DAEDRIC_WEAPON,
	  name = "Volendrung", state = OBJECTIVE_CONTROL_STATE_FLAG_HELD, pinType = MAP_PIN_TYPE_AVA_DAEDRIC_ARTIFACT_VOLENDRUNG_ALDMERI },
})
for _, command in ipairs({ "map on", "board on", "hud on", "offense on", "offense ours off", "log both",
	"hud held on", "hud fight on", "hud taken on", "hud scroll on" }) do Slash(command) end

local controlsMade = 0
local realCreateControl, realCreateWindow = WINDOW_MANAGER.CreateControl, WINDOW_MANAGER.CreateTopLevelWindow
WINDOW_MANAGER.CreateControl = function(...) controlsMade = controlsMade + 1; return realCreateControl(...) end
WINDOW_MANAGER.CreateTopLevelWindow = function(...) controlsMade = controlsMade + 1; return realCreateWindow(...) end

-- Every entry reachable from the add-on, and from the functions' own upvalues.
local function Held()
	local seenTables, count = {}, 0
	local function walk(value)
		if type(value) == "table" then
			if seenTables[value] then return end
			seenTables[value] = true
			for key, inner in pairs(value) do
				count = count + 1
				walk(key); walk(inner)
			end
		elseif type(value) == "function" then
			if seenTables[value] then return end
			seenTables[value] = true
			local index = 1
			while true do
				local name, upvalue = debug.getupvalue(value, index)
				if not name then break end
				walk(upvalue)
				index = index + 1
			end
		end
	end
	-- The stand-in client's own controls are reached through the add-on and record what is
	-- done to them; they are walked too, so a control that piles up anchors would show.
	walk(addon)
	return count
end
local function Timers()
	local running = 0
	for _, name in ipairs({ "PBsCyrodiilAlert", "PBsCyrodiilAlertMapTick", "PBsCyrodiilAlertHUDUpdate" }) do
		if UpdateRunning(name) then running = running + 1 end
	end
	return running
end

local tick = 0
local function Hour()
	for _ = 1, 3600 do
		tick = tick + 1
		if tick % 7 == 0 then SetKeep(VLASTARUS, { attacked = tick % 14 == 0 }) end
		if tick % 11 == 0 then SetKeep(ARRIUS, { attacked = tick % 22 == 0 }) end
		if tick % 97 == 0 then SetKeep(MINE, { alliance = ({ AD, EP, DC })[tick % 3 + 1] }) end
		if tick % 13 == 0 then GroupMembers[2].place = { (tick % 100) / 100, 0.5 } end
		if tick % 300 == 0 then CurrentScene = INVENTORY_SCENE; CurrentMapId = TAMRIEL_MAP_ID end
		if tick % 300 == 20 then CurrentScene = HUD_SCENE; CurrentMapId = CYRODIIL_MAP_ID end
		if tick % 600 == 50 then CurrentMapId = CITY_MAP_ID end
		if tick % 600 == 80 then CurrentMapId = CYRODIIL_MAP_ID end
		if tick % 1800 == 100 then EmitArtifactSpawned() end
		if tick % 1800 == 700 then EmitArtifactState(OBJECTIVE_CONTROL_STATE_UNKNOWN, OBJECTIVE_CONTROL_STATE_FLAG_HELD, nil, AD) end
		if tick % 1800 == 1500 then EmitArtifactState(OBJECTIVE_CONTROL_STATE_FLAG_HELD, OBJECTIVE_CONTROL_STATE_UNKNOWN, nil, AD) end
		if tick % 900 == 300 then EmitScroll(OBJECTIVE_CONTROL_EVENT_FLAG_TAKEN, "Ghartok", CHALMAN, "Someone", AD) end
		if tick % 300 == 150 then Fire(EVENT_CAMPAIGN_SELECTION_DATA_CHANGED) end
		if tick % 2400 == 1200 then SetInAvA(false); Fire(EVENT_PLAYER_ACTIVATED) end
		if tick % 2400 == 1300 then SetInAvA(true); Fire(EVENT_PLAYER_ACTIVATED) end
		if tick % 1200 == 600 then Slash("") end
		Advance(1)
		if tick % 600 == 0 then ClearOutput() end
	end
	-- End each hour in the same place: in Cyrodiil, on the HUD, settled.
	SetInAvA(true); CurrentScene = HUD_SCENE; CurrentMapId = CYRODIIL_MAP_ID
	Fire(EVENT_PLAYER_ACTIVATED)
	Advance(10)
	ClearOutput()
end

Hour()
local heldAfterOne, controlsAfterOne, timersAfterOne = Held(), controlsMade, Timers()
Hour()
local heldAfterTwo, controlsAfterTwo, timersAfterTwo = Held(), controlsMade, Timers()
check("no control made in the second hour that the first did not", controlsAfterTwo, controlsAfterOne)
check("the same timers running", timersAfterTwo, timersAfterOne)
-- The live state moves a little with what is going on at the moment the hour ends (who is
-- under attack, how many alert lines are up), so it is held to a small band, not to the entry.
check("the state held after two hours is what it was after one (+/- 2%)",
	math.abs(heldAfterTwo - heldAfterOne) <= heldAfterOne * 0.02, true)
print(string.format("     held entries: %d after one hour, %d after two; controls made %d", heldAfterOne, heldAfterTwo, controlsAfterTwo))

WINDOW_MANAGER.CreateControl, WINDOW_MANAGER.CreateTopLevelWindow = realCreateControl, realCreateWindow
SetGroup({})
SetSelectionData({})
SetObjectives({})
ClearOutput()

print("\n== 41. every row on the panel can be read ==")
-- LibHarvensAddonSettings calls getFunction on every row when it builds and when it updates.
-- One row that answers with nil -- or throws -- takes the whole settings panel down with it,
-- which is exactly what a slider did on a live console: its reader's name was derived from the
-- setting's name, and one setting's reader is not called what its field is called.
local unreadable = {}
for _, row in ipairs(PanelRows) do
	if row.getFunction then
		local ok, value = pcall(row.getFunction)
		if not ok then
			unreadable[#unreadable + 1] = tostring(row.label) .. " (threw)"
		elseif value == nil then
			unreadable[#unreadable + 1] = tostring(row.label) .. " (nil)"
		end
	end
end
check("every row answers when the panel reads it", table.concat(unreadable, ", "), "")

-- Setting a row and reading it back is the other half: the panel has to show what it just did.
local roundTrips = {}
for _, row in ipairs(PanelRows) do
	if row.type == LibHarvensAddonSettings.ST_SLIDER and row.getFunction and row.setFunction then
		local before = row.getFunction()
		local wanted = row.min + row.step
		row.setFunction(wanted)
		if row.getFunction() ~= wanted then
			roundTrips[#roundTrips + 1] = tostring(row.label)
		end
		row.setFunction(before)
	end
end
check("and every slider reads back what it was set to", table.concat(roundTrips, ", "), "")

print("\n== 42. the panel ==")
-- A heading with nothing under it draws as an empty collapsible row. Every heading has to be
-- followed by something that is not another heading, and the panel must not end on one.
local emptySections = {}
for index, row in ipairs(PanelRows) do
	if row.type == LibHarvensAddonSettings.ST_SECTION then
		local next_ = PanelRows[index + 1]
		if not next_ or next_.type == LibHarvensAddonSettings.ST_SECTION then
			emptySections[#emptySections + 1] = row.label
		end
	end
end
-- The name the settings library is given. It carries the typographic apostrophe: with an
-- ASCII one the library ate the whole "PB's " and the panel was called "CyrodiilAlert".
check("the panel is named after the add-on", PanelTitle, "PB\u{2019}s CyrodiilAlert 2.8.3")
-- Byte positions, not characters: the apostrophe is three bytes, which is exactly the sort of
-- thing that makes a string comparison look right and be wrong.
check("with the prefix intact", PanelTitle:find("PB\u{2019}s ", 1, true), 1)

check("no empty sections", #emptySections, 0)
check("a group checkbox reads the live setting", PanelRow("Resources").getFunction(), addon:GroupEnabled("resources"))
local before = PanelUpdates
Slash("towns off")
check("a chat command redraws the panel", PanelUpdates > before, true)
check("and the panel agrees", PanelRow("Towns").getFunction(), false)
PanelRow("Towns").setFunction(true)
check("and the panel can set it back", addon:GroupEnabled("towns"), true)

print("\n== 43. the two languages line up ==")
local english = CollectStringKeys(ADDON_DIR .. "/lang/strings.lua")
local japanese = CollectStringKeys(ADDON_DIR .. "/lang/jp.lua")
local missing, extra = {}, {}
for key in pairs(english) do if not japanese[key] then missing[#missing + 1] = key end end
for key in pairs(japanese) do if not english[key] then extra[#extra + 1] = key end end
table.sort(missing)
table.sort(extra)
check("jp.lua translates every string", table.concat(missing, ","), "")
check("jp.lua invents none", table.concat(extra, ","), "")

print("")
if failures == 0 then
	print("all checks passed")
else
	print(failures .. " CHECK(S) FAILED")
	os.exit(1)
end
