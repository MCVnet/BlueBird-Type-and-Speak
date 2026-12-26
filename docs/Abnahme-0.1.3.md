# Abnahme 0.1.3

## Dock und Menüleiste

Die App zeigt **Bluebird Type & Speak** als Dock-Symbol und bleibt zusätzlich über das Symbol in der Menüleiste erreichbar. Das Schließen des Hauptfensters beendet den Prozess nicht. Der Menüleistenpunkt **Bluebird Type & Speak beenden** beendet die App. Nach dem Schließen öffnet ein Klick auf das Dock-Symbol das Fenster wieder.

## Änderungen

- App- und Menüleistenname heißen jetzt **Bluebird Type & Speak**.
- Die bestehende Bundle-ID und der lokale Datenspeicher bleiben erhalten.
- Der Menüleistenpunkt und die Build-Ausgabe tragen den neuen Namen.

## Prüfergebnisse

- `Tools/test.sh`: bestanden. Der isolierte Pasteboard-Test lief mit dem macOS-Pasteboarddienst außerhalb der Workspace-Sandbox.
- `build.sh`: Apple-Silicon-Build für macOS 14+ bestanden. Das fest gepinnte llama.cpp b13710 wurde aus der vorhandenen, zuvor geprüften Laufzeit verwendet.
- App-Start: In der laufenden Oberfläche ist der Name **Bluebird Type & Speak** sichtbar.
- Dock-Konfiguration: `CFBundleDisplayName` und `CFBundleName` enthalten den neuen Namen, `LSUIElement` ist nicht gesetzt und die App verwendet `NSApplication.ActivationPolicy.regular`.
- Schließen: `applicationShouldTerminateAfterLastWindowClosed` gibt `false` zurück. Die App bleibt für das Menüleistenmenü mit Aktionen, Verlauf, Einstellungen und **Bluebird Type & Speak beenden** aktiv.
- Signatur und Paket: Developer-ID-Signatur, beide Notarisierungstickets, Gatekeeper-Akzeptanz (`source=Notarized Developer ID`), DMG-Integrität und SHA-256 sind bestätigt.

Die macOS-Oberflächensteuerung konnte den Fensterschließknopf und das Dock nicht zuverlässig bedienen. Das Verhalten nach einem echten Klick auf „Schließen“ und das erneute Öffnen über das Dock wurden daher nicht als live ausgeführt markiert.
