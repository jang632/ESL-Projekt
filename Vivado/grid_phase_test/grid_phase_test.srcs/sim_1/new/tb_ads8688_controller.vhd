library ieee;
use ieee.std_logic_1164.all;

entity tb_ads8688_controller is
end tb_ads8688_controller;

architecture behavior of tb_ads8688_controller is

  signal clk         : std_logic := '0';
  signal reset_n     : std_logic := '0';
  signal adc_trigger : std_logic := '0';
  signal miso        : std_logic := '0';

  signal sclk        : std_logic;
  signal ss_n        : std_logic_vector(0 downto 0);
  signal mosi        : std_logic;
  signal config_done : std_logic;
  signal v_grid      : std_logic_vector(15 downto 0);
  signal i_meas      : std_logic_vector(15 downto 0);
  signal i_pwm       : std_logic_vector(15 downto 0);
  signal v_dc        : std_logic_vector(15 downto 0);
  signal i_cap       : std_logic_vector(15 downto 0);

  constant clk_period : time := 10 ns;

begin

  uut: entity work.ads8688_controller
    generic map (
      clk_freq   => 100,
      data_rate  => "0100",
      data_range => "00"
    )
    port map (
      clk         => clk,
      reset_n     => reset_n,
      adc_trigger => adc_trigger,
      miso        => miso,
      sclk        => sclk,
      ss_n        => ss_n,
      mosi        => mosi,
      config_done => config_done,
      v_grid      => v_grid,
      i_meas      => i_meas,
      i_pwm       => i_pwm,
      v_dc        => v_dc,
      i_cap       => i_cap
    );

  clk_process: process
  begin
    clk <= '0';
    wait for clk_period/2;
    clk <= '1';
    wait for clk_period/2;
  end process;

  trigger_proc: process
  begin
    adc_trigger <= '0';
    wait until config_done = '1';
    
    loop
      wait for 19990 ns;
      wait until rising_edge(clk);
      adc_trigger <= '1';
      wait until rising_edge(clk);
      adc_trigger <= '0';
    end loop;
  end process;

  adc_mock_proc: process
    type data_array_t is array (0 to 1) of std_logic_vector(15 downto 0);
    constant MOCK_DATA : data_array_t := (x"ABCD", x"1234");
    
    variable data_index : integer range 0 to 1 := 0;
    variable mosi_is_zero : boolean;
  begin
    miso <= '0';
    
    loop
      wait until ss_n(0) = '0';
      mosi_is_zero := true;
      
      for i in 1 to 16 loop
        wait until falling_edge(sclk) or ss_n(0) = '1';
        exit when ss_n(0) = '1';
        
        if mosi = '1' then
          mosi_is_zero := false;
        end if;
      end loop;
      
      if ss_n(0) = '0' and mosi_is_zero then
        for i in 15 downto 0 loop
          wait until rising_edge(sclk) or ss_n(0) = '1';
          exit when ss_n(0) = '1';
          
          miso <= MOCK_DATA(data_index)(i);
        end loop;
        
        if data_index = 0 then
          data_index := 1;
        else
          data_index := 0;
        end if;
      end if;
      
      if ss_n(0) = '0' then
        wait until ss_n(0) = '1';
      end if;
      
      miso <= '0';
    end loop;
  end process;

  stim_proc: process
  begin
    reset_n <= '0';
    wait for 100 ns;
    wait until rising_edge(clk);
    
    reset_n <= '1';
    
    wait for 2 ms;
    wait until rising_edge(clk);
    
    assert false report "Koniec symulacji" severity note;
    wait;
  end process;

end behavior;