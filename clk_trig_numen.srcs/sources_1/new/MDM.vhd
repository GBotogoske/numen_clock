-- Gabriel Botogoske
-- SER INFN Napoli
-- NUMEN
--
-- Modulo MDM - Master Distribution Module
--
-- Funzioni implementate:
--   1. Ricezione dei comandi RUN/STOP tramite UART.
--   2. Memorizzazione dello stato di acquisizione.
--   3. Trasmissione seriale RUN/STOP codificata in 8b/10b verso LDM.
--   4. Distribuzione locale del segnale RUN/STOP verso gli ADC.
--
-- Trigger temporaneamente esclusi.
--
-- Clock di sistema: 62.5 MHz, fornito dal Si5345.
-- UART: 115200 baud (richiede configurazione del modulo RS232_come_USB).
--

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
Library UNISIM;
use UNISIM.vcomponents.all;


--------------------------------------------------------------
-- ENTITY MDM
--
-- Definizione degli ingressi e delle uscite della FPGA.
--------------------------------------------------------------

entity MDM is
    Port (

        -- Reset generale del modulo (attivo alto)
        RESET       : in  STD_LOGIC;

        -- Clock a 62.5 MHz proveniente dal Si5345
        CLK         : in  STD_LOGIC;

        -- Interfaccia UART con il computer
        RXD         : in  STD_LOGIC;  -- Ricezione dati
        TXD         : out STD_LOGIC;  -- Trasmissione dati

        -- RUN/STOP serializzato (8b/10b) verso LDM
        SMDM_Sync   : inout STD_LOGIC;

        -- RUN/STOP locale verso il FAN OUT degli ADC
        SYNC_OUT    : out STD_LOGIC;

        -- Impulso ogni 10 cicli di clock
        -- Utilizzato per identificare i frame 8b/10b
        Frame       : out STD_LOGIC;
        
        --uscita controlo run/stop
        
        LED_RUN : out STD_LOGIC;
        
        
        -- uscita SMA
        out_SMA_8B10B : out STD_LOGIC; -- SMAout0 - PIO13
        out_SMA_RUNSTOP: out STD_LOGIC -- SMAout1 - PIO14
        
        

    );
end MDM;


--------------------------------------------------------------
-- ARCHITECTURE
--------------------------------------------------------------

architecture Behavioral of MDM is


    ----------------------------------------------------------
    -- 1. BUS INTERNO UART
    --
    -- Il modulo RS232_come_USB riceve i comandi dal computer
    -- e li converte in operazioni di lettura/scrittura.
    --
    -- BDATA_OUT: dati ricevuti dal computer (16 bit).
    -- BDATA_IN : dati da inviare al computer (16 bit).
    -- BADDR    : indirizzo del registro (16 bit).
    -- BWR      : richiesta di scrittura.
    -- BRD      : richiesta di lettura.
    ----------------------------------------------------------

    signal BDATA_IN  : STD_LOGIC_VECTOR(15 downto 0);
    signal BDATA_OUT : STD_LOGIC_VECTOR(15 downto 0);
    signal BADDR     : STD_LOGIC_VECTOR(15 downto 0);

    signal BWR       : STD_LOGIC;
    signal BRD       : STD_LOGIC;


    ----------------------------------------------------------
    -- 2. STATO DI ACQUISIZIONE
    --
    -- MDM_AcqON = '0' : STOP
    -- MDM_AcqON = '1' : RUN
    --
    -- Lo stato viene memorizzato in un registro della FPGA
    -- e rimane invariato fino a un nuovo comando UART.
    ----------------------------------------------------------

    signal MDM_AcqON : STD_LOGIC := '0';


    ----------------------------------------------------------
    -- 3. SEGNALE FRAME
    --
    -- Il trasmettitore 8b/10b invia simboli da 10 bit.
    -- RFRAME genera un impulso ogni 10 cicli di clock.
    ----------------------------------------------------------

    signal int_Frame : STD_LOGIC;
    
    signal RUN_STOP_MDM: STD_LOGIC;

    signal SMDM_Sync_signal: STD_LOGIC;
    
    signal RXTX_BUFFER: STD_LOGIC;

    ----------------------------------------------------------
    -- 4. INDIRIZZO DEL REGISTRO RUN/STOP
    --
    -- Indirizzo scelto provvisoriamente: 0x0001
    --
    -- Protocollo UART:
    --
    --   0001 0001 + CR  --> RUN
    --   0001 0000 + CR  --> STOP
    --   0001      + CR  --> Lettura dello stato
    --
    -- L'indirizzo deve essere verificato con il protocollo
    -- di controllo definitivo del sistema NUMEN.
    ----------------------------------------------------------

    constant ADDR_RUN_STOP :
        STD_LOGIC_VECTOR(15 downto 0) := x"0001";


begin


    ----------------------------------------------------------
    -- 5. RICEZIONE E TRASMISSIONE UART
    --
    -- Utilizza il modulo RS232_come_USB originale.
    --
    -- Il modulo interpreta i comandi ASCII esadecimali
    -- ricevuti dal computer e genera i segnali del bus.
    --
    -- Esempio:
    --
    -- Comando ricevuto: "0001 0001" + CR
    --
    -- BADDR     = 0x0001
    -- BDATA_OUT = 0x0001
    -- BWR       = '1'
    --
    -- NOTA: il divisore UART deve essere configurato
    -- per il clock di 62.5 MHz.
    ----------------------------------------------------------

    Inst_RS232_come_USB : entity work.RS232_come_USB
        port map (

            CLK       => CLK,
            RESET     => RESET,

            -- Collegamento UART
            RS232_TX  => TXD,
            RS232_RX  => RXD,

            -- Bus interno
            BDATA_IN  => BDATA_IN,
            BDATA_OUT => BDATA_OUT,
            BADDR     => BADDR,
            BWR       => BWR,
            BRD       => BRD

        );


    ----------------------------------------------------------
    -- 6. REGISTRO RUN/STOP
    --
    -- Questo processo controlla lo stato dell'acquisizione.
    --
    -- Ad ogni fronte di salita del clock:
    --
    -- 1. Se RESET = '1', imposta STOP.
    --
    -- 2. Se arriva un comando di scrittura UART
    --    all'indirizzo RUN/STOP, aggiorna MDM_AcqON.
    --
    -- 3. In assenza di nuovi comandi, mantiene
    --    lo stato precedente.
    --
    -- Il bit 0 del dato ricevuto determina lo stato:
    --
    -- BDATA_OUT(0) = '0' --> STOP
    -- BDATA_OUT(0) = '1' --> RUN
    ----------------------------------------------------------

    process(CLK)
    begin

        if rising_edge(CLK) then

            if RESET = '1' then

                -- Arresta l'acquisizione
                MDM_AcqON <= '0';

            elsif BWR = '1' and BADDR = ADDR_RUN_STOP then

                -- Aggiorna RUN/STOP con il dato UART
                MDM_AcqON <= BDATA_OUT(0);

            end if;

        end if;

    end process;


    IOBUF_inst : IOBUF
    port map (
        O  => RXTX_BUFFER,   -- Uscita verso la logica interna (verso IDDR)
        IO => SMDM_Sync,   -- Connessione al pin top-level
        I  => SMDM_Sync_signal,     -- Ingresso dalla logica interna (dati da trasmettere)
        T  => '0'     -- Controllo Tri-state
    );

    ----------------------------------------------------------
    -- 7. LETTURA DELLO STATO RUN/STOP
    --
    -- Permette al computer di leggere lo stato attuale.
    --
    -- MDM_AcqON = '0' --> BDATA_IN = 0x0000
    -- MDM_AcqON = '1' --> BDATA_IN = 0x0001
    --
    -- Il valore viene inviato al modulo UART per la risposta.
    --
    -- Per ora esiste un solo registro leggibile.
    ----------------------------------------------------------

    BDATA_IN <= (0 => MDM_AcqON, others => '0');


    ----------------------------------------------------------
    -- 8. TRASMETTITORE RUN/STOP 8b/10b
    --
    -- Utilizza il modulo originale SSyncTx_8b10b.
    --
    -- Riceve lo stato MDM_AcqON (1 bit) e trasmette
    -- continuamente simboli seriali da 10 bit.
    --
    -- Nel modulo originale:
    --
    -- MDM_AcqON = '0' --> K28.5 (STOP/Idle)
    -- MDM_AcqON = '1' --> K27.7 (RUN/Sync)
    --
    -- La trasmissione utilizza il clock di 62.5 MHz.
    --
    -- Ogni simbolo contiene 10 bit:
    --
    -- T_simbolo = 10 / 62.5 MHz = 160 ns
    --
    -- SMDM_Sync viene inviato al LDM tramite il driver LVDS.
    ----------------------------------------------------------

    Inst_Sync_OUT : entity work.SSyncTx_8b10b
        port map (

            RESET     => RESET,
            CLK       => CLK,

            -- Stato RUN/STOP
            SYNC      => MDM_AcqON,

            -- Uscita seriale verso LDM
            SSYNC_Out => SMDM_Sync_signal,

            -- Segnale di frame
            RFRAME    => int_Frame

        );
        
        
    Inst_Sync_IN : entity work.SSyncRx_8b10b
    port map (

        RESET  => RESET,
        CLK    => CLK,

        -- Ingresso seriale dal MDM
        SSYNC  => RXTX_BUFFER,

        -- Stato RUN/STOP decodificato
        SYNC   => RUN_STOP_MDM,

        -- Frame non utilizzato
        RFRAME => open

    );


    ----------------------------------------------------------
    -- 9. SINCRONIZZAZIONE LOCALE
    --
    -- Uscita RUN/STOP non codificata.
    --
    -- Il segnale viene inviato al circuito FAN OUT
    -- per la distribuzione locale verso gli ADC.
    --
    -- RUN  --> SYNC_OUT = '1'
    -- STOP --> SYNC_OUT = '0'
    --
    -- NOTA: questa implementazione assume che SYNC_OUT
    -- debba rappresentare un livello logico continuo.
    ----------------------------------------------------------

    SYNC_OUT <= RUN_STOP_MDM;
    LED_RUN <= MDM_AcqON;
    out_SMA_8B10B <= SMDM_Sync_signal;
    out_SMA_RUNSTOP <= RUN_STOP_MDM;
    

    ----------------------------------------------------------
    -- 10. USCITA FRAME
    --
    -- Impulso di un ciclo di clock ogni 10 bit trasmessi.
    --
    -- Attualmente utilizzato solo per debug.
    ----------------------------------------------------------

    Frame <= int_Frame;


end Behavioral;