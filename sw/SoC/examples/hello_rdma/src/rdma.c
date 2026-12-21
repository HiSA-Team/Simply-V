// Author: Manuel Maddaluno <manuel.maddaluno@unina.it>
// Description:
//  This file implements the functions to adoperate the RDMA RoCEv2 engine

#include "simplyv.h"
#include "rdma.h"

#define RDMA_POLL_TIMEOUT    100000u

static size_t put_be(uint8_t* buf, uint64_t value, size_t bytes)
{
    for (size_t i = 0; i < bytes; i++) {
        buf[i] = (uint8_t)(value >> (8u * (bytes - 1u - i)));
    }
    return bytes;
}

void rdma_config(uintptr_t baseaddr, const rdma_node_t* local)
{
    uint32_t mac_lo = ((uint32_t)local->mac[2] << 24) | ((uint32_t)local->mac[3] << 16) |
                      ((uint32_t)local->mac[4] << 8)  |  (uint32_t)local->mac[5];
    uint32_t mac_hi = ((uint32_t)local->mac[0] << 8)  |  (uint32_t)local->mac[1];

    iowrite32(baseaddr + RDMA_MAC_LO_REG, mac_lo);
    iowrite32(baseaddr + RDMA_MAC_HI_REG, mac_hi);
    iowrite32(baseaddr + RDMA_IP_REG, local->ip);
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_CLEAR_ARP);
}

size_t rdma_cm_frame(uint8_t* frame, const rdma_node_t* engine, const rdma_node_t* peer, const rdma_cm_req_t* req)
{
    size_t n = 0;
    uint32_t sum = 0;
    uint8_t qp_info_valid = (req->req_type != RDMA_CM_REQ_NULL) ? 1u : 0u;
    uint8_t txmeta_valid  = (req->req_type == RDMA_CM_REQ_NULL) ? 1u : 0u;

    // Ethernet header: from the peer to the engine
    for (size_t i = 0; i < 6; i++) frame[n++] = engine->mac[i];
    for (size_t i = 0; i < 6; i++) frame[n++] = peer->mac[i];
    n += put_be(&frame[n], 0x0800, 2);

    // IPv4 header (no options, don't fragment, TTL 64, UDP)
    size_t ip_start = n;
    n += put_be(&frame[n], 0x4500, 2);
    n += put_be(&frame[n], 20u + 8u + RDMA_CM_PAYLOAD_BYTES, 2);
    n += put_be(&frame[n], 0x0000, 2);
    n += put_be(&frame[n], 0x4000, 2);
    n += put_be(&frame[n], 0x4011, 2);
    n += put_be(&frame[n], 0x0000, 2);  // Checksum, computed below
    n += put_be(&frame[n], peer->ip, 4);
    n += put_be(&frame[n], engine->ip, 4);
    for (size_t i = ip_start; i < ip_start + 20u; i += 2) {
        sum += ((uint32_t)frame[i] << 8) | (uint32_t)frame[i + 1];
    }
    sum = (sum & 0xFFFFu) + (sum >> 16);
    sum = (sum & 0xFFFFu) + (sum >> 16);
    put_be(&frame[ip_start + 10u], (~sum) & 0xFFFFu, 2);

    // UDP header (no checksum): the CM requires the UDP length of a 64-byte payload
    n += put_be(&frame[n], RDMA_CM_REPLY_UDP_PORT, 2);
    n += put_be(&frame[n], RDMA_CM_UDP_PORT, 2);
    n += put_be(&frame[n], 8u + RDMA_CM_PAYLOAD_BYTES, 2);
    n += put_be(&frame[n], 0x0000, 2);

    // CM payload (big endian), "local" is the peer and "remote" is the engine
    frame[n++] = (uint8_t)((req->req_type << 1) | qp_info_valid);   //  0: {ack_type, ack_valid, req_type, qp_info_valid}
    n += put_be(&frame[n], req->peer_qpn & 0xFFFFFFu, 4);           //  1: local QPN
    n += put_be(&frame[n], 0, 4);                                   //  5: local PSN
    n += put_be(&frame[n], req->peer_r_key, 4);                     //  9: local r_key
    n += put_be(&frame[n], req->peer_addr, 8);                      // 13: local base address
    n += put_be(&frame[n], peer->ip, 4);                            // 21: local IP
    n += put_be(&frame[n], req->qpn & 0xFFFFFFu, 4);                // 25: remote QPN
    n += put_be(&frame[n], 0, 4);                                   // 29: remote PSN
    n += put_be(&frame[n], 0, 4);                                   // 33: remote r_key
    n += put_be(&frame[n], 0, 8);                                   // 37: remote base address
    n += put_be(&frame[n], engine->ip, 4);                          // 45: remote IP
    n += put_be(&frame[n], RDMA_CM_REPLY_UDP_PORT, 2);              // 49: listening port
    frame[n++] = (uint8_t)((1u << 3) | ((req->start ? 1u : 0u) << 1) | txmeta_valid); // 51: {WRITE, immediate, start, valid}
    n += put_be(&frame[n], req->length, 4);                         // 52: RDMA length
    n += put_be(&frame[n], req->n_transfers, 4);                    // 56: number of transfers
    n += put_be(&frame[n], 0, 4);                                   // 60: frequency (0: back to back)

    return n;
}

int rdma_inject(uintptr_t baseaddr, const uint8_t* frame, size_t size)
{
    if (frame == 0 || size == 0u || size > RDMA_INJ_BUF_BYTES) {
        return SIMPLYV_ERROR;
    }

    // Wait for a previous injection
    uint32_t timeout = RDMA_POLL_TIMEOUT;
    while ((ioread32(baseaddr + RDMA_STATUS_REG) & RDMA_STATUS_INJ_BUSY) && (timeout > 0u)) {
        timeout--;
    }
    if (timeout == 0u) {
        return SIMPLYV_ERROR;
    }

    // Byte n of the frame is byte (n % 4) of word (n / 4)
    for (size_t i = 0; i < size; i += 4) {
        uint32_t word = 0;
        for (size_t b = 0; (b < 4u) && (i + b < size); b++) {
            word |= ((uint32_t)frame[i + b]) << (8u * b);
        }
        iowrite32(baseaddr + RDMA_INJ_BUF + i, word);
    }
    iowrite32(baseaddr + RDMA_INJ_LEN_REG, (uint32_t)size);
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_INJECT);

    return SIMPLYV_OK;
}

int rdma_qp_spy(uintptr_t baseaddr, uint32_t qpn, rdma_qp_info_t* info)
{
    iowrite32(baseaddr + RDMA_SPY_QPN_REG, qpn);
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_QP_SPY);

    // Only the QPNs handled by the engine produce a snapshot
    uint32_t timeout = RDMA_POLL_TIMEOUT;
    while (((ioread32(baseaddr + RDMA_STATUS_REG) & RDMA_STATUS_SPY_VALID) == 0u) && (timeout > 0u)) {
        timeout--;
    }
    if (timeout == 0u) {
        return SIMPLYV_ERROR;
    }

    uint32_t state = ioread32(baseaddr + RDMA_SPY_STATE_REG);
    info->state         = state & 0x7u;
    info->syndrome      = (state >> 8) & 0xFFu;
    info->loc_qpn       = ioread32(baseaddr + RDMA_SPY_LOC_QPN_REG);
    info->rem_qpn       = ioread32(baseaddr + RDMA_SPY_REM_QPN_REG);
    info->loc_psn       = ioread32(baseaddr + RDMA_SPY_LOC_PSN_REG);
    info->rem_psn       = ioread32(baseaddr + RDMA_SPY_REM_PSN_REG);
    info->rem_acked_psn = ioread32(baseaddr + RDMA_SPY_REM_ACKED_PSN_REG);
    info->rem_ip        = ioread32(baseaddr + RDMA_SPY_REM_IP_REG);

    return SIMPLYV_OK;
}

int rdma_engine_reset(uintptr_t baseaddr)
{
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_ENGINE_RESET);

    uint32_t timeout = RDMA_POLL_TIMEOUT;
    while ((ioread32(baseaddr + RDMA_STATUS_REG) & RDMA_STATUS_ENGINE_RESET) && (timeout > 0u)) {
        timeout--;
    }
    return (timeout == 0u) ? SIMPLYV_ERROR : SIMPLYV_OK;
}

int rdma_rxbuf_clear(uintptr_t baseaddr)
{
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_RXBUF_CLEAR);

    uint32_t timeout = RDMA_POLL_TIMEOUT;
    while ((ioread32(baseaddr + RDMA_STATUS_REG) & RDMA_STATUS_RXBUF_BUSY) && (timeout > 0u)) {
        timeout--;
    }
    return (timeout == 0u) ? SIMPLYV_ERROR : SIMPLYV_OK;
}

uint32_t rdma_rxbuf_read(uintptr_t baseaddr, uint32_t byte_offset)
{
    return ioread32(baseaddr + RDMA_RXBUF_BASE + (byte_offset & ~0x3u));
}

void rdma_txbuf_write(uintptr_t baseaddr, uint32_t byte_offset, uint32_t value)
{
    iowrite32(baseaddr + RDMA_TXBUF_BASE + (byte_offset & ~0x3u), value);
}

uint32_t rdma_txbuf_read(uintptr_t baseaddr, uint32_t byte_offset)
{
    // The buffer window reads the TX buffer only while TX_CFG[8] is set: set it, read, restore the RX buffer
    uint32_t cfg = ioread32(baseaddr + RDMA_TX_CFG_REG);
    iowrite32(baseaddr + RDMA_TX_CFG_REG, cfg | RDMA_TX_CFG_TXBUF_READ);
    uint32_t value = ioread32(baseaddr + RDMA_TXBUF_BASE + (byte_offset & ~0x3u));
    iowrite32(baseaddr + RDMA_TX_CFG_REG, cfg & ~RDMA_TX_CFG_TXBUF_READ);
    return value;
}

int rdma_tx_source(uintptr_t baseaddr, uint32_t qpn, uint32_t source)
{
    if ((qpn < RDMA_FIRST_QPN) || (qpn >= RDMA_FIRST_QPN + RDMA_N_QUEUE_PAIRS)) {
        return SIMPLYV_ERROR;
    }

    uint32_t cfg = ioread32(baseaddr + RDMA_TX_CFG_REG);
    if (source == RDMA_TX_SRC_PORTS) {
        cfg |= RDMA_TX_CFG_QP_SRC(qpn);
    }
    else {
        cfg &= ~RDMA_TX_CFG_QP_SRC(qpn);
    }
    iowrite32(baseaddr + RDMA_TX_CFG_REG, cfg);

    return SIMPLYV_OK;
}

static int rdma_post(uintptr_t baseaddr, uint32_t qpn, uint32_t local_off, uint32_t len, uint64_t remote_off,
                     int imm_en, uint32_t imm)
{
    if ((qpn < RDMA_FIRST_QPN) || (qpn >= RDMA_FIRST_QPN + RDMA_N_QUEUE_PAIRS) || (len == 0) ||
        ((len % RDMA_TX_LEN_MULTIPLE) != 0) || (len > RDMA_TXBUF_BYTES) || (local_off > RDMA_TXBUF_BYTES - len) ||
        ((local_off % RDMA_TXBUF_ALIGN) != 0)) {
        return SIMPLYV_ERROR;
    }
    if (RDMA_TX_STATUS_FREE(ioread32(baseaddr + RDMA_TX_STATUS_REG)) == 0) {
        return SIMPLYV_ERROR;
    }

    // The TX_DESC_* registers keep their values: the write of TX_DESC_POST posts them
    iowrite32(baseaddr + RDMA_TX_DESC_LOCAL_REG, local_off);
    iowrite32(baseaddr + RDMA_TX_DESC_LEN_REG, len);
    iowrite32(baseaddr + RDMA_TX_DESC_REMOTE_LO_REG, (uint32_t)remote_off);
    iowrite32(baseaddr + RDMA_TX_DESC_REMOTE_HI_REG, (uint32_t)(remote_off >> 32));
    if (imm_en) {
        iowrite32(baseaddr + RDMA_TX_DESC_IMM_REG, imm);
    }
    iowrite32(baseaddr + RDMA_TX_DESC_POST_REG, qpn | (imm_en ? RDMA_TX_POST_IMM : 0u));

    return SIMPLYV_OK;
}

int rdma_post_write(uintptr_t baseaddr, uint32_t qpn, uint32_t local_off, uint32_t len, uint64_t remote_off)
{
    return rdma_post(baseaddr, qpn, local_off, len, remote_off, 0, 0);
}

int rdma_post_write_imm(uintptr_t baseaddr, uint32_t qpn, uint32_t local_off, uint32_t len, uint64_t remote_off,
                        uint32_t imm)
{
    return rdma_post(baseaddr, qpn, local_off, len, remote_off, 1, imm);
}

void rdma_tx_stats(uintptr_t baseaddr, rdma_tx_stats_t* stats)
{
    uint32_t status = ioread32(baseaddr + RDMA_TX_STATUS_REG);

    stats->posted     = ioread32(baseaddr + RDMA_TX_POSTED_REG);
    stats->consumed   = ioread32(baseaddr + RDMA_TX_CONSUMED_REG);
    stats->errors     = ioread32(baseaddr + RDMA_TX_ERRORS_REG);
    stats->free_slots = RDMA_TX_STATUS_FREE(status);
    stats->busy       = (status & RDMA_TX_STATUS_BUSY) ? 1u : 0u;
    stats->last_error = RDMA_TX_STATUS_ERROR(status);
}

int rdma_tx_wait_idle(uintptr_t baseaddr)
{
    for (uint32_t t = 0; t < RDMA_POLL_TIMEOUT; t++) {
        if ((ioread32(baseaddr + RDMA_TX_STATUS_REG) & RDMA_TX_STATUS_BUSY) == 0) {
            return SIMPLYV_OK;
        }
    }
    return SIMPLYV_ERROR;
}

int rdma_resp_mr(uintptr_t baseaddr, const rdma_mr_t* mr)
{
    if (mr->index >= RDMA_N_MR) {
        return SIMPLYV_ERROR;
    }

    // Invalid while it changes, valid last
    iowrite32(baseaddr + RDMA_RESP_MR_REG(mr->index, RDMA_RESP_MR_CTRL), 0);
    iowrite32(baseaddr + RDMA_RESP_MR_REG(mr->index, RDMA_RESP_MR_BASE_LO), (uint32_t)mr->base);
    iowrite32(baseaddr + RDMA_RESP_MR_REG(mr->index, RDMA_RESP_MR_BASE_HI), (uint32_t)(mr->base >> 32));
    iowrite32(baseaddr + RDMA_RESP_MR_REG(mr->index, RDMA_RESP_MR_LEN), mr->length);
    iowrite32(baseaddr + RDMA_RESP_MR_REG(mr->index, RDMA_RESP_MR_CTRL),
              ((uint32_t)mr->pd << 16) | ((uint32_t)mr->key << 8) |
              (mr->perms & (RDMA_MR_REMOTE_WRITE | RDMA_MR_REMOTE_READ)) | RDMA_MR_VALID);

    return SIMPLYV_OK;
}

int rdma_set_access(uintptr_t baseaddr, uint32_t index, uint32_t perms)
{
    if (index >= RDMA_N_MR) {
        return SIMPLYV_ERROR;
    }

    // One write of MR_CTRL, then the fence
    uint32_t ctrl = ioread32(baseaddr + RDMA_RESP_MR_REG(index, RDMA_RESP_MR_CTRL));
    ctrl &= ~(RDMA_MR_REMOTE_WRITE | RDMA_MR_REMOTE_READ);
    ctrl |= perms & (RDMA_MR_REMOTE_WRITE | RDMA_MR_REMOTE_READ);
    iowrite32(baseaddr + RDMA_RESP_MR_REG(index, RDMA_RESP_MR_CTRL), ctrl);
    iowrite32(baseaddr + RDMA_RESP_FENCE_REG, 1);
    for (uint32_t t = 0; t < RDMA_POLL_TIMEOUT; t++) {
        if (ioread32(baseaddr + RDMA_RESP_FENCE_REG) & 1u) {
            return SIMPLYV_OK;
        }
    }
    return SIMPLYV_ERROR;
}

int rdma_resp_qp(uintptr_t baseaddr, const rdma_resp_qp_t* qp)
{
    if ((qp->qpn < RDMA_FIRST_QPN) || (qp->qpn >= RDMA_FIRST_QPN + RDMA_N_QUEUE_PAIRS)) {
        return SIMPLYV_ERROR;
    }
    uint32_t i = qp->qpn - RDMA_FIRST_QPN;

    // Invalid while it changes, valid last (it also loads the start PSN as expected PSN)
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_CTRL), 0);
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_REM_QPN), qp->rem_qpn & 0xFFFFFFu);
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_REM_IP), qp->rem_ip);
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_START_PSN), qp->start_psn & 0xFFFFFFu);
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_PD), qp->pd);
    iowrite32(baseaddr + RDMA_RESP_QP_REG(i, RDMA_RESP_QP_CTRL), 1);

    return SIMPLYV_OK;
}

void rdma_resp_enable(uintptr_t baseaddr, int enable)
{
    iowrite32(baseaddr + RDMA_RESP_CTRL_REG, enable ? 1u : 0u);
}

void rdma_resp_stats(uintptr_t baseaddr, rdma_resp_stats_t* stats)
{
    stats->write_pkts   = ioread32(baseaddr + RDMA_RESP_CNT_WRITE_PKTS_REG);
    stats->write_bytes  = ioread32(baseaddr + RDMA_RESP_CNT_WRITE_BYTES_REG);
    stats->acks         = ioread32(baseaddr + RDMA_RESP_CNT_ACK_REG);
    stats->naks         = ioread32(baseaddr + RDMA_RESP_CNT_NAK_REG);
    stats->dups         = ioread32(baseaddr + RDMA_RESP_CNT_DUP_REG);
    stats->drops        = ioread32(baseaddr + RDMA_RESP_CNT_DROP_REG);
    stats->dma_errors   = ioread32(baseaddr + RDMA_RESP_CNT_DMA_ERR_REG);
    stats->last_nak     = ioread32(baseaddr + RDMA_RESP_LAST_NAK_REG);
    stats->last_nak_qpn = ioread32(baseaddr + RDMA_RESP_LAST_NAK_QPN_REG);
}

void rdma_perf_config(uintptr_t baseaddr, uint32_t cfg)
{
    iowrite32(baseaddr + RDMA_PERF_CFG_REG, cfg);
}

void rdma_perf_clear(uintptr_t baseaddr)
{
    iowrite32(baseaddr + RDMA_CTRL_REG, RDMA_CTRL_PERF_CLEAR);
}

uint32_t rdma_perf_cycles(uintptr_t baseaddr)
{
    return ioread32(baseaddr + RDMA_PERF_CYCLES_REG);
}

void rdma_perf_read(uintptr_t baseaddr, rdma_perf_t* perf)
{
    perf->status     = ioread32(baseaddr + RDMA_PERF_STATUS_REG);
    perf->req_count  = ioread32(baseaddr + RDMA_PERF_REQ_COUNT_REG);
    perf->req_first  = ioread32(baseaddr + RDMA_PERF_REQ_FIRST_REG);
    perf->req_last   = ioread32(baseaddr + RDMA_PERF_REQ_LAST_REG);
    perf->rsp_count  = ioread32(baseaddr + RDMA_PERF_RSP_COUNT_REG);
    perf->rsp_first  = ioread32(baseaddr + RDMA_PERF_RSP_FIRST_REG);
    perf->rsp_last   = ioread32(baseaddr + RDMA_PERF_RSP_LAST_REG);
    perf->nak_count  = ioread32(baseaddr + RDMA_PERF_NAK_COUNT_REG);
    perf->lat_count  = ioread32(baseaddr + RDMA_PERF_LAT_COUNT_REG);
    perf->lat_min    = ioread32(baseaddr + RDMA_PERF_LAT_MIN_REG);
    perf->lat_max    = ioread32(baseaddr + RDMA_PERF_LAT_MAX_REG);
    perf->lat_sum_lo = ioread32(baseaddr + RDMA_PERF_LAT_SUM_LO_REG);
    perf->lat_sum_hi = ioread32(baseaddr + RDMA_PERF_LAT_SUM_HI_REG);
}
