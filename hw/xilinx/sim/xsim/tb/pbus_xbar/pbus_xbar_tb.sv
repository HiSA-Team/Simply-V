// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: PBUS crossbar bench (xsim, Xilinx AXI VIP). The DUT is simplyv_axilite_xbar,
//              for XBAR_IMPL. One AXI-Lite master VIP per slave port, one AXI-Lite slave
//              memory VIP per master port.
//              Use cases, in this order:
//              1. Only master 0 writes to slave 0 and reads back
//              2. Only master 0 reads an unmapped address -> DECERR
//              3. Only master 0 writes to an unmapped address -> DECERR
//              4. Random stress: every master writes to every slave and reads back

`timescale 1ns / 1ps

`include "simplyv_axi.svh"

import axi_vip_pkg::*;
import simplyv_pkg::*;

// VIP port <-> element i of a bus array
`define VIP_AXILITE_PORTS(vip_side, array_name, i)                   \
    .``vip_side``_axi_awaddr  ( ``array_name``_axilite_awaddr[i]  ), \
    .``vip_side``_axi_awprot  ( ``array_name``_axilite_awprot[i]  ), \
    .``vip_side``_axi_awvalid ( ``array_name``_axilite_awvalid[i] ), \
    .``vip_side``_axi_awready ( ``array_name``_axilite_awready[i] ), \
    .``vip_side``_axi_wdata   ( ``array_name``_axilite_wdata[i]   ), \
    .``vip_side``_axi_wstrb   ( ``array_name``_axilite_wstrb[i]   ), \
    .``vip_side``_axi_wvalid  ( ``array_name``_axilite_wvalid[i]  ), \
    .``vip_side``_axi_wready  ( ``array_name``_axilite_wready[i]  ), \
    .``vip_side``_axi_bresp   ( ``array_name``_axilite_bresp[i]   ), \
    .``vip_side``_axi_bvalid  ( ``array_name``_axilite_bvalid[i]  ), \
    .``vip_side``_axi_bready  ( ``array_name``_axilite_bready[i]  ), \
    .``vip_side``_axi_araddr  ( ``array_name``_axilite_araddr[i]  ), \
    .``vip_side``_axi_arprot  ( ``array_name``_axilite_arprot[i]  ), \
    .``vip_side``_axi_arvalid ( ``array_name``_axilite_arvalid[i] ), \
    .``vip_side``_axi_arready ( ``array_name``_axilite_arready[i] ), \
    .``vip_side``_axi_rdata   ( ``array_name``_axilite_rdata[i]   ), \
    .``vip_side``_axi_rresp   ( ``array_name``_axilite_rresp[i]   ), \
    .``vip_side``_axi_rvalid  ( ``array_name``_axilite_rvalid[i]  ), \
    .``vip_side``_axi_rready  ( ``array_name``_axilite_rready[i]  )

module pbus_xbar_tb;

    logic PBUS_clock_i  = 1'b0;
    logic PBUS_reset_ni = 1'b0;
    always begin
        #5 PBUS_clock_i = ~PBUS_clock_i;
    end

    /////////
    // DUT //
    /////////
    `DECLARE_AXILITE_BUS_ARRAY(PBUS_masters, PBUS_NUM_SI, PBUS_DATA_WIDTH, PBUS_ADDR_WIDTH)
    `DECLARE_AXILITE_BUS_ARRAY(PBUS_slaves, PBUS_NUM_MI, PBUS_DATA_WIDTH, PBUS_ADDR_WIDTH)
    simplyv_axilite_xbar #(
        .NUM_SI        ( PBUS_NUM_SI     ),
        .NUM_MI        ( PBUS_NUM_MI     ),
        .DATA_WIDTH    ( PBUS_DATA_WIDTH ),
        .ADDR_WIDTH    ( PBUS_ADDR_WIDTH )
    ) dut (
        .aclk              ( PBUS_clock_i                 ),
        .aresetn           ( PBUS_reset_ni                ),
        .s_axilite_awaddr  ( PBUS_masters_axilite_awaddr  ),
        .s_axilite_awprot  ( PBUS_masters_axilite_awprot  ),
        .s_axilite_awvalid ( PBUS_masters_axilite_awvalid ),
        .s_axilite_awready ( PBUS_masters_axilite_awready ),
        .s_axilite_wdata   ( PBUS_masters_axilite_wdata   ),
        .s_axilite_wstrb   ( PBUS_masters_axilite_wstrb   ),
        .s_axilite_wvalid  ( PBUS_masters_axilite_wvalid  ),
        .s_axilite_wready  ( PBUS_masters_axilite_wready  ),
        .s_axilite_bresp   ( PBUS_masters_axilite_bresp   ),
        .s_axilite_bvalid  ( PBUS_masters_axilite_bvalid  ),
        .s_axilite_bready  ( PBUS_masters_axilite_bready  ),
        .s_axilite_araddr  ( PBUS_masters_axilite_araddr  ),
        .s_axilite_arprot  ( PBUS_masters_axilite_arprot  ),
        .s_axilite_arvalid ( PBUS_masters_axilite_arvalid ),
        .s_axilite_arready ( PBUS_masters_axilite_arready ),
        .s_axilite_rdata   ( PBUS_masters_axilite_rdata   ),
        .s_axilite_rresp   ( PBUS_masters_axilite_rresp   ),
        .s_axilite_rvalid  ( PBUS_masters_axilite_rvalid  ),
        .s_axilite_rready  ( PBUS_masters_axilite_rready  ),
        .m_axilite_awaddr  ( PBUS_slaves_axilite_awaddr   ),
        .m_axilite_awprot  ( PBUS_slaves_axilite_awprot   ),
        .m_axilite_awvalid ( PBUS_slaves_axilite_awvalid  ),
        .m_axilite_awready ( PBUS_slaves_axilite_awready  ),
        .m_axilite_wdata   ( PBUS_slaves_axilite_wdata    ),
        .m_axilite_wstrb   ( PBUS_slaves_axilite_wstrb    ),
        .m_axilite_wvalid  ( PBUS_slaves_axilite_wvalid   ),
        .m_axilite_wready  ( PBUS_slaves_axilite_wready   ),
        .m_axilite_bresp   ( PBUS_slaves_axilite_bresp    ),
        .m_axilite_bvalid  ( PBUS_slaves_axilite_bvalid   ),
        .m_axilite_bready  ( PBUS_slaves_axilite_bready   ),
        .m_axilite_araddr  ( PBUS_slaves_axilite_araddr   ),
        .m_axilite_arprot  ( PBUS_slaves_axilite_arprot   ),
        .m_axilite_arvalid ( PBUS_slaves_axilite_arvalid  ),
        .m_axilite_arready ( PBUS_slaves_axilite_arready  ),
        .m_axilite_rdata   ( PBUS_slaves_axilite_rdata    ),
        .m_axilite_rresp   ( PBUS_slaves_axilite_rresp    ),
        .m_axilite_rvalid  ( PBUS_slaves_axilite_rvalid   ),
        .m_axilite_rready  ( PBUS_slaves_axilite_rready   )
    );

    //////////
    // VIPs //
    //////////
    typedef axi_mst_agent #(
        .C_AXI_PROTOCOL        ( 2               ),
        .C_AXI_ADDR_WIDTH      ( PBUS_ADDR_WIDTH ),
        .C_AXI_WDATA_WIDTH     ( PBUS_DATA_WIDTH ),
        .C_AXI_RDATA_WIDTH     ( PBUS_DATA_WIDTH ),
        .C_AXI_SUPPORTS_NARROW ( 0               ),
        .C_AXI_HAS_BURST       ( 0               ),
        .C_AXI_HAS_LOCK        ( 0               ),
        .C_AXI_HAS_CACHE       ( 0               ),
        .C_AXI_HAS_REGION      ( 0               ),
        .C_AXI_HAS_QOS         ( 0               )
    ) mst_t;
    typedef axi_slv_mem_agent #(
        .C_AXI_PROTOCOL        ( 2               ),
        .C_AXI_ADDR_WIDTH      ( PBUS_ADDR_WIDTH ),
        .C_AXI_WDATA_WIDTH     ( PBUS_DATA_WIDTH ),
        .C_AXI_RDATA_WIDTH     ( PBUS_DATA_WIDTH ),
        .C_AXI_SUPPORTS_NARROW ( 0               ),
        .C_AXI_HAS_BURST       ( 0               ),
        .C_AXI_HAS_LOCK        ( 0               ),
        .C_AXI_HAS_CACHE       ( 0               ),
        .C_AXI_HAS_REGION      ( 0               ),
        .C_AXI_HAS_QOS         ( 0               )
    ) slv_t;
    mst_t mst [PBUS_NUM_SI];
    slv_t slv [PBUS_NUM_MI];

    for (genvar i = 0; i < PBUS_NUM_SI; i++) begin : g_mst
        axi_vip_v1_1_19_top #(
            .C_AXI_PROTOCOL        ( 2               ),
            .C_AXI_INTERFACE_MODE  ( 0               ),
            .C_AXI_ADDR_WIDTH      ( PBUS_ADDR_WIDTH ),
            .C_AXI_WDATA_WIDTH     ( PBUS_DATA_WIDTH ),
            .C_AXI_RDATA_WIDTH     ( PBUS_DATA_WIDTH ),
            .C_AXI_SUPPORTS_NARROW ( 0               ),
            .C_AXI_HAS_BURST       ( 0               ),
            .C_AXI_HAS_LOCK        ( 0               ),
            .C_AXI_HAS_CACHE       ( 0               ),
            .C_AXI_HAS_REGION      ( 0               ),
            .C_AXI_HAS_QOS         ( 0               )
        ) vip (
            .aclk    ( PBUS_clock_i  ),
            .aclken  ( 1'b1          ),
            .aresetn ( PBUS_reset_ni ),
            `VIP_AXILITE_PORTS(m, PBUS_masters, i)
        );
        initial begin
            mst[i] = new($sformatf("m%0d", i), vip.IF);
        end
    end

    for (genvar j = 0; j < PBUS_NUM_MI; j++) begin : g_slv
        axi_vip_v1_1_19_top #(
            .C_AXI_PROTOCOL        ( 2               ),
            .C_AXI_INTERFACE_MODE  ( 2               ),
            .C_AXI_ADDR_WIDTH      ( PBUS_ADDR_WIDTH ),
            .C_AXI_WDATA_WIDTH     ( PBUS_DATA_WIDTH ),
            .C_AXI_RDATA_WIDTH     ( PBUS_DATA_WIDTH ),
            .C_AXI_SUPPORTS_NARROW ( 0               ),
            .C_AXI_HAS_BURST       ( 0               ),
            .C_AXI_HAS_LOCK        ( 0               ),
            .C_AXI_HAS_CACHE       ( 0               ),
            .C_AXI_HAS_REGION      ( 0               ),
            .C_AXI_HAS_QOS         ( 0               )
        ) vip (
            .aclk    ( PBUS_clock_i  ),
            .aclken  ( 1'b1          ),
            .aresetn ( PBUS_reset_ni ),
            `VIP_AXILITE_PORTS(s, PBUS_slaves, j)
        );
        initial begin
            slv[j] = new($sformatf("s%0d", j), vip.IF);
        end
    end

    ///////////
    // Tests //
    ///////////
    // Address map of the crossbar: PBUS_XBAR_BASE and PBUS_XBAR_BITS, one range per slave
    `include "generated/interconnects/pbus_crossbar.svinc"
    // Last page of the address space: no profile maps it
    localparam logic [PBUS_ADDR_WIDTH-1:0] UNMAPPED_ADDR = '1 << 12;

    int errors = 0;

    // Master m writes a random word to a random address of slave s and reads it back.
    // Checks: OKAY responses, read data equal to the written data, and written data in the
    // memory of slave s, i.e. the write reached the right slave.
    // Each master writes only to its own slice of a slave, so concurrent masters do not
    // overwrite each other.
    //   m: master index, 0 to PBUS_NUM_SI-1
    //   s: slave index, 0 to PBUS_NUM_MI-1
    task automatic write_read_back(int m, int s);
        logic [PBUS_ADDR_WIDTH-1:0] slice;
        logic [PBUS_ADDR_WIDTH-1:0] addr;
        logic [PBUS_DATA_WIDTH-1:0] wdata;
        bit [8*8-1:0]               rdata;
        xil_axi_resp_t              bresp;
        xil_axi_resp_t              rresp;
        slice = (PBUS_ADDR_WIDTH'(1) << PBUS_XBAR_BITS[s]) >> $clog2(PBUS_NUM_SI);
        addr  = PBUS_XBAR_BASE[s] + m * slice + PBUS_DATA_WIDTH / 8 * $urandom_range(slice / (PBUS_DATA_WIDTH / 8) - 1);
        wdata = $urandom();
        mst[m].AXI4LITE_WRITE_BURST(addr, 0, wdata, bresp);
        mst[m].AXI4LITE_READ_BURST(addr, 0, rdata, rresp);
        if (bresp != XIL_AXI_RESP_OKAY || rresp != XIL_AXI_RESP_OKAY || rdata[PBUS_DATA_WIDTH-1:0] !== wdata) begin
            errors++;
            $display("ERROR m%0d -> s%0d @%h: bresp %0d, rresp %0d, read %h, expected %h", m, s, addr, bresp, rresp, rdata[PBUS_DATA_WIDTH-1:0], wdata);
        end
        if (slv[s].mem_model.backdoor_memory_read(addr) !== wdata) begin
            errors++;
            $display("ERROR m%0d -> s%0d @%h: the word is not in the slave memory", m, s, addr);
        end
    endtask

    initial begin
        bit [8*8-1:0]  rdata;
        xil_axi_resp_t bresp;
        xil_axi_resp_t rresp;

        // Reset, then start the VIPs
        #200 PBUS_reset_ni = 1'b1;
        #100;
        foreach (slv[s]) begin
            slv[s].start_slave();
        end
        foreach (mst[m]) begin
            mst[m].start_master();
        end

        // 1. Only master 0 writes to slave 0 and reads back
        write_read_back(0, 0);

        // 2. Only master 0 reads an unmapped address -> DECERR
        mst[0].AXI4LITE_READ_BURST(UNMAPPED_ADDR, 0, rdata, rresp);
        if (rresp != XIL_AXI_RESP_DECERR) begin
            errors++;
            $display("ERROR read @%h: no DECERR", UNMAPPED_ADDR);
        end

        // 3. Only master 0 writes to an unmapped address -> DECERR
        mst[0].AXI4LITE_WRITE_BURST(UNMAPPED_ADDR, 0, '0, bresp);
        if (bresp != XIL_AXI_RESP_DECERR) begin
            errors++;
            $display("ERROR write @%h: no DECERR", UNMAPPED_ADDR);
        end

        // 4. Random stress: all the masters at the same time, each one writes 40 random
        //    words to every slave and reads them back
        for (int m = 0; m < PBUS_NUM_SI; m++) begin
            fork
                automatic int master = m;
                repeat (40) begin
                    for (int s = 0; s < PBUS_NUM_MI; s++) begin
                        write_read_back(master, s);
                    end
                end
            join_none
        end
        wait fork;

        $display("[PBUS-XBAR] %s %s errors=%0d", XBAR_IMPL.name(), errors ? "FAIL" : "PASS", errors);
        $finish;
    end

endmodule
