-- BugCompass - Copyright (c) 2026 CompassFamilyDev. All Rights Reserved.
-- deDE
local _, ns = ...
if GetLocale() ~= "deDE" then return end
local L = ns.L

L.FOUND = "Fehler in %s gesammelt."
L.EMPTY = "Keine Fehler gesammelt."
L.HINT = "Eintrag anklicken, dann Strg+C"
L.PAGE = "Seite %d/%d"
L.CLEAR = "Alle löschen"
L.DELSEL = "Auswahl löschen (%d)"
L.SEND = "Melden"
L.ASK = "Was ist passiert?"
L.GENERAL = "Addon wählen"
L.NONE = "Weiß nicht / allgemein"
L.THANKS = "Meldung gespeichert. Mit /bugc kopieren."
L.NEW = "Neue Fehler: %d"
L.HELP = "/bugc Fenster, /bugc melden <Addon> <Text>, /bugc clear, /bugc minimap, /bugc test [extern|konflikt]"
L.OPEN = "Bericht öffnen"
L.OTHERS = "Andere Addons"
L.ALL = "Alles"
L.CONFLICT = "Möglicher Konflikt mit %s."
L.UNMUTE = "Stumm aufheben"
L.MUTE = "Rechtsklick: stummschalten"
L.MUTED = "%s stummgeschaltet. Seine Fehler werden nicht mehr gesammelt."
L.UNMUTED = "Stummschaltung aufgehoben. Neue Fehler werden wieder gesammelt."
L.OWNMUTE = "CompassFamily-Addons werden nie stummgeschaltet."
L.MUTEDLIST = "Stumm (Klick hebt auf):"
