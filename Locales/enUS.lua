-- BugCompass - Copyright (c) 2026 CompassFamilyDev. All Rights Reserved.
-- English is the base: anything another language does not translate stays English.
local _, ns = ...

local L = {}
ns.L = L

L.FOUND = "Error in %s collected."
L.EMPTY = "No errors collected."
L.HINT = "Click an entry, then Ctrl+C"
L.PAGE = "Page %d/%d"
L.CLEAR = "Delete all"
L.DELSEL = "Delete selected (%d)"
L.SEND = "Report"
L.ASK = "What happened?"
L.GENERAL = "Choose add-on"
L.NONE = "Not sure / general"
L.THANKS = "Report saved. In /bugc click 'Report on GitHub', or copy it for Discord."
L.NEW = "New errors: %d"
L.HELP = "/bugc report window, /bugc report <addon> <text>, /bugc clear, /bugc minimap"
L.OPEN = "Open report"
L.OTHERS = "Other add-ons"
L.ALL = "All"
L.CONFLICT = "Possible conflict with %s."
L.UNMUTE = "Unmute all"
L.MUTE = "right-click: mute"
L.MUTED = "%s muted. Its errors are no longer collected."
L.UNMUTED = "Muting removed. New errors are collected again."
L.OWNMUTE = "CompassFamily add-ons are never muted."
L.MUTEDLIST = "Muted (click to restore):"
L.ONGITHUB = "Report on GitHub"
L.GITHUBTITLE = "This link is selected. Your report is already inside."
L.GITHUBSTEPS = "1. Press Ctrl+C\n2. Paste it into your browser's address bar and press Enter\n3. Check the form, then Submit (GitHub account needed)"
L.CFTITLE = "This link is selected. It opens the comments on CurseForge."
L.CFSTEPS = "1. Press Ctrl+C and open the page in your browser\n2. Come back, click Back, click your entry and press Ctrl+C\n3. Paste it as a comment"
L.INSIDE = "This is what the link contains:"
L.COPIED = "Copied! Now paste it into your browser."
L.BACK = "Back"
L.THANKSOTHER = "Report saved. Copy it from /bugc and send it to the author of that add-on."
