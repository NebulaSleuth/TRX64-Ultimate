-- SPDX-License-Identifier: GPL-3.0-or-later
-- VIC-X build (TRX_CUT eth): the Ethernet MAC (Gideon's ethernet_interface, ultimate_sys.vhd i_eth) left out to make room, for a
-- build that keeps the WiFi instead. The same entity.
--
-- What the application expects of this block, and how a build without it has to look (read from Gideon's driver, which the core
-- application links unchanged: software/io/network/rmii_interface.cc in TRX64U-MultiCore's host-app):
--   - The driver makes its interface, its buffers and its task only when the capability bit CAPAB_ETH_RMII is set. build.tcl
--     clears that bit with this stub (top.v ETH_RMII = 0), so the application has NO Ethernet interface: nothing polls the PHY,
--     nothing waits for a link, the network list holds the WiFi alone. That, and not this file, is what makes the cut sound: with
--     the bit left set the driver would find the PHY over MDIO (which stays), bring the link up with a cable in, and send its
--     DHCP requests into a transmitter that takes them and sends nothing.
--   - With the bit clear one access is left: the write "receiver off" (RMII_RX_ENABLE, offset 8) when the core is left
--     (coreapp hw.cc). It is acknowledged here like every other access.
--   - Should some software still talk to the registers, they answer as an idle MAC: every access is acknowledged in the next
--     clock (the bus never waits), every read is 0 (RMII_TX_BUSY 0: not busy; RMII_ALLOC_VALID 0: no received frame), no
--     interrupt is ever raised, no memory request is made, nothing is transmitted.
-- The PHY itself is untouched: it keeps its reset defaults and its link LED works, the RMII transceiver in top.v stays (its
-- receive side then drives nothing and is trimmed).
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
    -- one clock after the request, as Gideon's register blocks answer (io_bus_splitter adds none)
    process(sys_clock)
    begin
        if rising_edge(sys_clock) then
            io_resp      <= c_io_resp_init;                 -- data 0, no ack
            io_resp.ack  <= io_req.read or io_req.write;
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
