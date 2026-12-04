library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

use work.pkg.all;

entity top is
  port (
    rst : in std_logic;
    clk : in std_logic;

    miso : in std_logic;
    sclk : buffer std_logic;
    ss_n : buffer std_logic_vector(0 downto 0);
    mosi : out std_logic;

    bram_clk  : in std_logic;
    bram_din  : in std_logic_vector (31 downto 0);
    bram_dout : out std_logic_vector (31 downto 0);
    bram_addr : in std_logic_vector (13 downto 0);
    bram_we   : in std_logic_vector (3 downto 0);
    bram_en   : in std_logic;
    bram_rst  : in std_logic;

    tdata     : out std_logic_vector(127 downto 0);
    tkeep     : out std_logic_vector(15 downto 0);
    tlast     : out std_logic;
    tready    : in std_logic;
    tvalid    : out std_logic;
    s_axis_clk : out std_logic
  );
end top;

architecture Behavioral of top is

  constant W0 : std_logic_vector(31 downto 0) := x"274518b4"; -- fixed point 21

  signal b0_alpha : signed(31 downto 0); -- fixed point 28
  signal b1_alpha : signed(31 downto 0); -- fixed point 28
  signal b2_alpha : signed(31 downto 0); -- fixed point 28
  signal b0_beta  : signed(31 downto 0); -- fixed point 28
  signal b1_beta  : signed(31 downto 0); -- fixed point 28
  signal b2_beta  : signed(31 downto 0); -- fixed point 28
  signal a1       : signed(31 downto 0); -- fixed point 28
  signal a2       : signed(31 downto 0); -- fixed point 28

  signal processor_data_register      : t_processor_data_register_bank;
  signal processor_data_register_sync : t_processor_data_register_bank;
  signal coeff_register               : t_coeff_register_bank;

  signal v_grid        : std_logic_vector(15 downto 0);
  signal v_grid_scaled : signed(15 downto 0);
  signal v_grid_sync   : signed(15 downto 0);

  signal enable          : std_logic;
  signal ff1_adc_trigger : std_logic;
  signal ff2_adc_trigger : std_logic;
  signal adc_trigger     : std_logic;
  signal omega           : signed(31 downto 0);
  signal phase           : signed(31 downto 0);

  signal config_done : std_logic;
  signal load_fifo   : std_logic;

  signal clk_10M  : std_logic;
  signal clk_100M : std_logic;

  signal locked : std_logic;

  signal rst_100M_meta, rst_100M_sync : std_logic := '1';
  signal rst_10M_meta, rst_10M_sync   : std_logic := '1';
  signal safe_rst                     : std_logic := '1';

  attribute ASYNC_REG                                     : string;
  attribute ASYNC_REG of rst_100M_meta, rst_100M_sync     : signal is "TRUE";
  attribute ASYNC_REG of rst_10M_meta, rst_10M_sync       : signal is "TRUE";
  attribute ASYNC_REG of ff1_adc_trigger, ff2_adc_trigger : signal is "TRUE";
  
  attribute X_INTERFACE_INFO : string;
  attribute X_INTERFACE_PARAMETER : string;
  attribute X_INTERFACE_PARAMETER of s_axis_clk : signal is "ASSOCIATED_BUSIF interface_axis";

  component clk_wiz_0
    port (
      clk_out1 : out std_logic;
      clk_out2 : out std_logic;
      reset    : in std_logic;
      locked   : out std_logic;
      clk_in1  : in std_logic
    );
  end component;

begin

  clk_pll : clk_wiz_0
  port map
  (
    clk_out1 => clk_100M,
    clk_out2 => clk_10M,
    reset    => rst,
    locked   => locked,
    clk_in1  => clk
  );

  safe_rst  <= not locked or rst;
  s_axis_clk <= clk_10M;

  process (clk_100M)
  begin
    if rising_edge(clk_100M) then
      rst_100M_meta <= safe_rst;
      rst_100M_sync <= rst_100M_meta;
    end if;
  end process;

  process (clk_100M)
  begin
    if rising_edge(clk_100M) then
      if rst_100M_sync = '1' then
        ff1_adc_trigger <= '0';
        ff2_adc_trigger <= '0';
        adc_trigger     <= '0';
      else
        ff1_adc_trigger <= enable;
        ff2_adc_trigger <= ff1_adc_trigger;
        adc_trigger     <= ff2_adc_trigger;
      end if;
    end if;
  end process;

  process (clk_10M)
  begin
    if rising_edge(clk_10M) then
      if rst_10M_sync = '1' then
        v_grid_sync <= (others => '0');
        load_fifo   <= '0';
      else
        v_grid_sync <= v_grid_scaled;
        load_fifo   <= enable;
      end if;
    end if;
  end process;

  process (clk_10M)
  begin
    if rising_edge(clk_10M) then
      rst_10M_meta <= safe_rst;
      rst_10M_sync <= rst_10M_meta;
    end if;
  end process;

  process (bram_clk)
  begin
    if rising_edge(bram_clk) then
      if rst = '1' then
        processor_data_register_sync(0) <= W0;
      else
        processor_data_register_sync <= processor_data_register;
      end if;
    end if;
  end process;
  
  u_raw_binary_to_fixed_point : entity work.raw_binary_to_fixed_point
    generic map(
      FIXED_POINT       => 10,
      SYMMETRICAL_RANGE => '1',
      ADC_RANGE         => 5.12,
      MULTIPLIER        => 66.66,
      OFFSET            => 32000,
      SHIFT             => 2,
      INVERT            => '0'
    )
    port map
    (
      clk        => clk_100M,
      rst        => rst_100M_sync,
      raw_binary => v_grid,
      data_out   => v_grid_scaled
    );

  u_fifo_loader : entity work.fifo_loader
    port map
    (
      rst => rst_10M_sync,
      clk => clk_10M,

      new_sample => load_fifo,
      omega      => omega,
      phase      => phase,
      v_grid     => std_logic_vector(v_grid_sync),

      data  => tdata,
      keep  => tkeep,
      last  => tlast,
      ready => tready,
      valid => tvalid
    );

  u_bram_controller : entity work.bram_controller
    port map
    (
      rst_global              => rst,
      rst_10M                 => rst_10M_sync,
      clk                     => clk_10M,
      processor_data_register => processor_data_register_sync,
      bram_clk                => bram_clk,
      bram_din                => bram_din,
      bram_dout               => bram_dout,
      bram_addr               => bram_addr,
      bram_we                 => bram_we,
      bram_en                 => bram_en,
      bram_rst                => bram_rst,
      coeff_register          => coeff_register
    );

  u_register_handler : entity work.register_handler
    port map
    (
      clk                     => clk_10M,
      rst                     => rst_10M_sync,
      coeff_register          => coeff_register,
      omega                   => omega,
      v_grid                  => std_logic_vector(v_grid_sync),
      b0_alpha                => b0_alpha,
      b1_alpha                => b1_alpha,
      b2_alpha                => b2_alpha,
      b0_beta                 => b0_beta,
      b1_beta                 => b1_beta,
      b2_beta                 => b2_beta,
      a1                      => a1,
      a2                      => a2,
      processor_data_register => processor_data_register
    );

  u_sogi_pll : entity work.sogi_pll
    port map
    (
      clk      => clk_10M,
      rst      => rst_10M_sync,
      ce       => enable,
      v_grid   => v_grid_sync,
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

  u_enable_generator : entity work.enable_generator
    generic map(
      COUNT => 200
    )
    port map
    (
      clk        => clk_10M,
      rst        => rst_10M_sync,
      enable_out => enable
    );

  u_ads8688_controller : entity work.ads8688_controller
    generic map(
      clk_freq   => 100,
      data_rate  => "0100",
      data_range => "00"
    )
    port map
    (
      clk         => clk_100M,
      reset_n     => not rst_100M_sync,
      adc_trigger => adc_trigger,
      miso        => miso,
      sclk        => sclk,
      ss_n        => ss_n,
      mosi        => mosi,
      v_grid      => v_grid,
      i_meas      => open,
      i_pwm       => open,
      v_dc        => open,
      i_cap       => open
    );

end Behavioral;
