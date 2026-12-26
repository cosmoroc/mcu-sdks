#pragma once

/* lwIP without an operating system. The SDK runs it from interrupts. */
#define NO_SYS 1
#define LWIP_NETCONN 0
#define LWIP_SOCKET 0
#define MEM_ALIGNMENT 4
#define MEM_SIZE (8 * 1024)
#define LWIP_IPV6 1
#define LWIP_IPV6_MLD 1
#define LWIP_DHCP 1
#define LWIP_DNS 1
#define LWIP_IGMP 1
#define LWIP_NETIF_TX_SINGLE_PBUF 1
#define LWIP_ALTCP 1
#define LWIP_ALTCP_TLS 1
#define LWIP_ALTCP_TLS_MBEDTLS 1
#define LWIP_MDNS_RESPONDER 1
#define LWIP_NUM_NETIF_CLIENT_DATA 1
#define LWIP_NETIF_EXT_STATUS_CALLBACK 1
#define LWIP_DHCP_GET_NTP_SRV 1
#define LWIP_STATS 1
#define MIB2_STATS 1
#define LWIP_SNMP 1
