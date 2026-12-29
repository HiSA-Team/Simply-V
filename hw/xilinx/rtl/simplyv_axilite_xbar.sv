// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: PBUS crossbar. On XBAR_IMPL, simplyv_axilite_xbar wraps the
//              xlnx_pbus_crossbar IP or simplyv_axilite_xbar_rtl with the generated
//              address map.
//              simplyv_axilite_xbar_rtl is an AXI4-Lite crossbar, NUM_SI slave ports to
//              NUM_MI master ports. Address decode on MI_BASE/MI_RANGE_BITS (one range
//              per master port), round-robin arbitration per master port, DECERR on
//              unmapped addresses.
//              AXI-Lite has no IDs: the owner of each master port is recorded until
//              the response returns. AW and W are independent handshakes, so a slave
//              that holds AWREADY until WVALID cannot deadlock the crossbar.
// NOTE: one outstanding transaction per port and channel.

import simplyv_pkg::*;

`include "simplyv_axi.svh"

module simplyv_axilite_xbar #(
    parameter int unsigned NUM_SI     = 1,
    parameter int unsigned NUM_MI     = 2,
    parameter int unsigned DATA_WIDTH = 32,
    parameter int unsigned ADDR_WIDTH = 32
) (
    input  logic aclk,
    input  logic aresetn,

    `DEFINE_AXILITE_SLAVE_PORTS_ARRAY(s, NUM_SI, DATA_WIDTH, ADDR_WIDTH),
    `DEFINE_AXILITE_MASTER_PORTS_ARRAY(m, NUM_MI, DATA_WIDTH, ADDR_WIDTH)
);

    generate
    if (simplyv_pkg::XBAR_IMPL == simplyv_pkg::XBAR_CUSTOM) begin : xbar_custom
        // Address map, defined with XBAR_CUSTOM only
        `include "generated/interconnects/pbus_crossbar.svinc"
        simplyv_axilite_xbar_rtl #(
            .NUM_SI        ( NUM_SI         ),
            .NUM_MI        ( NUM_MI         ),
            .DATA_WIDTH    ( DATA_WIDTH     ),
            .ADDR_WIDTH    ( ADDR_WIDTH     ),
            .MI_BASE       ( PBUS_XBAR_BASE ),
            .MI_RANGE_BITS ( PBUS_XBAR_BITS )
        ) xbar_u (
            .aclk              ( aclk              ),
            .aresetn           ( aresetn           ),
            .s_axilite_awaddr  ( s_axilite_awaddr  ),
            .s_axilite_awprot  ( s_axilite_awprot  ),
            .s_axilite_awvalid ( s_axilite_awvalid ),
            .s_axilite_awready ( s_axilite_awready ),
            .s_axilite_wdata   ( s_axilite_wdata   ),
            .s_axilite_wstrb   ( s_axilite_wstrb   ),
            .s_axilite_wvalid  ( s_axilite_wvalid  ),
            .s_axilite_wready  ( s_axilite_wready  ),
            .s_axilite_bresp   ( s_axilite_bresp   ),
            .s_axilite_bvalid  ( s_axilite_bvalid  ),
            .s_axilite_bready  ( s_axilite_bready  ),
            .s_axilite_araddr  ( s_axilite_araddr  ),
            .s_axilite_arprot  ( s_axilite_arprot  ),
            .s_axilite_arvalid ( s_axilite_arvalid ),
            .s_axilite_arready ( s_axilite_arready ),
            .s_axilite_rdata   ( s_axilite_rdata   ),
            .s_axilite_rresp   ( s_axilite_rresp   ),
            .s_axilite_rvalid  ( s_axilite_rvalid  ),
            .s_axilite_rready  ( s_axilite_rready  ),
            .m_axilite_awaddr  ( m_axilite_awaddr  ),
            .m_axilite_awprot  ( m_axilite_awprot  ),
            .m_axilite_awvalid ( m_axilite_awvalid ),
            .m_axilite_awready ( m_axilite_awready ),
            .m_axilite_wdata   ( m_axilite_wdata   ),
            .m_axilite_wstrb   ( m_axilite_wstrb   ),
            .m_axilite_wvalid  ( m_axilite_wvalid  ),
            .m_axilite_wready  ( m_axilite_wready  ),
            .m_axilite_bresp   ( m_axilite_bresp   ),
            .m_axilite_bvalid  ( m_axilite_bvalid  ),
            .m_axilite_bready  ( m_axilite_bready  ),
            .m_axilite_araddr  ( m_axilite_araddr  ),
            .m_axilite_arprot  ( m_axilite_arprot  ),
            .m_axilite_arvalid ( m_axilite_arvalid ),
            .m_axilite_arready ( m_axilite_arready ),
            .m_axilite_rdata   ( m_axilite_rdata   ),
            .m_axilite_rresp   ( m_axilite_rresp   ),
            .m_axilite_rvalid  ( m_axilite_rvalid  ),
            .m_axilite_rready  ( m_axilite_rready  )
        );
    end else begin : xbar_xilinx
        // Xilinx IP: address map from its config.tcl
        xlnx_pbus_crossbar xbar_u (
            .aclk          ( aclk              ),
            .aresetn       ( aresetn           ),
            .s_axi_awaddr  ( s_axilite_awaddr  ),
            .s_axi_awprot  ( s_axilite_awprot  ),
            .s_axi_awvalid ( s_axilite_awvalid ),
            .s_axi_awready ( s_axilite_awready ),
            .s_axi_wdata   ( s_axilite_wdata   ),
            .s_axi_wstrb   ( s_axilite_wstrb   ),
            .s_axi_wvalid  ( s_axilite_wvalid  ),
            .s_axi_wready  ( s_axilite_wready  ),
            .s_axi_bresp   ( s_axilite_bresp   ),
            .s_axi_bvalid  ( s_axilite_bvalid  ),
            .s_axi_bready  ( s_axilite_bready  ),
            .s_axi_araddr  ( s_axilite_araddr  ),
            .s_axi_arprot  ( s_axilite_arprot  ),
            .s_axi_arvalid ( s_axilite_arvalid ),
            .s_axi_arready ( s_axilite_arready ),
            .s_axi_rdata   ( s_axilite_rdata   ),
            .s_axi_rresp   ( s_axilite_rresp   ),
            .s_axi_rvalid  ( s_axilite_rvalid  ),
            .s_axi_rready  ( s_axilite_rready  ),
            .m_axi_awaddr  ( m_axilite_awaddr  ),
            .m_axi_awprot  ( m_axilite_awprot  ),
            .m_axi_awvalid ( m_axilite_awvalid ),
            .m_axi_awready ( m_axilite_awready ),
            .m_axi_wdata   ( m_axilite_wdata   ),
            .m_axi_wstrb   ( m_axilite_wstrb   ),
            .m_axi_wvalid  ( m_axilite_wvalid  ),
            .m_axi_wready  ( m_axilite_wready  ),
            .m_axi_bresp   ( m_axilite_bresp   ),
            .m_axi_bvalid  ( m_axilite_bvalid  ),
            .m_axi_bready  ( m_axilite_bready  ),
            .m_axi_araddr  ( m_axilite_araddr  ),
            .m_axi_arprot  ( m_axilite_arprot  ),
            .m_axi_arvalid ( m_axilite_arvalid ),
            .m_axi_arready ( m_axilite_arready ),
            .m_axi_rdata   ( m_axilite_rdata   ),
            .m_axi_rresp   ( m_axilite_rresp   ),
            .m_axi_rvalid  ( m_axilite_rvalid  ),
            .m_axi_rready  ( m_axilite_rready  )
        );
    end
    endgenerate

endmodule

module simplyv_axilite_xbar_rtl #(
    parameter int unsigned NUM_SI     = 1,
    parameter int unsigned NUM_MI     = 2,
    parameter int unsigned DATA_WIDTH = 32,
    parameter int unsigned ADDR_WIDTH = 32,
    parameter logic [NUM_MI-1:0][ADDR_WIDTH-1:0] MI_BASE       = '0,
    parameter logic [NUM_MI-1:0][7:0]            MI_RANGE_BITS = '0
) (
    input  logic aclk,
    input  logic aresetn,

    `DEFINE_AXILITE_SLAVE_PORTS_ARRAY(s, NUM_SI, DATA_WIDTH, ADDR_WIDTH),
    `DEFINE_AXILITE_MASTER_PORTS_ARRAY(m, NUM_MI, DATA_WIDTH, ADDR_WIDTH)
);

    localparam int unsigned SI_W     = (NUM_SI > 1) ? $clog2(NUM_SI) : 1;
    localparam int unsigned NUM_MI_E = NUM_MI + 1;                 // + error slave
    localparam int unsigned MI_W     = $clog2(NUM_MI_E);
    localparam logic [1:0] DECERR    = 2'b11;
    // Magic value returned on the read data of an unmapped address
    localparam logic [DATA_WIDTH-1:0] ERR_RDATA = {(DATA_WIDTH/32){32'h5BADBEEF}};

    function automatic logic [MI_W-1:0] decode(input logic [ADDR_WIDTH-1:0] addr);
        decode = MI_W'(NUM_MI);
        for (int j = 0; j < NUM_MI; j++) begin
            if ((addr >> MI_RANGE_BITS[j]) == (MI_BASE[j] >> MI_RANGE_BITS[j])) begin
                decode = MI_W'(j);
            end
        end
    endfunction

    function automatic logic [NUM_SI-1:0] rr_pick(input logic [NUM_SI-1:0] req, input logic [SI_W-1:0] ptr);
        rr_pick = '0;
        for (int k = 0; k < NUM_SI; k++) begin
            int i = (int'(ptr) + k >= NUM_SI) ? int'(ptr) + k - NUM_SI : int'(ptr) + k;
            if (req[i] && rr_pick == '0) begin
                rr_pick[i] = 1'b1;
            end
        end
    endfunction

    function automatic logic [SI_W-1:0] onehot_idx(input logic [NUM_SI-1:0] oh);
        onehot_idx = '0;
        for (int i = 0; i < NUM_SI; i++) begin
            if (oh[i]) begin
                onehot_idx = SI_W'(i);
            end
        end
    endfunction

    logic [NUM_SI-1:0]               si_wr_busy, si_rd_busy;
    logic [NUM_SI-1:0][MI_W-1:0]     aw_dec, ar_dec;
    logic [NUM_MI_E-1:0][NUM_SI-1:0] aw_req, aw_gnt, ar_req, ar_gnt;
    logic [NUM_MI_E-1:0][SI_W-1:0]   aw_rr, ar_rr, aw_idx, ar_idx;

    // Write side: owner latched on the first grant and held until the B response;
    // aw_done/w_done track the two handshakes separately
    logic [NUM_MI_E-1:0]             wr_busy, aw_done, w_done;
    logic [NUM_MI_E-1:0][SI_W-1:0]   wr_owner;

    // Read side: grant held per master port while valid and not yet
    // accepted (address stability); one outstanding read per port.
    logic [NUM_MI_E-1:0]             ar_lock;
    logic [NUM_MI_E-1:0][SI_W-1:0]   ar_lock_idx;
    logic [NUM_MI_E-1:0]             rd_st;
    logic [NUM_MI_E-1:0][SI_W-1:0]   rd_owner;

    // Internal master-side buses; index NUM_MI is the error slave
    `DECLARE_AXILITE_BUS_ARRAY(mi, NUM_MI_E, DATA_WIDTH, ADDR_WIDTH)
    `DECLARE_AXILITE_BUS(err, DATA_WIDTH, ADDR_WIDTH)
    logic [NUM_MI_E-1:0][SI_W-1:0] cur_owner;
    logic [NUM_MI_E-1:0] aw_v, w_v, resp_ready;

    always_comb begin
        for (int i = 0; i < NUM_SI; i++) begin
            aw_dec[i] = decode(s_axilite_awaddr[i]);
            ar_dec[i] = decode(s_axilite_araddr[i]);
        end
        aw_req = '0;
        ar_req = '0;
        for (int i = 0; i < NUM_SI; i++) begin
            if (s_axilite_awvalid[i] && !si_wr_busy[i] && !wr_busy[aw_dec[i]]) begin
                aw_req[aw_dec[i]][i] = 1'b1;
            end
            if (s_axilite_arvalid[i] && !si_rd_busy[i] && !rd_st[ar_dec[i]]) begin
                ar_req[ar_dec[i]][i] = 1'b1;
            end
        end
        for (int j = 0; j < NUM_MI_E; j++) begin
            aw_gnt[j] = rr_pick(aw_req[j], aw_rr[j]);
            aw_idx[j] = onehot_idx(aw_gnt[j]);
            if (ar_lock[j]) begin
                automatic int li = int'(ar_lock_idx[j]);
                ar_gnt[j]     = '0;
                ar_gnt[j][li] = 1'b1;
                ar_idx[j]     = ar_lock_idx[j];
            end else begin
                ar_gnt[j] = rr_pick(ar_req[j], ar_rr[j]);
                ar_idx[j] = onehot_idx(ar_gnt[j]);
            end
            cur_owner[j]  = wr_busy[j] ? wr_owner[j] : aw_idx[j];
            aw_v[j]       = (!wr_busy[j] && |aw_gnt[j]) || (wr_busy[j] && !aw_done[j]);
            w_v[j]        = (!wr_busy[j] && |aw_gnt[j]) || (wr_busy[j] && !w_done[j]);
            resp_ready[j] = wr_busy[j] && aw_done[j] && w_done[j];
        end
    end

    // Per master port: payload of the current owner, handshakes and B/R back to it
    always_comb begin
        s_axilite_awready = '0;
        s_axilite_arready = '0;
        s_axilite_wready  = '0;
        s_axilite_bvalid  = '0;
        s_axilite_bresp   = '0;
        s_axilite_rvalid  = '0;
        s_axilite_rresp   = '0;
        s_axilite_rdata   = '0;
        mi_axilite_bready = '0;
        mi_axilite_rready = '0;
        for (int j = 0; j < NUM_MI_E; j++) begin
            automatic int ai = int'(cur_owner[j]);
            automatic int ri = int'(ar_idx[j]);
            automatic int wo = int'(wr_owner[j]);
            automatic int ro = int'(rd_owner[j]);
            mi_axilite_awvalid[j] = aw_v[j];
            mi_axilite_awaddr[j]  = s_axilite_awaddr[ai];
            mi_axilite_awprot[j]  = s_axilite_awprot[ai];
            mi_axilite_arvalid[j] = |ar_gnt[j];
            mi_axilite_araddr[j]  = s_axilite_araddr[ri];
            mi_axilite_arprot[j]  = s_axilite_arprot[ri];
            mi_axilite_wvalid[j]  = w_v[j] && s_axilite_wvalid[ai];
            mi_axilite_wdata[j]   = s_axilite_wdata[ai];
            mi_axilite_wstrb[j]   = s_axilite_wstrb[ai];
            if (aw_v[j]) begin
                s_axilite_awready[ai] = mi_axilite_awready[j];
            end
            if (|ar_gnt[j]) begin
                s_axilite_arready[ri] = mi_axilite_arready[j];
            end
            if (w_v[j]) begin
                s_axilite_wready[ai] = mi_axilite_wready[j];
            end
            if (resp_ready[j] && mi_axilite_bvalid[j]) begin
                s_axilite_bvalid[wo] = 1'b1;
                s_axilite_bresp[wo]  = mi_axilite_bresp[j];
                mi_axilite_bready[j] = s_axilite_bready[wo];
            end
            if (rd_st[j] && mi_axilite_rvalid[j]) begin
                s_axilite_rvalid[ro] = 1'b1;
                s_axilite_rresp[ro]  = mi_axilite_rresp[j];
                s_axilite_rdata[ro]  = mi_axilite_rdata[j];
                mi_axilite_rready[j] = s_axilite_rready[ro];
            end
        end
    end

    // Error slave: accepts every request, answers DECERR
    assign err_axilite_awready = 1'b1;
    assign err_axilite_wready  = 1'b1;
    assign err_axilite_arready = 1'b1;
    assign err_axilite_bvalid  = resp_ready[NUM_MI];
    assign err_axilite_bresp   = DECERR;
    assign err_axilite_rvalid  = rd_st[NUM_MI];
    assign err_axilite_rresp   = DECERR;
    assign err_axilite_rdata   = ERR_RDATA;

    `CONCAT_AXILITE_SLAVES_ARRAY2(mi, err, m)

    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            si_wr_busy <= '0;
            si_rd_busy <= '0;
            rd_st      <= '0;
            aw_rr      <= '0;
            ar_rr      <= '0;
            rd_owner   <= '0;
            ar_lock    <= '0;
            wr_busy    <= '0;
            wr_owner   <= '0;
            aw_done    <= '0;
            w_done     <= '0;
        end else begin
            for (int i = 0; i < NUM_SI; i++) begin
                if (s_axilite_awvalid[i] && s_axilite_awready[i]) begin
                    si_wr_busy[i] <= 1'b1;
                end
                if (s_axilite_bvalid[i] && s_axilite_bready[i]) begin
                    si_wr_busy[i] <= 1'b0;
                end
                if (s_axilite_arvalid[i] && s_axilite_arready[i]) begin
                    si_rd_busy[i] <= 1'b1;
                end
                if (s_axilite_rvalid[i] && s_axilite_rready[i]) begin
                    si_rd_busy[i] <= 1'b0;
                end
            end
            for (int j = 0; j < NUM_MI_E; j++) begin
                automatic logic aw_fire = mi_axilite_awvalid[j] && mi_axilite_awready[j];
                automatic logic w_fire  = mi_axilite_wvalid[j]  && mi_axilite_wready[j];
                if (!wr_busy[j]) begin
                    if (|aw_gnt[j]) begin
                        wr_busy[j]  <= 1'b1;
                        wr_owner[j] <= aw_idx[j];
                        aw_done[j]  <= aw_fire;
                        w_done[j]   <= w_fire;
                        aw_rr[j]    <= (int'(aw_idx[j]) + 1 >= NUM_SI) ? '0 : aw_idx[j] + 1'b1;
                    end
                end else begin
                    if (aw_fire) begin
                        aw_done[j] <= 1'b1;
                    end
                    if (w_fire) begin
                        w_done[j] <= 1'b1;
                    end
                    if (resp_ready[j] && mi_axilite_bvalid[j] && mi_axilite_bready[j]) begin
                        wr_busy[j] <= 1'b0;
                        aw_done[j] <= 1'b0;
                        w_done[j]  <= 1'b0;
                    end
                end
                if (mi_axilite_arvalid[j] && mi_axilite_arready[j]) begin
                    rd_st[j]    <= 1'b1;
                    rd_owner[j] <= ar_idx[j];
                    ar_rr[j]    <= (int'(ar_idx[j]) + 1 >= NUM_SI) ? '0 : ar_idx[j] + 1'b1;
                end
                if (rd_st[j] && mi_axilite_rvalid[j] && mi_axilite_rready[j]) begin
                    rd_st[j] <= 1'b0;
                end
                if (mi_axilite_arvalid[j] && !mi_axilite_arready[j]) begin
                    ar_lock[j]     <= 1'b1;
                    ar_lock_idx[j] <= ar_idx[j];
                end else begin
                    ar_lock[j] <= 1'b0;
                end
            end
        end
    end

endmodule
