# Tap Runner

Steuert das eigene iPhone: per KI-Sitzung am Mac (Claude, GPT, Grok, Gemini) oder mit Maestro-Flows direkt auf dem iPhone. Oberfläche und Steuerung sind eine App.

## Einrichten

Voraussetzungen: Mac mit Xcode und Flutter, iPhone im Entwicklermodus, dein Apple-Team im Projekt `driver/TapRunner.xcodeproj`.

    tool/install.sh   # bauen und installieren

## Ein und aus

- **Ein:** auf dem iPhone auf das App-Symbol tippen. Dafür braucht es weder Xcode noch einen Prozess auf dem Mac.
- **Aus:** das App-Symbol gedrückt halten und auf Stop tippen, auch mitten in einer Aufgabe.

Beides machst nur du. Solange Tap Runner aus ist, kann keine KI ihn benutzen, und `tool/tap` und `tool/install.sh` brechen ab. Solange er ein ist, bleibt er ein; einen Befehl zum Ausschalten gibt es für die KI nicht. Beim Installieren einer neuen Fassung beendet iOS ihn kurz, danach startet `tool/install.sh` ihn wieder. Nur die erste Installation geht im ausgeschalteten Zustand.

Nach einem Neustart des iPhones muss es einmal mit dem Mac verbunden sein, bevor der Start über das Symbol geht.

## Mit KI steuern

In diesem Ordner die KI starten, mit deinem normalen Login: `claude`, `codex`, `grok` oder `agy` (Antigravity, für Gemini). Dann sagen, was das iPhone tun soll. Die Anleitung für alle steht in `AGENTS.md`, der Befehl ist `tool/tap`.

## Flows

Flows sind Maestro-YAML-Dateien. Du schreibst sie in der App oder legst sie in der Dateien-App unter "Tap Runner" ab, zusammen mit Unterflows, Skripten und Bildern. Pfade gelten relativ zum Flow. Falsche und nicht mögliche Befehle meldet die App vor dem Start.

| Bereich | Befehle |
|---|---|
| Apps | `launchApp` (auch mit `arguments`), `stopApp`, `killApp`, `openLink` |
| Tippen und Wischen | `tapOn`, `doubleTapOn`, `longPressOn`, `swipe`, `scroll`, `scrollUntilVisible`, `back` |
| Text | `inputText`, `inputRandom…`, `eraseText`, `copyTextFrom`, `setClipboard`, `pasteText`, `pressKey`, `hideKeyboard` |
| Prüfen und warten | `assertVisible`, `assertNotVisible`, `assertTrue`, `extendedWaitUntil`, `waitForAnimationToEnd`, `takeScreenshot`, `assertScreenshot` |
| Gerät | `setLocation`, `travel` (Standort gilt nur während des Flows), `setOrientation`, `setDarkMode`, `toggleDarkMode`, `assertDarkMode`, `assertLightMode`, `addMedia` |
| Logik | `repeat`, `retry`, `runFlow`, `runScript`, `evalScript`, `env`, `${…}`, `onFlowStart`, `onFlowComplete` |

Elemente findest du über `text`, `id`, `index`, `below`, `above`, `leftOf`, `rightOf`, `childOf`, `containsChild`, `containsDescendants`, `enabled`, `selected`, `checked`, `focused`, `width`, `height`, `traits` und `point`.

Nicht möglich auf einem echten iPhone: Daten oder Rechte anderer Apps ändern (`clearState`, `clearKeychain`, `setPermissions`), Flugmodus und Bildschirmaufnahme per Befehl. Die KI-Prüfbefehle von Maestro brauchen einen API-Key und sind deshalb nicht dabei.

## Grenzen

- Der Schalter schützt vor versehentlicher Nutzung. Wer vollen Zugriff auf deinen Mac und das gekoppelte iPhone hat, kann Apps auch mit Apples Werkzeugen starten.
- Solange Tap Runner läuft, versucht die App das iPhone wach zu halten. Das kostet Akku. Beenden mit Stop am App-Symbol. `tool/tap wake` weckt ein gesperrtes iPhone, entsperren musst du selbst.
- Code, Face ID und Zahlungen kann nur der Nutzer bestätigen.
- Nicht für App Store oder TestFlight: Die App nutzt Apples Testschnittstellen.
- Teile der Steuerung stammen aus Maestro (Apache 2.0), siehe `driver/Engine/NOTICE.md` und `driver/Engine/LICENSE`.
