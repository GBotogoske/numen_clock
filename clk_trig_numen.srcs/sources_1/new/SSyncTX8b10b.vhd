----------------------------------------------------------------------------------
-- Modulo: SSyncTx_8b10b
-- Descrizione: Trasmettitore 8b/10b con ODDR per trasmissione su FALLING_EDGE.
--              - Se SYNC = '0', trasmette continuamente K28.5 (Idle).
--              - Se SYNC = '1', trasmette K27.7 (Sync) all'inizio del nuovo frame.
--              - Genera RFRAME ad ogni inizio/fine simbolo (10 bit).
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library UNISIM;
use UNISIM.VComponents.all;

entity SSyncTx_8b10b is
    Port ( 
        RESET        : in  STD_LOGIC;
        CLK          : in  STD_LOGIC; -- Clock 62.5 MHz
        SYNC         : in  STD_LOGIC; -- '0' => K28.5, '1' => K27.7
        
        SSYNC_Out    : out STD_LOGIC; -- Stream seriale in uscita (gestito da ODDR)
        RFRAME       : out STD_LOGIC  -- Impulso '1' ad ogni inizio simbolo (10 bit)
        
        
        
    );
end SSyncTx_8b10b;

architecture Behavioral of SSyncTx_8b10b is

    -- Costanti Pattern 8b/10b (Default RD-)
    constant K28_5_PATTERN : std_logic_vector(9 downto 0) := "0011111010"; -- K28.5 (0x0FA)
    constant K28_5_PATTERN_N : std_logic_vector(9 downto 0) := not K28_5_PATTERN; -- K28.5 (0x0FA)
    constant K28_7_PATTERN : std_logic_vector(9 downto 0) := "0011111000"; -- K28.7
    constant K28_7_PATTERN_N : std_logic_vector(9 downto 0) := not K28_7_PATTERN; -- K28.7

    -- Shift register di trasmissione
    signal tx_shift_reg   : std_logic_vector(9 downto 0) := K28_5_PATTERN;
    
    -- Contatore di bit (0 a 9)
    signal bit_counter    : integer range 0 to 9 := 0;
    
    signal parity_signal: std_logic := '0';
    
    -- Bit interno pronto per la trasmissione tramite ODDR
    signal tx_bit_falling : std_logic := '0';

begin


SSYNC_Out <= tx_bit_falling;
    -----------------------------------------------------------------
    -- Processo Principale: Logica su FRONTE DI SALITA (rising_edge)
    -----------------------------------------------------------------
    proc_tx : process(CLK, RESET)
    begin
        if RESET = '1' then
            tx_shift_reg   <= K28_5_PATTERN;
            bit_counter    <= 0;
            tx_bit_falling <= '0';
            RFRAME         <= '0';
            parity_signal <= '0';

        elsif rising_edge(CLK) then
            
            -- Preleva il bit MSB attuale per passarlo all'ODDR (trasmissione MSB first)
            tx_bit_falling <= tx_shift_reg(9);
            
            -- Impulso RFRAME di default a '0'
            RFRAME <= '0';

            -- Scansione dei 10 bit del simbolo
            if bit_counter = 9 then
                bit_counter <= 0;
                RFRAME      <= '1'; -- Impulso di fine/inizio simbolo
                parity_signal <= not parity_signal;
                
                -- Caricamento del nuovo simbolo a seconda dell'ingresso SYNC
                if SYNC = '1' then
                    if parity_signal = '1' then
                        tx_shift_reg <= K28_7_PATTERN; -- Invia K28.7
                     else
                        tx_shift_reg <= K28_7_PATTERN_N;
                     end if;
                else
                    if parity_signal = '1' then
                        tx_shift_reg <= K28_5_PATTERN; -- Invia K28.5 (Idle)
                    else
                        tx_shift_reg <= K28_5_PATTERN_N;
                    end if;
                end if;
                
            else
                bit_counter  <= bit_counter + 1;
                -- Shift a sinistra verso MSB
                tx_shift_reg <= tx_shift_reg(8 downto 0) & '0';
            end if;

        end if;
    end process;

end Behavioral;