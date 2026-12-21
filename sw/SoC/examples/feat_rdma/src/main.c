// Author: Manuel Maddaluno <manuel.maddaluno@unina.it>
// Description:
//  Board-to-board test of the multi-packet RDMA WRITE and of the access permissions of the RDMA RoCEv2 engine in the
//  CMAC subsystem (two boards connected through QSFP0).
//  Board A (ROLE=TX, default) lowers its PMTU to 512 bytes and sends three messages of MSG_BYTES (2048 bytes, i.e.
//  FIRST, MIDDLE, MIDDLE, LAST) on one QP, each one with its own data pattern and to its own area of the RX buffer of
//  board B. Board B (ROLE=RX) changes the remote permissions of its memory region between the messages:
//    1. write allowed: the responder stages the packets and writes the whole message at the LAST; 4 ACK;
//    2. write removed (rdma_set_access): FIRST and MIDDLE are staged and acknowledged, the LAST is refused with a NAK
//       remote access error (0x62) and nothing is written. The refused request is consumed (expected PSN + 1, one
//       refused request in QP_MSN) and the QP of board A stays in RTS;
//    3. write given back: the same QP of board A writes again.
//  The boards have no control channel: board B follows its responder counters (a message written or a NAK sent starts
//  its next step), board A waits PHASE_GAP_MS between two messages, the time for board B to check and change the
//  permissions.
//  Build with: make ROLE=TX (board A) or make ROLE=RX (board B). Run board B first, then board A; to repeat the
//  test, restart both (both reset their engine at start, so the first QP of board A is always QPN 256 and board B
//  expects PSN 0 again).
//  Expected: both boards print only "OK:" lines and end with "PASS".
//  Board A: after message n (1 to 3) QP in RTS, acked PSN 4n - 1, 4n WRITE sent and 4n ACK/NAK received (no
//  retransmission), 1 NAK from message 2 on.
//  Board B: 4 / 7 / 11 WRITE packets, 2048 / 2048 / 4096 bytes written, 4 / 7 / 11 ACK, 0 / 1 / 1 NAK, last NAK 0x62
//  with PSN 7, 1 refused request, expected PSN 4 / 8 / 12; areas 1 and 3 hold their pattern, area 2 stays zero.

#include "simplyv.h"
#include "rdma.h"
#include <stdint.h>

// CMAC Base Address
#define CMAC_BASEADDR   ((uintptr_t)_peripheral_CMAC_CSR_start)
// RDMA register offsets in rdma.h already include +0x10000.
#define RDMA_BASEADDR   ((uintptr_t)_peripheral_CMAC_CSR_start)

// Board A: sends the RDMA WRITE
#define BOARD_A_MAC     { 0x00, 0x0A, 0x35, 0xDE, 0xAD, 0x01 }
#define BOARD_A_IP      RDMA_IPV4(22, 1, 212, 10)
// Board B: receives the RDMA WRITE
#define BOARD_B_MAC     { 0x00, 0x0A, 0x35, 0xDE, 0xAD, 0x02 }
#define BOARD_B_IP      RDMA_IPV4(22, 1, 212, 11)

// PMTU of board A (NET_CFG[18:16], bytes = 256 << code) and messages: MSG_BYTES in MSG_PACKETS packets, at most the
// stage FIFO of a responder QP (RESP_STAGE_BYTES, 8192). FIRST and MIDDLE carry PMTU bytes, a multiple of 64 as the
// responder requires.
#define NET_CFG_PMTU_SHIFT  16u
#define NET_CFG_PMTU_MASK   (0x7u << NET_CFG_PMTU_SHIFT)
#define PMTU_CODE           1u
#define PMTU_BYTES          (256u << PMTU_CODE)
#define MSG_BYTES           2048u
#define MSG_WORDS           (MSG_BYTES / 4u)
#define MSG_PACKETS         (MSG_BYTES / PMTU_BYTES)
#define N_MSG               3u
// Message m (0 to N_MSG - 1): TX buffer offset on board A (multiple of 64, RDMA_TXBUF_ALIGN), offset in the memory
// region of board B (multiple of 64: RESP_ALIGNED_WRITES = 1), data word i (never zero)
#define TXBUF_OFFSET(m)     ((m) * MSG_BYTES)
#define PEER_OFFSET(m)      ((m) * 0x1000u)
#define MSG_WORD(m, i)      (0x5EED0000u | (((m) + 1u) << 12) | (i))
// Message refused by board B (write permission removed)
#define MSG_REFUSED         1u

// Responder of board B: memory region over the whole RX buffer, protection domain shared with the QP
#define RX_MR_INDEX         0u
#define RX_MR_KEY           0x5Au
#define RX_PD               1u
// Remote QP and memory as seen by board A: responder QP of board B, R_Key of its memory region,
// virtual address = offset in the memory region
#define PEER_QPN            RDMA_FIRST_QPN
#define PEER_R_KEY          RDMA_R_KEY(RX_MR_INDEX, RX_MR_KEY)
#define PEER_ADDR           0x0u
// QPN of board A (first QP opened after the engine reset), accepted by the responder of board B
#define BOARD_A_QPN         RDMA_FIRST_QPN
#define NAK_REM_ACCESS      0x62u

// Busy wait (approximate, main clock at 100 MHz) and timeouts
#define LOOPS_PER_MS        10000u
#define LINK_PRINT_MS       2000u
#define CYCLES_PER_MS       (RDMA_CLOCK_HZ / 1000u)
#define START_DELAY_MS      500u    // board A: before the first message (board B sets up its responder)
#define PHASE_GAP_MS        3000u   // board A: between two messages (board B checks and changes the permissions)
#define RSP_TIMEOUT_MS      1000u   // board A: ACK/NAK of a message
#define SETTLE_MS           10u     // both: after the event waited for, before reading the counters
#define RX_POLL_MS          10u     // board B: period of the counter polling
#define RX_TIMEOUT_MS       20000u  // board B: next message of board A (the first one is waited without timeout)

static uint32_t errors;

static void delay_ms(uint32_t ms)
{
  for (volatile uint32_t i = 0; i < ms * LOOPS_PER_MS; i++);
}

static void print_ip(uint32_t ip)
{
  printf("%u.%u.%u.%u", (unsigned)(ip >> 24), (unsigned)((ip >> 16) & 0xFF), (unsigned)((ip >> 8) & 0xFF), (unsigned)(ip & 0xFF));
}

static void print_qp(const rdma_qp_info_t* qp)
{
  printf("  QP %lu: state %lu, syndrome 0x%02lx, remote QPN 0x%lx, remote IP ", (unsigned long)qp->loc_qpn,
         (unsigned long)qp->state, (unsigned long)qp->syndrome, (unsigned long)qp->rem_qpn);
  print_ip(qp->rem_ip);
  printf(", local PSN %lu, remote PSN %lu, acked PSN %lu\n\r", (unsigned long)qp->loc_psn,
         (unsigned long)qp->rem_psn, (unsigned long)qp->rem_acked_psn);
}

// Print the result of a check and count the failures
static void check(int ok, const char* what)
{
  printf("%s %s\n\r", ok ? "OK:" : "ERROR:", what);
  if (!ok) {
    errors++;
  }
}

static void print_summary(const char* board)
{
  if (errors == 0u) {
    printf("\n\rfeat_rdma %s: PASS\n\r", board);
  } else {
    printf("\n\rfeat_rdma %s: FAIL (%lu errors)\n\r", board, (unsigned long)errors);
  }
}

// Initialize the CMAC and wait for the link (RX aligned)
// NOTE: the link comes up only once the peer CMAC is initialized too (TX enabled, same RS-FEC setting),
//       so wait without timeout: board B is started first and waits here for board A
static void cmac_link_up()
{
  printf("Initializing the CMAC...\n\r");
  xlnx_cmac_init(CMAC_BASEADDR);

  uint32_t status = xlnx_cmac_rx_status(CMAC_BASEADDR);
  for (uint32_t ms = 0; (status & CMAC_STAT_RX_STATUS) == 0u; ms += 10) {
    if ((ms % LINK_PRINT_MS) == 0u) {
      printf("Waiting for the link, i.e. for the peer CMAC (STAT_RX_STATUS 0x%08lx)...\n\r", (unsigned long)status);
    }
    delay_ms(10);
    status = xlnx_cmac_rx_status(CMAC_BASEADDR);
  }
  printf("CMAC link up (STAT_RX_STATUS 0x%08lx)\n\r", (unsigned long)status);
}

////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Board A
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

// Set the PMTU of the engine, return the previous NET_CFG
static uint32_t set_pmtu(uint32_t code)
{
  uint32_t cfg = ioread32(RDMA_BASEADDR + RDMA_NET_CFG_REG);
  iowrite32(RDMA_BASEADDR + RDMA_NET_CFG_REG, (cfg & ~NET_CFG_PMTU_MASK) | (code << NET_CFG_PMTU_SHIFT));
  return cfg;
}

// Open a QP toward board B (the engine moves it to RTS) and return its QPN, 0 if no QP is in RTS
static uint32_t tx_open_qp(const rdma_node_t* engine, const rdma_node_t* peer)
{
  uint8_t frame[RDMA_CM_FRAME_BYTES];
  rdma_cm_req_t req = { 0 };
  rdma_qp_info_t qp;

  req.req_type   = RDMA_CM_REQ_OPEN_QP;
  req.peer_qpn   = PEER_QPN;
  req.peer_r_key = PEER_R_KEY;
  req.peer_addr  = PEER_ADDR;
  size_t frame_size = rdma_cm_frame(frame, engine, peer, &req);
  if (rdma_inject(RDMA_BASEADDR, frame, frame_size) != SIMPLYV_OK) {
    printf("ERROR: injection failed\n\r");
    return 0;
  }
  delay_ms(1);

  for (uint32_t i = 0; i < RDMA_N_QUEUE_PAIRS; i++) {
    if ((rdma_qp_spy(RDMA_BASEADDR, RDMA_FIRST_QPN + i, &qp) == SIMPLYV_OK) && (qp.state == RDMA_QP_STATE_RTS) &&
        (qp.rem_qpn == PEER_QPN) && (qp.rem_ip == peer->ip)) {
      print_qp(&qp);
      return RDMA_FIRST_QPN + i;
    }
  }

  printf("ERROR: no QP in RTS (STATUS 0x%08lx)\n\r", (unsigned long)ioread32(RDMA_BASEADDR + RDMA_STATUS_REG));
  for (uint32_t i = 0; i < RDMA_N_QUEUE_PAIRS; i++) {
    if (rdma_qp_spy(RDMA_BASEADDR, RDMA_FIRST_QPN + i, &qp) == SIMPLYV_OK) {
      print_qp(&qp);
    } else {
      printf("  QP %lu: no spy snapshot\n\r", (unsigned long)(RDMA_FIRST_QPN + i));
    }
  }
  return 0;
}

// Wait until the PERF monitor has seen count ACK/NAK, with a timeout in ms (engine clock)
static int tx_wait_rsp(uint32_t count, uint32_t timeout_ms)
{
  uint32_t t0 = rdma_perf_cycles(RDMA_BASEADDR);
  while (ioread32(RDMA_BASEADDR + RDMA_PERF_RSP_COUNT_REG) < count) {
    if ((rdma_perf_cycles(RDMA_BASEADDR) - t0) > timeout_ms * CYCLES_PER_MS) {
      return SIMPLYV_ERROR;
    }
  }
  return SIMPLYV_OK;
}

// Counters and QP state after message m (the counters are cumulative: m + 1 messages sent so far)
static void tx_check(uint32_t m, uint32_t qpn)
{
  rdma_tx_stats_t tx;
  rdma_perf_t perf;
  rdma_qp_info_t qp = { 0 };
  uint32_t sent    = m + 1u;
  uint32_t packets = sent * MSG_PACKETS;
  uint32_t naks    = (m >= MSG_REFUSED) ? 1u : 0u;

  rdma_tx_stats(RDMA_BASEADDR, &tx);
  rdma_perf_read(RDMA_BASEADDR, &perf);
  int spy = rdma_qp_spy(RDMA_BASEADDR, qpn, &qp);

  printf("TX data source: %lu posted, %lu read from the TX buffer, %lu errors (last error %lu)\n\r",
         (unsigned long)tx.posted, (unsigned long)tx.consumed, (unsigned long)tx.errors, (unsigned long)tx.last_error);
  printf("WRITE packets sent %lu, ACK/NAK received %lu (%lu NAK), PERF status 0x%08lx\n\r", (unsigned long)perf.req_count,
         (unsigned long)perf.rsp_count, (unsigned long)perf.nak_count, (unsigned long)perf.status);
  if (spy == SIMPLYV_OK) {
    print_qp(&qp);
  }

  check((tx.posted == sent) && (tx.consumed == sent) && (tx.errors == 0u), "message read from the TX buffer");
  check(perf.req_count == packets, "one WRITE packet per PMTU of payload, no retransmission");
  check((perf.rsp_count == packets) && (perf.nak_count == naks),
        (m == MSG_REFUSED) ? "one NAK for the LAST, one ACK for each other packet" : "one ACK per packet, no new NAK");
  check((spy == SIMPLYV_OK) && (qp.state == RDMA_QP_STATE_RTS) && (qp.rem_acked_psn == packets - 1u),
        (m == MSG_REFUSED) ? "QP still in RTS after the NAK, PSN of the refused LAST acknowledged"
                           : "QP in RTS, PSN of the LAST acknowledged");
}

// Board A: open a QP, send the N_MSG messages from the TX buffer, close the QP
static void rdma_tx_test(const rdma_node_t* engine, const rdma_node_t* peer)
{
  uint8_t frame[RDMA_CM_FRAME_BYTES];
  rdma_cm_req_t req = { 0 };

  printf("Opening a QP...\n\r");
  uint32_t qpn = tx_open_qp(engine, peer);
  if (qpn == 0u) {
    errors++;
    return;
  }

  // Messages into the TX buffer, read back
  uint32_t diff = 0;
  for (uint32_t m = 0; m < N_MSG; m++) {
    for (uint32_t i = 0; i < MSG_WORDS; i++) {
      rdma_txbuf_write(RDMA_BASEADDR, TXBUF_OFFSET(m) + 4u * i, MSG_WORD(m, i));
    }
  }
  for (uint32_t m = 0; m < N_MSG; m++) {
    for (uint32_t i = 0; i < MSG_WORDS; i++) {
      if (rdma_txbuf_read(RDMA_BASEADDR, TXBUF_OFFSET(m) + 4u * i) != MSG_WORD(m, i)) {
        diff++;
      }
    }
  }
  check(diff == 0u, "TX buffer read back");

  // QP on the TX data source ports, PERF monitor as requester (WRITE sent, ACK/NAK received)
  rdma_tx_source(RDMA_BASEADDR, qpn, RDMA_TX_SRC_PORTS);
  rdma_perf_config(RDMA_BASEADDR, 0);
  rdma_perf_clear(RDMA_BASEADDR);
  iowrite32(RDMA_BASEADDR + RDMA_MON_QPN_REG, qpn);
  delay_ms(START_DELAY_MS);

  for (uint32_t m = 0; m < N_MSG; m++) {
    printf("\n\rMessage %lu: RDMA WRITE of %lu bytes (%lu packets) on QP %lu, to address 0x%lx of board B (%s)\n\r",
           (unsigned long)(m + 1u), (unsigned long)MSG_BYTES, (unsigned long)MSG_PACKETS, (unsigned long)qpn,
           (unsigned long)PEER_OFFSET(m), (m == MSG_REFUSED) ? "write permission removed" : "write allowed");
    check(rdma_post_write(RDMA_BASEADDR, qpn, TXBUF_OFFSET(m), MSG_BYTES, PEER_OFFSET(m)) == SIMPLYV_OK,
          "descriptor posted");
    check(tx_wait_rsp((m + 1u) * MSG_PACKETS, RSP_TIMEOUT_MS) == SIMPLYV_OK, "ACK/NAK of every packet received");
    delay_ms(SETTLE_MS);
    tx_check(m, qpn);
    if (m + 1u < N_MSG) {
      printf("Waiting %lu ms: board B changes the permissions\n\r", (unsigned long)PHASE_GAP_MS);
      delay_ms(PHASE_GAP_MS);
    }
  }

  // QP back on the data generator, then close it
  rdma_tx_source(RDMA_BASEADDR, qpn, RDMA_TX_SRC_GENERATOR);
  req.req_type   = RDMA_CM_REQ_CLOSE_QP;
  req.peer_qpn   = PEER_QPN;
  req.peer_r_key = PEER_R_KEY;
  req.peer_addr  = PEER_ADDR;
  req.qpn        = qpn;
  size_t frame_size = rdma_cm_frame(frame, engine, peer, &req);
  rdma_inject(RDMA_BASEADDR, frame, frame_size);
  delay_ms(1);
  printf("QP %lu closed\n\r", (unsigned long)qpn);
}

////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Board B
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

// Set up the responder (memory region over the RX buffer, QP of board A)
static int rdma_rx_setup(const rdma_node_t* peer)
{
  uint32_t rxbuf_bytes = ioread32(RDMA_BASEADDR + RDMA_RXBUF_SIZE_REG);
  rdma_mr_t mr = { .index = RX_MR_INDEX, .key = RX_MR_KEY, .pd = RX_PD, .perms = RDMA_MR_REMOTE_WRITE,
                   .base = 0, .length = rxbuf_bytes };
  rdma_resp_qp_t qp = { .qpn = PEER_QPN, .rem_qpn = BOARD_A_QPN, .rem_ip = peer->ip, .start_psn = 0, .pd = RX_PD };

  if (rdma_rxbuf_clear(RDMA_BASEADDR) != SIMPLYV_OK) {
    printf("ERROR: RX buffer clear\n\r");
    return SIMPLYV_ERROR;
  }
  if ((rdma_resp_mr(RDMA_BASEADDR, &mr) != SIMPLYV_OK) || (rdma_resp_qp(RDMA_BASEADDR, &qp) != SIMPLYV_OK)) {
    printf("ERROR: responder setup\n\r");
    return SIMPLYV_ERROR;
  }
  rdma_resp_enable(RDMA_BASEADDR, 1);

  printf("Responder: MR %lu (R_Key 0x%08lx) over the RX buffer (%lu bytes), QP %lu <- QP %lu of ",
         (unsigned long)mr.index, (unsigned long)RDMA_R_KEY(mr.index, mr.key), (unsigned long)rxbuf_bytes,
         (unsigned long)qp.qpn, (unsigned long)qp.rem_qpn);
  print_ip(qp.rem_ip);
  printf("\n\r");
  return SIMPLYV_OK;
}

// Words of the RX buffer area of message m that differ from its pattern (zero = 0) or from zero (zero = 1)
static uint32_t rx_diff(uint32_t m, int zero)
{
  uint32_t diff = 0;
  for (uint32_t i = 0; i < MSG_WORDS; i++) {
    if (rdma_rxbuf_read(RDMA_BASEADDR, PEER_OFFSET(m) + 4u * i) != (zero ? 0u : MSG_WORD(m, i))) {
      diff++;
    }
  }
  return diff;
}

// Wait until the responder has written a message or sent a NAK since the counters in from (timeout_ms 0: no
// timeout), then read the counters into now
static int rx_wait(const rdma_resp_stats_t* from, rdma_resp_stats_t* now, uint32_t timeout_ms)
{
  for (uint32_t ms = 0; (timeout_ms == 0u) || (ms < timeout_ms); ms += RX_POLL_MS) {
    rdma_resp_stats(RDMA_BASEADDR, now);
    if ((now->write_bytes != from->write_bytes) || (now->naks != from->naks)) {
      delay_ms(SETTLE_MS);
      rdma_resp_stats(RDMA_BASEADDR, now);
      return SIMPLYV_OK;
    }
    delay_ms(RX_POLL_MS);
  }
  return SIMPLYV_ERROR;
}

// Counters of the responder after message m (cumulative), refused requests and expected PSN of the QP
static void rx_check(uint32_t m, const rdma_resp_stats_t* s)
{
  uint32_t qp_index = PEER_QPN - RDMA_FIRST_QPN;
  uint32_t msn      = ioread32(RDMA_BASEADDR + RDMA_RESP_QP_REG(qp_index, RDMA_RESP_QP_MSN));
  uint32_t epsn     = ioread32(RDMA_BASEADDR + RDMA_RESP_QP_REG(qp_index, RDMA_RESP_QP_EPSN));
  uint32_t refused  = (m >= MSG_REFUSED) ? 1u : 0u;
  // The LAST of the refused message is neither accepted nor acknowledged, and its message is not written
  uint32_t packets  = (m + 1u) * MSG_PACKETS - refused;
  uint32_t bytes    = (m + 1u - refused) * MSG_BYTES;

  printf("Responder: %lu WRITE packets (%lu bytes), %lu ACK, %lu NAK, %lu duplicates, %lu dropped, %lu memory errors\n\r",
         (unsigned long)s->write_pkts, (unsigned long)s->write_bytes, (unsigned long)s->acks, (unsigned long)s->naks,
         (unsigned long)s->dups, (unsigned long)s->drops, (unsigned long)s->dma_errors);
  if (s->naks != 0u) {
    printf("Responder: last NAK syndrome 0x%02lx, PSN %lu, QP %lu\n\r", (unsigned long)(s->last_nak >> 24),
           (unsigned long)(s->last_nak & 0xFFFFFFu), (unsigned long)s->last_nak_qpn);
  }
  printf("Responder QP %lu: %lu refused requests, expected PSN %lu\n\r", (unsigned long)PEER_QPN, (unsigned long)msn,
         (unsigned long)epsn);

  check((s->write_pkts == packets) && (s->acks == packets),
        (m == MSG_REFUSED) ? "FIRST and MIDDLE accepted and acknowledged, LAST not accepted"
                           : "every WRITE packet accepted and acknowledged");
  check(s->write_bytes == bytes, (m == MSG_REFUSED) ? "nothing written" : "whole message written");
  check((s->naks == refused) && (s->dups == 0u) && (s->drops == 0u) && (s->dma_errors == 0u),
        (m == MSG_REFUSED) ? "one NAK, no duplicate, drop or memory error" : "no new NAK, duplicate, drop or memory error");
  if (m >= MSG_REFUSED) {
    check(((s->last_nak >> 24) == NAK_REM_ACCESS) && ((s->last_nak & 0xFFFFFFu) == (MSG_REFUSED + 1u) * MSG_PACKETS - 1u) &&
          (s->last_nak_qpn == PEER_QPN), "NAK remote access error (0x62) with the PSN of the refused LAST");
  }
  check((msn == refused) && (epsn == (m + 1u) * MSG_PACKETS),
        (m == MSG_REFUSED) ? "refused request consumed: one refused request, expected PSN after the LAST"
                           : "refused requests and expected PSN");

  // Memory: every message written so far holds its pattern, the refused one and the ones to come are zero
  uint32_t diff = 0;
  for (uint32_t k = 0; k < N_MSG; k++) {
    diff += rx_diff(k, (k > m) || (k == MSG_REFUSED));
  }
  check(diff == 0u, (m == MSG_REFUSED) ? "RX buffer: area of the refused message still zero, the others unchanged"
                                       : "RX buffer: message at its address, the other areas unchanged");
}

// Board B: follow the N_MSG messages of board A, changing the remote permissions between them
static void rdma_rx_test()
{
  rdma_resp_stats_t from, now;

  rdma_resp_stats(RDMA_BASEADDR, &from);
  printf("Waiting for board A...\n\r");
  for (uint32_t m = 0; m < N_MSG; m++) {
    if (rx_wait(&from, &now, (m == 0u) ? 0u : RX_TIMEOUT_MS) != SIMPLYV_OK) {
      printf("\n\rMessage %lu\n\r", (unsigned long)(m + 1u));
      check(0, "message of board A not seen (timeout)");
      rx_check(m, &now);
      return;
    }
    printf("\n\rMessage %lu (%s)\n\r", (unsigned long)(m + 1u),
           (m == MSG_REFUSED) ? "write permission removed" : "write allowed");
    rx_check(m, &now);
    from = now;

    // Permissions for the next message: on return every write accepted before is in memory
    if (m + 1u == MSG_REFUSED) {
      check(rdma_set_access(RDMA_BASEADDR, RX_MR_INDEX, 0) == SIMPLYV_OK, "remote write permission removed");
    } else if (m == MSG_REFUSED) {
      check(rdma_set_access(RDMA_BASEADDR, RX_MR_INDEX, RDMA_MR_REMOTE_WRITE) == SIMPLYV_OK,
            "remote write permission given back");
    }
  }
}

int main()
{
  rdma_node_t board_a = { .mac = BOARD_A_MAC, .ip = BOARD_A_IP };
  rdma_node_t board_b = { .mac = BOARD_B_MAC, .ip = BOARD_B_IP };
#ifdef RDMA_ROLE_RX
  const rdma_node_t* local = &board_b;
#else
  const rdma_node_t* local = &board_a;
#endif

  // Initialize HAL
  simplyv_init();

#ifdef RDMA_ROLE_RX
  printf("RDMA RoCEv2 multi-packet WRITE and permissions test, board B (RX)\n\r");
#else
  printf("RDMA RoCEv2 multi-packet WRITE and permissions test, board A (TX)\n\r");
#endif

  // Check the RDMA engine
  uint32_t id = ioread32(RDMA_BASEADDR + RDMA_ID_REG);
  if (id != RDMA_ID) {
    printf("ERROR: RDMA ID 0x%08lx\n\r", (unsigned long)id);
    while (1);
  }

  // CMAC link
  cmac_link_up();

  // Engine reset (no QP open, responder tables empty), then the local addresses of the engine
  if (rdma_engine_reset(RDMA_BASEADDR) != SIMPLYV_OK) {
    printf("ERROR: engine reset\n\r");
    while (1);
  }
  rdma_config(RDMA_BASEADDR, local);
  printf("RDMA engine IP ");
  print_ip(local->ip);
  printf("\n\r");

#ifdef RDMA_ROLE_RX
  if (rdma_rx_setup(&board_a) == SIMPLYV_OK) {
    rdma_rx_test();
  } else {
    errors++;
  }
  print_summary("board B");
#else
  // PMTU of the test; the engine reset keeps the CSR, so the previous value is restored at the end
  uint32_t net_cfg = set_pmtu(PMTU_CODE);
  printf("PMTU %lu bytes\n\r", (unsigned long)PMTU_BYTES);
  rdma_tx_test(&board_a, &board_b);
  iowrite32(RDMA_BASEADDR + RDMA_NET_CFG_REG, net_cfg);
  print_summary("board A");
#endif

  while (1);

  return 0;
}
