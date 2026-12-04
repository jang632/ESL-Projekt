library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;

entity tb_sogi_pll is
end entity tb_sogi_pll;

architecture Behavioral of tb_sogi_pll is

  -- =========================================================================
  -- ======================= PARAMETRY SYMULACJI =============================
  -- =========================================================================
  constant CLK_PERIOD : time := 100 ns;               -- Zegar główny 10 MHz (1/10MHz = 100ns)
  constant Fs         : real := 50000.0;              -- Częstotliwość próbkowania 50 kHz
  constant Ts         : real := 1.0 / Fs;             -- Okres próbkowania (20 us)
  
  constant CYCLES_PER_SAMP : integer := integer( (Ts * 1.0 sec) / CLK_PERIOD ); -- 200 cykli dla 10 MHz
  
  constant GRID_FREQ  : real := 49.0;                 -- Nominalna częstotliwość sieci
  constant SOGI_K_VAL : real := 1.0;                  -- Współczynnik tłumienia SOGI (sqrt(2))
  
  constant SCALE_Q15  : real := 2.0 ** 15;            -- Skalowanie dla v_grid (Q1.15)
  constant SCALE_Q21  : real := 2.0 ** 21;            -- Skalowanie dla omega (Q11.21)
  constant SCALE_Q28  : real := 2.0 ** 28;            -- Skalowanie dla współczynników (Q4.28)

  -- =========================================================================
  -- ======================= SYGNAŁY =========================================
  -- =========================================================================
  signal clk        : std_logic := '0';
  signal rst        : std_logic := '1';
  signal ce         : std_logic := '0';

  signal v_grid     : signed(15 downto 0) := (others => '0');
  
  signal b0_alpha   : signed(31 downto 0) := (others => '0');
  signal b1_alpha   : signed(31 downto 0) := (others => '0');
  signal b2_alpha   : signed(31 downto 0) := (others => '0');
  signal b0_beta    : signed(31 downto 0) := (others => '0');
  signal b1_beta    : signed(31 downto 0) := (others => '0');
  signal b2_beta    : signed(31 downto 0) := (others => '0');
  signal a1         : signed(31 downto 0) := (others => '0');
  signal a2         : signed(31 downto 0) := (others => '0');
  
  signal omega      : signed(31 downto 0);
  signal phase      : signed(31 downto 0);

begin

  -- =========================================================================
  -- ======================= INSTANCJA MODUŁU ================================
  -- =========================================================================
  uut : entity work.sogi_pll
    port map (
      clk      => clk,
      rst      => rst,
      ce       => ce,
      v_grid   => v_grid,
      b0_alpha => b0_alpha,
      b1_alpha => b1_alpha,
      b2_alpha => b2_alpha,
      b0_beta  => b0_beta,
      b1_beta  => b1_beta,
      b2_beta  => b2_beta,
      a1       => a1,
      a2       => a2,
      omega    => omega,
      phase    => phase
    );

  -- Zegar 10 MHz
  clk_process : process
  begin
    clk <= '0';
    wait for CLK_PERIOD / 2;
    clk <= '1';
    wait for CLK_PERIOD / 2;
  end process;

  -- =========================================================================
  -- ======================= PROCES GŁÓWNY STYMULACJI ========================
  -- =========================================================================
  stim_proc : process
    variable n            : integer := 0;
    
    variable theta_var    : real := 0.0;
    variable TWO_PI       : real := 2.0 * math_pi;
    variable THETA_STEP   : real := TWO_PI * GRID_FREQ * Ts;
    
    variable v_grid_real  : real := 0.0;
    variable grid_amp     : real := 0.5; -- Amplituda znormalizowana (bezpieczna dla Q1.15)
    
    -- Zmienne do obliczeń współczynników
    variable w0           : real := TWO_PI * 50.0; 
    variable x, y, D      : real;
    variable inv_D, ky    : real;
    
    variable v_b0_alpha, v_b2_alpha                 : real;
    variable v_b0_beta, v_b1_beta, v_b2_beta        : real;
    variable v_a1, v_a2                             : real;

    constant SIM_SAMPLES : integer := 2500000; -- 5 sekund symulacji (50 000 probek = 1s)
  begin
    -- Inicjalizacja
    rst <= '1';
    ce  <= '0';
    wait for 50 us;

    wait until rising_edge(clk);
    rst <= '0';

    -- Główna pętla symulacyjna wykonująca się co próbkę (Ts = 20 us)
    while n < SIM_SAMPLES loop
      
      -- 1. Impuls CE (Clock Enable) - układ przelicza dane
      ce <= '1';
      wait until rising_edge(clk);
      ce <= '0';

      -- Zawsze odczekujemy kilka taktów na ustalenie się sygnałów (symetria pętli)
      wait for 10 * CLK_PERIOD; 
      
      -- 2 i 3. Aktualizacja współczynników co 2 ms (100 próbek)
      if (n mod 90) = 0 then
        -- Konwersja omega z formatu stałoprzecinkowego (Q21) na real
        w0 := real(to_integer(omega)) / SCALE_Q21;
        
        -- Zabezpieczenie przed "rozbieganiem" się pętli na samym początku symulacji
        if w0 < 100.0 or w0 > 600.0 then 
          w0 := TWO_PI * 50.0;
        end if;

        -- Przeliczenie współczynników SOGI "w locie" na podstawie nowego w0
        x     := 2.0 * SOGI_K_VAL * w0 * Ts;
        y     := (w0 * Ts) ** 2;
        D     := 4.0 + x + y;
        inv_D := 1.0 / D;
        ky    := SOGI_K_VAL * y;

        v_b0_alpha := x * inv_D;
        v_b2_alpha := - x * inv_D;
        v_b0_beta  := ky * inv_D;
        v_b1_beta  := 2.0 * ky * inv_D;
        v_b2_beta  := ky * inv_D;
        v_a1       := (8.0 - 2.0 * y) * inv_D;
        v_a2       := - (4.0 - x + y) * inv_D;

        -- Przypisanie do sygnałów (skalowanie do Q28)
        b0_alpha <= to_signed(integer(v_b0_alpha * SCALE_Q28), 32);
        b1_alpha <= (others => '0'); -- b1_alpha to zawsze 0 w tej dyskretyzacji
        b2_alpha <= to_signed(integer(v_b2_alpha * SCALE_Q28), 32);
        
        b0_beta  <= to_signed(integer(v_b0_beta * SCALE_Q28), 32);
        b1_beta  <= to_signed(integer(v_b1_beta * SCALE_Q28), 32);
        b2_beta  <= to_signed(integer(v_b2_beta * SCALE_Q28), 32);
        
        a1       <= to_signed(integer(v_a1 * SCALE_Q28), 32);
        a2       <= to_signed(integer(v_a2 * SCALE_Q28), 32);
      end if;

      -- 4. Generowanie napięcia sieci (na kolejny takt próbkowania)
      theta_var := theta_var + THETA_STEP;
      if theta_var >= TWO_PI then
        theta_var := theta_var - TWO_PI;
      end if;

      -- Sprawdzenie czy upłynęła 1 sekunda (50 000 próbek * 20 us = 1 s)
      if n < 150000 then
        v_grid_real := 0.02 + grid_amp * sin(theta_var) 
                     + grid_amp * 0.07 * sin(3.0 * theta_var) 
                     + grid_amp * 0.04 * sin(5.0 * theta_var);
      else
        THETA_STEP := TWO_PI * 51.0 * Ts;
        -- Sieć + 5% trzeciej harmonicznej + 3% piątej harmonicznej
        v_grid_real := 0.02 + grid_amp * sin(theta_var) 
                     + grid_amp * 0.03 * sin(3.0 * theta_var) 
                     + grid_amp * 0.01 * sin(5.0 * theta_var);
      end if;

      -- Konwersja na typ logiczny signed (format Q1.15)
      v_grid <= to_signed(integer(v_grid_real * SCALE_Q15), 16);

      -- 5. Odczekanie reszty czasu próbkowania (200 taktów zegara dla 10MHz - 11 wykorzystanych)
      for i in 1 to (CYCLES_PER_SAMP - 11) loop
        wait until rising_edge(clk);
      end loop;

      n := n + 1;
    end loop;

    -- Zakończenie symulacji
    report "Symulacja zakonczona sukcesem." severity note;
    finish;
    wait;
  end process;

end architecture Behavioral;