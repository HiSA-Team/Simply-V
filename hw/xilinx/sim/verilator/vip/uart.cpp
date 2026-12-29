// Author: Salvatore Bramante <salvatore.bramante@imtlucca.it>
// Description: UART 8N1 VIP of the Verilator testbench (see uart.h).

#include "uart.h"

UartRx::UartRx(long steps_per_bit) : spb_(steps_per_bit) {}

void UartRx::sample(uint8_t line) {
    line &= 1;
    switch (state_) {
    case IDLE:
        if (prev_ && !line) {
            state_ = START;
            ctr_ = 0;
        }
        break;
    case START:
        // Confirm the start bit at mid-bit
        if (++ctr_ >= spb_ / 2) {
            state_ = line ? IDLE : DATA;
            ctr_ = 0;
            bit_ = 0;
            byte_ = 0;
        }
        break;
    case DATA:
        if (++ctr_ >= spb_) {
            ctr_ = 0;
            byte_ |= uint8_t(line << bit_);
            if (++bit_ == 8) {
                state_ = STOP;
            }
        }
        break;
    case STOP:
        if (++ctr_ >= spb_) {
            captured_.push_back(char(byte_));
            state_ = IDLE;
        }
        break;
    }
    prev_ = line;
}

const std::string& UartRx::captured() const {
    return captured_;
}

UartTx::UartTx(long steps_per_bit) : spb_(steps_per_bit) {}

void UartTx::send(const std::string& s) {
    data_ += s;
}

// Start bit, 8 data bits LSB first, stop bit
uint8_t UartTx::step() {
    if (idx_ >= data_.size()) {
        return 1;
    }
    const long bit = ctr_ / spb_;
    const uint8_t level = bit == 0 ? 0 : bit <= 8 ? (uint8_t(data_[idx_]) >> (bit - 1)) & 1 : 1;
    if (++ctr_ == 10 * spb_) {
        ctr_ = 0;
        ++idx_;
    }
    return level;
}
