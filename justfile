set positional-arguments

version := trim(read("VERSION"))
pico_sdk_version := trim(read("rp2/SDK_VERSION"))
pico_sdk_url := "https://github.com/raspberrypi/pico-sdk.git"
# The newest version of newlib, the C library, in the toolchains of mise.toml.
newlib_version := "4.6.0"
newlib_license_url := "https://raw.githubusercontent.com/cygwin/cygwin/newlib-" + newlib_version + "/COPYING.NEWLIB"
newlib_license_sha256 := "f3afe48e4bc6ed8466a42e9dacb6be1d8f9cbf5aac15cb8e474a5ccde8b40ef6"
rp2_chips := "rp2040 rp2350a-arm rp2350a-riscv rp2350b-arm rp2350b-riscv"
mise_cache := justfile_directory() / ".cache/mise"

export MISE_DATA_DIR := mise_cache / "data"
export MISE_CACHE_DIR := mise_cache / "cache"
export MISE_STATE_DIR := mise_cache / "state"
export MISE_TMP_DIR := mise_cache / "tmp"
export ZIG_LOCAL_CACHE_DIR := justfile_directory() / ".cache/zig-cache"
export ZIG_GLOBAL_CACHE_DIR := justfile_directory() / ".cache/zig-global-cache"

# Build everything, and pack it into .cache/release/mcu-sdks.tar.zst.
build: setup
    @mise exec -- just build-release

# Check that the files shared by several boards are right for all of them.
check: build
    @mise exec -- just check-boards

# Run the unit tests of the build tools.
test:
    mise exec -- zig test rp2/tools/pack.zig -lc
    mise exec -- zig test rp2/tools/boot-stage.zig

# Push a tag for the version in VERSION, so that GitHub Actions releases it.
release:
    #!/bin/sh
    set -eu
    tag="v{{version}}"
    git fetch --quiet origin main
    if [ -n "$(git status --porcelain)" ] || [ "$(git rev-parse HEAD)" != "$(git rev-parse FETCH_HEAD)" ]; then
        echo "Commit everything and push it to main first." >&2
        exit 1
    fi

    pushed=$(git ls-remote origin "refs/tags/$tag")
    released=$(mise exec -- gh release list --limit 1000 --json tagName --jq ".[].tagName | select(. == \"$tag\")")
    if [ -n "$pushed$released" ]; then
        printf '%s already has a %s. Delete and release again from this commit? [y/N] ' \
            "$tag" "${pushed:+tag}${pushed:+${released:+ and a }}${released:+release}"
        read -r answer
        case $answer in y | Y | yes) ;; *) echo "Nothing changed."; exit ;; esac
        if [ -n "$released" ]; then mise exec -- gh release delete "$tag" --yes; fi
        if [ -n "$pushed" ]; then git push --quiet --delete origin "refs/tags/$tag"; fi
    fi
    git tag --force --message "$tag" "$tag"
    git push origin "refs/tags/$tag"

# Fetch the Pico SDK with its submodules, and the license of newlib.
setup:
    #!/bin/sh
    set -eu
    sdk=.cache/pico-sdk
    patch="$PWD/rp2/tools/boot-stage.patch"
    if [ "$(git -C "$sdk" describe --tags --exact-match 2>/dev/null)" != "{{pico_sdk_version}}" ] ||
        ! git -C "$sdk" apply --reverse --check "$patch" 2>/dev/null
    then
        mkdir -p .cache
        staging=$(mktemp -d .cache/.pico-sdk.XXXXXX)
        trap 'rm -rf "$staging"' EXIT
        git clone --branch "{{pico_sdk_version}}" --depth 1 --recurse-submodules \
            --shallow-submodules "{{pico_sdk_url}}" "$staging/pico-sdk"
        git -C "$staging/pico-sdk" apply "$patch"
        rm -rf "$sdk" .cache/rp2
        mv "$staging/pico-sdk" "$sdk"
    fi

    # The toolchains have no license for newlib, or an outdated one.
    license=.cache/licenses/newlib.txt
    is_expected() { [ -e "$1" ] && echo "{{newlib_license_sha256}}  $1" | shasum -a 256 --check --status; }
    if ! is_expected "$license"; then
        mkdir -p .cache/licenses
        curl --fail --silent --show-error --location --retry 3 --output "$license.new" "{{newlib_license_url}}"
        if ! is_expected "$license.new"; then
            echo "{{newlib_license_url}} does not have the expected checksum." >&2
            exit 1
        fi
        mv "$license.new" "$license"
    fi

[private]
build-release:
    #!/bin/sh
    set -eu
    newlib=$(for gcc in arm-none-eabi-gcc riscv32-pico-elf-gcc; do
        echo '#include <newlib.h>' | "$gcc" -E -dM -
    done | sed -n 's/^#define _NEWLIB_VERSION "\(.*\)"$/\1/p' | sort -V | tail -n 1)
    if [ "$newlib" != "{{newlib_version}}" ]; then
        echo "The toolchains have newlib $newlib. Update newlib_version and its checksum in the justfile." >&2
        exit 1
    fi

    # CMake keeps using the compilers that it found first.
    if ! cmp -s mise.toml .cache/rp2/mise.toml; then
        rm -rf .cache/rp2
        mkdir -p .cache/rp2
        cp mise.toml .cache/rp2/
    fi

    mkdir -p .cache/tools
    zig build-exe rp2/tools/pack.zig -lc -O ReleaseSafe -femit-bin=.cache/tools/pack
    zig build-exe rp2/tools/boot-stage.zig -O ReleaseSafe -femit-bin=.cache/tools/boot-stage

    release=.cache/release/mcu-sdks
    rm -rf .cache/release
    mkdir -p "$release/rp2"
    printf '%s\n' {{rp2_chips}} | xargs -P 5 -I CHIP just build-rp2-chip CHIP

    cp "$(mise where zig)/LICENSE" .cache/licenses/zig.txt
    cp LICENSE .cache/licenses/mcu-sdks.txt
    cp LICENSE "$release/"
    .cache/tools/pack release .cache/pico-sdk "{{version}}" .cache/licenses "$release/rp2" \
      .cache/mcu-sdks.tar $(printf '.cache/rp2/%s ' {{rp2_chips}})
    # A window as large as the archive finds what several chips have in common.
    zstd --quiet --force -19 --long=26 .cache/mcu-sdks.tar -o "$release.tar.zst"
    ls -l "$release.tar.zst"

[private]
build-rp2-chip chip:
    #!/bin/sh
    set -eu
    build="$PWD/.cache/rp2/$1"
    case $1 in
        rp2040) target=thumb-freestanding-eabi cpu=cortex_m0plus ;;
        *-arm) target=thumb-freestanding-eabi cpu=cortex_m33+dsp+fp_armv8d16sp ;;
        *-riscv) target=riscv32-freestanding-none cpu=generic_rv32+a+c+m+zba+zbb+zbkb+zbs ;;
    esac
    # RISC-V mode needs the helpers for all floating-point arithmetic, so speed matters.
    # On Arm, the SDK has faster versions of most of them.
    case $1 in
        *-riscv) helpers_mode=ReleaseFast ;;
        *) helpers_mode=ReleaseSmall ;;
    esac
    mkdir -p "$build"
    zig build-obj rp2/src/compiler_helpers.zig -target "$target" -mcpu "$cpu" -O "$helpers_mode" \
        -fcompiler-rt -ffunction-sections -fdata-sections -femit-bin="$build/compiler-helpers.o"
    for program in blink keyboard usb_host; do
        zig build-obj "rp2/test/$program.zig" -target "$target" -mcpu "$cpu" -O ReleaseSmall \
            -fno-compiler-rt -femit-bin="$build/$program.o"
    done

    if ! cmake -S rp2 -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCHIP="$1" \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=1 -DPICO_NO_PICOTOOL=1 \
        -DPACK_TOOL="$PWD/.cache/tools/pack" \
        -DBOOT_STAGE_TOOL="$PWD/.cache/tools/boot-stage" > "$build/cmake.log" 2>&1
    then
        cat "$build/cmake.log" >&2
        exit 1
    fi
    # Five of these run at once.
    cmake --build "$build" --parallel $(($(getconf _NPROCESSORS_ONLN) / 5 + 1)) -- --quiet
    .cache/tools/pack chip "$build" "$build/compiler-helpers.o" rp2/c-functions.txt \
        .cache/release/mcu-sdks/rp2 "$build/blink.o" "$build/keyboard.o" "$build/usb_host.o"

[private]
check-boards:
    #!/bin/sh
    set -eu
    for chip in {{rp2_chips}}; do .cache/tools/pack check "$PWD/.cache/rp2/$chip"; done
