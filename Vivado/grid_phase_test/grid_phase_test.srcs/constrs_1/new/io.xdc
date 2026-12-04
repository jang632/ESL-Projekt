create_clock -period 20.000 -name bram_clk -waveform {0.000 10.000} [get_ports bram_clk]
create_clock -period 8.000 -name clk -waveform {0.000 4.000} [get_ports clk]

#set_property -dict { PACKAGE_PIN H16    IOSTANDARD LVCMOS33 } [get_ports { clk }]; #IO_L13P_T2_MRCC_35 Sch=SYSCLK

set_property -dict { PACKAGE_PIN D19    IOSTANDARD LVCMOS33 } [get_ports { rst }]; #IO_L4P_T0_35 Sch=BTN0

set_property -dict { PACKAGE_PIN W14   IOSTANDARD LVCMOS33 } [get_ports { miso }]; #IO_L8P_T1_34 Sch=JB1_P (Pin 1)
set_property -dict { PACKAGE_PIN Y14   IOSTANDARD LVCMOS33 } [get_ports { mosi }]; #IO_L8N_T1_34 Sch=JB1_N (Pin 2)
set_property -dict { PACKAGE_PIN T11   IOSTANDARD LVCMOS33 } [get_ports { sclk }]; #IO_L1P_T0_34 Sch=JB2_P (Pin 3)
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { ss_n }]; #IO_L1N_T0_34 Sch=JB2_N (Pin 4)


