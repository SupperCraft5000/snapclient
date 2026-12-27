# App UI – Anleitung

[English](app-ui.md) (dort auch die technischen Einzelheiten)

![Snapclient mit der App UI auf drei Handys](img/app-ui-hero.jpg)

Eine Weboberfläche auf einer Seite, für Handy und PC, auf Deutsch und Englisch, hell und dunkel. Sie ist
beim Amped-ESP32-S3-Plus eingeschaltet, bei allen anderen Boards aus (`CONFIG_SNAPCLIENT_APP_UI`).
Die Bilder zeigen die echte Oberfläche mit Beispieldaten.

## Schnellstart

1. Firmware aufspielen und das Board mit dem WLAN verbinden.
2. Die IP-Adresse des Boards im Browser öffnen und das Gerätepasswort festlegen. Das geht nur in den
   ersten 10 Minuten nach dem Einschalten.
3. **Netzwerk:** Namen vergeben und den Snapserver eintragen, falls er nicht von selbst gefunden wird.
   Nach einem Neustart geht auch `http://<name>.local/`.
4. **Start:** eine Stunde Musik spielen und nach Aussetzern sehen.

## Start: Signal, Aussetzer und Puffer

![Startseite auf PC und Handy](img/app-ui-dropouts.jpg)

Der Verlauf zeigt das WLAN-Signal der letzten Stunde, ein Punkt markiert einen Aussetzer. Er beginnt nach
jedem Neustart leer. Pausen zählen in der Regel nicht als Aussetzer.

Der Puffer ist der Musikvorrat im Board. Stockt das WLAN, spielt es daraus weiter.

|             | gut        | mittel          | schwach / knapp |
|-------------|------------|-----------------|-----------------|
| WLAN-Signal | ab −67 dBm | −68 bis −75 dBm | unter −75 dBm   |
| Puffer      | ab 70 %    | 30 bis 70 %     | unter 30 %      |

Die Prozente beziehen sich auf den Puffer, der am Server eingestellt ist (`buffer` in `snapserver.conf`).

## Klang

![Klang mit Frequenzgang](img/app-ui-sound.jpg)

Neutral, Bass und Höhen, Bassanhebung oder Bi-Amp. Änderungen sind sofort hörbar. Die Kurve ist
vereinfacht, keine Messung.

## Endstufe (Louder, Audio Brick)

Diese Ansicht gibt es nur bei Boards mit TAS5805M oder TAS5825M. Am besten bei laufender Musik einstellen,
in Pausen übernimmt der Chip manche Werte nicht. Bisher ist sie nur mit Beispieldaten ausprobiert.

- **Status:** Zustand und Störungen, zum Beispiel Überhitzung.
- **Ausgang:** Verstärkung von 0 bis −15,5 dB und die Kanäle (Stereo, vertauscht, Mono, nur links, nur rechts).
- **Kanalpegel:** −24 bis +24 dB für jeden Kanal.
- **Equalizer:** 15 Bänder von 20 Hz bis 16 kHz, für beide Kanäle gleich oder getrennt. Die *Frequenzweiche*
  gibt stattdessen jedem Kanal einen Tiefpass oder Hochpass, etwa für Subwoofer und Satellit.
- **Für Fachleute:** Lautsprecheranschluss (BTL oder PBTL) und Schaltfrequenzen. Der Anschluss muss zur
  Verdrahtung passen, sonst kann der Verstärker Schaden nehmen.

Die Ansicht „Klang“ arbeitet vor der Endstufe. Ändern beide den Bass, addiert sich das.

## Passwort, Update und Strom sparen

- **Gerätepasswort:** mindestens 10 Zeichen. Ansehen geht ohne, jede Änderung braucht es. Es wird nie über
  das Netz übertragen. Vergessen? Dann den Speicher per USB löschen und das vollständige Image neu flashen;
  alle Einstellungen gehen dabei verloren.
- **Firmware-Update** (System): die Datei mit der Endung `-ota.bin` wählen. Vor einer Datei für ein anderes
  Board wird gewarnt. Startet die neue Firmware nicht richtig, kehrt das Board zur alten zurück.
- **Werkseinstellungen** (System): löscht alle Einstellungen, das WLAN und das Gerätepasswort. Alte Daten
  bleiben im Speicher noch lesbar: vor dem Weitergeben den Speicher per USB löschen.
- **Strom sparen** (Netzwerk): ab Werk an. Aus hält Funk und Prozessor immer wach.

Unter „System“ steht auch, warum das Board zuletzt gestartet ist.
