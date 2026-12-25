# Abnahme und Laufzeit

## Modellvergleich

Apple M6 mit 24 GiB gemeinsamem Speicher, macOS 27.3.1 (26C91), llama.cpp b13710 für arm64 mit Metal. Die Benchmarks liefen in einer Test-Sandbox mit Netzwerkzugriff ausschließlich auf Loopback. Die Messwerte stammen aus je einem vollständigen Durchlauf pro Modell. Der Prozess war vor der ersten Anfrage beendet. Der Dateisystem-Cache wurde zwischen den Durchläufen beibehalten.

| Modell | Dateigröße | Max. Prozess-RSS | Erste Anfrage | Folgeanfrage | Langer Text |
| --- | ---: | ---: | ---: | ---: | ---: |
| Qwen2.5 1.5B Q4_K_M | 1,12 GB | 1,67 GiB | 0,98 s | 0,27 s | 9,26 s |
| Qwen3 1.7B Q8_0 | 1,83 GB | 3,74 GiB | 1,44 s | 0,46 s | 14,79 s |
| **Qwen3.5 4B Q4_K_M** | **3,01 GB** | **4,70 GiB** | **2,29 s** | **0,66 s** | **20,52 s** |

Der lange Text umfasst 3.469 UTF-8-Bytes und 24 Absätze. Die Tabelle zeigt Ende-zu-Ende-Zeiten ohne GUI und den alle 250 ms abgetasteten RSS des Modellprozesses. Modell- und Metal-Speicher können sich im gemeinsamen Speicher überlappen.

Qwen3.5 war in dieser Stichprobe bei der deutschen Korrektur inklusive Du-Form am zuverlässigsten. Qwen2.5 machte aus der Frage eine Antwort. Qwen3 ließ die formale Ansprache und einen Grammatikfehler stehen. Qwen3.5 übersetzte den Termin korrekt ins Englische und Französische. Im Spanischen enthielt die Ausgabe einen falschen Artikel. Die drei Übersetzungen mit Qwen3.5 dauerten 0,71 bis 0,90 s.

Die Tests deckten die vier Stilprompts und das Ableiten eines Profils aus bewusst übergebenen Beispielen ab. Qwen3.5 setzte den professionellen Stil sichtbar um. Bei der kurzen sachlichen Probe lieferte es für persönlich, sportlich und den eigenen Stil denselben Wortlaut. Das Modell kann Stil- oder Grammatikvorgaben verfehlen. Die Vorschau ist deshalb die Standardeinstellung. Die Zitatprobe mit wörtlichem deutschem Zitat in der französischen Ausgabe blieb nach der Wiederherstellung korrekt erhalten. Der Abbruch wurde bei allen drei Modellen beobachtet.

Mit `Tools/benchmark.sh /absoluter/Pfad/llama-server /absoluter/Pfad/modell.gguf` kannst du die Messung wiederholen. Die Ausgabe enthält ausschließlich die synthetischen Testtexte.

## Automatisierte Tests

`Tools/test.sh` prüft Standardwerte, die Stil- und Sprachprompts, Zitat- und Absatzschutz, Dauer und optionale Texte beim Speichern des Verlaufs, GGUF-Erkennung, SHA-256 und das Wiederherstellen einer separaten Test-Zwischenablage. Eine nachträgliche Änderung der Test-Zwischenablage blieb erhalten.

## Mac-Integration

Die startbare App wurde auf dem Mac geöffnet. Der erste Start zeigte die fehlende Bedienungshilfen-Freigabe an. Das Standardmodell wurde über die Modellverwaltung geladen und per SHA-256 geprüft. Auf macOS 27.3.1 ist der Zugriff auf vier Quell-Apps auf „Erst fragen“ eingestellt. Der erste Build erhielt den globalen Kurzbefehl nicht zuverlässig. Die Registrierung über den Carbon Event Dispatcher wurde anschließend mit einem physischen Kurzbefehl in TextEdit geprüft.

| Quell-App | Live-Abnahme |
| --- | --- |
| TextEdit | Korrigieren mit physischem Kurzbefehl bestätigt. Der korrigierte Text stand im selben Dokument und der Verlauf meldete „Ersetzt“. |
| Apple Mail | Kopier-Fallback liest die Auswahl im Nachrichtentext. Die Vorschau liefert das Ergebnis mit „Kopieren“. Das manuelle Einfügen in den Entwurf ohne Empfänger wurde bestätigt. |
| Google Chrome | Lokales HTML-Textfeld gelesen, korrigierte Ausgabe in der Vorschau angezeigt und über „Übernehmen“ im selben Formularfeld ersetzt. Die Textaktion in einem separaten Passwort-Testfeld wurde abgewiesen. |
| Microsoft Word | Die Auswahl aus dem Word-Dokument erschien korrigiert in der Vorschau mit „Kopieren“. Manuelles Einfügen im gleichen Dokument wurde bestätigt. |

Bei der Live-Abnahme verweigerte macOS den Zugriff zunächst für mehrere Ziel-Apps. Die App schrieb den Fehlerstatus in den Verlauf. Nach erfolgreicher temporärer Freigabe funktionierten die dokumentierten Abläufe. Der physische Kurzbefehl wurde in TextEdit geprüft. Die anderen Quell-App-Proben lösten die reguläre Textaktion über einen separaten lokalen Test-Build aus.

Ein Abbruch während der Chrome-Verarbeitung erschien als „Abgebrochen“. Bei aktivem direktem Ersetzen führte der Wechsel von Chrome zu TextEdit während der Inferenz zur Vorschau mit deaktiviertem Übernehmen. Beide Eingabefelder blieben unverändert. Die Verlaufssuche filterte TextEdit-Einträge. Ein eigenes Stilbeispiel ließ sich in der Oberfläche erfassen, lokal auswerten und zusammen mit dem erstellten Profil wieder löschen. Einrichtung und Modellverwaltung wurden in heller bzw. dunkler Darstellung visuell geprüft.

Die automatisierten Speicher- und Clipboard-Tests decken die Speicherung von Verlaufsmetadaten und das Wiederherstellen der Zwischenablage unabhängig von der Quell-App ab. Ein vollständiger Ab- und Anmeldezyklus zur Prüfung des optionalen Anmeldestarts wurde nicht ausgeführt.

## Installationspaket

Die App und das DMG wurden mit Developer ID signiert und von Apple notarisiert. Die App aus dem schreibgeschützt eingehängten DMG bestand die Gatekeeper-Prüfung. Das DMG bestand die Integritätsprüfung und seine SHA-256-Prüfung.

Die eingebettete Laufzeit erkannte die Metal-GPU des Apple M6. Mit dem Standardmodell in der Loopback-Sandbox absolvierte die eingebettete Laufzeit 12 Testfälle inklusive 24 Absätzen, wörtlichem Zitat und einem separaten Abbruch. Die Wiederholungsmessung ergab 2,32 s für die erste Anfrage, 0,84 s für die warme Folgeanfrage und 25,32 s für 24 Absätze.
