--------------------------------------------------------------------------------
--! Company    : PIT-RADWAR, RSS
--! Module Name: shadow_buffer - Behavioral
--! Description: Moduł buforujący dane z magistrali BRAM, po zapełnieniu całego
--!              bufora wystawiany jest sygnał latch który zatrzaskuje w całości 
--!              zapisany bufor do rejestru konfiguracyjnego, dzięki temu 
--!              uniknięto sytuacji gdzie tylko część nowych danych została 
--!              wprowadzona do rejestru.
--------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity shadow_buffer is
  port (
    rst     : in  std_logic;
    bram_clk   : in  std_logic;
    bram_addr  : in  std_logic_vector (5 downto 0);
    bram_we    : in  std_logic_vector (3 downto 0);
    bram_en    : in  std_logic;
    latch_en   : out std_logic
  );
end shadow_buffer;

architecture Behavioral of shadow_buffer is

  signal addr_prev  : std_logic_vector (5 downto 0);
  signal addr_count : unsigned (7 downto 0);

  signal i_latch_en : std_logic;

begin

  latch_en <= i_latch_en;

  process (bram_clk)
  begin
    if rising_edge(bram_clk) then
      if rst = '1' then
        addr_count <= (others => '0');
        i_latch_en <= '0';
      else
        i_latch_en <= '0';
        if bram_en = '1' then

          addr_prev <= bram_addr;
          
          if bram_we /= "0000" then
            if addr_count < 8 then

              if unsigned(bram_addr) = 0 then
                addr_count <= addr_count + 1;
              elsif unsigned(addr_prev) + 1 = unsigned(bram_addr) then
                addr_count <= addr_count + 1;
              else
                addr_count <= (others => '0');
              end if;

            else

              i_latch_en <= '1';
              addr_count <= (others => '0');

            end if;
          end if;
          
        end if;
      end if;
    end if;
  end process;

end Behavioral;