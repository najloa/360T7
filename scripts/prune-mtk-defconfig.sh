#!/usr/bin/env bash
#
# 为 Qihoo 360T7 精简 MediaTek Unified Autobuild 配置。
#
# 适用于 OpenWrt 25.12 对应的 MTK unified autobuild feed。
# 克隆 mtk-openwrt-feeds 后、运行 `autobuild.sh ... prepare` 前执行：
#
#   bash scripts/prune-mtk-defconfig.sh [path/to/mtk-openwrt-feeds] [path/to/selected-mtk.config]
#
# 脚本从 Filogic 继承的四层 defconfig 中移除可选软件包和诊断功能，
# 并修改对应 hook，避免 prepare 阶段重新启用这些项目。
# 本脚本不筛选设备 profile；具体设备由 OpenWrt .config 选择，
# 本构建应为 CONFIG_TARGET_PROFILE="DEVICE_qihoo_360t7"。
#
# 可重复执行：不会累积重复的禁用项或规则修改。
# 如果 MTK feed 的目录结构或关键规则函数发生变化，脚本会报错退出。

set -Eeuo pipefail

readonly FEEDS_ROOT="${1:-mtk-openwrt-feeds}"
readonly SELECTED_CONFIG="${2:-${CONFIG_FILE:-}}"
readonly BASE_DIR="${FEEDS_ROOT}/autobuild/unified/filogic"
readonly DEFCONFIGS=(
    "${BASE_DIR}/25.12/defconfig"
    "${BASE_DIR}/mac80211/25.12/defconfig"
    "${BASE_DIR}/mac80211/mt798x_rfb/25.12/defconfig"
    "${BASE_DIR}/mac80211/mt798x_rfb/wifi6_nic/25.12/defconfig"
)
readonly PLATFORM_RULES="${BASE_DIR}/rules"
readonly WIFI_RULES="${BASE_DIR}/mac80211/rules"
readonly MEMDUMP_MAKEFILE="${BASE_DIR}/files/package/mtk/memdump_cfg/Makefile"

for file in "${DEFCONFIGS[@]}" "$PLATFORM_RULES" "$WIFI_RULES" "$MEMDUMP_MAKEFILE"; do
    if [[ ! -f "$file" ]]; then
        printf 'ERROR: Expected MTK 25.12 file is missing: %s\n' "$file" >&2
        exit 1
    fi
done
if [[ -n "$SELECTED_CONFIG" && ! -f "$SELECTED_CONFIG" ]]; then
    printf 'ERROR: Selected OpenWrt configuration is missing: %s\n' "$SELECTED_CONFIG" >&2
    exit 1
fi

# 以下软件包按用途分类，便于逐类审阅和维护。
# 360T7 没有 USB 主机接口，内部存储为 SPI-NAND，不需要 USB 外设和可移动盘支持。
readonly PACKAGE_GLOBS=(
    # USB 主机、USB 存储及对应管理工具。
    'kmod-usb*' 'usbutils'

    # 可移动存储、eMMC/磁盘维护与文件系统工具；不影响路由器自身 SPI-NAND/UBI。
    'block-mount' 'blkid' 'e2fsprogs' 'f2fsck' 'mkf2fs' 'lsblk' 'sfdisk'
    'mmc-utils' 'fio'
    'kmod-ata-core' 'kmod-scsi-core' 'kmod-scsi-generic'
    'kmod-fs-ext4' 'kmod-fs-f2fs' 'kmod-fs-vfat' 'kmod-fs-msdos'
    'kmod-fs-exfat' 'kmod-fs-ntfs3'

    # 其它设备的外置 PHY、2.5G PHY、SFP 与对应固件。
    'airoha-phy-firmware' 'as2xxxx-firmware' 'aqr10g-phy-firmware'
    'airoha-*' 'aqr10g-*' 'kmod-phy-air*' 'kmod-phy-airoha-*'
    'kmod-phy-aquantia' 'kmod-phy-marvell*' 'kmod-mt798x-2p5g-phy'
    'mt798x-2p5g-phy-firmware-internal' 'kmod-sfp'

    # 其它 MTK SoC/Wi-Fi 芯片固件；保留 360T7 所需的 MT7981 项。
    'mt7986-wo-firmware' 'mt7988-wo-firmware' 'kmod-mt7986-firmware'
    'kmod-mt7990-firmware' 'kmod-mt7992*' 'kmod-mt7996*'

    # 内存测量、性能分析与抓包工具。tcpdump/libpcap 按要求强制精简。
    'procps-ng' 'procps-ng-slabtop' 'procps-ng-pmap' 'kmod-memdump-cfg'
    'libpcap' 'tcpdump' 'perf' 'atenl' 'mt76-test' 'CFG80211_TESTMODE'

    # MTK 工厂测试、寄存器、总线和 PHY 调试工具；日常路由不需要直接操作 PHY 寄存器。
    'quick_track' 'flex' 'regs' 'netsys_dbg_util' 'smp_util' 'mtk_factory_rw'
    'mii_mgr' 'ephy-utils'
    'spidev-test' 'iio-utils' 'gpiod-tools' 'i2c-tools' 'lm-sensors' 'pciutils'

    # 360T7 未安装的 RFB 风扇、I2C 扩展板、RTC 和 GPIO 扩展器驱动。
    'kmod-hwmon-pwmfan' 'kmod-i2c-mux-pca954x' 'kmod-eeprom-at24'
    'kmod-rtc-pcf8563' 'kmod-gpio-pca953x'

    # 未使用的 IPsec/StrongSwan VPN。
    'strongswan' 'strongswan-*' 'kmod-ipsec*' 'kmod-ipt-ipsec'
    'iptables-mod-ipsec'

    # 未使用的 PPTP/L2TP VPN；不匹配 PPPoE。
    'pptpd' 'xl2tpd' 'ppp-mod-pptp' 'ppp-mod-pppol2tp' 'kmod-pptp'
    'kmod-pppol2tp' 'kmod-l2tp*'

    # 旧版 iptables 防火墙扩展；本配置使用 firewall4/nftables。
    'ip6tables-zz-legacy' 'iptables-zz-legacy' 'iptables-mod-*' 'kmod-ipt-*'

    # 未使用的 SMB、mDNS、无线中继/组播代理和 6 GHz AFC 服务。
    'ksmbd-server' 'luci-app-ksmbd' 'wsdd2' 'kmod-fs-ksmbd'
    'avahi-*' 'luci-app-omcproxy' 'luci-app-udpxy' 'relayd'
    'luci-proto-relay' 'afcd'

    # 文件传输客户端/服务端。TFTP 按要求强制精简。
    'lftp' 'tftp*' 'atftp*' 'luci-app-tftp'
)

# 按功能分类关闭可选配置，不关闭路由、Wi-Fi、MTK WO 固件、nftables 流量卸载
# 或 360T7 设备支持。
readonly DISABLE_SYMBOLS=(
    # BusyBox 内置 TFTP 客户端功能。
    CONFIG_BUSYBOX_CONFIG_TFTP
    CONFIG_BUSYBOX_CONFIG_FEATURE_TFTP_GET
    CONFIG_BUSYBOX_CONFIG_FEATURE_TFTP_PUT

    # 内存占用测量和性能分析所需的可选内核/用户态功能。
    CONFIG_KERNEL_SLUB_DEBUG
    CONFIG_KERNEL_PROC_PAGE_MONITOR
    CONFIG_PACKAGE_procps-ng
    CONFIG_PACKAGE_procps-ng-slabtop
    CONFIG_PACKAGE_procps-ng-pmap
    CONFIG_KERNEL_PERF_EVENTS
    CONFIG_KERNEL_PROFILING
    CONFIG_PACKAGE_kmod-memdump-cfg
)

PRUNE_PACKAGE_GLOBS_TEXT="$(printf '%s\n' "${PACKAGE_GLOBS[@]}")" \
PRUNE_DISABLE_SYMBOLS_TEXT="$(printf '%s\n' "${DISABLE_SYMBOLS[@]}")" \
PRUNE_SELECTED_CONFIG="$SELECTED_CONFIG" \
python3 - "$BASE_DIR" "${DEFCONFIGS[@]}" <<'PY'
from pathlib import Path
import fnmatch
import os
import re
import sys
import tempfile

base = Path(sys.argv[1])
defconfigs = [Path(p) for p in sys.argv[2:]]
selected_config = Path(os.environ["PRUNE_SELECTED_CONFIG"]) if os.environ.get("PRUNE_SELECTED_CONFIG") else None
config_files = defconfigs + ([selected_config] if selected_config else [])
platform_rules = base / "rules"
wifi_rules = base / "mac80211" / "rules"
memdump_makefile = base / "files/package/mtk/memdump_cfg/Makefile"

patterns = os.environ["PRUNE_PACKAGE_GLOBS_TEXT"].splitlines()
symbols = os.environ["PRUNE_DISABLE_SYMBOLS_TEXT"].splitlines()


def atomic_write(path: Path, text: str) -> None:
    """原子替换文件并保留原权限。"""
    mode = path.stat().st_mode
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    finally:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)


def set_disabled(symbol: str) -> bool:
    """删除各层中的重复赋值，并在最具体一层写入唯一的禁用项。"""
    assignment = re.compile(r"^" + re.escape(symbol) + r"=")
    unset = f"# {symbol} is not set"
    changed = False
    for file in config_files:
        lines = file.read_text(encoding="utf-8").splitlines()
        kept = [line for line in lines if not assignment.match(line) and line != unset]
        if kept != lines:
            atomic_write(file, "\n".join(kept) + "\n")
            changed = True
    for file in config_files:
        lines = file.read_text(encoding="utf-8").splitlines()
        if unset not in lines:
            lines.append(unset)
            atomic_write(file, "\n".join(lines) + "\n")
            changed = True
    return changed


def remove_hook_line(text: str, exact: str) -> tuple[str, bool]:
    lines = text.splitlines()
    kept = [line for line in lines if line.strip() != exact]
    return "\n".join(kept) + "\n", kept != lines


def remove_function_lines(text: str, function: str, lines_to_remove: set[str]) -> tuple[str, bool]:
    """只删除指定 shell 函数中的命令，保留其它逻辑。"""
    start_re = re.compile(r"^" + re.escape(function) + r"\s*\(\s*\)\s*\{")
    lines = text.splitlines()
    starts = [i for i, line in enumerate(lines) if start_re.match(line)]
    if len(starts) != 1:
        raise SystemExit(f"ERROR: Expected exactly one {function}() in MTK rules; found {len(starts)}")
    start = starts[0]
    end = next((i for i in range(start + 1, len(lines)) if lines[i].strip() == "}"), None)
    if end is None:
        raise SystemExit(f"ERROR: Unterminated {function}() in MTK rules")
    kept = [line for line in lines[start:end + 1] if line.strip() not in lines_to_remove]
    changed = len(kept) != end - start + 1
    lines[start:end + 1] = kept
    return "\n".join(lines) + "\n", changed


def remove_function(text: str, function: str) -> tuple[str, bool]:
    pattern = re.compile(
        r"(?ms)^" + re.escape(function) + r"\s*\(\s*\)\s*\{.*?^\}\s*\n?"
    )
    matches = list(pattern.finditer(text))
    if len(matches) > 1:
        raise SystemExit(f"ERROR: Multiple definitions of {function}() in MTK rules")
    if not matches:
        return text, False
    match = matches[0]
    return text[:match.start()] + text[match.end():], True


# 只扫描继承层中实际启用的软件包，再按包名通配模式匹配。
enabled_packages = set()
for file in config_files:
    for line in file.read_text(encoding="utf-8").splitlines():
        match = re.match(r"^CONFIG_PACKAGE_([A-Za-z0-9_.+-]+)=(?:y|m)$", line)
        if match:
            enabled_packages.add(match.group(1))

removed = set()
for package in sorted(enabled_packages):
    if any(fnmatch.fnmatchcase(package, pattern) for pattern in patterns):
        # MT7981 WO 固件是设备运行所需项；若将来规则误匹配到它，立即中止。
        if package == "mt7981-wo-firmware":
            raise SystemExit("ERROR: Refusing to remove required mt7981-wo-firmware")
        set_disabled("CONFIG_PACKAGE_" + package)
        removed.add(package)

# 另外显式关闭非软件包形式的选项，例如 BusyBox applet 和内核诊断功能。
for symbol in symbols:
    set_disabled(symbol)

# MTK hook 会为 eMMC QVL 测试重新启用 fio/lsblk/sfdisk/mmc-utils。
# 只移除这四条命令，保留函数以及将来可能加入的其它逻辑。
text = platform_rules.read_text(encoding="utf-8")
text, changed = remove_function_lines(
    text,
    "platform_change_openwrt_config",
    {
        "openwrt_config_enable CONFIG_PACKAGE_fio",
        "openwrt_config_enable CONFIG_PACKAGE_lsblk",
        "openwrt_config_enable CONFIG_PACKAGE_sfdisk",
        "openwrt_config_enable CONFIG_PACKAGE_mmc-utils",
    },
)
if changed:
    atomic_write(platform_rules, text)

# memory_measure.sh 会重新启用 pmap/slabtop 及其内核测量选项，因此移除该 hook。
text = platform_rules.read_text(encoding="utf-8")
text, changed = remove_hook_line(text, ". ${ab_global}/memory_measure.sh")
if changed:
    atomic_write(platform_rules, text)

# 移除可选的 KDB 内核调试器和外置 PHY 固件 hook。
# 保留 MTK 基础网络、流量卸载及 Wi-Fi 启动校准命令。
text = platform_rules.read_text(encoding="utf-8")
for hook_line in (
    "list_add_after $(hooks autobuild_prepare) filogic_change_kernel_config change_kernel_kdb_config",
    "list_append $(hooks autobuild_prepare) airoha_firmware_install",
    "list_add_after $(hooks autobuild_prepare) airoha_firmware_install copy_phy_firmware",
):
    text, _ = remove_hook_line(text, hook_line)
for function in ("change_kernel_kdb_config", "airoha_firmware_install", "copy_phy_firmware"):
    text, _ = remove_function(text, function)
text = re.sub(r"(?m)^[ \t]*extra_firmware(?:\+)?=.*\n", "", text)
text = re.sub(
    r"(?m)^[ \t]*kernel_config_enable CONFIG_EXTRA_FIRMWARE(?:_DIR)?(?:[ \t]+.*)?\n",
    "",
    text,
)

# 下列选项对应诊断功能或 360T7 不具备的外设。
# 暂时保留 DEVAPC、EMIMPU、PCIe PHY；需要针对本机验证后再决定是否关闭。
kernel_disable = (
    # 其它设备的 PHY 和交换芯片驱动；保留 360T7 所需的 MT753X_GSW。
    "CONFIG_AIR_EN8811H_PHY", "CONFIG_AIR_EN8811H_PHY_DEBUGFS",
    "CONFIG_AN8855_GSW", "CONFIG_NET_DSA_MXL862",
    "CONFIG_NET_DSA_TAG_MXL862", "CONFIG_NET_DSA_TAG_MXL862_8021Q",
    "CONFIG_AS21XXX_PHY", "CONFIG_AQUANTIA_PHY", "CONFIG_AIROHA_AN8801_PHY",
    "CONFIG_AIR_AN8811HB_PHY", "CONFIG_AIR_AN8811HB_PHY_DEBUGFS",

    # RFB 外设、传感器和硬件仿真功能。
    "CONFIG_SENSORS_PWM_FAN", "CONFIG_IIO", "CONFIG_ZTS8032",
    "CONFIG_ZTS8232", "CONFIG_THERMAL_EMULATION",
    "CONFIG_PTP_1588_CLOCK", "CONFIG_LEDS_PWM_MULTICOLOR",

    # 内存转储、内核调试器/性能分析等开发诊断功能。
    "CONFIG_MTK_ATF_MEMDUMP", "CONFIG_ARM64_PSEUDO_NMI",
    "CONFIG_ARM64_DEBUG_PRIORITY_MASKING", "CONFIG_CRASH_DUMP",
    "CONFIG_KERNEL_PERF_EVENTS", "CONFIG_KERNEL_PROFILING",
)
for symbol in kernel_disable:
    text = re.sub(
        r"(?m)^[ \t]*kernel_config_enable " + re.escape(symbol) + r"(?:[ \t]+.*)?\n",
        "",
        text,
    )

func_re = re.compile(r"(?ms)^filogic_change_kernel_config\s*\(\s*\)\s*\{.*?^\}")
matches = list(func_re.finditer(text))
if len(matches) != 1:
    raise SystemExit(
        "ERROR: Expected exactly one filogic_change_kernel_config() in MTK rules; "
        f"found {len(matches)}"
    )
body = matches[0].group(0)
for symbol in kernel_disable:
    command = f"\tkernel_config_disable {symbol}"
    if command not in body:
        body = body[:-1].rstrip() + "\n" + command + "\n}"
text = text[:matches[0].start()] + body + text[matches[0].end():]
atomic_write(platform_rules, text)

# 移除未使用的 relayd 无线中继 hook。
# 保留 Wi-Fi coredump hook 和 feeds 初始化 hook。
text = wifi_rules.read_text(encoding="utf-8")
text, changed = remove_hook_line(
    text,
    "list_add_after $(hooks autobuild_prepare) variant_change_openwrt_config change_openwrt_relayd_conf",
)
text, function_changed = remove_function_lines(
    text,
    "change_openwrt_relayd_conf",
    {
        "openwrt_config_enable CONFIG_PACKAGE_relayd",
        "openwrt_config_enable CONFIG_PACKAGE_luci-proto-relay",
    },
)
if changed or function_changed:
    atomic_write(wifi_rules, text)

# memdump-cfg Makefile 默认对所有 MediaTek 目标启用该包；只改 defconfig 不够，
# 因此同时移除这个默认选择，避免它在 Kconfig 阶段被重新选中。
make_text = memdump_makefile.read_text(encoding="utf-8")
default_line = "  DEFAULT:=y if TARGET_mediatek"
count = make_text.splitlines().count(default_line)
if count > 1:
    raise SystemExit("ERROR: Multiple memdump-cfg MediaTek default lines; inspect the feed")
if count == 1:
    atomic_write(memdump_makefile,
                 "\n".join(line for line in make_text.splitlines() if line != default_line) + "\n")

print("已精简的软件包：")
for package in sorted(removed):
    print(f"  - {package}")
print("已关闭的 BusyBox/诊断配置：")
for symbol in symbols:
    print(f"  - {symbol}")
print("已保留 MT7981 Wi-Fi/WO 固件；设备型号仍由 .config 选择。")
print("已保留 CONFIG_MTK_DEVAPC、CONFIG_MTK_EMIMPU 和 CONFIG_PHY_MTK_PCIE；")
print("如需精简这些选项，请先针对 360T7 验证，再作决定。")
if selected_config:
    print(f"已同步精简工作流将加载的配置文件：{selected_config}")
else:
    print("警告：未传入所选 .config；仅修改了 MTK feed 默认配置。")
PY

echo "MTK 25.12 defconfig 精简完成。"
