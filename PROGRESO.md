# Progreso: Sage II para la familia MiST

Organización: rwmist-devel. Core nuevo (no hay un core de origen). Referencias: la ROM 1.2 desensamblada, el simulador SAGE de SIMH (Holger Veit) y el driver `sage2` de MAME.
Los manuales de Sage (Technical Manual, SDT con los esquemas, Service Manual) no se han podido leer: están en sitios que excluyen a los robots. Submódulos:
fx68k@0602ee4 (ijor), mist-modules@d239442. Partes que vienen de otros cores de la casa: uPD765 y SDRAM de Dimension68K_MiST, teclado de Xerox820_MiST.

## Hecho (30/12/2026, primera versión; RBF 20261230)
- Ordenador completo: 68000 a 8 MHz exactos, RAM de 128 KB a 1 MB, dos 8253, 8259, dos 8251, dos 8255, uPD765 y dos disqueteras.
- Terminal dentro del core: TeleVideo 950, VT52/H19 y ANSI. 640x480 a 60 Hz, o 240 líneas a 15 kHz.
- El puerto del terminal, el del módem o la impresora, por los pines serie de la placa.
- Relojes: 84 MHz para todo (27 x 28/9 y 50 x 42/25) y 25,2 MHz para la imagen (27 x 14/15 y 50 x 63/125), exactos en todas las placas. Dos ciclos de la CPU cada 21 relojes.

## 31/12/2026: escritura segura en la SD (RBF 20261231; los del 20261230 no se deben publicar)
- `rtl/user_io_sd.v`, de SharpMZ800_MiST@04c3535: imagen y bloque fijos antes de dar la orden, y una escritura sin fichero pasa a lectura. Aquí, además, el cambio de disco en el
  mismo reloj de la petición.
- `sage_fdc.sv`: si el disco cambia, la orden acaba como *not ready* (ST0 = 48) y no pide más bloques; la unidad y `sd_lba` se fijan al pedir; un reset espera a que acabe el bloque pedido.
- `sim/sd.sh`: 20 semillas, 7.678 cambios de disco, 2.006 resets y 5.150 escrituras, ninguna indebida. La versión anterior, con la misma prueba: 606 bloques en el disco nuevo, 68 en la otra
  unidad, 95 a una unidad sin fichero, 95 fuera de la imagen y 9 a la propia tarjeta (estos, con el firmware como si la imagen 0 no se hubiera usado nunca).
- En la máquina completa: PIP con verificación, y cambio de disco en mitad del formateo de SAGE4UTL: el disco viejo queda con las 21 pistas hechas y ninguna a medias. SAGE4UTL no se para: reintenta
  y sigue con órdenes nuevas en el disco nuevo. Eso no lo puede evitar el controlador.

## 2/1/2027: user_io_sd.v, montaje justo antes de la escritura
- `rtl/user_io_sd.v` pasa a ser el mismo que el de los demás cores (QX10_MiST, 1/1/2027): anula también una escritura pedida
  en los tres relojes que siguen al montaje de otro disco, antes de que el core pueda saberlo. Es un caso muy improbable.
- `sim/sd.sh`, 20 semillas: 0 escrituras equivocadas.

- Compilación (2/1/2027, Quartus 17.0.2; MiST con 13.1.4):

| | MiST | SiDi | SiDi128 | Poseidon |
|---|---|---|---|---|
| Elementos lógicos | 14.282 (58 %) | 13.907 (62 %) | 15.084 (13 %) | 13.986 (9 %) |
| Bloques de memoria M9K | 34 de 66 | 34 de 66 | 43 de 432 | 34 de 720 |
| Peor setup / hold | 0,99 / 0,14 ns | 0,36 / 0,15 ns | 0,66 / 0,13 ns | 1,37 / 0,04 ns |

## Cosas que no eran evidentes
- **Error de bus**: la ROM mide la memoria de 128 en 128 KB hasta que una dirección no contesta, y los sistemas buscan así la placa de la Sage IV (FFC503, FFC507, FFC583, FFC587).
  MAME no lo da. Los 16 us de espera son una suposición.
- **ROM**: después del reset está también en 000000, hasta el primer acceso a FE0000. Las 2.x (Sage IV) son de 16 KB y también arrancan.
- **8259 sin INTA**: los programas piden el número con la orden *poll*. La interrupción de recepción del terminal no pasa por él: es el nivel 5 del 68000; la de disco, el 6.
- **Disquetera**: la línea READY la mueve el programa (8255 U22, PC1), no las unidades. Sin disco, READ ID no acaba nunca, y la ROM lo corta quitando READY. Los bits de unidad de las
  órdenes son siempre 0: la unidad la eligen PC3 y PC4.
- **READ ID con Fast**: la ROM y los sistemas cuentan los sectores leyendo identificadores hasta que se repite el mayor, así que cada orden tiene que dar el siguiente.
- **Interruptores**: 7 es 19200 y el bit 3 a 0, sin paridad. MAME lo tiene bien, y SIMH lo explica al revés en su comentario.
- **Terminal en paralelo**: recibe los bytes enteros del 8251, no la línea, y por eso no le importan la velocidad ni la paridad que elija el programa.
- **Atributos del TeleVideo**: ocupan un carácter, como en el original, pero aquí no cambian los caracteres que ya estaban detrás.
- **128 KB no bastan para todo**: el formateador de SAGE4UTL llena un búfer de pista que pisa el BDOS (seguido escritura a escritura: el programa está en 00CC08 y escribe en
  018B60, dentro del CP/M), y el p-System IV.13 de SIMH da un error de bus al entrar en el Filer, con las ROM 1.2 y 2.3. Con 512 KB van los dos.

## Comprobado en simulación (Verilator, máquina completa con fx68k y un modelo de la SDRAM)
- CP/M-68K 1.2: arranque, DIR, PIP con verificación a otro disco, MINCE (editor a pantalla completa con el TeleVideo 950), SAGE4UTL y su formateador (disco entero, con 512 KB). También con 128 KB y con 1 MB (959 KB libres) y con el disco a su
  velocidad original (16 s desde el encendido).
- UCSD p-System IV.13: arranque hasta el menú y listado de un disco con el Filer; con la ROM 1.2 y con la 2.3.
- Depurador de la ROM. Arranque sin disco: lo pide, se pone, se pulsa una tecla y arranca.
- El puerto del terminal por los pines, en los dos sentidos.
- Memoria: 0 errores del protocolo de la SDRAM y un refresco cada 7,6 us; 1 de cada 600 accesos espera un ciclo (por el refresco).
- Terminal aparte: 400 secuencias ANSI al azar iguales a las de pyte (corregidos en la referencia unos detalles de pyte, `sim/check.py`) y 46 casos a mano de los tres (`sim/hand.py`).
  El carácter más lento tarda 92 us; a 19200 llega uno cada 520.
- 8251 en todos los formatos asíncronos (`sim/uart.cpp`): 576 caracteres, 0 mal.
- Top completo de la Poseidon con y sin ROM (`sim/build_top.sh`): 31,50 kHz y 60,00 Hz, o 15,75 kHz y 60,11 Hz; OSD centrado.

## Pendiente
- Probar en placa: todo. Nada se ha probado todavía en ninguna.
- Sin probar ni en simulación: la impresora, el puerto del módem en el ordenador completo, discos de 40 cilindros y otros formatos, escribir en el p-System, su editor de pantalla.
- Contrastar con los manuales de Sage: esquemas, tiempo del error de bus, estados de espera de la RAM y de los registros.
- El modo BCD del 8253 no está. El modo 3 con valor 1 tampoco (no es válido en el chip).
- Posible segunda versión: la placa de la Sage IV (disco duro ST-506, cuatro puertos 2651) y el IEEE-488.

## Simulación
- `sim/sd.sh <carpeta> 20`: escrituras en la SD, al azar.
- `sim/build.sh <carpeta>` y, desde esa carpeta (lee ahí los `.mem` del fx68k), `FAST=1 obj/sim SAGE2.ROM a.dsk - 40 '?A>~dir\r'`. Las opciones están al principio de `sim/sim.cpp`.
  Con `TURBO=1 RAM=2` arranca mucho antes: la mayor parte del tiempo es la prueba de la memoria.
- Terminal: `verilator --cc --exe --build --top-module term --Mdir obj rtl/sage_term.sv rtl/sage_screen.sv sim/term.sv sim/term.cpp -o term`, y desde la misma carpeta `python3 sim/hand.py` y `python3 sim/check.py 400` (necesita pyte).
- `tools/mkall.sh` vuelve a escribir los proyectos de las placas, y `tools/mkfont.py` las letras.
