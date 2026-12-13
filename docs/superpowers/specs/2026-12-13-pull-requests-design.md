# Abschnitt „PRs“: offene Pull Requests sehen und mergen

## Ziel
Auf einen Blick sehen, welche Pull Requests in allen Repositories offen sind, auf die das
angemeldete GitHub-Konto Zugriff hat (eigene, Collaborator, Organisation), und einen PR, der gefällt,
mit zwei Tipps mergen. Kein Browser nötig.

Nicht-Ziele: Code-Diff lesen, Kommentare schreiben, PRs erstellen, Issues.
Anti-Ziel: versehentliches Mergen (deshalb immer Bestätigung).

## Ansätze
1. **`gh` CLI (gewählt).** Die App ruft `gh api graphql` und `gh pr merge` über den vorhandenen
   `CommandLine.run` auf. Nutzt die bestehende Anmeldung, kein eigener Token, kein Keychain-Zugriff.
2. Eigener GitHub-Token / OAuth-App: mehr Kontrolle, aber Token-Verwaltung nötig. Verworfen.
3. Nur Benachrichtigungen (notifications API): zeigt keine fremden Repos ohne Abo. Verworfen.

## Daten
Eine GraphQL-Abfrage alle 60 s (Query siehe Plan): `viewer.repositories` (Affiliations OWNER,
COLLABORATOR, ORGANIZATION_MEMBER, nicht archiviert, max. 100, nach PUSHED_AT) mit je bis zu 20
offenen PRs: Nummer, Titel, URL, Draft, createdAt/updatedAt, +/−, geänderte Dateien, Autor, Branches,
mergeable, mergeStateStatus, reviewDecision, viewerCanUpdate, angefragte Reviewer, CI-Rollup
(state + einzelne Checks), erlaubte Merge-Methoden des Repos.

## Darstellung
Abschnitt „PRs“ auf der Mac-Seite direkt unter „Agenten“ (Symbol `arrow.triangle.pull`, Akzent grün).
Untertitel: „N offen“ bzw. „keine offenen“.
- Leer: ruhige Karte „Keine offenen Pull Requests“ mit Zeitpunkt der letzten Abfrage.
- Fehler (gh fehlt / nicht angemeldet): Karte mit Hinweis `gh auth login`.
- Karten im Raster wie die Agenten-Karten (2 Spalten quer, 1 hoch), alle gleich hoch:
  Zeile 1: Repo-Name (ohne Owner, wenn Owner = Viewer) · `#Nummer`, rechts Status-Kapsel + Alter.
  Zeile 2: Titel (1 Zeile). Zeile 3 (grau): Autor · `head → base` · `+120 −30`.
  Status-Kapsel, Priorität: Entwurf (grau) · Konflikt (rot) · CI läuft (gelb) · CI rot (rot) ·
  Änderungen erbeten (orange) · Review nötig (blau) · bereit (grün).
  Kleiner Hinweis „Review von dir“ wenn der Viewer angefragt ist.
- Sortierung: Review von dir angefragt → bereit → Rest, innerhalb nach updatedAt absteigend.
- Tipp auf Karte → Detailblatt: Titel, Repo, Branches, Autor, Zahlen, Liste der Checks mit ✓/✗/…,
  Review-Status, Buttons **Mergen** (grün), **Approven** (nur wenn Autor ≠ Viewer), **Auf GitHub öffnen**.

## Mergen
- „Mergen“ öffnet ein Bestätigungs-Modal (Muster wie Roborock-Start): „<repo> #<n> mergen?“,
  darunter Methode und „Branch danach löschen“ (Schalter, Standard an bei gleichem Repo).
- Methode: erste erlaubte aus merge → squash → rebase.
- Ausführung: `gh pr merge <n> -R <owner/repo> --merge|--squash|--rebase [--delete-branch]`.
- Button deaktiviert mit Grund, wenn: Entwurf, Konflikt, `viewerCanUpdate` falsch, oder
  mergeStateStatus BLOCKED (Text „durch Regeln blockiert“). CI rot erlaubt Mergen nicht.
- Nach Erfolg sofort neu abfragen; Fehlertext von gh im Blatt zeigen.
- Approven: `gh pr review <n> -R <repo> --approve`, ebenfalls mit Bestätigung.

## Demo-Modus
Feste neutrale Beispiel-PRs (z. B. `wingdeck #42`, `notes-app #7`), keine echten Namen.

## Datenschutz
Keine Repo-Namen, Nutzernamen oder Tokens in Tests, Screenshots oder Repo-Dateien außer Demo-Daten.
