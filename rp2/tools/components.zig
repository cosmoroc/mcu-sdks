//! The projects that the files of a release come from.

const std = @import("std");

pub const Component = struct {
    id: []const u8,
    name: []const u8,
    /// An SPDX license expression.
    license: []const u8,
    /// The license text, in the SDK or in `.cache/licenses`, where the `justfile` puts the others.
    license_file: []const u8,
    /// The parts of the SDK's source tree that have its files.
    sources: []const []const u8 = &.{},
};

/// A file belongs to the first component that has one of `sources` in its path.
pub const all = [_]Component{
    mcu_sdks,
    .{
        .id = "cyw43-driver",
        .name = "CYW43 driver and firmware",
        .license = "LicenseRef-CYW43-RP",
        .license_file = "lib/cyw43-driver/LICENSE.RP",
        .sources = &.{"/lib/cyw43-driver/"},
    },
    .{
        .id = "lwip",
        .name = "lwIP",
        .license = "BSD-3-Clause",
        .license_file = "lib/lwip/COPYING",
        .sources = &.{"/lib/lwip/"},
    },
    .{
        .id = "bluedroid",
        .name = "Bluedroid SBC codec",
        .license = "Apache-2.0",
        .license_file = "src/rp2_common/cmsis/stub/CMSIS/LICENSE.txt",
        .sources = &.{"/lib/btstack/3rd-party/bluedroid/"},
    },
    .{
        .id = "micro-ecc",
        .name = "micro-ecc",
        .license = "BSD-2-Clause",
        .license_file = "lib/btstack/3rd-party/micro-ecc/LICENSE.txt",
        .sources = &.{"/lib/btstack/3rd-party/micro-ecc/"},
    },
    .{
        .id = "segger-rtt",
        .name = "SEGGER RTT",
        .license = "BSD-1-Clause",
        .license_file = "lib/tinyusb/lib/SEGGER_RTT/LICENSE.md",
        .sources = &.{ "/pico_stdio_rtt/SEGGER/", "/lib/btstack/3rd-party/segger-rtt/" },
    },
    .{
        .id = "yxml",
        .name = "Yxml",
        .license = "MIT",
        .license_file = "lib/btstack/3rd-party/yxml/COPYING",
        .sources = &.{"/lib/btstack/3rd-party/yxml/"},
    },
    .{
        .id = "btstack",
        .name = "BTstack",
        .license = "LicenseRef-BTstack-RP",
        .license_file = "src/rp2_common/pico_btstack/LICENSE.RP",
        .sources = &.{"/lib/btstack/"},
    },
    .{
        .id = "mbedtls",
        .name = "Mbed TLS",
        .license = "Apache-2.0 OR GPL-2.0-or-later",
        .license_file = "lib/mbedtls/LICENSE",
        .sources = &.{"/lib/mbedtls/"},
    },
    .{
        .id = "tinyusb",
        .name = "TinyUSB",
        .license = "MIT",
        .license_file = "lib/tinyusb/LICENSE",
        .sources = &.{ "/lib/tinyusb/", "/src/usb_" },
    },
    .{
        .id = "printf",
        .name = "Tiny printf",
        .license = "MIT",
        .license_file = "src/rp2_common/pico_printf/LICENSE",
        .sources = &.{"/pico_printf/"},
    },
    pico_sdk,
    newlib,
    compiler_rt,
};

/// What this repository adds. Its other C files only make functions of the SDK available.
pub const mcu_sdks: Component = .{
    .id = "mcu-sdks",
    .name = "mcu-sdks",
    .license = "UPL-1.0",
    .license_file = "mcu-sdks.txt",
    .sources = &.{ "/src/board.c", "/src/mbedtls_clock.c", "/src/no_bluetooth.c" },
};

/// Everything else that is compiled along with the SDK.
pub const pico_sdk: Component = .{
    .id = "pico-sdk",
    .name = "Raspberry Pi Pico SDK",
    .license = "BSD-3-Clause",
    .license_file = "LICENSE.TXT",
};

/// The C library of the GCC toolchains.
pub const newlib: Component = .{
    .id = "newlib",
    .name = "newlib",
    .license = "LicenseRef-newlib",
    .license_file = "newlib.txt",
};

/// The functions of `compiler_helpers.zig`.
pub const compiler_rt: Component = .{
    .id = "compiler-rt",
    .name = "Zig compiler-rt",
    .license = "MIT",
    .license_file = "zig.txt",
};

/// The component that a compiled file of the SDK belongs to.
pub fn ofObject(path: []const u8) Component {
    for (all) |component| {
        for (component.sources) |source| if (std.mem.find(u8, path, source) != null) return component;
    }
    return pico_sdk;
}

test "the most specific component comes first" {
    const object = "CMakeFiles/sdk.dir/x/pico-sdk/lib/btstack/";
    try std.testing.expectEqualStrings("micro-ecc", ofObject(object ++ "3rd-party/micro-ecc/uECC.c.o").id);
    try std.testing.expectEqualStrings("btstack", ofObject(object ++ "src/hci.c.o").id);
    try std.testing.expectEqualStrings("pico-sdk", ofObject("CMakeFiles/sdk.dir/src/functions.c.o").id);
    try std.testing.expectEqualStrings("mcu-sdks", ofObject("CMakeFiles/board_pico.dir/./src/board.c.o").id);
}
