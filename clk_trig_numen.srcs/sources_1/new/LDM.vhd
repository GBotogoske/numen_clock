-- Gabriel Botogoske
-- SER INFN Napoli
-- NUMEN
--
-- Modulo LDM - Local Distribution Module
--
-- Funzioni implementate:
--   1. Ricezione RUN/STOP serializzato dal MDM (8b/10b).
--   2. Ricezione RUN/STOP locale tramite UART.
--   3. Combinazione dei due segnali RUN/STOP con logica OR.
--   4. Distribuzione del segnale RUN/STOP verso gli ADC.
--
-- Trigger temporaneamente esclusi.
--
-- Clock di sistema: 62.5 MHz, fornito dal Si5345.
-- UART: 115200 baud.
--

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;


--------------------------------------------------------------
-- ENTITY LDM
--
-- Definizione degli ingressi e delle uscite della FPGA.
--------------------------------------------------------------

entity LDM is
    Port (

        -- Reset generale del modulo (attivo alto)
        RESET       : in  STD_LOGIC;

        -- Clock a 62.5 MHz proveniente dal Si5345
        CLK         : in  STD_LOGIC;

        -- RUN/STOP serializzato ricevuto dal MDM
        SFMDM_Sync  : in  STD_LOGIC;

        -- Interfaccia UART locale con il computer
        RXD         : in  STD_LOGIC;
        TXD         : out STD_LOGIC;

        -- RUN/STOP verso il FAN OUT degli ADC
        SYNC_OUT    : out STD_LOGIC;

        LED_RUN : out STD_LOGIC;
        
        -- uscita SMA
        out_SMA_8B10B : out STD_LOGIC; -- SMAout0 - PIO13
        out_SMA_RUNSTOP: out STD_LOGIC -- SMAout1 - PIO14

    );
end LDM;


--------------------------------------------------------------
-- ARCHITECTURE
--------------------------------------------------------------

architecture Behavioral of LDM is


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
    -- 2. SEGNALI RUN/STOP
    --
    -- RUN_STOP_MDM:
    --   Stato ricevuto dal MDM tramite 8b/10b.
    --
    -- RUN_STOP_UART:
    --   Stato impostato localmente tramite UART.
    --
    -- RUN_STOP_FINAL:
    --   Risultato della combinazione OR.
    --
    --   RUN_STOP_FINAL = RUN_STOP_MDM OR RUN_STOP_UART
    --
    --   RUN se almeno una sorgente richiede RUN.
    --   STOP solo quando entrambe richiedono STOP.
    ----------------------------------------------------------

    signal RUN_STOP_MDM   : STD_LOGIC := '0';
    signal RUN_STOP_UART  : STD_LOGIC := '0';
    signal RUN_STOP_FINAL : STD_LOGIC;


    ----------------------------------------------------------
    -- 3. INDIRIZZO DEL REGISTRO RUN/STOP LOCALE
    --
    -- Indirizzo provvisorio: 0x0001
    --
    -- Protocollo UART:
    --
    --   0001 0001 + CR  --> RUN locale
    --   0001 0000 + CR  --> STOP locale
    --
    -- Lettura dei registri:
    --
    --   0001 + CR --> Stato RUN/STOP UART
    --   0002 + CR --> Stato RUN/STOP MDM
    --   0003 + CR --> Stato RUN/STOP finale
    ----------------------------------------------------------

    constant ADDR_RUN_STOP :
        STD_LOGIC_VECTOR(15 downto 0) := x"0001";


begin


    ----------------------------------------------------------
    -- 4. RICEVITORE RUN/STOP DAL MDM
    --
    -- Il segnale seriale arriva dal MDM tramite RJ45.
    --
    -- Il modulo SSyncRx_8b10b riconosce:
    --
    -- K28.5 --> STOP
    -- K27.7 --> RUN
    --
    -- Lo stato decodificato viene memorizzato
    -- nel segnale RUN_STOP_MDM.
    ----------------------------------------------------------

    Inst_Sync_IN : entity work.SSyncRx_8b10b
        port map (

            RESET  => RESET,
            CLK    => CLK,

            -- Ingresso seriale dal MDM
            SSYNC  => SFMDM_Sync,

            -- Stato RUN/STOP decodificato
            SYNC   => RUN_STOP_MDM,

            -- Frame non utilizzato
            RFRAME => open
            
            

        );


    ----------------------------------------------------------
    -- 5. COMUNICAZIONE UART LOCALE
    --
    -- Utilizza il modulo originale RS232_come_USB.
    --
    -- Protocollo:
    --
    -- aaaa dddd + CR -> Scrittura
    -- aaaa      + CR -> Lettura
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
    -- 6. REGISTRO RUN/STOP LOCALE
    --
    -- Questo processo memorizza il comando ricevuto
    -- direttamente dal computer tramite UART.
    --
    -- Scrittura all'indirizzo 0x0001:
    --
    -- BDATA_OUT(0) = '0' --> STOP locale
    -- BDATA_OUT(0) = '1' --> RUN locale
    --
    -- In assenza di nuovi comandi, il registro
    -- mantiene lo stato precedente.
    ----------------------------------------------------------

    process(CLK)
    begin

        if rising_edge(CLK) then

            if RESET = '1' then

                -- Stato iniziale: STOP
                RUN_STOP_UART <= '0';

            elsif BWR = '1' and BADDR = ADDR_RUN_STOP then

                -- Aggiorna lo stato RUN/STOP locale
                RUN_STOP_UART <= BDATA_OUT(0);

            end if;

        end if;

    end process;


    ----------------------------------------------------------
    -- 7. COMBINAZIONE RUN/STOP CON LOGICA OR
    --
    -- Entrambe le sorgenti possono richiedere RUN.
    --
    -- MDM UART | RISULTATO
    -- --------------------
    --  0    0  | STOP
    --  0    1  | RUN
    --  1    0  | RUN
    --  1    1  | RUN
    --
    -- IMPORTANTE:
    -- Se una sorgente rimane a RUN, il comando STOP
    -- dell'altra sorgente non interrompe l'acquisizione.
    ----------------------------------------------------------

    RUN_STOP_FINAL <= RUN_STOP_MDM or RUN_STOP_UART;

    out_SMA_8B10B <= SFMDM_Sync;
    out_SMA_RUNSTOP   <=  RUN_STOP_FINAL;
    ----------------------------------------------------------
    -- 8. LETTURA DEGLI STATI RUN/STOP
    --
    -- Permette al computer di leggere i registri:
    --
    -- 0x0001 --> RUN/STOP UART
    -- 0x0002 --> RUN/STOP ricevuto dal MDM
    -- 0x0003 --> RUN/STOP finale
    --
    -- Ogni risposta contiene 16 bit.
    -- Solo il bit 0 viene utilizzato.
    ----------------------------------------------------------

    process(BADDR, RUN_STOP_UART, RUN_STOP_MDM, RUN_STOP_FINAL)
    begin

        BDATA_IN <= (others => '0');

        case BADDR is

            when x"0001" =>
                BDATA_IN(0) <= RUN_STOP_UART;

            when x"0002" =>
                BDATA_IN(0) <= RUN_STOP_MDM;

            when x"0003" =>
                BDATA_IN(0) <= RUN_STOP_FINAL;

            when others =>
                null;

        end case;

    end process;


    ----------------------------------------------------------
    -- 9. DISTRIBUZIONE RUN/STOP VERSO GLI ADC
    --
    -- Il segnale RUN_STOP_FINAL viene inviato
    -- al FAN OUT della scheda.
    --
    -- RUN  --> SYNC_OUT = '1'
    -- STOP --> SYNC_OUT = '0'
    --
    -- NOTA: si assume che SYNC_OUT rappresenti un
    -- livello logico continuo e non un impulso.
    ----------------------------------------------------------

    SYNC_OUT <= RUN_STOP_FINAL;
    LED_RUN <= RUN_STOP_FINAL;


end Behavioral;