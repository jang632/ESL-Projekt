library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

use work.pkg.all;

entity bram_master is
  port (
    clk           : in std_logic;
    rst           : in std_logic;
    write_request : in std_logic;
    bram_clk      : out std_logic;
    bram_wrdata   : out std_logic_vector (31 downto 0);
    bram_rddata   : in std_logic_vector (31 downto 0);
    bram_addr     : out std_logic_vector (13 downto 0);
    bram_we       : out std_logic_vector (3 downto 0);
    bram_en       : out std_logic;
    bram_rst      : out std_logic
  );
end bram_master;

architecture Behavioral of bram_master is

  type state_t is (IDLE, WRITE, READ);
  signal state                   : state_t;
  signal i_addr                  : unsigned(13 downto 0);
  signal prev_addr               : unsigned(13 downto 0);
  signal r_coeff_register        : t_coeff_register_bank;
  signal coeff_register          : t_coeff_register_bank;
  signal processor_data_register : std_logic_vector(31 downto 0);

  constant Ts          : real    := 1.0 / 50000.0;
  constant SOGI_K_VAL  : real    := 0.25 * sqrt(2.0); -- SOGI error gain
  constant COEFF_WIDTH : integer := 32;

  signal i_bram_clk : std_logic;
  signal prev_ready : std_logic;

begin

  bram_addr <= std_logic_vector(i_addr);
  bram_clk  <= clk;
  bram_rst  <= rst;

  process (clk)
  begin
    if rising_edge(clk) then

      if rst = '1' then
        bram_wrdata             <= (others => '0');
        processor_data_register <= (others => '0'); -- Zabezpieczono przed wyjściem poza zakres tablicy
        bram_en                 <= '0';
        i_addr                  <= to_unsigned(32, 14);
        bram_we                 <= "0000";
        prev_addr               <= to_unsigned(32, 14);
        prev_ready              <= '0';
        state                   <= IDLE;

      else
        prev_addr <= i_addr;

        case state is
          when IDLE =>
            bram_en <= '0';
            bram_we <= "0000";
            i_addr  <= to_unsigned(32, 14);
            state   <= READ;

          when WRITE =>
            bram_en     <= '1';
            
            -- Piszemy dane dla 8 rejestrów (adresy 0, 4, 8, 12, 16, 20, 24, 28)
            -- Indeksy tablicy od 0 do 7
            if i_addr < 28 then
              -- Przygotuj dane z jednokrokowym wyprzedzeniem dla BRAM
              bram_wrdata <= coeff_register(to_integer(i_addr(5 downto 2)) + 1);
              bram_we     <= "1111";
              i_addr      <= i_addr + 4;
            else
              -- Zakończenie zapisu, powrót do trybu odczytu (adres 36)
              bram_wrdata <= (others => '0');
              bram_we     <= "0000";
              i_addr      <= to_unsigned(32, 14);
              state       <= READ;
            end if;

          when READ =>
            bram_en <= '1';
            
            if write_request = '1' then
              state       <= WRITE;
              i_addr      <= (others => '0');
              bram_we     <= "1111";
              -- Krytyczna poprawka: Wystaw pierwsze dane od razu, by zgadzały się z we="1111" i i_addr=0
              bram_wrdata <= coeff_register(0); 
            else
              -- Zapis z BRAM do wewnętrznego rejestru
              if prev_addr = 32 then
                processor_data_register <= bram_rddata;
              end if;
            end if;
            
          when others =>
            state <= IDLE;

        end case;
      end if;
    end if;
  end process;

  -- Proces przeliczający zmiennoprzecinkowo w locie (tylko na potrzeby symulacji)
  process (clk)
    variable w0                               : real;
    variable K_val                            : real := SOGI_K_VAL;
    variable x, y, D, inv_D, ky               : real;
    variable v_b0_alpha, v_b2_alpha           : real;
    variable v_b0_beta, v_b1_beta, v_b2_beta  : real;
    variable v_a1, v_a2                       : real;
    constant SCALE_Q28                        : real := 2.0 ** 28;
    variable norm_factor                      : real;
    variable n                                : integer := 0;

  begin
    if rising_edge(clk) then
      if rst = '1' then

        r_coeff_register <= INIT_COEFF;
        coeff_register   <= INIT_COEFF;

      else

        w0 := real(to_integer(signed(processor_data_register))) / 2.0 ** 21;
        
        -- Zabezpieczenie na starcie (aby w0 nie wynosiło 0)
        if w0 < 100.0 then
           w0 := 2.0 * math_pi * 50.0;
        end if;

        x     := 2.0 * K_val * w0 * Ts;
        y     := (w0 * Ts) ** 2;
        D     := 4.0 + x + y;
        inv_D := 1.0 / D;
        ky    := K_val * y;

        v_b0_alpha := x * inv_D;
        v_b2_alpha := - x * inv_D;
        v_b0_beta  := ky * inv_D;
        v_b1_beta  := 2.0 * ky * inv_D;
        v_b2_beta  := ky * inv_D;
        v_a1       := (8.0 - 2.0 * y) * inv_D;
        v_a2       := - (4.0 - x + y) * inv_D;

        r_coeff_register(0) <= std_logic_vector(to_signed(integer(v_b0_alpha * SCALE_Q28), 32));
        r_coeff_register(1) <= std_logic_vector(to_signed(integer(0.0), 32));
        r_coeff_register(2) <= std_logic_vector(to_signed(integer(v_b2_alpha * SCALE_Q28), 32));
        r_coeff_register(3) <= std_logic_vector(to_signed(integer(v_b0_beta * SCALE_Q28), 32));
        r_coeff_register(4) <= std_logic_vector(to_signed(integer(v_b1_beta * SCALE_Q28), 32));
        r_coeff_register(5) <= std_logic_vector(to_signed(integer(v_b2_beta * SCALE_Q28), 32));
        r_coeff_register(6) <= std_logic_vector(to_signed(integer(v_a1 * SCALE_Q28), 32));
        r_coeff_register(7) <= std_logic_vector(to_signed(integer(v_a2 * SCALE_Q28), 32));

        n := n + 1;
        if n = 5 then
          n := 0;
          coeff_register <= r_coeff_register;
        end if;

      end if;
    end if;
  end process;

end Behavioral;