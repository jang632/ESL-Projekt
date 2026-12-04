library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

use work.pkg.all;

entity register_handler is
  port (
    clk                     : in std_logic;
    rst                     : in std_logic;
    coeff_register          : in t_coeff_register_bank;
    omega                   : in signed(31 downto 0);
    v_grid                  : in std_logic_vector(15 downto 0);
    b0_alpha                : out signed(31 downto 0); -- fixed point 28
    b1_alpha                : out signed(31 downto 0); -- fixed point 28
    b2_alpha                : out signed(31 downto 0); -- fixed point 28
    b0_beta                 : out signed(31 downto 0); -- fixed point 28
    b1_beta                 : out signed(31 downto 0); -- fixed point 28
    b2_beta                 : out signed(31 downto 0); -- fixed point 28
    a1                      : out signed(31 downto 0); -- fixed point 28
    a2                      : out signed(31 downto 0); -- fixed point 28
    processor_data_register : out t_processor_data_register_bank
  );

end register_handler;

architecture Behavioral of register_handler is

  constant OMEGA_INIT : signed(31 downto 0) := x"274518b4";

begin

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        b0_alpha                <= signed(INIT_COEFF(0));
        b1_alpha                <= signed(INIT_COEFF(1));
        b2_alpha                <= signed(INIT_COEFF(2));
        b0_beta                 <= signed(INIT_COEFF(3));
        b1_beta                 <= signed(INIT_COEFF(4));
        b2_beta                 <= signed(INIT_COEFF(5));
        a1                      <= signed(INIT_COEFF(6));
        a2                      <= signed(INIT_COEFF(7));
        processor_data_register(0) <= std_logic_vector(OMEGA_INIT);
      else

        b0_alpha <= signed(coeff_register(0));
        b1_alpha <= signed(coeff_register(1));
        b2_alpha <= signed(coeff_register(2));
        b0_beta  <= signed(coeff_register(3));
        b1_beta  <= signed(coeff_register(4));
        b2_beta  <= signed(coeff_register(5));
        a1       <= signed(coeff_register(6));
        a2       <= signed(coeff_register(7));

        processor_data_register(0) <= std_logic_vector(omega);
        processor_data_register(1) <= x"0000" & v_grid;

      end if;
    end if;
  end process;
end Behavioral;
