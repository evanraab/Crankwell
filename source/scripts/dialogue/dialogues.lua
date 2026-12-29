-- All dialogue text, keyed by id. A DialogueTrigger's `dialogueId` field in LDtk
-- must match one of these keys. Each entry is a list of pages; A advances a page.
-- A page can be a table to ask a question with choices, each branching to another id:
--   { text = "Sound good?", choices = { { label = "Yes", next = "idA" }, { label = "No", next = "idB" } } }
-- A dialogue entry can also set npcDialogue = "<id>": the NPC says that next time.
-- A choice with npcDialogue = "<id>" makes the NPC being talked to say that dialogue next time.
-- Note: playdate's drawText treats *text* as bold and _text_ as italic.
-- Optional helperImage = "<name>" shows a picture from images/helpers/ above the
-- box ("crank" turns clockwise, "crank_ccw" counterclockwise). An LDtk helperImage field
-- on the trigger/sign/chest overrides it.
Dialogues = {
    flutterHint = {
        "Turn the crank while jumping for a little boost.",
        helperImage = "crank",
    },

    slamHint = {
        "Crank counterclockwise to ground pound!",
        helperImage = "crank_ccw",
    },

    slamMinDistanceHint = {
        "You need a certain amount of distance in order to break ground with a slam.",
    },

    -- shown after collecting an item / opening a chest whose LDtk dialogueId is "gotSlam"
    gotSlam = {
        "You learned *Ground Pound*!",
        "Crank counterclockwise while midair to slam down!",
    },

    flutterHint_2 = {
        "Tip: you don't even need to crank that hard, be gentle on your crank!",
    },

    -- the character who pops out of the first boss (scripts/npcs/npc.lua, NpcTypes.hubGuide)
    hubGuideIntro = {
        "Phew! Thanks for getting me out of there!",
        "That big helmet swallowed me whole. I thought I'd be stuck in there forever.",
        "I owe you one. Come find me if you need a hand!",
    },

    -- what the hub guide says after the floor gives way under the two of you
    hubGuideAfterFall = {
        "Ow... well, that's one way down.",
        "Don't worry, I've got a feeling this is where we needed to be anyway.",
    },
    -- shown by HeartPiece (scripts/items/heartPiece.lua) on every piece picked up
    gotHeartPiece = {
        "You got a heart piece! Collect 3 to increase your health.",
    },
    -- shown right after the piece that completes a heart container
    gotHeartContainer = {
        "Three pieces! Your max health went up by one heart.",
    },
    jumpHint = {
        "Press UP on the Dpad to JUMP",
    },
    attackHint = {
        "Jump on an enemy to squash them",
    },
     badBunnyIntro = {
        "Hey! You stocking up your haypile too?",
        "What?",
        "Someone's been taking haypiles from your family?",
        "Shameful. But maybe we can help each other out.",
        "Rumor is there's a whole flower field around here with haypiles taller than the mountains.",
        "Of course someone locked this door. Probably trying to keep people out of their haypile stash too. Can't say I blame them.",
        "Heard the key is behind me. Been a little too freaked out by how protective everyone is getting so I've been keeping this gate closed.",
        {
            text = "If you can get that key, I'll tell you where the haypile is. Sound good?",
            choices = {
                { label = "Deal", next = "badBunnyYes", switchId = "EventSwitch", npcDialogue = "badBunnyAfterDeal" },
                { label = "No thanks", next = "badBunnyNo", npcDialogue = "badBunnyOffer" },
            },
        },
    },
    -- what he says if you talk to him again after declining: straight back to the question
    badBunnyOffer = {
        {
            text = "Changed your mind? Get me that key and I'll tell you where the haypile is.",
            choices = {
                { label = "Deal", next = "badBunnyYes", switchId = "EventSwitch", npcDialogue = "badBunnyAfterDeal" },
                { label = "No thanks", next = "badBunnyNo", npcDialogue = "badBunnyOffer" },
            },
        },
    },
    -- what he says every time you talk to him after taking the deal
    badBunnyAfterDeal = {
        "Go on, the key's right through there. I'll be here.",
    },
    -- the player talks to him holding the key after the deal. Afterwards he switches to
    -- badBunnyAfterKey (npcDialogue)
    badBunnyKeyReturn = {
        "You got the key! Told you it was back there.",
        "A deal's a deal. The haypile is past the locked door, then follow the flowers.",
        npcDialogue = "badBunnyAfterKey",
    },
    badBunnyAfterKey = {
        "Good luck out there. Watch your haypile!",
    },
    badBunnyYes = {
        "Great! Knew you looked smart. Key's right behind me. Don't get spooked.",
    },
    badBunnyNo = {
        "Suit yourself. The offer stands if you change your mind.",
    },
}
