// The facts about a board that go into `boards.json`. Only the symbol table of this file
// is used. The symbol `fact.led.gpio` becomes `"led": {"gpio": ...}`.

#include "pico.h"
#include "hardware/platform_defs.h"

#ifdef __riscv
#define NUMBER "%0"
#else
// This leaves out the `#` before a number.
#define NUMBER "%c0"
#endif
#define FACT(name, value) \
    __asm__ volatile(".global fact." name "\n.set fact." name ", " NUMBER ::"i"(value))

void board_facts(void) {
    FACT("gpio_count", NUM_BANK0_GPIOS);
    FACT("flash_size", PICO_FLASH_SIZE_BYTES);
#ifdef PICO_PSRAM_SIZE_BYTES
    FACT("psram_size", PICO_PSRAM_SIZE_BYTES);
#endif

#ifdef PICO_DEFAULT_LED_PIN
    FACT("led.gpio", PICO_DEFAULT_LED_PIN);
#ifdef PICO_DEFAULT_LED_PIN_INVERTED
    FACT("led.active_low", PICO_DEFAULT_LED_PIN_INVERTED);
#endif
#elif defined(CYW43_WL_GPIO_LED_PIN)
    // This pin is on the wireless chip.
    FACT("led.wireless_gpio", CYW43_WL_GPIO_LED_PIN);
#endif
#ifdef PICO_DEFAULT_WS2812_PIN
    FACT("rgb_led.gpio", PICO_DEFAULT_WS2812_PIN);
#ifdef PICO_DEFAULT_WS2812_POWER_PIN
    FACT("rgb_led.power_gpio", PICO_DEFAULT_WS2812_POWER_PIN);
#endif
#endif

#ifdef PICO_DEFAULT_UART
    FACT("uart.instance", PICO_DEFAULT_UART);
#ifdef PICO_DEFAULT_UART_TX_PIN
    FACT("uart.tx", PICO_DEFAULT_UART_TX_PIN);
#endif
#ifdef PICO_DEFAULT_UART_RX_PIN
    FACT("uart.rx", PICO_DEFAULT_UART_RX_PIN);
#endif
#endif

#ifdef PICO_DEFAULT_I2C
    FACT("i2c.instance", PICO_DEFAULT_I2C);
#ifdef PICO_DEFAULT_I2C_SDA_PIN
    FACT("i2c.sda", PICO_DEFAULT_I2C_SDA_PIN);
#endif
#ifdef PICO_DEFAULT_I2C_SCL_PIN
    FACT("i2c.scl", PICO_DEFAULT_I2C_SCL_PIN);
#endif
#endif

#ifdef PICO_DEFAULT_SPI
    FACT("spi.instance", PICO_DEFAULT_SPI);
#ifdef PICO_DEFAULT_SPI_SCK_PIN
    FACT("spi.sck", PICO_DEFAULT_SPI_SCK_PIN);
#endif
#ifdef PICO_DEFAULT_SPI_TX_PIN
    FACT("spi.tx", PICO_DEFAULT_SPI_TX_PIN);
#endif
#ifdef PICO_DEFAULT_SPI_RX_PIN
    FACT("spi.rx", PICO_DEFAULT_SPI_RX_PIN);
#endif
#ifdef PICO_DEFAULT_SPI_CSN_PIN
    FACT("spi.cs", PICO_DEFAULT_SPI_CSN_PIN);
#endif
#endif
}
