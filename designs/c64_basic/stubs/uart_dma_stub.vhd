-- SPDX-License-Identifier: GPL-3.0-or-later
-- VIC-X build (TRX_CUT wifi): the WiFi module's UART (Gideon's uart_dma, ultimate_sys.vhd i_wifi) cut down to make room. The same
-- entity and the same registers towards the application. What stays is the receive side as far as the ESP32's BUTTON PACKETS:
-- on the C64 Ultimate the menu and freeze buttons reach the application as bytes 0x81-0x83 from the ESP32 (ultimate_sys.vhd,
-- wifi_event), so a build without this line has no menu button. The receiver (Gideon's rx), his SLIP decoder and rx_dma's event
-- rule are here: a packet whose first byte has bit 7 set is an event, the packet is dropped. Every other packet is dropped too.
-- What is gone: the transmitter and both DMA engines (and their FIFOs). A packet the application pushes is gone at once (the
-- transmitter is always ready for the next one, so the application gets its buffer back), nothing is ever stored, no memory is
-- touched. The application talks to a module that never answers: no WiFi.
-- (Two earlier stand-ins and what they cost: one that only acknowledged the bus never said "ready for a new transmit", and the
-- application's WiFi task ran out of buffers and kept the processor; one without the receiver had no menu button.)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.io_bus_pkg.all;
use work.mem_bus_pkg.all;

entity uart_dma is
generic (
    g_rx_tag    : std_logic_vector(7 downto 0) := X"14";
    g_tx_tag    : std_logic_vector(7 downto 0) := X"15";
    g_events    : boolean := false;
    g_divisor   : natural := 35 );
port (
    clock       : in  std_logic;
    reset       : in  std_logic;

    io_req      : in  t_io_req;
    io_resp     : out t_io_resp;
    irq         : out std_logic;

    event       : out std_logic_vector(7 downto 0);
    event_valid : out std_logic;

    mem_req     : out t_mem_req_32;
    mem_resp    : in  t_mem_resp_32;

    boot        : out std_logic;
    enable      : out std_logic;
    route       : out std_logic;
    txd         : out std_logic;
    rxd         : in  std_logic := '1';
    rts         : out std_logic;
    cts         : in  std_logic := '1' );
end entity;

architecture stub of uart_dma is
    signal divisor        : std_logic_vector(10 downto 0);
    signal boot_i, enable_i, route_i, loopback, cts_enable, slip_enable : std_logic;
    signal rx_irq_enable, tx_irq_enable, buf_irq_enable : std_logic;
    signal rx_addr_valid  : std_logic;            -- the application gave a receive buffer (it is never used)
    signal tx_interrupt, buf_interrupt : std_logic;
    signal soft_reset     : std_logic := '0';

    signal rxchar         : std_logic_vector(7 downto 0);
    signal rx_ack         : std_logic;
    signal hold_data      : std_logic_vector(7 downto 0) := X"00";   -- one received byte, until the decoder takes it
    signal hold_valid     : std_logic := '0';
    signal hold_ready     : std_logic;
    signal rx_data        : std_logic_vector(7 downto 0);
    signal rx_valid, rx_last, rx_ready : std_logic;
    signal dropping       : std_logic := '0';
begin
    my_rx: entity work.rx
    port map (
        divisor => divisor,
        clk     => clock,
        reset   => reset,
        tick    => '1',
        rxd     => rxd,
        timeout => open,
        rxchar  => rxchar,
        rx_ack  => rx_ack );

    slip_decoder_inst: entity work.slip_decoder
    port map (
        clock       => clock,
        reset       => reset,
        slip_enable => slip_enable,
        in_data     => hold_data,
        in_valid    => hold_valid,
        in_ready    => hold_ready,
        out_data    => rx_data,
        out_last    => rx_last,
        out_valid   => rx_valid,
        out_ready   => rx_ready );

    rx_ready <= dropping;                         -- rx_dma: a packet is taken only while it is being dropped

    process(clock)
    begin
        if rising_edge(clock) then
            io_resp     <= c_io_resp_init;
            soft_reset  <= '0';
            event_valid <= '0';

            -- the byte in hand
            if hold_valid = '1' and hold_ready = '1' then
                hold_valid <= '0';
            end if;
            if rx_ack = '1' then
                hold_data  <= rxchar;
                hold_valid <= '1';
            end if;

            -- rx_dma's idle and dropping states: the first byte of a packet says whether it is an event
            if dropping = '0' then
                if rx_valid = '1' then
                    if g_events and rx_data(7) = '1' then
                        event       <= rx_data;
                        event_valid <= '1';
                    end if;
                    dropping <= '1';
                end if;
            elsif rx_valid = '1' and rx_last = '1' then
                dropping <= '0';
            end if;

            if io_req.write = '1' then
                io_resp.ack <= '1';
                case io_req.address(3 downto 0) is
                when "0000" => divisor(7 downto 0) <= io_req.data;
                when "0001" => divisor(10 downto 8) <= io_req.data(2 downto 0);
                when "0010" =>                                      -- interrupt mask: b7 set / clear
                    if io_req.data(7) = '1' then
                        rx_irq_enable  <= rx_irq_enable or io_req.data(0);
                        tx_irq_enable  <= tx_irq_enable or io_req.data(1);
                        buf_irq_enable <= buf_irq_enable or io_req.data(2);
                    else
                        rx_irq_enable  <= rx_irq_enable and not io_req.data(0);
                        tx_irq_enable  <= tx_irq_enable and not io_req.data(1);
                        buf_irq_enable <= buf_irq_enable and not io_req.data(2);
                    end if;
                when "0011" =>                                      -- flow control and the module's lines
                    cts_enable  <= io_req.data(0);
                    loopback    <= io_req.data(1);
                    slip_enable <= io_req.data(2);
                    boot_i      <= io_req.data(4);
                    enable_i    <= io_req.data(5);
                    route_i     <= io_req.data(6);
                    soft_reset  <= io_req.data(7);
                    if io_req.data(7) = '1' then                    -- soft reset
                        rx_irq_enable <= '0'; tx_irq_enable <= '0'; buf_irq_enable <= '0';
                        rx_addr_valid <= '0';
                    end if;
                when "1111" => rx_addr_valid <= '1';                -- the receive buffer's address, last byte
                when others => null;                                -- transmit address, length, push: the packet is gone
                end case;
            elsif io_req.read = '1' then
                io_resp.ack <= '1';
                case io_req.address(3 downto 0) is
                when "0000" => io_resp.data <= divisor(7 downto 0);
                when "0001" => io_resp.data(1 downto 0) <= divisor(9 downto 8);
                when "0010" =>                                      -- status
                    io_resp.data(1) <= tx_interrupt;
                    io_resp.data(2) <= buf_interrupt;
                    io_resp.data(4) <= '1';                         -- clear to send
                    io_resp.data(6) <= '1';                         -- ready for a new transmit, always
                    io_resp.data(7) <= not rx_addr_valid;           -- needs a receive buffer
                when "0011" =>
                    io_resp.data(0) <= cts_enable;
                    io_resp.data(1) <= loopback;
                    io_resp.data(2) <= slip_enable;
                    io_resp.data(4) <= boot_i;
                    io_resp.data(5) <= enable_i;
                    io_resp.data(6) <= route_i;
                when others => null;                                -- received length: 0
                end case;
            end if;
            if reset = '1' or soft_reset = '1' then
                hold_valid <= '0'; dropping <= '0';
            end if;
            if reset = '1' then
                boot_i <= '1'; enable_i <= '0'; route_i <= '0'; loopback <= '0'; cts_enable <= '0'; slip_enable <= '0';
                rx_irq_enable <= '0'; tx_irq_enable <= '0'; buf_irq_enable <= '0'; rx_addr_valid <= '0';
                divisor <= std_logic_vector(to_unsigned(g_divisor - 1, divisor'length));
                event <= (others => '0');
            end if;
        end if;
    end process;

    tx_interrupt  <= tx_irq_enable;                                 -- the transmitter is always ready
    buf_interrupt <= buf_irq_enable and not rx_addr_valid;
    irq           <= tx_interrupt or buf_interrupt;                 -- never a received packet
    mem_req       <= c_mem_req_32_init;
    boot          <= boot_i;
    enable        <= enable_i;
    route         <= route_i;
    txd           <= '1';                                           -- idle line
    rts           <= '0';                                           -- active low: the ESP32 may always send
end architecture;
