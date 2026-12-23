// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: MBUS crossbar bench (xsim, Xilinx AXI VIP). The DUT is simplyv_axi_xbar, for
//              XBAR_IMPL. One master VIP per slave port, one slave memory VIP per master port.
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
`define VIP_AXI_PORTS(vip_side, array_name, i)                     \
    .``vip_side``_axi_awid     ( ``array_name``_axi_awid[i]     ), \
    .``vip_side``_axi_awaddr   ( ``array_name``_axi_awaddr[i]   ), \
    .``vip_side``_axi_awlen    ( ``array_name``_axi_awlen[i]    ), \
    .``vip_side``_axi_awsize   ( ``array_name``_axi_awsize[i]   ), \
    .``vip_side``_axi_awburst  ( ``array_name``_axi_awburst[i]  ), \
    .``vip_side``_axi_awlock   ( ``array_name``_axi_awlock[i]   ), \
    .``vip_side``_axi_awcache  ( ``array_name``_axi_awcache[i]  ), \
    .``vip_side``_axi_awprot   ( ``array_name``_axi_awprot[i]   ), \
    .``vip_side``_axi_awregion ( ``array_name``_axi_awregion[i] ), \
    .``vip_side``_axi_awqos    ( ``array_name``_axi_awqos[i]    ), \
    .``vip_side``_axi_awvalid  ( ``array_name``_axi_awvalid[i]  ), \
    .``vip_side``_axi_awready  ( ``array_name``_axi_awready[i]  ), \
    .``vip_side``_axi_wdata    ( ``array_name``_axi_wdata[i]    ), \
    .``vip_side``_axi_wstrb    ( ``array_name``_axi_wstrb[i]    ), \
    .``vip_side``_axi_wlast    ( ``array_name``_axi_wlast[i]    ), \
    .``vip_side``_axi_wvalid   ( ``array_name``_axi_wvalid[i]   ), \
    .``vip_side``_axi_wready   ( ``array_name``_axi_wready[i]   ), \
    .``vip_side``_axi_bid      ( ``array_name``_axi_bid[i]      ), \
    .``vip_side``_axi_bresp    ( ``array_name``_axi_bresp[i]    ), \
    .``vip_side``_axi_bvalid   ( ``array_name``_axi_bvalid[i]   ), \
    .``vip_side``_axi_bready   ( ``array_name``_axi_bready[i]   ), \
    .``vip_side``_axi_arid     ( ``array_name``_axi_arid[i]     ), \
    .``vip_side``_axi_araddr   ( ``array_name``_axi_araddr[i]   ), \
    .``vip_side``_axi_arlen    ( ``array_name``_axi_arlen[i]    ), \
    .``vip_side``_axi_arsize   ( ``array_name``_axi_arsize[i]   ), \
    .``vip_side``_axi_arburst  ( ``array_name``_axi_arburst[i]  ), \
    .``vip_side``_axi_arlock   ( ``array_name``_axi_arlock[i]   ), \
    .``vip_side``_axi_arcache  ( ``array_name``_axi_arcache[i]  ), \
    .``vip_side``_axi_arprot   ( ``array_name``_axi_arprot[i]   ), \
    .``vip_side``_axi_arregion ( ``array_name``_axi_arregion[i] ), \
    .``vip_side``_axi_arqos    ( ``array_name``_axi_arqos[i]    ), \
    .``vip_side``_axi_arvalid  ( ``array_name``_axi_arvalid[i]  ), \
    .``vip_side``_axi_arready  ( ``array_name``_axi_arready[i]  ), \
    .``vip_side``_axi_rid      ( ``array_name``_axi_rid[i]      ), \
    .``vip_side``_axi_rdata    ( ``array_name``_axi_rdata[i]    ), \
    .``vip_side``_axi_rresp    ( ``array_name``_axi_rresp[i]    ), \
    .``vip_side``_axi_rlast    ( ``array_name``_axi_rlast[i]    ), \
    .``vip_side``_axi_rvalid   ( ``array_name``_axi_rvalid[i]   ), \
    .``vip_side``_axi_rready   ( ``array_name``_axi_rready[i]   )

module mbus_xbar_tb;

    logic MBUS_clk  = 1'b0;
    logic MBUS_rstn = 1'b0;
    always begin
        #5 MBUS_clk = ~MBUS_clk;
    end

    /////////
    // DUT //
    /////////
    `DECLARE_AXI_BUS_ARRAY(MBUS_masters, MBUS_NUM_SI, MBUS_DATA_WIDTH, MBUS_ADDR_WIDTH, MBUS_ID_WIDTH)
    `DECLARE_AXI_BUS_ARRAY(MBUS_slaves, MBUS_NUM_MI, MBUS_DATA_WIDTH, MBUS_ADDR_WIDTH, MBUS_ID_WIDTH)
    simplyv_axi_xbar #(
        .NUM_SI        ( MBUS_NUM_SI     ),
        .NUM_MI        ( MBUS_NUM_MI     ),
        .DATA_WIDTH    ( MBUS_DATA_WIDTH ),
        .ADDR_WIDTH    ( MBUS_ADDR_WIDTH ),
        .ID_WIDTH      ( MBUS_ID_WIDTH   )
    ) dut (
        .aclk           ( MBUS_clk                  ),
        .aresetn        ( MBUS_rstn                 ),
        .s_axi_awid     ( MBUS_masters_axi_awid     ),
        .s_axi_awaddr   ( MBUS_masters_axi_awaddr   ),
        .s_axi_awlen    ( MBUS_masters_axi_awlen    ),
        .s_axi_awsize   ( MBUS_masters_axi_awsize   ),
        .s_axi_awburst  ( MBUS_masters_axi_awburst  ),
        .s_axi_awlock   ( MBUS_masters_axi_awlock   ),
        .s_axi_awcache  ( MBUS_masters_axi_awcache  ),
        .s_axi_awprot   ( MBUS_masters_axi_awprot   ),
        .s_axi_awregion ( MBUS_masters_axi_awregion ),
        .s_axi_awqos    ( MBUS_masters_axi_awqos    ),
        .s_axi_awvalid  ( MBUS_masters_axi_awvalid  ),
        .s_axi_awready  ( MBUS_masters_axi_awready  ),
        .s_axi_wdata    ( MBUS_masters_axi_wdata    ),
        .s_axi_wstrb    ( MBUS_masters_axi_wstrb    ),
        .s_axi_wlast    ( MBUS_masters_axi_wlast    ),
        .s_axi_wvalid   ( MBUS_masters_axi_wvalid   ),
        .s_axi_wready   ( MBUS_masters_axi_wready   ),
        .s_axi_bid      ( MBUS_masters_axi_bid      ),
        .s_axi_bresp    ( MBUS_masters_axi_bresp    ),
        .s_axi_bvalid   ( MBUS_masters_axi_bvalid   ),
        .s_axi_bready   ( MBUS_masters_axi_bready   ),
        .s_axi_arid     ( MBUS_masters_axi_arid     ),
        .s_axi_araddr   ( MBUS_masters_axi_araddr   ),
        .s_axi_arlen    ( MBUS_masters_axi_arlen    ),
        .s_axi_arsize   ( MBUS_masters_axi_arsize   ),
        .s_axi_arburst  ( MBUS_masters_axi_arburst  ),
        .s_axi_arlock   ( MBUS_masters_axi_arlock   ),
        .s_axi_arcache  ( MBUS_masters_axi_arcache  ),
        .s_axi_arprot   ( MBUS_masters_axi_arprot   ),
        .s_axi_arregion ( MBUS_masters_axi_arregion ),
        .s_axi_arqos    ( MBUS_masters_axi_arqos    ),
        .s_axi_arvalid  ( MBUS_masters_axi_arvalid  ),
        .s_axi_arready  ( MBUS_masters_axi_arready  ),
        .s_axi_rid      ( MBUS_masters_axi_rid      ),
        .s_axi_rdata    ( MBUS_masters_axi_rdata    ),
        .s_axi_rresp    ( MBUS_masters_axi_rresp    ),
        .s_axi_rlast    ( MBUS_masters_axi_rlast    ),
        .s_axi_rvalid   ( MBUS_masters_axi_rvalid   ),
        .s_axi_rready   ( MBUS_masters_axi_rready   ),
        .m_axi_awid     ( MBUS_slaves_axi_awid      ),
        .m_axi_awaddr   ( MBUS_slaves_axi_awaddr    ),
        .m_axi_awlen    ( MBUS_slaves_axi_awlen     ),
        .m_axi_awsize   ( MBUS_slaves_axi_awsize    ),
        .m_axi_awburst  ( MBUS_slaves_axi_awburst   ),
        .m_axi_awlock   ( MBUS_slaves_axi_awlock    ),
        .m_axi_awcache  ( MBUS_slaves_axi_awcache   ),
        .m_axi_awprot   ( MBUS_slaves_axi_awprot    ),
        .m_axi_awregion ( MBUS_slaves_axi_awregion  ),
        .m_axi_awqos    ( MBUS_slaves_axi_awqos     ),
        .m_axi_awvalid  ( MBUS_slaves_axi_awvalid   ),
        .m_axi_awready  ( MBUS_slaves_axi_awready   ),
        .m_axi_wdata    ( MBUS_slaves_axi_wdata     ),
        .m_axi_wstrb    ( MBUS_slaves_axi_wstrb     ),
        .m_axi_wlast    ( MBUS_slaves_axi_wlast     ),
        .m_axi_wvalid   ( MBUS_slaves_axi_wvalid    ),
        .m_axi_wready   ( MBUS_slaves_axi_wready    ),
        .m_axi_bid      ( MBUS_slaves_axi_bid       ),
        .m_axi_bresp    ( MBUS_slaves_axi_bresp     ),
        .m_axi_bvalid   ( MBUS_slaves_axi_bvalid    ),
        .m_axi_bready   ( MBUS_slaves_axi_bready    ),
        .m_axi_arid     ( MBUS_slaves_axi_arid      ),
        .m_axi_araddr   ( MBUS_slaves_axi_araddr    ),
        .m_axi_arlen    ( MBUS_slaves_axi_arlen     ),
        .m_axi_arsize   ( MBUS_slaves_axi_arsize    ),
        .m_axi_arburst  ( MBUS_slaves_axi_arburst   ),
        .m_axi_arlock   ( MBUS_slaves_axi_arlock    ),
        .m_axi_arcache  ( MBUS_slaves_axi_arcache   ),
        .m_axi_arprot   ( MBUS_slaves_axi_arprot    ),
        .m_axi_arregion ( MBUS_slaves_axi_arregion  ),
        .m_axi_arqos    ( MBUS_slaves_axi_arqos     ),
        .m_axi_arvalid  ( MBUS_slaves_axi_arvalid   ),
        .m_axi_arready  ( MBUS_slaves_axi_arready   ),
        .m_axi_rid      ( MBUS_slaves_axi_rid       ),
        .m_axi_rdata    ( MBUS_slaves_axi_rdata     ),
        .m_axi_rresp    ( MBUS_slaves_axi_rresp     ),
        .m_axi_rlast    ( MBUS_slaves_axi_rlast     ),
        .m_axi_rvalid   ( MBUS_slaves_axi_rvalid    ),
        .m_axi_rready   ( MBUS_slaves_axi_rready    )
    );

    //////////
    // VIPs //
    //////////
    typedef axi_mst_agent #(
        .C_AXI_PROTOCOL    ( 0               ),
        .C_AXI_ADDR_WIDTH  ( MBUS_ADDR_WIDTH ),
        .C_AXI_WDATA_WIDTH ( MBUS_DATA_WIDTH ),
        .C_AXI_RDATA_WIDTH ( MBUS_DATA_WIDTH ),
        .C_AXI_WID_WIDTH   ( MBUS_ID_WIDTH   ),
        .C_AXI_RID_WIDTH   ( MBUS_ID_WIDTH   )
    ) mst_t;
    typedef axi_slv_mem_agent #(
        .C_AXI_PROTOCOL    ( 0               ),
        .C_AXI_ADDR_WIDTH  ( MBUS_ADDR_WIDTH ),
        .C_AXI_WDATA_WIDTH ( MBUS_DATA_WIDTH ),
        .C_AXI_RDATA_WIDTH ( MBUS_DATA_WIDTH ),
        .C_AXI_WID_WIDTH   ( MBUS_ID_WIDTH   ),
        .C_AXI_RID_WIDTH   ( MBUS_ID_WIDTH   )
    ) slv_t;
    mst_t mst [MBUS_NUM_SI];
    slv_t slv [MBUS_NUM_MI];

    for (genvar i = 0; i < MBUS_NUM_SI; i++) begin : g_mst
        axi_vip_v1_1_19_top #(
            .C_AXI_PROTOCOL       ( 0               ),
            .C_AXI_INTERFACE_MODE ( 0               ),
            .C_AXI_ADDR_WIDTH     ( MBUS_ADDR_WIDTH ),
            .C_AXI_WDATA_WIDTH    ( MBUS_DATA_WIDTH ),
            .C_AXI_RDATA_WIDTH    ( MBUS_DATA_WIDTH ),
            .C_AXI_WID_WIDTH      ( MBUS_ID_WIDTH   ),
            .C_AXI_RID_WIDTH      ( MBUS_ID_WIDTH   )
        ) vip (
            .aclk    ( MBUS_clk  ),
            .aclken  ( 1'b1      ),
            .aresetn ( MBUS_rstn ),
            `VIP_AXI_PORTS(m, MBUS_masters, i)
        );
        initial begin
            mst[i] = new($sformatf("m%0d", i), vip.IF);
        end
    end

    for (genvar j = 0; j < MBUS_NUM_MI; j++) begin : g_slv
        axi_vip_v1_1_19_top #(
            .C_AXI_PROTOCOL       ( 0               ),
            .C_AXI_INTERFACE_MODE ( 2               ),
            .C_AXI_ADDR_WIDTH     ( MBUS_ADDR_WIDTH ),
            .C_AXI_WDATA_WIDTH    ( MBUS_DATA_WIDTH ),
            .C_AXI_RDATA_WIDTH    ( MBUS_DATA_WIDTH ),
            .C_AXI_WID_WIDTH      ( MBUS_ID_WIDTH   ),
            .C_AXI_RID_WIDTH      ( MBUS_ID_WIDTH   )
        ) vip (
            .aclk    ( MBUS_clk  ),
            .aclken  ( 1'b1      ),
            .aresetn ( MBUS_rstn ),
            `VIP_AXI_PORTS(s, MBUS_slaves, j)
        );
        initial begin
            slv[j] = new($sformatf("s%0d", j), vip.IF);
        end
    end

    ///////////
    // Tests //
    ///////////
    // Address map of the crossbar: MBUS_XBAR_BASE and MBUS_XBAR_BITS, one range per slave
    `include "generated/interconnects/mbus_crossbar.svinc"
    // Full-width beats
    localparam int unsigned   BEAT_BYTES = MBUS_DATA_WIDTH / 8;
    localparam xil_axi_size_t BEAT_SIZE  = xil_axi_size_t'($clog2(BEAT_BYTES));
    // Last page of the address space: no profile maps it
    localparam logic [MBUS_ADDR_WIDTH-1:0] UNMAPPED_ADDR = '1 << 12;

    int errors = 0;

    // Master m writes a random burst (address, length, ID, data) to slave s and reads it back.
    // Checks: OKAY write and read responses, read data equal to the written data, and written
    // data in the memory of slave s, i.e. the burst reached the right slave. The VIP protocol
    // checker checks the returned IDs.
    // Each master writes only to its own slice of a slave, so concurrent masters do not
    // overwrite each other.
    //   m: master index, 0 to MBUS_NUM_SI-1
    //   s: slave index, 0 to MBUS_NUM_MI-1
    task automatic write_read_back(int m, int s);
        xil_axi_ulong             slice;
        xil_axi_ulong             addr;
        xil_axi_len_t             len;
        xil_axi_uint              id;
        bit [8*4096-1:0]          wdata;
        bit [8*4096-1:0]          rdata;
        xil_axi_resp_t            bresp;
        xil_axi_resp_t [255:0]    rresp;
        xil_axi_data_beat [255:0] ruser;
        // Up to 8 beats, aligned to 8 beats inside the slice
        slice = (64'(1) << MBUS_XBAR_BITS[s]) >> $clog2(MBUS_NUM_SI);
        addr  = MBUS_XBAR_BASE[s] + m * slice + 8 * BEAT_BYTES * $urandom_range(slice / (8 * BEAT_BYTES) - 1);
        len   = $urandom_range(7);
        // The Xilinx IP returns only the low ID bits to a master, the slave-port index is above them
        id    = $urandom_range((1 << (MBUS_ID_WIDTH - $clog2(MBUS_NUM_SI))) - 1);
        void'(std::randomize(wdata));
        mst[m].AXI4_WRITE_BURST(id, addr, len, BEAT_SIZE, XIL_AXI_BURST_TYPE_INCR, XIL_AXI_ALOCK_NOLOCK, 0, 0, 0, 0, 0, wdata, '0, bresp);
        mst[m].AXI4_READ_BURST(id, addr, len, BEAT_SIZE, XIL_AXI_BURST_TYPE_INCR, XIL_AXI_ALOCK_NOLOCK, 0, 0, 0, 0, 0, rdata, rresp, ruser);
        if (bresp != XIL_AXI_RESP_OKAY) begin
            errors++;
            $display("ERROR m%0d -> s%0d @%h: bresp %0d", m, s, addr, bresp);
        end
        for (int k = 0; k <= len; k++) begin
            if (rresp[k] != XIL_AXI_RESP_OKAY) begin
                errors++;
                $display("ERROR m%0d -> s%0d @%h: beat %0d rresp %0d", m, s, addr, k, rresp[k]);
            end
            if (rdata[MBUS_DATA_WIDTH*k +: MBUS_DATA_WIDTH] !== wdata[MBUS_DATA_WIDTH*k +: MBUS_DATA_WIDTH]) begin
                errors++;
                $display("ERROR m%0d -> s%0d @%h: beat %0d read back differs", m, s, addr, k);
            end
            if (slv[s].mem_model.backdoor_memory_read(addr + k * BEAT_BYTES) !== wdata[MBUS_DATA_WIDTH*k +: MBUS_DATA_WIDTH]) begin
                errors++;
                $display("ERROR m%0d -> s%0d @%h: beat %0d is not in the slave memory", m, s, addr, k);
            end
        end
    endtask

    initial begin
        bit [8*4096-1:0]          rdata;
        xil_axi_resp_t            bresp;
        xil_axi_resp_t [255:0]    rresp;
        xil_axi_data_beat [255:0] ruser;

        // Reset, then start the VIPs
        #200 MBUS_rstn = 1'b1;
        #100;
        foreach (slv[s]) begin
            slv[s].start_slave();
        end
        foreach (mst[m]) begin
            mst[m].start_master();
        end

        // 1. Only master 0 writes to slave 0 and reads back
        write_read_back(0, 0);

        // 2. Only master 0 reads an unmapped address (2 beats) -> DECERR on both beats
        mst[0].AXI4_READ_BURST(0, UNMAPPED_ADDR, 1, BEAT_SIZE, XIL_AXI_BURST_TYPE_INCR, XIL_AXI_ALOCK_NOLOCK, 0, 0, 0, 0, 0, rdata, rresp, ruser);
        if (rresp[0] != XIL_AXI_RESP_DECERR || rresp[1] != XIL_AXI_RESP_DECERR) begin
            errors++;
            $display("ERROR read @%h: no DECERR", UNMAPPED_ADDR);
        end

        // 3. Only master 0 writes to an unmapped address (2 beats) -> DECERR
        mst[0].AXI4_WRITE_BURST(0, UNMAPPED_ADDR, 1, BEAT_SIZE, XIL_AXI_BURST_TYPE_INCR, XIL_AXI_ALOCK_NOLOCK, 0, 0, 0, 0, 0, '0, '0, bresp);
        if (bresp != XIL_AXI_RESP_DECERR) begin
            errors++;
            $display("ERROR write @%h: no DECERR", UNMAPPED_ADDR);
        end

        // 4. Random stress: all the masters at the same time, each one writes 20 random
        //    bursts to every slave and reads them back
        for (int m = 0; m < MBUS_NUM_SI; m++) begin
            fork
                automatic int master = m;
                repeat (20) begin
                    for (int s = 0; s < MBUS_NUM_MI; s++) begin
                        write_read_back(master, s);
                    end
                end
            join_none
        end
        wait fork;

        $display("[MBUS-XBAR] %s %s errors=%0d", XBAR_IMPL.name(), errors ? "FAIL" : "PASS", errors);
        $finish;
    end

endmodule
