library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;

entity tb_top is
end entity tb_top;

architecture Behavioral of tb_top is

  -- =========================================================================
  -- ======================= PARAMETRY SYMULACJI =============================
  -- =========================================================================
  constant CLK_PERIOD      : time := 10 ns;                   -- Zegar główny 125 MHz
  constant CLK_BRAM_PERIOD : time := 20 ns;                  -- Zegar BRAM 50 MHz
  
  constant Fs              : real := 50000.0;                -- Częstotliwość próbkowania 50 kHz
  constant Ts              : real := 1.0 / Fs;               -- Okres próbkowania (20 us)
  
  -- Zmieni się automatycznie na 2500 cykli (20 us / 8 ns)
  constant CYCLES_PER_SAMP : integer := integer( (Ts * 1.0 sec) / CLK_PERIOD ); 
  
  constant GRID_FREQ  : real := 51.0;                        -- Nominalna częstotliwość sieci
  constant SCALE_Q15  : real := 2.0 ** 8;                   -- Skalowanie dla v_grid (Q1.15)

  -- =========================================================================
  -- ======================= SYGNAŁY =========================================
  -- =========================================================================
  signal clk        : std_logic := '0';
  signal rst        : std_logic := '1';

  -- Zmienna utrzymująca wyliczony sygnał z modelu matematycznego sieci
  signal v_grid     : signed(15 downto 0) := (others => '0');
  
  -- Sygnały magistrali BRAM
  signal bram_clk      : std_logic := '0';
  signal bram_wrdata   : std_logic_vector(31 downto 0) := (others => '0');
  signal bram_rddata   : std_logic_vector(31 downto 0) := (others => '0');
  signal bram_addr     : std_logic_vector(13 downto 0) := (others => '0');
  signal bram_we       : std_logic_vector(3 downto 0)  := (others => '0');
  signal bram_en       : std_logic := '0';
  signal bram_rst      : std_logic := '0';
  
  signal write_request : std_logic := '0';

  -- Sygnały ADC (SPI)
  signal miso : std_logic := '0';
  signal sclk : std_logic;
  signal ss_n : std_logic_vector(0 downto 0);
  signal mosi : std_logic;

begin

  -- =========================================================================
  -- ======================= INSTANCJA MODUŁU TOP ============================
  -- =========================================================================
  uut : entity work.top
    port map (
      rst        => rst,
      clk        => clk,
      
      bram_clk   => bram_clk,
      bram_din   => bram_wrdata,    
      bram_dout  => bram_rddata,
      bram_addr  => bram_addr,
      bram_we    => bram_we,
      bram_en    => bram_en,
      bram_rst   => bram_rst,

      -- Połączenia SPI
      miso       => miso,
      sclk       => sclk,
      ss_n       => ss_n,
      mosi       => mosi
    );

  -- =========================================================================
  -- ======================= INSTANCJA BRAM MASTER ===========================
  -- =========================================================================
  u_bram_master : entity work.bram_master
    port map (
      clk           => bram_clk,
      rst           => rst,
      write_request => write_request,
      
      bram_clk      => open,
      bram_wrdata   => bram_wrdata,
      bram_rddata   => bram_rddata,
      bram_addr     => bram_addr,
      bram_we       => bram_we,
      bram_en       => bram_en,
      bram_rst      => bram_rst
    );

  -- =========================================================================
  -- ======================= GENERACJA ZEGARÓW ===============================
  -- =========================================================================
  
  -- Zegar główny 125 MHz
  clk_process : process
  begin
    clk <= '0';
    wait for CLK_PERIOD / 2;
    clk <= '1';
    wait for CLK_PERIOD / 2;
  end process;

  -- Zegar BRAM 50 MHz z przesunięciem fazowym
  bram_clk_process : process
  begin
    -- Sztuczne przesunięcie fazowe, aby zbocza nie pokrywały się z clk (asynchroniczność)
          bram_clk <= '1';
      wait for CLK_BRAM_PERIOD / 2;
      bram_clk <= '0';
      wait for CLK_BRAM_PERIOD / 2;
  end process;

  -- =========================================================================
  -- ======================= SYMULACJA SLAVE SPI (MOCK ADC) ==================
  -- =========================================================================
  adc_mock_proc: process
    variable mosi_is_zero : boolean;
    variable current_v_grid : std_logic_vector(15 downto 0);
  begin
    miso <= '0';
    
    loop
      wait until ss_n(0) = '0';
      mosi_is_zero := true;
      
      -- 1. Faza odbioru komendy od Mastera (16 bitów)
      for i in 1 to 16 loop
        wait until falling_edge(sclk) or ss_n(0) = '1';
        exit when ss_n(0) = '1';
        
        if mosi = '1' then
          mosi_is_zero := false;
        end if;
      end loop;
      
      -- 2. Faza transmisji danych do Mastera (16 bitów)
      if ss_n(0) = '0' and mosi_is_zero then
        
        -- Zatrzymujemy w zmiennej bieżącą wartość v_grid wygenerowaną przez stim_proc
        current_v_grid := std_logic_vector(v_grid);
        
        -- Wysyłamy dane (MSB First, czyli od indeksu 15 w dół)
        for i in 15 downto 0 loop
          wait until rising_edge(sclk) or ss_n(0) = '1';
          exit when ss_n(0) = '1';
          
          miso <= current_v_grid(i);
        end loop;
        
      end if;
      
      if ss_n(0) = '0' then
        wait until ss_n(0) = '1';
      end if;
      
      miso <= '0';
    end loop;
  end process;

  -- =========================================================================
  -- ======================= PROCES GŁÓWNY STYMULACJI ========================
  -- =========================================================================
  stim_proc : process
    variable n           : integer := 0;
    variable m           : integer := 0; -- Licznik do wyzwalania write_request
    
    variable theta_var   : real := 0.0;
    variable TWO_PI      : real := 2.0 * math_pi;
    variable THETA_STEP  : real := TWO_PI * GRID_FREQ * Ts;
    
    variable v_grid_real : real := 0.0;
    variable grid_amp    : real := 0.9; -- Amplituda znormalizowana
    
    constant SIM_SAMPLES : integer := 250000; -- 5 sekund symulacji (dla próbek 20 us)
  begin
    -- Inicjalizacja
    rst <= '1';
    write_request <= '0';
    wait for 50 us;

    wait until rising_edge(clk);
    rst <= '0';

    -- Główna pętla symulacyjna
    while n < SIM_SAMPLES loop
      
      -- 1. Generowanie napięcia sieci (na kolejny takt próbkowania)
      theta_var := theta_var + THETA_STEP;
      if theta_var >= TWO_PI then
        theta_var := theta_var - TWO_PI;
      end if;

      -- Sieć + harmoniczne
      v_grid_real := grid_amp;-- * sin(theta_var) 
--                   + grid_amp * 0.04 * sin(3.0 * theta_var) 
--                   + grid_amp * 0.02 * sin(5.0 * theta_var);

      -- Konwersja na typ logiczny signed (format Q1.15)
      v_grid <= to_signed(integer(25.0 * v_grid_real * SCALE_Q15), 16);

      -- 2. Odczekanie okresu próbkowania (2500 taktów zegara 125MHz)
      for i in 1 to CYCLES_PER_SAMP loop
        wait until rising_edge(clk);
      end loop;

      -- 3. Logika wyzwalania zapisu po magistrali BRAM
      n := n + 1;
      m := m + 1;

      -- Co 80 próbek (1.6 ms) wystaw żądanie do BRAM Mastera
      if m = 80 then
        m := 0;
        write_request <= '1';
      else
        write_request <= '0';
      end if;

    end loop;

    -- Zakończenie symulacji
    report "Symulacja zakonczona sukcesem." severity note;
    finish;
    wait;
  end process;

end architecture Behavioral;