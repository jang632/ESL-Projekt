library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sogi_pll is
port( 
    clk      : in std_logic;
    rst      : in std_logic;
    ce       : in std_logic;
    v_grid   : in signed(15 downto 0);
    b0_alpha : in signed(31 downto 0); -- +0.0035416832
    b1_alpha : in signed(31 downto 0); -- +0.0000000000
    b2_alpha : in signed(31 downto 0); -- -0.0035416832
    b0_beta  : in signed(31 downto 0); -- +0.0000111265
    b1_beta  : in signed(31 downto 0); -- +0.0000222531
    b2_beta  : in signed(31 downto 0); -- +0.0000111265
    a1       : in signed(31 downto 0); -- +1.9928772955
    a2       : in signed(31 downto 0); -- -0.9929166337
    omega : out signed(31 downto 0); -- fixed point 20
    phase : out signed(31 downto 0)  -- fixed point 28
);
end sogi_pll;

architecture Behavioral of sogi_pll is

signal v  : signed(31 downto 0); -- fixed point 28
signal qv : signed(31 downto 0); -- fixed point 28

begin

inst_adaptive_sogi : entity work.adaptive_sogi
  generic map (
    WIDTH => 16
  )
  port map (
    clk      => clk,
    rst      => rst,
    ce       => ce,
    b0_alpha => b0_alpha, -- +0.0035416832
    b1_alpha => b1_alpha, -- +0.0000000000
    b2_alpha => b2_alpha, -- -0.0035416832
    b0_beta  => b0_beta,  -- +0.0000111265
    b1_beta  => b1_beta,  -- +0.0000222531
    b2_beta  => b2_beta,  -- +0.0000111265
    a1       => a1,       -- +1.9928772955
    a2       => a2,       -- -0.9929166337
    v_n      => v_grid,      -- fixed point 15
    v        => v,        -- fixed point 28
    qv       => qv        -- fixed point 28
  );

inst_pll : entity work.pll
  port map (
    clk   => clk,
    rst   => rst,
    ce    => ce,
    v     => v,           -- fixed point 28
    qv    => qv,          -- fixed point 28
    error => open,   -- fixed point 24
    omega => open,   -- fixed point 20
    phase => phase        -- fixed point 28
  );

inst_fll : entity work.fll
  port map (
    clk   => clk,
    rst   => rst,
    ce    => ce,
    v     => v,           -- fixed point 28
    qv    => qv,          -- fixed point 28
    v_n   => v_grid,     -- fixed point 6
    omega => omega    -- fixed point 21
  );

end Behavioral;
