# WingDeck im Stil der Apple-Widgets

Stand: 13.12.2026 · Aufgabe G-015 · Branch `feature/widgets`

## Warum

Das bisherige UI sieht nach Entwicklerwerkzeug aus: Debug-Kopfzeile (Bildschirmname, Auflösung, Fill/On Top), halb
leere Seiten, ungleich hohe Kacheln, alles im selben Grau, Deutsch und Englisch gemischt. Onur will, dass WingDeck
„wie eine Apple-App“ wirkt, professionell und schön, weil es den ganzen Tag neben dem Hauptbildschirm steht und weil
das Repo als Portfolio dient (Screenshots im README, G-014).

Nach drei Mockup-Runden gewählt: **Widgets wie auf iPhone/iPad, alle Seiten untereinander in einer vertikal
scrollenden Liste**. Referenz-Mockup: `.superpowers/brainstorm/…/widgets-feed.html` (außerhalb des Repos).

## Ziele

- Ein Bildschirm, der wie Apples Widgets aussieht: Größen small / medium / large, Apple-Systemfarben, SF Pro und
  SF Rounded für Zahlen, Ecken und Abstände wie bei iOS, dunkler Verlauf als Hintergrund.
- Alle sechs Bereiche (System, Strom, Roborock, Licht, KI, Aktionen) als Abschnitte einer Liste, die man mit dem
  Finger nach unten scrollt.
- Eine schwebende Leiste oben (Kapsel, Glas) springt zu den Abschnitten und zeigt, wo man gerade ist.
- Keine Funktion geht verloren: alles, was die heutigen Seiten können, bleibt erreichbar.
- Durchgehend Deutsch.
- Danach Screenshots mit Demodaten fürs README.

## Nicht-Ziele

- Echte WidgetKit-Widgets auf dem Mac-Schreibtisch (nur alle paar Minuten aktualisiert, kaum Bedienung).
- Heller Modus.
- Neue Datenquellen oder Auswertungen (Strom-Analyse G-012 bleibt eigene Aufgabe).

## Was es nicht werden darf

- Ein „Web-Dashboard“-Look mit vielen gleichförmigen grauen Kästen.
- Abgeschnittene Texte oder Zahlen, egal ob quer (iPad) oder hochkant (ZOWIE).
- Ruckeln beim Scrollen über Sidecar.

## Ansätze

1. **Widgets nachbauen in der App, eine scrollende Liste** (gewählt). Volle Kontrolle, Live-Daten, alles bedienbar.
2. Echte WidgetKit-Widgets auf dem Schreibtisch. Verworfen: Aktualisierung nur im Minutentakt, keine Schieberegler
   oder Raumauswahl, WingDeck selbst wäre dann überflüssig.
3. Heutige Seiten behalten und nur restylen (Glas, Farben), Wischen links/rechts bleibt. Verworfen: Onur will ein
   komplett neues Design, und ihm gefällt das Scrollen nach unten besser als das seitliche Wischen.

## Aufbau

### Rahmen

- Hintergrund: dunkler Verlauf (Blau oben links, Violett rechts, Petrol unten auf fast Schwarz), statisch.
- Kopfzeile entfällt. „Nächster Bildschirm“, „Bildschirm füllen“ und „Immer oben“ wandern in die Einstellungen
  (Tab „Allgemein“); die Tastenkürzel bleiben.
- Schwebende Leiste oben mittig: Kapsel mit `ultraThinMaterial`, Einträge System · Strom · Roborock · Licht · KI ·
  Aktionen. Aktiver Eintrag weiß hinterlegt, schwarze Schrift. Tippen scrollt animiert zum Abschnitt. Die Leiste folgt
  dem Scrollen (Abschnitt, dessen Titel zuletzt oben angekommen ist).
- Der seitliche Pager (PagerModel, SwipePager, PagerOffset, Wischgesten) wird entfernt, samt seiner Tests.
- ⌃⌥⌘1–6 scrollt zum Abschnitt statt zur Seite. Der zuletzt sichtbare Abschnitt wird gemerkt (wie heute „selectedPage“).

### Raster

- Quer: 4 Spalten, hochkant: 2 Spalten. Spaltenbreite aus der Fensterbreite (Rand 40 pt quer / 24 pt hochkant,
  Abstand 20 pt / 16 pt). Small = 1×1 Quadrat, Medium = 2×1, Large = 2×2.
- Abschnittstitel: 24 pt fett, daneben 15 pt grauer Untertitel.
- Hochkant werden Medium-Widgets volle Breite, Small-Widgets paarweise.

### Widget-Bausteine

- `WidgetCard(size:style:)` mit Stilen: **plain** (#1C1C1E), **tinted** (Verlauf in einer Systemfarbe, weiße Schrift,
  z. B. Strom „Jetzt“), **light** (fast weiß, dunkle Schrift, für „an“-Zustände wie in der Home-App).
- Eckenradius proportional zur Spaltenbreite (≈ 11 %), Innenabstand 16 pt, kontinuierliche Ecken.
- Typografie: Beschriftung 13 pt semibold, oft mit kleinem farbigem Symbol; große Werte 44 pt SF Rounded semibold
  mit grauer Einheit 20 pt; Nebenzeilen 13 pt in `secondary`.
- Wiederverwendbar: Ringanzeige (Batterien-Widget), Flächen-Linienchart (Aktien), Balkenchart (Bildschirmzeit),
  Listenzeilen mit Trennlinie, Kapsel-Buttons, Raum-Chips, vertikaler Helligkeitsregler (Kontrollzentrum).
- Farben nur aus Apples Systempalette: Blau, Violett, Orange, Grün, Cyan, Rot, Indigo.

### Abschnitte und Widgets

| Abschnitt | Widgets (quer) |
|---|---|
| System | Medium „Auslastung“: Ringe CPU, Speicher, SSD, Akku · Small „Netzwerk“: Wert + Linienchart · Small „Prozesse“: Top 4 |
| Strom | Small tinted grün „Jetzt“: Watt, heute €, Monat ≈ € · Medium „Letzte 7 Tage“: Balken in € · Small „Geräte“: Watt je Steckdose |
| Roborock | Medium Status: Zustand, Akku, letzte Reinigung, Buttons Starten/Pause/Station · Small „Wartung“: fällige Teile · Small „Räume“: Raum-Chips |
| Licht | Small light/plain „Lampe“: an/aus per Tippen · Medium „Szenen“ · Small „Helligkeit“: vertikaler Regler |
| KI | Medium Ringe je Tool (verbleibend, Reset) · bei mehr Tools ein zweites Medium |
| Aktionen | Medium-Widgets im Kurzbefehle-Stil, je 4 Buttons aus der vorhandenen deck.json |

Platzhalter, wenn Daten fehlen: Widget bleibt in seiner Größe, zeigt „–“ und eine kurze Ursache in `secondary`
(z. B. „Helfer nicht eingerichtet“). Hinweise/Fehler eines Bereichs als schmale Zeile unter dem Abschnittstitel.

### Details per Tippen

Widgets sind kompakt; die vollen Bedienelemente von heute leben in **Detailblättern**. Tippen auf ein Widget öffnet
ein Blatt (eigenes Overlay, da das Fenster nicht aktivierend ist; Glas, abgedunkelter Hintergrund, Schließen per
Tippen daneben oder X):

- Strom: alle Steckdosen mit Schalter (weiterhin mit Sicherheitsabfrage), Kosten, 30-Tage-Chart.
- Roborock: Reinigung zusammenstellen (Räume, Modus, Saugstärke, Wasser, Route, Durchgänge), Verbrauchsteile,
  letzte Reinigungen, Gesamtwerte.
- Licht: Weißton, Farbe, Segmentring, alle Szenen.
- KI: alle Zähler je Tool.
- System: alle Laufwerke, mehr Prozesse.

Direkt im Widget bleiben die häufigsten Aktionen: Roborock Pause/Station (Starten fragt nach, wie heute), Lampe
an/aus, Helligkeit, Szene wählen, Aktionen-Buttons, Raum-Chips (wählen Räume für den nächsten Start).

Bestätigungen (Steckdose schalten, Reinigung starten) im Stil eines iOS-Alerts.

### Laden und Aktualisieren

- Licht und KI laden heute nur, wenn ihre Seite aktiv ist. Neu: wenn ihr Abschnitt sichtbar wird
  (`onScrollVisibilityChange`), plus beim Öffnen des Detailblatts.
- Strom und Roborock laufen wie heute über ihre Helfer; System-Sampler wie heute.

### Demomodus (für README)

Startargument `-demo`: alle Stores liefern feste Beispieldaten (neutrale Namen und Werte, keine echten Räume oder
Kosten), Helfer und Netzwerk bleiben aus. Damit entstehen die Screenshots für das README (quer und hochkant).

## Tests

- Rasterberechnung (Spaltenzahl, Spaltenbreite, Platz je Größe, quer/hochkant).
- Abschnitt aus Scrollposition bestimmen.
- Zuordnung Hotkey → Abschnitt, gemerkter Abschnitt.
- Formatierungen der Widgets (Werte, Einheiten, Platzhalter).
- Demodaten dekodieren bzw. vollständig.
- Bestehende Tests für Modelle/Parser bleiben; Pager-Tests entfallen mit dem Pager.

## Daten, die neu dazukommen

- Netzwerk-Linienchart: Der System-Sampler liefert nur den aktuellen Wert; ein Ringpuffer der letzten 60 Messungen
  (Download) kommt dazu. Gleiches für CPU, falls ein Verlauf gezeigt wird.
- Strom „Letzte 7 Tage“: Summe der vorhandenen Tageswerte (`days`) aller Steckdosen × Preis.
- Roborock: Die zusammengestellte Reinigung (`RobotCleanPlan`) wandert von der Seite in den `RobotStore`, damit
  Raum-Chips im Widget und das Detailblatt dieselbe Auswahl teilen.
- Keine CPU-Temperatur (gibt es heute nicht; nicht neu einführen).

## Offen für die Umsetzung

- Genaue Abstände und Größen am echten iPad (Sidecar 1324×993) und hochkant auf dem ZOWIE prüfen und nachziehen.
