# Lootmaster

- WOW Addon für 3.3.5
- optimiert für Rising Gods und den deutschen Client
- Tester für englischen Client gesucht

# Funktionen
## Allgemein
- Übersicht über die Rolls zu einem Item aus einer Raidwarning (Fokus Roll, Main Roll, Second Roll)
  - Rolls werden bis zu 5 Minuten lang aufgezeichnet
  - Rolls werden nach einer Minute Gelb
  - Rolls werden nach zwei Minuten rot
  - Für jeden Roll ist ein Timestamp vorhanden
  - Mehrfachrolls werden gekennzeichnet
  - Rolls können über das Kontextmenü bearbeitet werden (verschieben, löschen, als gewinner markieren)
- Wishlist mit Visual und optionalem Sound Effekt, wenn ein betroffenes Items verrollt wird.
  - Wishlist ist Charakter-spezifisch
  - Rechtsklick auf ein Item öffnet ein Kontextmenü zum Entfernen
  - Loot Browser ("Browse"): Loot aller Bosse, Sets, Fraktionen usw. durchstöbern und durchsuchen (Suchergebnisse mit dem höchsten Itemlevel zuerst)
    - Doppelklick auf ein Item setzt es auf die Wishlist bzw. entfernt es wieder
    - Optional: "Only WotLK loot" zeigt nur WotLK-Schlachtzüge, WotLK-Instanzen (normal und heroisch), T7 bis T10 und WotLK-Berufe
    - Atlasloot muss dafür nicht installiert sein
- History mit dem gedroppten Loot pro Boss (ab Episch, möglichst ohne Trash)
  - Ein Spieler in der Gruppe mit dem Addon muss den Boss anlooten
  - Optional: Einträge werden im Raid bzw. in der Gruppe mit allen geteilt, die das Addon haben (standardmäßig aktiviert)
  - Die aktuelle Seite kann per "Print" im Raid- bzw. Gruppenchat gepostet werden
  - "/slm debug" schaltet den Trash-Filter aus bzw. wieder ein, falls ein Boss fehlt
- BOEs werden ebenfalls unterstützt.
- Addon wird sichtbar wenn
  - /slm in den chat eingeben wird
  - ein Item von der Wishlist in der Raidwarning geposted wird
  - je nach Einstellung: ein Item in der Raidwarning geposted wird
## Für Raidleads / Plündermeister
- Automatischer Gruppeninvite über selbst festgelegte Keywords (mehrere mit Komma getrennt)
- Automatische Zuweisung von Loot / Splitter bzw. Fragmente an die verantwortlichen Spieler
  - Wird nach mit dem Invite zu einem Schlachtzug zurückgesetzt, damit nicht versehentlich die Items falsch zugewiesen werden.
- Erleichteres Posten von Loot über Tastenkombination + Klick auf Item (STRG+ALT+Rechtsklick)
  -  Optional mit Item Stats (Item Slot, Art, Main-Stats)
  -  "BOE" Zusatz
- Dem Gewinner wird innerhalb von 5 Minuten automatisch das Item ins Handelsfenster gelegt
  - Wird das Item automatisch gehandelt, so wird protokolliert, an welche Person das Item gehandelt wurde.
- Whisper Commands durch fremde Spieler (funktionieren nur, wenn man selbst Lead ist)
  - Optional: Mit "!assi" können Mitspieler sich Assistenzsrechte anfordern
  - Optional: Mit "!keinassi" können Mitspieler sich Assistenzsrechte wegnehmen
  - Mit "!pm" wechselt die Lootmethode zum Plündermeister. Raidlead wird PM
  - Mit "!pm me" wechselt die Lootmethode zu Plündermeister. Person wird zum PM nachdem der Raidlead es bestätigt.
  - Mit "!lead" können Mitspieler den Lead anfragen. Erfordert die Bestätigung des Raidleads.
  - Mit "!group" wechselt die Lootmethode zu Plündern als Gruppe. Erfodert die Bestätigung des Raidleads.

# Sonstiges
- Das Addon wurde im Juli 2026 fast vollständig mit Hilfe von KI entwickelt. Der Code wurde nicht gereviewed und es wurde keine Rücksicht auf die Code Qualität genommen.
- Neue Funktionen sind aktuell nicht geplant.
- Abgelehnte Funktionen
  - Elvui Skin: Für die meisten Anwender zu kompliziert zum Aktivieren, da für die Integration auch das ElvUI Addon aktualisiert werden muss.

# Credits
- Die Loot-Daten im Loot Browser stammen aus [AtlasLoot Enhanced](http://www.atlasloot.net) v5.11.04 von Hegarol, Daviesh, Lag, Cellelach, Asurn, Pernicus und vielen anderen. Sie stehen unter der GPL v2 (siehe SkyvasLootmaster/LICENSE-AtlasLoot.txt). Die Itemlevel für die Sortierung der Suche stammen aus der Item-Datenbank von [AzerothCore](https://www.azerothcore.org).
