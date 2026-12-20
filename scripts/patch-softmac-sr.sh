#!/usr/bin/env bash
set -euo pipefail

FILE="feeds/softmac_wifi_scripts/files-ucode/lib/netifd/wireless/mac80211.sh"

if [[ ! -f "$FILE" ]]; then
    echo "::error::找不到 MediaTek ucode 无线脚本：$FILE"
    exit 1
fi

python3 - "$FILE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()

old = '''system(`echo "${data.config.sr_enable}" > /sys/kernel/debug/ieee80211/phy0/mt76/band${data.config.radio}/sr_enable`);
system(`echo "${data.config.sr_enhanced}" > /sys/kernel/debug/ieee80211/phy0/mt76/band${data.config.radio}/sr_enhanced_enable`);'''

new = '''let sr_enable_path = `/sys/kernel/debug/ieee80211/${data.phy}/mt76/sr_enable`;
let sr_enhanced_path = `/sys/kernel/debug/ieee80211/${data.phy}/mt76/sr_enhanced_enable`;

if (fs.access(sr_enable_path, "w"))
        system(`echo "${data.config.sr_enable}" > ${sr_enable_path}`);

if (fs.access(sr_enhanced_path, "w"))
        system(`echo "${data.config.sr_enhanced}" > ${sr_enhanced_path}`);'''

if new in text:
    print("SR debugfs 修复已经存在，跳过。")
elif old in text:
    path.write_text(text.replace(old, new, 1))
    print("已修复 MT76 SR debugfs 路径及接口兼容问题。")
else:
    print("::error::未找到预期的 SR 配置代码，源码可能已经变化。")
    sys.exit(1)
PY
