library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

use work.pkg.all;

entity fifo_loader is
  port (
    rst : in std_logic;
    clk : in std_logic;

    new_sample : in std_logic;
    omega      : in signed(31 downto 0);
    phase      : in signed(31 downto 0);
    v_grid     : in std_logic_vector(15 downto 0);

    data  : out std_logic_vector(127 downto 0);
    keep  : out std_logic_vector(15 downto 0);
    last  : out std_logic;
    ready : in std_logic;
    valid : out std_logic
  );
end fifo_loader;

architecture Behavioral of fifo_loader is

  type t_state is (IDLE, WAITING_FOR_SAMPLES, LOADING_DATA);

  type t_data_packet is record
    omega  : std_logic_vector(31 downto 0);
    phase  : std_logic_vector(31 downto 0);
    v_grid : std_logic_vector(31 downto 0);
  end record;
  
  signal data_packet : t_data_packet;
  signal state       : t_state;

  signal counter : unsigned(7 downto 0) := (others => '0');
  
  
--COMPONENT ila_0
--PORT (
--	clk : IN STD_LOGIC;
--	probe0 : IN STD_LOGIC_VECTOR(0 DOWNTO 0); 
--	probe1 : IN STD_LOGIC_VECTOR(15 DOWNTO 0); 
--	probe2 : IN STD_LOGIC_VECTOR(15 DOWNTO 0); 
--	probe3 : IN STD_LOGIC_VECTOR(15 DOWNTO 0); 
--	probe4 : IN STD_LOGIC_VECTOR(31 DOWNTO 0); 
--	probe5 : IN STD_LOGIC_VECTOR(15 DOWNTO 0); 
--	probe6 : IN STD_LOGIC_VECTOR(0 DOWNTO 0); 
--	probe7 : IN STD_LOGIC_VECTOR(0 DOWNTO 0);
--	probe8 : IN STD_LOGIC_VECTOR(0 DOWNTO 0)
--);
--END COMPONENT;

begin

--  your_instance_name : ila_0
--  PORT MAP (
--	clk => clk,
--	probe0(0) => new_sample, 
--	probe1 => std_logic_vector(resize(omega,16)), 
--	probe2 => std_logic_vector(resize(phase,16)), 
--	probe3 => v_grid, 
--	probe4 => data(31 downto 0), 
--	probe5 => keep, 
--	probe6(0) => last, 
--	probe7(0) => ready,
--	probe8(0) => valid
--    );

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        counter <= (others => '0');
        data    <= (others => '0');
        keep    <= (others => '0');
        last    <= '0';
        valid   <= '0';
        state   <= IDLE;
      else
        case state is
          when IDLE =>
            valid   <= '0';
            last    <= '0';
            keep    <= x"FFFF";
            counter <= (others => '0');
            state   <= WAITING_FOR_SAMPLES;

          when WAITING_FOR_SAMPLES =>
            valid <= '0';
            last  <= '0';
            if new_sample = '1' then
              data_packet.omega  <= std_logic_vector(omega);
              data_packet.phase  <= std_logic_vector(phase);
              data_packet.v_grid <= std_logic_vector(resize(signed(v_grid),32));
              state              <= LOADING_DATA;
            end if;

          when LOADING_DATA =>
            if valid = '0' then 
                if counter < 89 then
                  valid <= '1';
                  data  <= x"00000000" & data_packet.omega & data_packet.phase & data_packet.v_grid;
                else
                  valid   <= '1';
                  last    <= '1';
                  data    <= x"00000000" & data_packet.omega & data_packet.phase & data_packet.v_grid;
                end if;
            elsif valid = '1' then
                if ready = '1' then
                  valid <= '0';
                  last  <= '0';
                  if counter = 89 then
                    counter <= (others => '0');
                  else
                    counter <= counter + 1;
                  end if;
                  state <= WAITING_FOR_SAMPLES;
                end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end Behavioral;
