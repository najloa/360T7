#!/usr/bin/env bash
set -euo pipefail

FILE="feeds/softmac_wifi_scripts/files-ucode/lib/netifd/wireless/mac80211.sh"

if [[ ! -f "$FILE" ]]; then
    echo "::error::找不到目标文件：$FILE"
    exit 1
fi

python3 - "$FILE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text().splitlines()

sr_enable = [
    i for i, line in enumerate(lines)
    if 'data.config.sr_enable' in line
]

sr_enhanced = [
    i for i, line in enumerate(lines)
    if 'data.config.sr_enhanced' in line
]

print(f"目标文件：{path}")
print(f"sr_enable 匹配数量：{len(sr_enable)}")
print(f"sr_enhanced 匹配数量：{len(sr_enhanced)}")

if len(sr_enable) == 1 and len(sr_enhanced) == 1:
    i, j = sr_enable[0], sr_enhanced[0]

    if '${data.phy}/mt76/sr_enable' in lines[i] and \
       '${data.phy}/mt76/sr_enhanced_enable' in lines[j]:
        print("SR debugfs 修复已经存在，跳过。")
        sys.exit(0)

    indent = lines[i][:len(lines[i]) - len(lines[i].lstrip())]

    if i == j or 'system(' not in lines[i] or 'system(' not in lines[j]:
        print("::error::匹配到了 SR 配置，但代码结构与预期不符。")
    else:
        lines[i] = [
            f'{indent}let sr_enable_path = `/sys/kernel/debug/ieee80211/${{data.phy}}/mt76/sr_enable`;',
            f'{indent}if (fs.access(sr_enable_path, "w"))',
            f'{indent}\tsystem(`echo "${{data.config.sr_enable}}" > ${{sr_enable_path}}`);'
        ]
        lines[j] = [
            f'{indent}let sr_enhanced_path = `/sys/kernel/debug/ieee80211/${{data.phy}}/mt76/sr_enhanced_enable`;',
            f'{indent}if (fs.access(sr_enhanced_path, "w"))',
            f'{indent}\tsystem(`echo "${{data.config.sr_enhanced}}" > ${{sr_enhanced_path}}`);'
        ]

        for index in sorted([i, j], reverse=True):
            lines[index:index + 1] = (
                lines[index] if isinstance(lines[index], list)
                else [lines[index]]
            )

        path.write_text('\n'.join(lines) + '\n')
        print("SR debugfs 修复完成。")
        sys.exit(0)

print("::error::无法安全识别 SR 配置代码，未修改源码。")
print("\n以下是目标文件中 SR 相关代码：")

for i, line in enumerate(lines):
    if 'sr_enable' in line or 'sr_enhanced' in line:
        start = max(0, i - 2)
        end = min(len(lines), i + 3)
        print(f"\n--- 第 {i + 1} 行附近 ---")
        for n in range(start, end):
            print(f"{n + 1}: {lines[n]}")

sys.exit(1)
PY
