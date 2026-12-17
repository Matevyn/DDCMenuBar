<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="DDCMenuBar Icon" />
</p>

# DDCMenuBar

Ľahká natívna macOS menu bar aplikácia v štýle **Control Center** na ovládanie externého monitora cez DDC/CI (`ddcctl`).

## Funkcie
- **Automatický jas podľa Macu:** priebežne synchronizuje jas externého monitora s jasom vstavaného displeja MacBooku (vrátane automatického jasu podľa svetelného senzora) s podporou vlastného posunu (offsetu).
- **Control Center rozhranie:** natívne sklenené rozhranie s pilulkovými posuvníkmi pre **Jas** (`0x10`) a **Zvuk** (`0x62`) vrátane stlmenia kliknutím na ikonu reproduktora.
- **Prepínanie vstupov a napájanie:** rýchle prepínanie medzi `DisplayPort 2` a `HDMI 1`, zapnutie/vypnutie monitora (`0xD6`) a automatické vypínanie pri uspaní Macu alebo zavretí veka (clamshell).
- **Úsporný režim bez externého monitora:** ak nie je pripojený žiadny externý monitor, aplikácia skryje ikonu z menu baru, uvoľní UI, zastaví všetky časovače a prejde do úsporného režimu (App Nap) s nulovou záťažou CPU. Po pripojení monitora sa okamžite automaticky aktivuje.

## Požiadavky
- macOS 13+ (Apple Silicon)
- Nainštalovaný `/opt/homebrew/bin/ddcctl`

## Zostavenie
```bash
chmod +x build.sh
./build.sh ~/Desktop/DDCMenuBar.app
open ~/Desktop/DDCMenuBar.app
```
