// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: Simulation wrapper of the embedded SoC, shared by every backend.
//              simplyv is built with VERIFICATION: the testbench drives the clocks,
//              the PLL lock, the core reset (in place of the VIO) and the AXI port
//              of sys_master (in place of JTAG2AXI). glbl, which the Xilinx netlists
//              refer to, is instantiated here for every simulator: the design has
//              one top.

`include "simplyv_axi.svh"

import simplyv_pkg::*;

module simplyv_sim_wrapper (
    input  logic                         sys_clock_i,
    input  logic                         sys_reset_i,
    input  logic                         uart_rx_i,
    output logic                         uart_tx_o,
    input  logic [GPIO_IN_WIDTH  -1 : 0] gpio_in_i,
    output logic [GPIO_OUT_WIDTH -1 : 0] gpio_out_o,
    input  logic                         clk_10MHz_i,
    input  logic                         clk_20MHz_i,
    input  logic                         clk_50MHz_i,
    input  logic                         clk_100MHz_i,
    input  logic                         locked_i,
    input  logic                         vio_resetn_i,
    `DEFINE_AXI_SLAVE_PORTS(jtag, 32, MBUS_ADDR_WIDTH, MBUS_ID_WIDTH)
);

    simplyv simplyv_u (
        .sys_clock_i       ( sys_clock_i       ),
        .sys_reset_i       ( sys_reset_i       ),
        .uart_rx_i         ( uart_rx_i         ),
        .uart_tx_o         ( uart_tx_o         ),
        .gpio_in_i         ( gpio_in_i         ),
        .gpio_out_o        ( gpio_out_o        ),
        .clk_10MHz_i       ( clk_10MHz_i       ),
        .clk_20MHz_i       ( clk_20MHz_i       ),
        .clk_50MHz_i       ( clk_50MHz_i       ),
        .clk_100MHz_i      ( clk_100MHz_i      ),
        .locked_i          ( locked_i          ),
        .vio_resetn_i      ( vio_resetn_i      ),
        .jtag_axi_awid     ( jtag_axi_awid     ),
        .jtag_axi_awaddr   ( jtag_axi_awaddr   ),
        .jtag_axi_awlen    ( jtag_axi_awlen    ),
        .jtag_axi_awsize   ( jtag_axi_awsize   ),
        .jtag_axi_awburst  ( jtag_axi_awburst  ),
        .jtag_axi_awlock   ( jtag_axi_awlock   ),
        .jtag_axi_awcache  ( jtag_axi_awcache  ),
        .jtag_axi_awprot   ( jtag_axi_awprot   ),
        .jtag_axi_awqos    ( jtag_axi_awqos    ),
        .jtag_axi_awvalid  ( jtag_axi_awvalid  ),
        .jtag_axi_awready  ( jtag_axi_awready  ),
        .jtag_axi_awregion ( jtag_axi_awregion ),
        .jtag_axi_wdata    ( jtag_axi_wdata    ),
        .jtag_axi_wstrb    ( jtag_axi_wstrb    ),
        .jtag_axi_wlast    ( jtag_axi_wlast    ),
        .jtag_axi_wvalid   ( jtag_axi_wvalid   ),
        .jtag_axi_wready   ( jtag_axi_wready   ),
        .jtag_axi_bid      ( jtag_axi_bid      ),
        .jtag_axi_bresp    ( jtag_axi_bresp    ),
        .jtag_axi_bvalid   ( jtag_axi_bvalid   ),
        .jtag_axi_bready   ( jtag_axi_bready   ),
        .jtag_axi_araddr   ( jtag_axi_araddr   ),
        .jtag_axi_arlen    ( jtag_axi_arlen    ),
        .jtag_axi_arsize   ( jtag_axi_arsize   ),
        .jtag_axi_arburst  ( jtag_axi_arburst  ),
        .jtag_axi_arlock   ( jtag_axi_arlock   ),
        .jtag_axi_arcache  ( jtag_axi_arcache  ),
        .jtag_axi_arprot   ( jtag_axi_arprot   ),
        .jtag_axi_arqos    ( jtag_axi_arqos    ),
        .jtag_axi_arvalid  ( jtag_axi_arvalid  ),
        .jtag_axi_arready  ( jtag_axi_arready  ),
        .jtag_axi_arid     ( jtag_axi_arid     ),
        .jtag_axi_arregion ( jtag_axi_arregion ),
        .jtag_axi_rid      ( jtag_axi_rid      ),
        .jtag_axi_rdata    ( jtag_axi_rdata    ),
        .jtag_axi_rresp    ( jtag_axi_rresp    ),
        .jtag_axi_rlast    ( jtag_axi_rlast    ),
        .jtag_axi_rvalid   ( jtag_axi_rvalid   ),
        .jtag_axi_rready   ( jtag_axi_rready   )
    );

    glbl glbl ();

endmodule : simplyv_sim_wrapper
