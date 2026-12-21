// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: MBUS crossbar bench (xsim, Xilinx AXI VIP). The DUT is simplyv_axi_xbar,
//              with the CSV address map of the generated mbus_crossbar.svinc, for XBAR_IMPL.
//              One master VIP per slave port, one slave memory VIP per master port.
//              Every master writes random bursts to random slaves and reads them back;
//              routing is checked by a backdoor read of the target memory. An unmapped
//              address must get DECERR (and 'h5BADBEEF read data with XBAR_CUSTOM).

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

    localparam int unsigned AW = MBUS_ADDR_WIDTH;
    localparam int unsigned DW = MBUS_DATA_WIDTH;
    localparam int unsigned IW = MBUS_ID_WIDTH;
    // ID bits returned to a master by the Xilinx IP, the slave-port index is above them
    localparam int unsigned THREAD_ID_WIDTH = IW - $clog2(MBUS_NUM_SI);
    localparam logic [DW-1:0] ERR_RDATA = {(DW/32){32'h5BADBEEF}};
    localparam xil_axi_size_t BEAT_SIZE = xil_axi_size_t'($clog2(DW / 8));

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
    `include "generated/interconnects/mbus_crossbar.svinc"
    simplyv_axi_xbar #(
        .NUM_SI        ( MBUS_NUM_SI     ),
        .NUM_MI        ( MBUS_NUM_MI     ),
        .DATA_WIDTH    ( MBUS_DATA_WIDTH ),
        .ADDR_WIDTH    ( MBUS_ADDR_WIDTH ),
        .ID_WIDTH      ( MBUS_ID_WIDTH   ),
        .MI_BASE       ( MBUS_XBAR_BASE  ),
        .MI_RANGE_BITS ( MBUS_XBAR_BITS  )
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
        .C_AXI_PROTOCOL    ( 0  ),
        .C_AXI_ADDR_WIDTH  ( AW ),
        .C_AXI_WDATA_WIDTH ( DW ),
        .C_AXI_RDATA_WIDTH ( DW ),
        .C_AXI_WID_WIDTH   ( IW ),
        .C_AXI_RID_WIDTH   ( IW )
    ) mst_t;
    typedef axi_slv_mem_agent #(
        .C_AXI_PROTOCOL    ( 0  ),
        .C_AXI_ADDR_WIDTH  ( AW ),
        .C_AXI_WDATA_WIDTH ( DW ),
        .C_AXI_RDATA_WIDTH ( DW ),
        .C_AXI_WID_WIDTH   ( IW ),
        .C_AXI_RID_WIDTH   ( IW )
    ) slv_t;
    mst_t mst [MBUS_NUM_SI];
    slv_t slv [MBUS_NUM_MI];

    for (genvar i = 0; i < MBUS_NUM_SI; i++) begin : g_mst
        axi_vip_v1_1_19_top #(
            .C_AXI_PROTOCOL       ( 0  ),
            .C_AXI_INTERFACE_MODE ( 0  ),
            .C_AXI_ADDR_WIDTH     ( AW ),
            .C_AXI_WDATA_WIDTH    ( DW ),
            .C_AXI_RDATA_WIDTH    ( DW ),
            .C_AXI_WID_WIDTH      ( IW ),
            .C_AXI_RID_WIDTH      ( IW )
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
            .C_AXI_PROTOCOL       ( 0  ),
            .C_AXI_INTERFACE_MODE ( 2  ),
            .C_AXI_ADDR_WIDTH     ( AW ),
            .C_AXI_WDATA_WIDTH    ( DW ),
            .C_AXI_RDATA_WIDTH    ( DW ),
            .C_AXI_WID_WIDTH      ( IW ),
            .C_AXI_RID_WIDTH      ( IW )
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
    int errors = 0;

    function automatic bit is_mapped(logic [AW-1:0] addr);
        is_mapped = 1'b0;
        for (int j = 0; j < MBUS_NUM_MI; j++) begin
            is_mapped |= (addr >> MBUS_XBAR_BITS[j]) == (MBUS_XBAR_BASE[j] >> MBUS_XBAR_BITS[j]);
        end
    endfunction

    // First address past the end of a slave that no slave decodes
    function automatic logic [AW-1:0] unmapped_addr();
        logic [AW-1:0] addr;
        unmapped_addr = '0;
        for (int j = MBUS_NUM_MI - 1; j >= 0; j--) begin
            addr = MBUS_XBAR_BASE[j] + (AW'(1) << MBUS_XBAR_BITS[j]);
            if (!is_mapped(addr)) begin
                unmapped_addr = addr;
            end
        end
    endfunction

    // n write/read-back bursts from master i; each master owns a slice of every slave
    task automatic traffic(int i, int n);
        axi_transaction wr, rd;
        bit [8*4096-1:0] wdata, rdata;
        xil_axi_ulong lo, hi, slice;
        xil_axi_uint  tid_max = (1 << THREAD_ID_WIDTH) - 1;
        int j;
        repeat (n) begin
            j     = $urandom_range(MBUS_NUM_MI - 1);
            slice = (64'(1) << MBUS_XBAR_BITS[j]) >> $clog2(MBUS_NUM_SI);
            lo    = MBUS_XBAR_BASE[j] + i * slice;
            hi    = lo + slice - 8 * DW / 8;
            wr = mst[i].wr_driver.create_transaction($sformatf("m%0d_wr", i));
            if (!wr.randomize() with {
                addr inside {[lo:hi]};
                addr % (DW / 8) == 0;
                len < 8;
                burst == XIL_AXI_BURST_TYPE_INCR;
                size == BEAT_SIZE;
                id <= tid_max;
            }) begin
                $fatal(1, "randomize");
            end
            wr.set_driver_return_item_policy(XIL_AXI_PAYLOAD_RETURN);
            mst[i].wr_driver.send(wr);
            mst[i].wr_driver.wait_rsp(wr);
            rd = mst[i].rd_driver.create_transaction($sformatf("m%0d_rd", i));
            rd.set_read_cmd(wr.get_addr(), wr.get_burst(), wr.get_id(), wr.get_len(), wr.get_size());
            rd.set_driver_return_item_policy(XIL_AXI_PAYLOAD_RETURN);
            mst[i].rd_driver.send(rd);
            mst[i].rd_driver.wait_rsp(rd);
            wdata = wr.get_data_block();
            rdata = rd.get_data_block();
            if (wr.get_bresp() != XIL_AXI_RESP_OKAY || rdata !== wdata) begin
                errors++;
                $display("ERROR m%0d -> s%0d @%h: bresp %0d, read back %s", i, j, wr.get_addr(), wr.get_bresp(),
                         rdata === wdata ? "ok" : "differs");
            end
            for (int k = 0; k <= wr.get_len(); k++) begin
                if (slv[j].mem_model.backdoor_memory_read(wr.get_addr() + k * DW / 8) !== wdata[DW*k +: DW]) begin
                    errors++;
                    $display("ERROR routing m%0d -> s%0d beat %0d", i, j, k);
                end
            end
        end
    endtask

    // Unmapped write and read from master 0, with the VIP response checks off
    task automatic decerr();
        axi_transaction wr, rd;
        bit [8*4096-1:0] rdata;
        logic [AW-1:0] addr = unmapped_addr();
        g_mst[0].vip.IF.clr_write_response_error_check();
        g_mst[0].vip.IF.clr_read_response_error_check();
        wr = mst[0].wr_driver.create_transaction("decerr_wr");
        wr.set_write_cmd(addr, XIL_AXI_BURST_TYPE_INCR, 0, 1, BEAT_SIZE);
        wr.set_driver_return_item_policy(XIL_AXI_PAYLOAD_RETURN);
        mst[0].wr_driver.send(wr);
        mst[0].wr_driver.wait_rsp(wr);
        rd = mst[0].rd_driver.create_transaction("decerr_rd");
        rd.set_read_cmd(addr, XIL_AXI_BURST_TYPE_INCR, 0, 1, BEAT_SIZE);
        rd.set_driver_return_item_policy(XIL_AXI_PAYLOAD_RETURN);
        mst[0].rd_driver.send(rd);
        mst[0].rd_driver.wait_rsp(rd);
        g_mst[0].vip.IF.set_write_response_error_check();
        g_mst[0].vip.IF.set_read_response_error_check();
        if (wr.get_bresp() != XIL_AXI_RESP_DECERR || rd.get_rresp(0) != XIL_AXI_RESP_DECERR || rd.get_rresp(1) != XIL_AXI_RESP_DECERR) begin
            errors++;
            $display("ERROR @%h: no DECERR", addr);
        end
        rdata = rd.get_data_block();
        if (XBAR_IMPL == XBAR_CUSTOM && rdata[2*DW-1:0] !== {ERR_RDATA, ERR_RDATA}) begin
            errors++;
            $display("ERROR @%h: read data %h", addr, rdata[2*DW-1:0]);
        end
    endtask

    initial begin
        repeat (20) begin
            @(posedge MBUS_clk);
        end
        MBUS_rstn <= 1'b1;
        repeat (10) begin
            @(posedge MBUS_clk);
        end
        foreach (slv[j]) begin
            slv[j].start_slave();
        end
        foreach (mst[i]) begin
            mst[i].start_master();
        end
        for (int i = 0; i < MBUS_NUM_SI; i++) begin
            fork
                automatic int fi = i;
                traffic(fi, 100);
            join_none
        end
        wait fork;
        decerr();
        foreach (mst[i]) begin
            mst[i].wait_drivers_idle();
        end
        $display("[MBUS-XBAR] %s %s errors=%0d", XBAR_IMPL.name(), errors ? "FAIL" : "PASS", errors);
        $finish;
    end

endmodule
