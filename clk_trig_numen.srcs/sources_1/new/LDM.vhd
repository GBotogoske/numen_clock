-- Gabriel Botogoske SER INFN Napoli
-- NUMEN
-- Modulo LDM - Local Distribution Module
--
-- Ricezione RUN/STOP 8b10b
-- Trigger temporaneamente esclusi

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity LDM is
    Port (
        -- Reset generale
        RESET       : in STD_LOGIC;

        -- Clock 62.5 MHz dal Si5345
        CLK         : in STD_LOGIC;

        -- RUN/STOP serializzato ricevuto dal MDM
        SFMDM_Sync  : in STD_LOGIC;

        -- RUN/STOP decodificato verso il FAN OUT degli ADC
        SYNC_OUT    : out STD_LOGIC
    );
end LDM;


architecture Behavioral of LDM is

begin

    ----------------------------------------------------------
    -- RICEVITORE RUN/STOP 8b10b
    --
    -- Riceve il segnale seriale dal MDM.
    --
    -- Il modulo SSyncRx_8b10b riconosce i simboli:
    --
    -- K28.5 -> STOP (0)
    -- K27.7 -> RUN  (1)
    --
    -- Il segnale decodificato viene inviato al FAN OUT
    -- attraverso SYNC_OUT.
    ----------------------------------------------------------

    Inst_Sync_IN : entity work.SSyncRx_8b10b
        port map (
            RESET  => RESET,
            CLK    => CLK,

            -- Ingresso seriale dal MDM
            SSYNC  => SFMDM_Sync,

            -- Uscita RUN/STOP decodificata
            SYNC   => SYNC_OUT,

            -- Frame non utilizzato
            RFRAME => open
        );

end Behavioral;