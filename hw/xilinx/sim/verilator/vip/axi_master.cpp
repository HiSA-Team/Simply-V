// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: AXI4 master VIP of the Verilator testbench (see axi_master.h).
//              Handshakes are sampled before the clock edge.

#include "axi_master.h"

AxiMaster::AxiMaster(Vsimplyv_sim_wrapper& top, std::function<void()> tick) : top_(top), tick_(tick) {
    top_.jtag_axi_awvalid  = 0;
    top_.jtag_axi_wvalid   = 0;
    top_.jtag_axi_bready   = 0;
    top_.jtag_axi_arvalid  = 0;
    top_.jtag_axi_rready   = 0;
    top_.jtag_axi_awid     = 0;
    top_.jtag_axi_arid     = 0;
    top_.jtag_axi_awlen    = 0;
    top_.jtag_axi_arlen    = 0;
    top_.jtag_axi_awsize   = 2;
    top_.jtag_axi_arsize   = 2;
    top_.jtag_axi_awburst  = 1;
    top_.jtag_axi_arburst  = 1;
    top_.jtag_axi_awlock   = 0;
    top_.jtag_axi_awcache  = 0;
    top_.jtag_axi_awprot   = 0;
    top_.jtag_axi_awqos    = 0;
    top_.jtag_axi_awregion = 0;
    top_.jtag_axi_arlock   = 0;
    top_.jtag_axi_arcache  = 0;
    top_.jtag_axi_arprot   = 0;
    top_.jtag_axi_arqos    = 0;
    top_.jtag_axi_arregion = 0;
    top_.jtag_axi_wstrb    = 0xf;
    top_.jtag_axi_wlast    = 1;
}

// AW and W are raised together: a slave may wait for both valids
void AxiMaster::write(uint64_t addr, uint32_t data) {
    top_.jtag_axi_awaddr  = addr;
    top_.jtag_axi_wdata   = data;
    top_.jtag_axi_awvalid = 1;
    top_.jtag_axi_wvalid  = 1;
    while (top_.jtag_axi_awvalid || top_.jtag_axi_wvalid) {
        top_.eval();
        const bool aw = top_.jtag_axi_awready;
        const bool w  = top_.jtag_axi_wready;
        tick_();
        if (aw) {
            top_.jtag_axi_awvalid = 0;
        }
        if (w) {
            top_.jtag_axi_wvalid = 0;
        }
    }
    top_.jtag_axi_bready = 1;
    for (bool b = false; !b; ) {
        top_.eval();
        b = top_.jtag_axi_bvalid;
        err_ |= b && (top_.jtag_axi_bresp & 2);
        tick_();
    }
    top_.jtag_axi_bready = 0;
}

void AxiMaster::load(uint64_t base, const std::vector<uint8_t>& image) {
    for (size_t i = 0; i < image.size(); i += 4) {
        uint32_t w = 0;
        for (size_t b = 0; b < 4 && i + b < image.size(); ++b) {
            w |= uint32_t(image[i + b]) << (8 * b);
        }
        write(base + i, w);
    }
}

bool AxiMaster::error() const {
    return err_;
}
