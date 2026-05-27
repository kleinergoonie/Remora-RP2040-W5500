# IP-Referenzen für Remora

Gefundene Codezeilen und Verweise auf die IP-Adresse `10.10.10.10`:

- Firmware (`remora.cpp`):

  - IP setzen:
  ```c
  IP4_ADDR(&g_ip, 10, 10, 10, 10);
  IP4_ADDR(&g_mask, 255, 255, 255, 0);
  IP4_ADDR(&g_gateway, 10, 10, 10, 1);
  ```

  - Netzwerkschnittstelle hinzufügen:
  ```c
  netif_add(&g_netif, &g_ip, &g_mask, &g_gateway, NULL, netif_initialize, netif_input);
  ```

  - UDP an `g_ip` binden:
  ```c
  err = udp_bind(upcb, &g_ip, 27181);  // 27181 is the server UDP port
  ```

- Dokumentation / Skripte:

  - README.md: Hinweis, dass die Remora-IP `10.10.10.10` sein soll.
  - Upload‑Skript: `LinuxCNC/Configs/remora-rp2040/upload_config.py`
  ```py
  client = tftpy.TftpClient("10.10.10.10", 69)
  ```

Fazit: Die Adresse `10.10.10.10` wird in `remora.cpp` mittels `IP4_ADDR(&g_ip, 10, 10, 10, 10);` gesetzt und zusätzlich in README und im Upload-Skript referenziert.

Wenn du möchtest, kann ich die IP konfigurierbar machen (z.B. JSON‑Konfig oder Compile‑Flag). Soll ich das einbauen?

## Konfig-Upload über LAN

Kurzüberblick:

- Die Firmware startet einen kleinen TFTP‑Server (nur Schreibzugriffe = WRQ). Der Server läuft in `tftpserver.cpp` und wird von `remora.cpp` über `IAP_tftpd_init()` gestartet.
- Upload erfolgt über UDP/Port 69 (TFTP). Nach Empfang wird die Datei blockweise in einen temporären Flash‑Bereich geschrieben und nach Abschluss zur permanenten Konfiguration verschoben.

Wichtige Code‑Stellen (Auszüge):

- TFTP‑Server starten (`tftpserver.cpp`):
```c
/* create a new UDP PCB structure  */
UDPpcb = udp_new();
/* Bind this PCB to port 69  */
err = udp_bind(UDPpcb, IP_ADDR_ANY, 69);
/* Initialize receive callback function  */
udp_recv(UDPpcb, IAP_tftp_recv_callback, NULL);
```

- Empfang / Schreib‑Verarbeitung (`tftpserver.cpp`):
```c
/* Bei WRQ: flash_range_erase(JSON_UPLOAD_ADDRESS, ...)
  und dann blockweise:
  flash_range_program(Flash_Write_Address, data_buffer, 512);
*/
/* Am Ende: newJson = true; */
```

- Upload‑Client (`LinuxCNC/Configs/remora-rp2040/upload_config.py`):
```py
client = tftpy.TftpClient("10.10.10.10", 69)
client.upload("config", "/tmp/config.txt", timeout=30)
```

Wie das Skript die Datei vorbereitet:
- prüft gültiges JSON
- fügt Padding auf 4‑Byte‑Grenzen hinzu (für CRC32)
- berechnet CRC32 und erstellt eine 512‑Byte Metadata‑Kopfzeile (CRC32, Längen)
- lädt die kombinierte Datei (Metadata + JSON) per TFTP unter dem Namen `config` hoch

Zieladresse in Flash:
- `JSON_UPLOAD_ADDRESS` (siehe `configuration.h`) liegt am Ende des QSPI‑Flash; das Projekt reserviert 32 kB für Upload und weitere 32 kB für die dauerhafte Speicherung.

Nach erfolgreichem Upload:
- Der Server setzt `newJson = true;`. Die Hauptschleife in `remora.cpp` führt `checkJson()` aus, bei Erfolg `moveJson()` und anschließend `watchdog_reboot()` um die neue Konfiguration zu laden.

Kurzanleitung zum Hochladen:

```bash
python3 LinuxCNC/Configs/remora-rp2040/upload_config.py myconfig.json
```

Hinweis: Standard‑IP im Skript ist `10.10.10.10`. Falls dein Gerät eine andere IP hat, passe das Skript entsprechend an.

