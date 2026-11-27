-- SPDX-License-Identifier: GPL-3.0-or-later
-- VIC-X build (TRX_CUT eth): the Ethernet MAC (Gideon's ethernet_interface, ultimate_sys.vhd i_eth) left out to make room, for a
-- build that keeps the WiFi instead. The same entity; its registers answer every access (reading 0) so the application's bus
-- never waits, no interrupt, no memory request, nothing transmitted. The application finds no link.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.io_bus_pkg.all;
use work.mem_bus_pkg.all;

entity ethernet_interface is
generic (
    g_mem_tag       : std_logic_vector(7 downto 0) := X"12" );
port (
    sys_clock       : in  std_logic;
    sys_reset       : in  std_logic;

    io_req          : in  t_io_req;
    io_resp         : out t_io_resp;
    io_irq_tx       : out std_logic;
    io_irq_rx       : out std_logic;

    mem_req         : out t_mem_req_32;
    mem_resp        : in  t_mem_resp_32;

    eth_clock       : in std_logic;
    eth_reset       : in std_logic;

    eth_tx_data     : out std_logic_vector(7 downto 0);
    eth_tx_sof      : out std_logic := '0';
    eth_tx_eof      : out std_logic;
    eth_tx_valid    : out std_logic;
    eth_tx_ready    : in  std_logic;

    eth_rx_data     : in  std_logic_vector(7 downto 0);
    eth_rx_sof      : in  std_logic;
    eth_rx_eof      : in  std_logic;
    eth_rx_valid    : in  std_logic );
end entity;

architecture stub of ethernet_interface is
begin
    process(sys_clock)
    begin
        if rising_edge(sys_clock) then
            io_resp <= c_io_resp_init;
            io_resp.ack <= io_req.read or io_req.write;
        end if;
    end process;
    io_irq_tx    <= '0';
    io_irq_rx    <= '0';
    mem_req      <= c_mem_req_32_init;
    eth_tx_data  <= (others => '0');
    eth_tx_sof   <= '0';
    eth_tx_eof   <= '0';
    eth_tx_valid <= '0';
end architecture;
