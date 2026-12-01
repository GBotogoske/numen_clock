----------------------------------------------------------------------------------
-- Modulo: SSyncRx_8b10b
-- Descrizione: Deserializzatore 8b/10b con IDDR per campionamento su FALLING_EDGE
--              ed elaborazione su RISING_EDGE(CLK).
--              - Genera RFRAME per 1 clock ad ogni fine simbolo (10 bit).
--              - Riconosce K28.5 (Comma) per allineare la trama.
--              - SYNC è ALTO solo durante la ricezione di K27.7,
--                altrimenti torna/rimane a '0'.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library UNISIM;
use UNISIM.VComponents.all;

entity SSyncRx_8b10b is
    Port ( 
        RESET    : in  STD_LOGIC;
        CLK      : in  STD_LOGIC; -- Clock 62.5 MHz
        SSYNC    : in  STD_LOGIC; -- Stream seriale in ingresso
        
        SYNC     : out STD_LOGIC; -- ALTO solo durante la ricezione di K27.7
        RFRAME   : out STD_LOGIC  -- Impulso '1' ogni 10 bit (fine simbolo)
    );
end SSyncRx_8b10b;

architecture Behavioral of SSyncRx_8b10b is

    -- Costanti Pattern 8b/10b (RD- e RD+)
    constant K28_5_RD_MINUS : std_logic_vector(9 downto 0) := "0011111010"; -- 0x0FA
    constant K28_5_RD_PLUS  : std_logic_vector(9 downto 0) := "1100000101"; -- 0x305
    
    constant K27_7_RD_MINUS : std_logic_vector(9 downto 0) := "1101101000"; -- K27.7 RD-
    constant K27_7_RD_PLUS  : std_logic_vector(9 downto 0) := "0010010111"; -- K27.7 RD+

    -- Segnale in uscita dal fronte di discesa dell'IDDR
    signal SSSync_sampled : std_logic;

    -- Shift register a 10 bit per la deserializzazione
    signal shift_reg      : std_logic_vector(9 downto 0) := (others => '0');
    
    -- Contatore di bit (da 0 a 9) per scandire le parole da 10 bit
    signal bit_counter    : integer range 0 to 9 := 0;
    
    -- Flag di allineamento del frame
    signal aligned        : std_logic := '0';
    
    -- Registro interno per il segnale SYNC
    signal sync_latch     : std_logic := '0';

begin

    -- Connessione dell'uscita SYNC al registro interno
    SYNC <= sync_latch;

    -----------------------------------------------------------------
    -- IDDR per catturare il dato sul fronte di discesa (Q2)
    -----------------------------------------------------------------
    IDDR_inst : IDDR 
    generic map (
        DDR_CLK_EDGE => "SAME_EDGE", -- "OPPOSITE_EDGE", "SAME_EDGE" o "SAME_EDGE_PIPELINED"
        INIT_Q1      => '0',         -- Valore iniziale Q1
        INIT_Q2      => '0',         -- Valore iniziale Q2
        SRTYPE       => "SYNC"       -- Set/Reset di tipo SYNC
    ) 
    port map (
        Q1 => open,                  -- Non usato (fronte di salita)
        Q2 => SSSync_sampled,        -- Campionato sul FRONTE DI DISCESA
        C  => CLK,                   -- Clock
        CE => '1',                   -- Clock Enable sempre attivo
        D  => SSYNC,                 -- Ingresso dato seriale
        R  => RESET,                 -- Reset
        S  => '0'                    -- Set non attivo
    );

    -----------------------------------------------------------------
    -- Processo Principale: Elaborazione sul FRONTE DI SALITA (rising_edge)
    -----------------------------------------------------------------
    proc_rx : process(CLK, RESET)
    begin
        if RESET = '1' then
            shift_reg   <= (others => '0');
            bit_counter <= 0;
            aligned     <= '0';
            RFRAME      <= '0';
            sync_latch  <= '0';

        elsif rising_edge(CLK) then
            -- 1. Shift del bit campionata dall'IDDR (infilza da destra)
            shift_reg <= shift_reg(8 downto 0) & SSSync_sampled;

            -- RFRAME è un impulso della durata di un singolo ciclo di clock
            RFRAME <= '0';

            -- 2. Ricerca della Comma (K28.5) per l'allineamento della trama
            if (shift_reg(8 downto 0) & SSSync_sampled = K28_5_RD_MINUS) or 
               (shift_reg(8 downto 0) & SSSync_sampled = K28_5_RD_PLUS) then
                
                aligned     <= '1';
                bit_counter <= 0;   -- Sincronizza il contatore
                RFRAME      <= '1'; -- Segnala la fine della parola K28.5
                sync_latch  <= '0'; -- K28.5 -> SYNC a '0'
                
            elsif aligned = '1' then
                -- 3. Scansione dei 10 bit dopo l'allineamento
                if bit_counter = 9 then
                    bit_counter <= 0;
                    RFRAME      <= '1'; -- Impulso a fine di ogni parola da 10 bit
                    
                    -- Valutazione della parola appena completata
                    if (shift_reg(8 downto 0) & SSSync_sampled = K27_7_RD_MINUS) or 
                       (shift_reg(8 downto 0) & SSSync_sampled = K27_7_RD_PLUS) then
                        sync_latch <= '1'; -- Parola K27.7 ricevuta -> SYNC ALTO
                    else
                        sync_latch <= '0'; -- Qualsiasi altro simbolo -> SYNC BASSO
                    end if;
                    
                else
                    bit_counter <= bit_counter + 1;
                end if;
            end if;

        end if;
    end process;

end Behavioral;