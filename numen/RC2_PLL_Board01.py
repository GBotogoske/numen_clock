#!/usr/bin/env python3

import time
import sys
import os
import argparse

# Assicurati che il percorso includa la cartella dove si trova Si5345.py
sys.path.append(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))

from Si5345 import Si5345

# --- CONFIGURAZIONE ---
I2C_ADDR = 0x68
URL="ftdi://ftdi:2232:SI5345_01/2"
# Nome del file di configurazione fisso (modificalo se necessario)
#CONFIG_FILE = "LDM_In1_Banda2Hz_AI.txt"
CONFIG_FILE = "Numen_LDM_XOsc50Mhz_Mcc_200Hz.txt"

# Indirizzi dei registri di stato e controllo
#REG_INPUT_STATUS = 0x000D  # Bit 0-3: LOS IN0-IN3
#REG_PLL_STATUS = 0x000E    # Bit 1: LOL, Bit 5: HOLD
REG_INPUT_SEL = 0x052A     # Bit 0: Reg Control, Bit 1-2: Input Select

# Registri dei flag sticky (Interrupt Status)

REG_SYS_STATUS   = 0x000C  # b0 SYSINCAL, b1 LOSXAXB, b3 XAXB_ERR, b5 SMBUS_TIMEOUT
REG_INPUT_STATUS = 0x000D  # b3:0 LOS IN0-3, b7:4 OOF IN0-3
REG_PLL_STATUS   = 0x000E  # b1 LOL, b5 HOLD
REG_CAL_STATUS   = 0x000F  # b5 CAL_PLL

REG_FLG_0 = 0x0011  # sticky di 0x000C
REG_FLG_1 = 0x0012  # sticky di 0x000D (LOS_FLG b3:0, OOF_FLG b7:4)
REG_FLG_2 = 0x0013  # sticky di 0x000E (LOL_FLG b1, HOLD_FLG b5)
REG_FLG_3 = 0x0014  # sticky di 0x000F (CAL_FLG_PLL b5


# Registri da ignorare durante la verifica (come nel tuo script originale)
reserved_regs = [0x001C, 0x0B24, 0x0B25, 0x0540, 0x0514]

# IN3 è riservato al feedback di Zero Delay Mode (ZDM): NON selezionabile
INGRESSI_SELEZIONABILI = [0, 1, 2]  # IN0, IN1, IN2


def parse_args():
    parser = argparse.ArgumentParser(description="Si5345 Manager")
    parser.add_argument("-f", "--file", type=str, default=CONFIG_FILE, help="File di configurazione")
    return parser.parse_args()


def scrivi_configurazione(pll, filename):
    print(f"Scrittura configurazione da '{filename}'...")
    try:
        with open(filename, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#'):
                    continue
                if not line.startswith('0x'):
                    continue

                parts = line.split(',')
                if len(parts) != 2:
                    continue
                addr = int(parts[0], 16)
                value = int(parts[1], 16)

                pll.write_register(addr, value)

                # Pausa speciale per il preamble (come nel tuo script originale)
                if addr == 0x0540 and value == 0x01:
                    time.sleep(0.5)
        print("I: Scrittura completata.")
    except Exception as e:
        print(f"E: Errore durante la scrittura: {e}")


def verifica_configurazione(pll, filename):
    print(f"Verifica configurazione rispetto a '{filename}'...")
    errors = 0
    try:
        with open(filename, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#'):
                    continue
                if not line.startswith('0x'):
                    continue

                parts = line.split(',')
                if len(parts) != 2:
                    continue
                addr = int(parts[0], 16)
                expected = int(parts[1], 16)

                if addr in reserved_regs:
                    continue

                read_val = pll.read_register(addr)
                if int(read_val) != expected:
                    print(f"  Mismatch @ 0x{addr:04X}: atteso 0x{expected:02X}, letto 0x{int(read_val):02X}")
                    errors += 1
        if errors == 0:
            print("I: Verifica OK - 0 errori.")
        else:
            print(f"W: Verifica fallita - {errors} errori.")
    except Exception as e:
        print(f"E: Errore durante la verifica: {e}")


def mostra_stato_ingressi(pll):
    print("\n--- Stato Ingressi (LOS) ---")
    val = pll.read_register(REG_INPUT_STATUS)
    for i in range(4):
        los_bit = (val >> i) & 1
        stato = "PERSA (LOS)" if los_bit else "OK"
        if i == 3:
            print(f"  IN3: {stato}  [FB ZDM - non selezionabile]")
        else:
            print(f"  IN{i}: {stato}")
    print("----------------------------")


def mostra_stato_pll(pll):
    print("\n--- Stato PLL e Allarmi ---")
    sys_live = pll.read_register(REG_SYS_STATUS)
    pll_live = pll.read_register(REG_PLL_STATUS)
    cal_live = pll.read_register(REG_CAL_STATUS)

    syscal = sys_live & 1
    losxaxb = (sys_live >> 1) & 1
    xaxb_err = (sys_live >> 3) & 1
    lol = (pll_live >> 1) & 1
    hold = (pll_live >> 5) & 1
    cal_pll = (cal_live >> 5) & 1

    print(f"  Lock (LOL):       {'NO (PLL sbloccato)' if lol else 'SI (PLL agganciato)'}")
    print(f"  Holdover:         {'SI' if hold else 'NO'}")
    print(f"  Cristallo XA/XB:  {'PROBLEMA' if (losxaxb or xaxb_err) else 'OK'}")
    print(f"  Calib. sistema:   {'IN CORSO' if syscal else 'Completata'}")
    print(f"  Calib. PLL:       {'IN CORSO' if cal_pll else 'Completata'}")

    f0 = pll.read_register(REG_FLG_0)
    f1 = pll.read_register(REG_FLG_1)
    f2 = pll.read_register(REG_FLG_2)
    f3 = pll.read_register(REG_FLG_3)

    print("\n  --- Flag Allarmi (Sticky) ---")
    flags = {
        "SYSINCAL":  f0 & 0x01,
        "LOSXAXB":   (f0 >> 1) & 1,
        "XAXB_ERR":  (f0 >> 3) & 1,
        "LOS (IN)":  f1 & 0x0F,
        "OOF (IN)":  (f1 >> 4) & 0x0F,
        "LOL":       (f2 >> 1) & 1,
        "HOLD":      (f2 >> 5) & 1,
        "CAL_PLL":   (f3 >> 5) & 1,
    }
    attivi = {k: v for k, v in flags.items() if v}
    if attivi:
        for k, v in attivi.items():
            print(f"  [FLAG] {k} (0x{v:X})")
    else:
        print("  Nessun flag sticky attivo.")
    print("---------------------------")

def cambia_ingresso(pll):
    print("\n--- Cambio Ingresso ---")
    print("  0: IN0")
    print("  1: IN1")
    print("  2: IN2")
    print("  (IN3 non disponibile: usato per feedback Zero Delay Mode)")
    scelta = input("Seleziona l'ingresso (0-2): ")

    if scelta not in ['0', '1', '2']:
        print("E: Scelta non valida. IN3 è riservato al feedback ZDM.")
        return

    idx = int(scelta)

    try:
        current_val = pll.read_register(REG_INPUT_SEL)

        # Bit 0 = 1 (Register Control)
        # Bit 1-2 = idx (Input Select)
        # Mask: 0x07 (bits 0,1,2)
        new_val = (current_val & ~0x07) | 0x01 | (idx << 1)

        pll.write_register(REG_INPUT_SEL, new_val)
        print(f"I: Ingresso impostato su IN{idx} (Reg 0x052A = 0x{new_val:02X}).")

        time.sleep(0.2)
    except Exception as e:
        print(f"E: Errore durante il cambio ingresso: {e}")


def pulisci_allarmi(pll):
    print("\nPulizia dei flag sticky...")
    try:
        for reg in (REG_FLG_0, REG_FLG_1, REG_FLG_2, REG_FLG_3):
            pll.write_register(reg, 0x00)
        print("I: Flag cancellati.")
    except Exception as e:
        print(f"E: Errore durante la pulizia degli allarmi: {e}")


def main():
    args = parse_args()

    print(f"Inizializzazione Si5345 all'indirizzo 0x{I2C_ADDR:02X}...")
    try:
        pll = Si5345(I2C_ADDR,URL)
    except Exception as e:
        print(f"E: Impossibile inizializzare il dispositivo: {e}")
        sys.exit(1)

    while True:
        print("\n========== MENU SI5345 Board 01 ==========")
        print("1. Scrivi configurazione")
        print("2. Verifica configurazione")
        print("3. Mostra stato ingressi")
        print("4. Mostra stato PLL e Allarmi")
        print("5. Cambia ingresso (IN0/IN1/IN2)")
        print("6. Pulisci flag di allarme")
        print("0. Esci")
        print("=================================")

        scelta = input("Scegli un'opzione: ")

        if scelta == '1':
            scrivi_configurazione(pll, args.file)
        elif scelta == '2':
            verifica_configurazione(pll, args.file)
        elif scelta == '3':
            mostra_stato_ingressi(pll)
        elif scelta == '4':
            mostra_stato_pll(pll)
        elif scelta == '5':
            cambia_ingresso(pll)
        elif scelta == '6':
            pulisci_allarmi(pll)
        elif scelta == '0':
            print("Uscita.")
            break
        else:
            print("Opzione non valida.")


if __name__ == "__main__":
    main()