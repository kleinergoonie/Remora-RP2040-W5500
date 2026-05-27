# Remora RP2040 W5500 PWM — Projekt-Memory

## Hardware
- **MCU:** RP2040 (Pico) + W5500 Ethernet (MACRAW, kein TCP-Stack im W5500)
- **SPI-Pins (W5500):** SCK=GP18, MOSI=GP19, MISO=GP16, CS=GP17
- **Board-IP:** 10.10.10.10 (statisch), Host-IP: 10.10.10.11/24
- **Netzwerk:** Hyper-V External Switch auf Realtek GbE PCIe, Profil: Privat
- **Interface:** `vEthernet (Neuer virtueller Switch)`

## Software-Stack
- Pico SDK 2.2.0, Toolchain: GCC 14.2.1 (14_2_Rel1), CMake + Ninja
- lwIP in MACRAW-Mode, W5500 als Rohdaten-Socket
- TFTP-Server auf Port 69 für JSON-Config-Upload
- LinuxCNC HAL-Komponente: `remora-eth-3.0` (3-Achsen: X/Y/Z)

## Modul-Konfiguration (JSON: `LinuxCNC/Configs/remora-rp2040/1.txt`)
- **Stepgen X:** GP10 (Step), GP11 (Dir), Joint 0
- **Stepgen Y:** GP12 (Step), GP13 (Dir), Joint 1
- **Stepgen Z:** GP14 (Step), GP15 (Dir), Joint 2
- **Blink:** GP25 (Onboard-LED)
- **DigitalPin Input:** GP06, GP07
- **SpindlePWM:** Bei Bedarf mit explizitem "Pin"-Eintrag in JSON aktivieren

## TFTP-Upload (Windows)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "LinuxCNC\Configs\remora-rp2040\upload_config.ps1" -ConfigPath "LinuxCNC\Configs\remora-rp2040\1.txt"
```
- Wrapper ruft `upload_config.py` auf (tftpy-Bibliothek, venv: `.venv`)
- Python-venv: `.venv\Scripts\python.exe`
- Temp-Datei: `%TEMP%\remora_config_upload.bin`
- Board bootet nach erfolgreichem Upload automatisch neu (watchdog)

## Windows Firewall (KRITISCH für TFTP)
Permanente Regel nötig, da Board ACK von zufälligem TID-Port antwortet:
```powershell
# Als Administrator:
New-NetFirewallRule -Name "RemOra-Board-UDP" -DisplayName "RemOra Board UDP" ``
  -Direction Inbound -Protocol UDP -RemoteAddress 10.10.10.10 ``
  -Action Allow -Profile Any -Enabled True
```

## Build
```
# Im build/-Verzeichnis (bereits konfiguriert):
~/.pico-sdk/ninja/v1.12.1/ninja.exe -C build
```
Output: `build/remora.uf2`, `build/remora.elf`

## Wichtige Patches (bereits applied)
- `port/lwip/w5x00_lwip.c`: `#include <string.h>` für GCC14
- `libraries/ioLibrary_Driver/Internet/FTPClient/ftpc.h`: `#ifndef ftp_getc` Guard
- `tftpserver.cpp`: flash-Erase erst bei erstem DATA-Block (nicht bei WRQ)
- `modules/spindlePWM/spindlePWM.cpp/.h`: Backward-Compat-Guard (braucht expliziten "Pin" in JSON)

## SpindlePWM JSON-Beispiel
```json
{
  "Thread": "Servo",
  "Type": "SpindlePWM",
  "Pin": 16,
  "PWMFrequency": 1000,
  "JointNumber": 0
}
```
- Ohne gültigen "Pin" wird das Modul ignoriert (kein Crash, keine Regression)

## Bekannte Probleme / Lessons Learned
- Board kann einfrieren wenn TFTP WRQ kommt aber Transfer nicht abgeschlossen wird → gefixt in tftpserver.cpp
- Windows Firewall blockiert TFTP-TID-Antworten → permanente Regel nötig
- Bei komplettem Einfrieren: Stromzufuhr trennen (Watchdog allein hilft nicht immer)
- WSL2 für TFTP ungeeignet (NAT, Board nicht direkt erreichbar)
- tftpy exit 0 = Upload erfolgreich; Board rebooted automatisch
