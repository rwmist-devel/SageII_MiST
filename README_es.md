# Sage II para MiST, SiDi, SiDi128 y Poseidon

[English version](README.md)

La Sage II la hizo Sage Computer Technology, de Reno (Nevada), en 1982. Es un ordenador pequeño con un 68000 a 8 MHz sin esperas y dos disquetes de
640 KB, que se vendía sobre todo para el UCSD p-System y también llevaba CP/M-68K. No tiene pantalla ni teclado: se usaba con un terminal serie. Este es un
core nuevo, escrito para las placas de la familia MiST, y lleva el terminal dentro.

| | Sage II |
|---|---|
| CPU | 68000 a 8 MHz (o 14) |
| RAM | 512 KB, 256 KB, 128 KB o 1 MB |
| Terminal | TeleVideo 950, VT52 / Heath H19 o ANSI, de 80x24 con línea de estado |
| Disquetes | dos unidades de 80 cilindros, 655.360 bytes: leer, grabar y formatear |
| Puertos serie | el del terminal y el del módem; uno de ellos, en los pines de la placa |
| Impresora | por el puerto serie de la placa |
| No están | el puerto IEEE-488 y la placa de disco duro de la Sage IV |

| | Poseidon | SiDi128 | MiST | SiDi |
|---|---|---|---|---|
| FPGA | EP4CGX150 | 10CL120 | EP3C25 | EP4CE22 |
| Vídeo | VGA de 6 bits | VGA de 8 bits | VGA de 6 bits | VGA de 6 bits |
| Audio (el timbre) | I2S | I2S | sigma-delta | sigma-delta |
| HDMI | – | sí, con sonido | – | – |

## Instalación

1. Copia el `.rbf` de tu placa (en `releases/`) en la tarjeta SD.
2. Copia `SAGE2.ROM` en la raíz de la tarjeta SD. **La ROM no está en este repositorio**, porque es de sus propietarios. Esta orden
   la baja del simulador de la Sage de [SIMH](https://github.com/open-simh/simh/tree/master/SAGE/FILES) y crea el fichero:

   ```
   python3 tools/mkrom.py
   ```

   También se puede hacer con el juego `sage2` de MAME, o con otro `.hex` de SIMH:

   ```
   python3 tools/mkrom.py sage2.zip
   python3 tools/mkrom.py v2-3.hex
   ```

   Sin el fichero el ordenador no arranca: la pantalla queda en negro y solo sale el OSD.
3. Convierte los discos a DSK y cópialos (ver más abajo).

## Uso

Pon un disco de sistema en *Drive 0* y usa *Reset*. La ROM prueba la memoria (unos cuatro segundos) y arranca del disquete. Si no hay disco, lo pide: ponlo y
pulsa una tecla, o `Q` para ir al depurador de la ROM. Con *Start* en *Debugger* va directamente a él.

Los discos de [SIMH](https://github.com/open-simh/simh/tree/master/SAGE/FILES) valen para empezar: `cpm68k12.imd` es CP/M-68K 1.2 y `system.imd` el UCSD p-System IV.13.

### Discos

El core lee, graba y formatea imágenes crudas de sectores de 512 bytes, por cilindro, cara y número. Las IMD (ImageDisk) y TD0 (Teledisk) hay que convertirlas:

```
python3 tools/disk2dsk.py disco.imd
python3 tools/disk2dsk.py <carpeta> <carpeta de salida>
```

El formato sale del tamaño: 655.360 bytes (80 cilindros, 2 caras, 8 sectores) es el normal. También valen los de 9 y 10 sectores, y los de 40 cilindros y de una cara
(163.840, 184.320, 204.800, 327.680, 368.640, 409.600, 737.280 y 819.200 bytes). Se puede cambiar de disco en el OSD en cualquier momento: la orden que esté en marcha acaba con error y nada de ella va al disco nuevo (`rtl/user_io_sd.v` y
`rtl/sage_fdc.sv`; lo comprueba `sim/sd.sh`). Aun así, un programa que siga trabajando, como un formateador, dará órdenes nuevas y esas sí van al disco nuevo:
espera a que termine.

Para un disco en blanco, crea un fichero de 655.360 bytes y formatéalo.

### Terminal

*Terminal* en el OSD elige cuál es. Cada programa manda las órdenes del suyo, así que tienen que coincidir:

| Opción | Vale para |
|---|---|
| TeleVideo 950 | 925, 920, 912, ADM-3A y SOROC. Es con el que viene configurado el CP/M-68K 1.2 de SIMH |
| VT52 / H19 | DEC VT52 y Heath/Zenith H19, con sus gráficos y su línea 25 |
| ANSI | VT100, con insertar y borrar del VT102 |

El p-System sale sin configurar, como un teletipo: funciona con los tres, pero su editor de pantalla necesita saber cuál hay. El disco trae los ficheros
`TV925.MISCINFO`, `VT52.MISCINFO`, `H19.MISCINFO`, `ANSI.MISCINFO` y otros.

| Tecla | Terminal |
|---|---|
| flechas, Inicio, F1 a F10 | los códigos del terminal elegido |
| Insert, Supr | insertar un carácter, DEL (7F) |
| Mayús y Supr, Mayús y Tab | borrar un carácter, tabulador hacia atrás |
| Fin | LINE FEED |

### OSD

| Opción | Notas |
|---|---|
| Drive 0, 1 | los disquetes |
| Drive Speed | Fast no espera a que gire el disco |
| Write Protect | protege un disco o los dos |
| Memory | 512 KB (la de la máquina completa), 256 KB, 128 KB o 1 MB. Con 128 KB no todo funciona: el p-System IV.13 y el formateador del CP/M-68K necesitan más. Al cambiarla, arranca de nuevo |
| CPU | 8 MHz, sin esperas, o 14 MHz |
| Start | del disquete, o al depurador de la ROM. Son los interruptores de atrás. Arranca de nuevo |
| Drives | 96 TPI (80 cilindros) o 48 TPI (40), otro interruptor. Arranca de nuevo |
| Terminal | ver arriba |
| Terminal Speed | de 19200 a 300 baudios, otros interruptores. Arranca de nuevo |
| Serial Port | qué sale por los pines serie de la placa: el puerto del módem; el del terminal, a la vez que la pantalla, para usar también un terminal de verdad; o la impresora, a 9600 8N1 |
| Monitor | verde, ámbar, blanco o cian |
| Keyboard | US o español (con los símbolos de AltGr) |
| Reset | el botón de la máquina |

El LED se enciende mientras se usa un disco. Si *Serial Port* no es *Printer*, la impresora está siempre lista y lo que se imprime se pierde.

| | MiST | SiDi | SiDi128 | Poseidon |
|---|---|---|---|---|
| TX / RX | 46 / 31 | D1 / B1 | AB18 / AB16 | AF4 / AE5 |

Son señales de 3,3 V.

## Vídeo

El terminal lo hace el core, así que la señal es la estándar: 640x480 a 60 Hz (25,2 MHz, 800 puntos por línea, 31,5 kHz). Con el scandoubler desactivado en los ajustes del
firmware, son 15,75 kHz, 240 líneas a 60,1 Hz sin entrelazar, con otras letras más bajas. El HDMI de la SiDi128 va siempre a 640x480.

En la SiDi128 el ARM de la placa configura el transmisor HDMI 1-2 s después de cargar el core, así que el ordenador espera 2,5 s al encender.

## Estado

Compila y cumple los tiempos en las cuatro placas (MiST con Quartus 13.1, las demás con 17.0):

| | MiST | SiDi | SiDi128 | Poseidon |
|---|---|---|---|---|
| Elementos lógicos | 14.266 (58 %) | 13.910 (62 %) | 15.124 (13 %) | 14.005 (9 %) |
| Bloques de memoria M9K | 34 de 66 | 34 de 66 | 43 de 432 | 34 de 720 |
| Peor setup / hold | 0,57 / 0,13 ns | 0,40 / 0,14 ns | 0,53 / 0,13 ns | 1,35 / 0,07 ns |

Está probado en simulación con la máquina completa: CP/M-68K 1.2 (con MINCE, PIP y SAGE4UTL) y el UCSD p-System IV.13. **Todavía no se ha probado en ninguna placa.**
Los tiempos de espera del ordenador son aproximados.

## Ficheros

| | |
|---|---|
| `rtl/sage2.sv` | el ordenador: mapa, relojes, interrupciones |
| `rtl/sage_chips.sv` | 8253, 8259, 8251 y 8255 |
| `rtl/sage_fdc.sv` | uPD765 y las disqueteras |
| `rtl/sage_term.sv`, `sage_kbd.sv` | el terminal y su teclado |
| `rtl/sage_video.sv`, `sage_screen.sv`, `sage_font.sv` | la imagen, su memoria y las letras |
| `rtl/sdram_sage.sv` | la SDRAM |
| `tools/` | ROM, discos, letras y proyectos de las placas |
| `sim/` | simulación con Verilator. Ver `PROGRESO.md` |

## Créditos

- **Jorge Cwik**: [fx68k](https://github.com/ijor/fx68k), el 68000.
- **Holger Veit**: el simulador de la Sage de [SIMH](https://github.com/open-simh/simh), referencia para los chips, y sus ROM y discos, con los que se ha probado.
- **Curt Coder**: el driver `sage2` de MAME, referencia para las conexiones de la placa.
- **Frederic Cambus**: [Spleen](https://github.com/fcambus/spleen), las letras de 8x16 (BSD, `LICENSE.spleen`). **Daniel Hepper**: [font8x8](https://github.com/dhepper/font8x8), las de 8x8.
- **Manuel Teira**: la estructura de los ports y los módulos de MiST. **Gyorgy Szombathelyi**: los módulos y el HDMI de la familia MiST.

## Agradecimientos

- Al equipo FPGA-dev de **[Retro-Wiki](https://www.retrowiki.es)**.

## Ayuda de IA y recursos

Partes de este core se han desarrollado con la ayuda de Claude (Anthropic): código, simulación y documentación. El acceso lo ha facilitado
[Advanced Computer Trading, S.L.](https://www.actsl.com), que ha autorizado su publicación. Las decisiones de diseño, la integración, las pruebas en la placa y la
revisión final son del autor.

## Licencia

Este programa es software libre: se puede redistribuir y modificar según los términos de la GNU General Public License publicada por la Free
Software Foundation, versión 3 o (a elección) cualquier versión posterior. Ver [LICENSE](LICENSE). Los ficheros de terceros conservan sus avisos.

## Aviso

Este proyecto se ofrece "tal cual", sin garantía de ningún tipo. Los autores no responden de los daños que pueda causar su uso.

---

Por Shaeon (Carlos Palmero).
