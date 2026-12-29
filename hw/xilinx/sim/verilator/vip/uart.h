// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: UART 8N1 VIP for the Verilator testbench, one call per testbench time step.
//              UartRx decodes uart_tx_o, sampling each bit at the middle of its period;
//              UartTx serialises a string onto uart_rx_i. The bit period, in time
//              steps, comes from the uartlite configuration (sim.mk).

#ifndef SIMPLYV_UART_H
#define SIMPLYV_UART_H

#include <cstddef>
#include <cstdint>
#include <string>

class UartRx {
public:
    explicit UartRx(long steps_per_bit);

    // Feed the current level of the line
    void sample(uint8_t line);

    // Characters received so far
    const std::string& captured() const;

private:
    enum State { IDLE, START, DATA, STOP };
    const long  spb_;
    State       state_ = IDLE;
    long        ctr_ = 0;
    int         bit_ = 0;
    uint8_t     byte_ = 0;
    uint8_t     prev_ = 1;
    std::string captured_;
};

class UartTx {
public:
    explicit UartTx(long steps_per_bit);

    // Queue a string for transmission
    void send(const std::string& s);

    // Level to drive for this time step
    uint8_t step();

private:
    const long  spb_;
    std::string data_;
    size_t      idx_ = 0;
    long        ctr_ = 0;
};

#endif // SIMPLYV_UART_H
