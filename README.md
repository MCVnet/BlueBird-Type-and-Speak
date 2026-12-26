# Bluebird Type & Speak

<img src="docs/images/icon.png" width="112" alt="Bluebird Type & Speak App-Icon">

Bluebird Type & Speak korrigiert, überarbeitet und übersetzt markierten Text in deiner Mac-App. Das Modell läuft lokal mit llama.cpp und Metal. Die App gehört zu den Bluebird Tools.

## Einrichten

1. Zieh **Bluebird Type & Speak.app** aus dem DMG in deinen Programme-Ordner und starte sie. Das App-Symbol erscheint im Dock und die Sprechblase bleibt in der Menüleiste.
2. Öffne in der App **Einrichtung → Datenschutz-Einstellungen öffnen**. Ab macOS 27.3 findest du die Freigabe unter **Datenschutz & Sicherheit → Umgehen von Schutzfunktionen für System und Apps**. Füge **Bluebird Type & Speak** mit **+** hinzu und wähle **Apps**, um deine Quell-Apps einzeln freizugeben. Wenn für eine Quell-App **Erst fragen** eingestellt ist, bestätige den macOS-Dialog beim ersten Zugriff und wiederhole den Kurzbefehl. Auf älteren macOS-Versionen findest du die Freigabe unter **Bedienungshilfen**.
3. Öffne **Lokales Modell** und starte den Download von Qwen3.5 4B Q4_K_M (3,01 GB). Du kannst dort auch eine vorhandene GGUF-Datei von deinem Mac auswählen.
4. Markiere einen Text in einer freigegebenen App und drücke einen Kurzbefehl. In der Vorschau kannst du den Text übernehmen, kopieren oder die Aktion abbrechen. Die Sprechblase in der Menüleiste öffnet den Verlauf und die Einstellungen. Wenn du das Fenster schließt, bleibt die App aktiv. Öffne es über Dock oder Menüleiste wieder. **Bluebird Type & Speak beenden** in der Menüleiste schließt die App vollständig.

| Aktion | Standard |
| --- | --- |
| Korrigieren | ⌃⌥⌘C |
| Überarbeiten | ⌃⌥⌘R |
| Übersetzen | ⌃⌥⌘T |
| Aktionsmenü | ⌃⌥⌘Leertaste |

Du kannst je Aktion direktes Ersetzen einschalten. Bluebird Type & Speak prüft vor jeder Änderung erneut App, Fenster, Feld und Auswahl. Ob eine App Text ersetzen und Formatierung übernehmen kann, hängt von der Unterstützung des jeweiligen Eingabefelds ab. Bei einer geänderten Auswahl oder wenn das Ergebnis andere Zahlen enthält, erscheint die Vorschau.

Wähle unter **Schreibstile** persönlich, professionell, sportlich oder dein eigenes Stilprofil. Füge dem Profil bewusst eigene Beispiele hinzu oder speichere ein Ergebnis aus der Vorschau als Stilbeispiel. Die Textaktionen verwenden bei direkter Ansprache die Du-Form und schützen typische Anführungszeichen. Die Übersetzung verwendet Englisch, Spanisch oder Französisch und merkt sich die zuletzt gewählte Zielsprache.

## Datenschutz

Originale, Ergebnisse und Stilbeispiele werden lokal verarbeitet. Der Modellprozess ist nur über die Loopback-Adresse dieses Macs erreichbar. Der optionale Modell-Download verbindet sich mit Hugging Face und prüft die heruntergeladene Datei per SHA-256. Der Verlauf speichert standardmäßig Zeit, App, Aktion, Variante, Status und Dauer für 30 Tage. Du kannst die Speicherdauer ändern und die Speicherung von Original und Ergebnis einschalten. Stilbeispiele speichert Bluebird Type & Speak erst, wenn du sie eingibst oder ausdrücklich aus der Vorschau übernimmst.

## Bauen und prüfen

Du brauchst einen Apple-Silicon-Mac, macOS 14 oder neuer und für den Quellcode die Swift-6.4-Command-Line-Tools mit macOS-27.3-SDK.

```sh
./build.sh
Tools/test.sh
Tools/package.sh
```

Der Build erzeugt `dist/Bluebird Type & Speak.app` und die Icon-Größen in `.build/local/AppIcon.iconset`. Die erste Ausführung von `build.sh` lädt den fest gepinnten und per SHA-256 geprüften [llama.cpp-Build b13710](https://github.com/ggml-org/llama.cpp/releases/tag/b13710). Alternativ kannst du mit `TYPE_AND_SPEAK_RUNTIME_DIR` den Ordner einer bereits entpackten Kopie angeben. Für einen verteilbaren Build setzt du `TYPE_AND_SPEAK_SIGNING_IDENTITY` auf deine Developer-ID und für das Paket zusätzlich `TYPE_AND_SPEAK_NOTARY_PROFILE` auf dein vorhandenes Apple-Notary-Profil.

[Abnahme 0.1.3](docs/Abnahme-0.1.3.md) · [Abnahme und Laufzeitmessungen](docs/Abnahme.md) · [Drittanbieter-Lizenzen](docs/Lizenzen.md)
