// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: AXI4 master VIP on the jtag_axi_* port of the simulation wrapper (the
//              JTAG2AXI master on the FPGA): 32-bit single-beat INCR writes,
//              one outstanding, ID 0. Calls are blocking and advance time only
//              through the testbench tick(), one period of the main clock.

#ifndef SIMPLYV_AXI_MASTER_H
#define SIMPLYV_AXI_MASTER_H

#include "Vsimplyv_sim_wrapper.h"

#include <cstdint>
#include <functional>
#include <vector>

class AxiMaster {
public:
    AxiMaster(Vsimplyv_sim_wrapper& top, std::function<void()> tick);

    // One write of a 32-bit word
    void write(uint64_t addr, uint32_t data);

    // Same transactions as jtag2axi_load_binary.tcl: one little-endian word per write,
    // ascending addresses, the tail zero-padded to a word
    void load(uint64_t base, const std::vector<uint8_t>& image);

    // A write got an error response
    bool error() const;

private:
    Vsimplyv_sim_wrapper& top_;
    std::function<void()> tick_;
    bool                  err_ = false;
};

#endif // SIMPLYV_AXI_MASTER_H
