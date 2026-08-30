# X-Achse STEP/DIR/ENABLE Mini-Checkliste

Kurzanleitung zur Fehlersuche bei **Positionsfehler kurz nach Start** (LinuxCNC + Remora RP2040).

## A) Vorbereitung

- Jog/Vorschub langsam einstellen (z. B. 5 mm/s).
- X-Achse frei beweglich, keine aktiven Endschalter.
- Messmittel: ideal Oszilloskop, alternativ Logiktester/Frequenzzähler.

## B) X_STEP prüfen (Puls-Signal)

- [ ] Im Stillstand: konstantes Level, **keine Pulse**.
- [ ] Bei X+ Jog: saubere Pulsfolge.
- [ ] Bei X- Jog: ebenfalls saubere Pulsfolge.
- [ ] Pulsfrequenz steigt/fällt proportional zur Jog-Geschwindigkeit.

**Soll:** Pulse nur bei Bewegung, stabil ohne Aussetzer/Bursts.

## C) X_DIR prüfen (Richtungssignal)

- [ ] X+ Jog: stabiler Pegel (z. B. HIGH).
- [ ] Stop: Pegel bleibt stabil.
- [ ] X- Jog: Pegel wechselt eindeutig (z. B. LOW).
- [ ] Während der Bewegung kein Flattern.

**Soll:** Genau **ein** Pegelwechsel beim Richtungswechsel.

## D) X_EN prüfen (Enable, falls vorhanden)

- [ ] Vor Jog aktiv.
- [ ] Beim Start der Bewegung bleibt aktiv.
- [ ] Während Bewegung kein kurzer Drop/Glitch.
- [ ] Nach Stop weiterhin wie erwartet aktiv.

**Soll:** Kein kurzes Deaktivieren beim Anfahren.

## E) Typische Fehlerbilder

- STEP ok, DIR falsch → Achse fährt kurz falsch an, dann Following Error.
- STEP hat Pulse, aber EN droppt kurz → Motor setzt aus, FE direkt nach Start.
- DIR flattert beim Start → sporadischer Fehlstart, FE schnell.
- Keine STEP-Pulse trotz steigendem `pos-cmd` → Mapping/Config/Threadproblem.

## F) Parallel sinnvolle Sofortmaßnahme

Für Tests konservative Dynamik wählen:

- `MAX_ACCELERATION` reduzieren.
- `STEPGEN_MAXACCEL` leicht über `MAX_ACCELERATION` setzen.
- `FERROR`/`MIN_FERROR` testweise etwas erhöhen.

---

Wenn STEP vorhanden ist, DIR sauber schaltet und EN stabil bleibt, liegt die Ursache häufig in Dynamik-/Timing-Parametern statt in der elektrischen Ansteuerung.
