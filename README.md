# Release Candidate 1 (RC1)

**Status:** Vorabversion zum Testen auf unterschiedlichen Windows-Systemen.

## Unterstützte Umgebung
- Windows 10/11 (64 Bit)
- Visual Studio 2022 mit *Desktopentwicklung mit C++*
- Git
- CMake
- Internetverbindung

## Unterstützte ROM
Nur Majora's Mask PAL v1.0 mit passender SHA-1.
Der Installer enthält **keine** Nintendo-ROMs oder Nintendo-Assets.

## Bekannte Hinweise
- Der erste Build kann mehrere Minuten dauern.
- Während des Kompilierens können Compiler-Warnungen erscheinen; diese sind normal.
- Der Installer baut 2 Ship 2 Harkinian lokal aus dem Quellcode.

## Feedback
Bitte bei Problemen installer.log sowie Windows-Version und Visual-Studio-Version angeben.

---

# 2 Ship 2 Harkinian – Deutscher Dialogpatch

# Release 8.0

**German Translation & Installer by Lrd.Tiberius**

## Änderungen gegenüber 7.4

- schnellerer Git-Download durch einen flachen Klon und flache Submodule
- paralleler CMake-/Visual-Studio-Build über alle verfügbaren CPU-Kerne
- exakter verwendeter 2Ship-Git-Commit wird protokolliert
- abschließender Selbsttest prüft:
  - `2ship.exe`
  - `2ship.o2r`
  - `mm.o2r`
  - `message_data_static_de.bin`
  - Startskript
  - README
- Erfolg wird erst nach bestandenem Selbsttest gemeldet
- Gesamtdauer wird im Log und im Abschlussdialog angezeigt
- Kennzeichnung **by Lrd.Tiberius** im Installer, Abschlussdialog und in der
  erzeugten README

## Installation

1. ZIP vollständig entpacken.
2. `INSTALLATION-STARTEN.cmd` starten.
3. Den vorhandenen 2-Ship-Ordner auswählen.
4. Die deutsche Europa/PAL-ROM Version 1.0 auswählen.
5. Die eigene `mm.o2r` auswählen.
6. Bis zur Meldung **Installation erfolgreich** warten.

## Ergebnis

Im ausgewählten Ordner entsteht:

```text
2Ship Deutsch/
├── 2ship.exe
├── benötigte Laufzeitdateien
├── 2ship.o2r
├── mm.o2r
├── message_data_static_de.bin
├── 2Ship-Deutsch-starten.cmd
└── README-DEUTSCH.txt
```

## Voraussetzungen

- Windows 10 oder Windows 11, 64 Bit
- Git
- CMake
- Visual Studio 2022 mit **Desktopentwicklung mit C++**
- Internetverbindung

Python muss nicht installiert sein. Eine portable offizielle Python-Laufzeit
wird temporär verwendet und anschließend gelöscht.

## Unterstützte PAL-ROM

```text
SHA-1: c04599cdafee1c84a7af9a71df68f139179ada84
```

ROM und `mm.o2r` werden nicht mitgeliefert.

---

**by Lrd.Tiberius**
