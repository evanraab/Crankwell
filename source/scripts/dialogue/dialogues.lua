-- All dialogue text, keyed by id. A DialogueTrigger's `dialogueId` field in LDtk
-- must match one of these keys. Each entry is a list of pages; A advances a page.
-- Note: playdate's drawText treats *text* as bold and _text_ as italic.
Dialogues = {
    flutterHint = {
        "Turn the crank to get a jump boost.",
    },

    slamHint = {
        "Crank counterclockwise to ground pound!",
    },

    -- shown after collecting an item / opening a chest whose LDtk dialogueId is "gotSlam"
    gotSlam = {
        "You learned *Ground Pound*!",
        "Crank counterclockwise while midair to slam down!",
    },

    flutterHint_2 = {
        "Tip: you don't need to crank that hard either"
    },
}
