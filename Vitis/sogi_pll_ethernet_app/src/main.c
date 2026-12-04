/*
 * ZYNQ PS - lwIP UDP Server + AXI DMA + SOGI Coeff Calculator
 */

#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <math.h>
#include "xparameters.h"
#include "netif/xadapter.h"
#include "platform.h"
#include "platform_config.h"
#include "lwipopts.h"
#include "xil_printf.h"
#include "sleep.h"
#include "lwip/priv/tcp_priv.h"
#include "lwip/init.h"
#include "lwip/inet.h"
#include "lwip/udp.h"
#include "xil_cache.h"
#include "xil_io.h"
#include "xstatus.h"
#include "xaxidma.h"
#include "xscugic.h"
#include "xinterrupt_wrap.h"
#include "xemacps.h"

#if LWIP_DHCP==1
#include "lwip/dhcp.h"
extern volatile int dhcp_timoutcntr;
#endif

extern volatile int TcpFastTmrFlag;
extern volatile int TcpSlowTmrFlag;

#define DEFAULT_IP_ADDRESS  "192.168.1.10"
#define DEFAULT_IP_MASK     "255.255.255.0"
#define DEFAULT_GW_ADDRESS  "192.168.1.1"

#define PC_IP_ADDRESS       "192.168.1.100"
#define PC_UDP_PORT         5001

struct netif server_netif;
struct udp_pcb *udp_data_pcb;
ip_addr_t pc_ipaddr;

#define BRAM_BASE_ADDR       0x40000000U

#define BRAM_COEFF_B0_ALPHA  (BRAM_BASE_ADDR + 0x00)
#define BRAM_COEFF_PAD       (BRAM_BASE_ADDR + 0x04)
#define BRAM_COEFF_B2_ALPHA  (BRAM_BASE_ADDR + 0x08)
#define BRAM_COEFF_B0_BETA   (BRAM_BASE_ADDR + 0x0C)
#define BRAM_COEFF_B1_BETA   (BRAM_BASE_ADDR + 0x10)
#define BRAM_COEFF_B2_BETA   (BRAM_BASE_ADDR + 0x14)
#define BRAM_COEFF_A1        (BRAM_BASE_ADDR + 0x18)
#define BRAM_COEFF_A2        (BRAM_BASE_ADDR + 0x1C)

#define OMEGA_OFFSET         0x20U
#define BRAM_OMEGA_ADDR      (BRAM_BASE_ADDR + OMEGA_OFFSET)

#define DMA_DEVICE_ID        XPAR_XAXIDMA_0_BASEADDR
#define DMA_RX_INTR_ID       XPAR_FABRIC_AXI_DMA_0_INTR

#define SAMPLES_PER_PACKET   90U
#define WORDS_PER_SAMPLE     4U
#define BYTES_PER_WORD       4U
#define RX_BUFFER_SIZE       (SAMPLES_PER_PACKET * WORDS_PER_SAMPLE * BYTES_PER_WORD)

static XAxiDma AxiDma;
extern XScuGic Intc;

static uint8_t RxBuffer[RX_BUFFER_SIZE] __attribute__((aligned(64)));

static volatile int dma_rx_done = 0;
static volatile int dma_rx_error = 0;

int packet_counter = 0;

#define TS_SOGI       (1.0f / 50000.0f)
#define SCALE_Q28     (268435456.0f)
#define MATH_PI_F     (3.14159265358979f)

static void update_sogi_coefficients(float omega_rad_s)
{
    float K_val = 1.0f * sqrtf(2.0f);

    if (omega_rad_s < 100.0f || omega_rad_s > 600.0f) {
        omega_rad_s = 2.0f * MATH_PI_F * 50.0f;
    }

    float x = 2.0f * K_val * omega_rad_s * TS_SOGI;
    float y = (omega_rad_s * TS_SOGI) * (omega_rad_s * TS_SOGI);
    float D = 4.0f + x + y;
    float inv_D = 1.0f / D;
    float ky = K_val * y;

    float v_b0_alpha = x * inv_D;
    float v_b2_alpha = -x * inv_D;
    float v_b0_beta  = ky * inv_D;
    float v_b1_beta  = 2.0f * ky * inv_D;
    float v_b2_beta  = ky * inv_D;
    float v_a1       = (8.0f - 2.0f * y) * inv_D;
    float v_a2       = -(4.0f - x + y) * inv_D;

    Xil_Out32(BRAM_COEFF_B0_ALPHA, (int32_t)(v_b0_alpha * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_PAD,      0);
    Xil_Out32(BRAM_COEFF_B2_ALPHA, (int32_t)(v_b2_alpha * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_B0_BETA,  (int32_t)(v_b0_beta * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_B1_BETA,  (int32_t)(v_b1_beta * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_B2_BETA,  (int32_t)(v_b2_beta * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_A1,       (int32_t)(v_a1 * SCALE_Q28));
    Xil_Out32(BRAM_COEFF_A2,       (int32_t)(v_a2 * SCALE_Q28));
}

static void dma_rx_isr(void *CallbackRef)
{
    XAxiDma *AxiDmaInst = (XAxiDma *)CallbackRef;
    uint32_t IrqStatus;

    IrqStatus = XAxiDma_IntrGetIrq(AxiDmaInst, XAXIDMA_DEVICE_TO_DMA);
    XAxiDma_IntrAckIrq(AxiDmaInst, IrqStatus, XAXIDMA_DEVICE_TO_DMA);

    if (!(IrqStatus & XAXIDMA_IRQ_ALL_MASK)) return;

    if (IrqStatus & XAXIDMA_IRQ_ERROR_MASK) {
        dma_rx_error = 1;
        return;
    }

    if (IrqStatus & XAXIDMA_IRQ_IOC_MASK) {
        dma_rx_done = 1;
    }
}

static int setup_dma_interrupts(void)
{
    XAxiDma_Config *cfg = XAxiDma_LookupConfig(DMA_DEVICE_ID);
    if (!cfg) return XST_FAILURE;

    if (XAxiDma_CfgInitialize(&AxiDma, cfg) != XST_SUCCESS) return XST_FAILURE;

    XAxiDma_IntrDisable(&AxiDma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);

    int Status = XSetupInterruptSystem(&AxiDma,
                                       (Xil_InterruptHandler)dma_rx_isr,
                                       DMA_RX_INTR_ID,
                                       cfg->IntrParent,
                                       XINTERRUPT_DEFAULT_PRIORITY);
    if (Status != XST_SUCCESS) return XST_FAILURE;

    XAxiDma_IntrEnable(&AxiDma, (XAXIDMA_IRQ_IOC_MASK | XAXIDMA_IRQ_ERROR_MASK), XAXIDMA_DEVICE_TO_DMA);

    return XST_SUCCESS;
}

static void setup_udp_pc_connection(void)
{
    udp_data_pcb = udp_new();
    if (!udp_data_pcb) {
        xil_printf("[UDP] Blad tworzenia PCB!\r\n");
        return;
    }

    inet_aton(PC_IP_ADDRESS, &pc_ipaddr);

    if (udp_connect(udp_data_pcb, &pc_ipaddr, PC_UDP_PORT) == ERR_OK) {
        xil_printf("[UDP] Skonfigurowano wysylke na %s:%d\r\n", PC_IP_ADDRESS, PC_UDP_PORT);
    }
}

void platform_enable_interrupts(void);

static void assign_default_ip(ip_addr_t *ip, ip_addr_t *mask, ip_addr_t *gw) {
    inet_aton(DEFAULT_IP_ADDRESS, ip);
    inet_aton(DEFAULT_IP_MASK, mask);
    inet_aton(DEFAULT_GW_ADDRESS, gw);
}

int main(void)
{
    struct netif *netif = &server_netif;
    unsigned char mac_ethernet_address[] = { 0x00, 0x0a, 0x35, 0x00, 0x01, 0x02 };

    init_platform();

    xil_printf("\r\n\r\n----- lwIP UDP Server + SOGI Math -----\r\n");

    if (setup_dma_interrupts() != XST_SUCCESS) {
        xil_printf("[!] Blad konfiguracji DMA/Przerwan.\r\n");
        return -1;
    }

    XEmacPs MacInst;
    XEmacPs_Config *MacCfg = XEmacPs_LookupConfig(XPAR_XEMACPS_0_BASEADDR);
    XEmacPs_CfgInitialize(&MacInst, MacCfg, MacCfg->BaseAddress);
    u32 PhyAddr = 1;
    u16 PhyRegData = 0;
    XEmacPs_PhyRead(&MacInst, PhyAddr, 17, &PhyRegData);

    lwip_init();
    if (!xemac_add(netif, NULL, NULL, NULL, mac_ethernet_address, PLATFORM_EMAC_BASEADDR)) return -1;
    netif_set_default(netif);

#ifndef SDT
    platform_enable_interrupts();
#endif

    netif_set_up(netif);
    assign_default_ip(&(netif->ip_addr), &(netif->netmask), &(netif->gw));

    setup_udp_pc_connection();

    xil_printf("Ladowanie poczatkowych wspolczynnikow SOGI dla 50Hz...\r\n");
    update_sogi_coefficients(2.0f * MATH_PI_F * 50.0f);

    Xil_DCacheInvalidateRange((UINTPTR)RxBuffer, RX_BUFFER_SIZE);
    XAxiDma_SimpleTransfer(&AxiDma, (UINTPTR)RxBuffer, RX_BUFFER_SIZE, XAXIDMA_DEVICE_TO_DMA);

    while (1) {
        if (TcpFastTmrFlag) { tcp_fasttmr(); TcpFastTmrFlag = 0; }
        if (TcpSlowTmrFlag) { tcp_slowtmr(); TcpSlowTmrFlag = 0; }
        xemacif_input(netif);

        if (dma_rx_error) {
            dma_rx_error = 0;
            XAxiDma_Reset(&AxiDma);
            while (!XAxiDma_ResetIsDone(&AxiDma));
            setup_dma_interrupts();

            Xil_DCacheInvalidateRange((UINTPTR)RxBuffer, RX_BUFFER_SIZE);
            XAxiDma_SimpleTransfer(&AxiDma, (UINTPTR)RxBuffer, RX_BUFFER_SIZE, XAXIDMA_DEVICE_TO_DMA);
        }

        if (dma_rx_done) {
            dma_rx_done = 0;

            Xil_DCacheInvalidateRange((UINTPTR)RxBuffer, RX_BUFFER_SIZE);

            packet_counter++;
            packet_counter = 0;

            int32_t raw_omega = Xil_In32(BRAM_BASE_ADDR + OMEGA_OFFSET);

            float current_omega = ((float)raw_omega) / 2097152.0f;

            update_sogi_coefficients(current_omega);

            struct pbuf *p = pbuf_alloc(PBUF_TRANSPORT, RX_BUFFER_SIZE, PBUF_RAM);
            if (p != NULL) {
                memcpy(p->payload, RxBuffer, RX_BUFFER_SIZE);
                udp_send(udp_data_pcb, p);
                pbuf_free(p);
            }

            Xil_DCacheInvalidateRange((UINTPTR)RxBuffer, RX_BUFFER_SIZE);
            XAxiDma_SimpleTransfer(&AxiDma, (UINTPTR)RxBuffer, RX_BUFFER_SIZE, XAXIDMA_DEVICE_TO_DMA);
        }
    }

    cleanup_platform();
    return 0;
}