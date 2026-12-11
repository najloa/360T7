#!/usr/bin/env bash
set -euo pipefail

SOURCE="${1:?缺少源码方案参数}"

case "$SOURCE" in
  openwrt|mediatek-sdk) ;;
  *)
    echo "::error::不支持的源码方案：$SOURCE"
    exit 1
    ;;
esac

# 官方 OpenWrt 需要准备内核源码；
# MediaTek SDK 已经在前面的步骤中完成 prepare。
make target/linux/prepare -j1

# 定位 Linux 内核源码
LINUX_DIR=$(find build_dir/target-* -type f \
  -path '*/drivers/net/ethernet/mediatek/mtk_wed.c' \
  -print -quit | sed 's#/drivers/net/ethernet/mediatek/mtk_wed.c##')

if [[ -z "$LINUX_DIR" ]]; then
  echo "::error::找不到已经准备好的 Linux 内核源码"
  exit 1
fi

echo "Linux 源码目录：$LINUX_DIR"

# 三个目标文件，两种方案均收集
FILES=(
  drivers/net/ethernet/mediatek/mtk_wed.c
  drivers/net/wireless/mediatek/mt76/mt7915/mt7915.h
  drivers/net/ethernet/mediatek/mtk_eth_soc.c
)

# 准备参考文件目录
REF_DIR="$GITHUB_WORKSPACE/wed-patch-reference"

rm -rf "$REF_DIR"
mkdir -p "$REF_DIR"

# 保存修改前的文件，并生成修改副本
for file in "${FILES[@]}"; do
  if [[ ! -f "$LINUX_DIR/$file" ]]; then
    echo "::error::内核文件不存在：$file"
    exit 1
  fi

  name="${file##*/}"

  cp "$LINUX_DIR/$file" "$REF_DIR/${name}_before"
  cp "$LINUX_DIR/$file" "$REF_DIR/${name}_after"
done

# 修改 WED 和 mt76 参数
python3 - "$REF_DIR" "$SOURCE" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
source = sys.argv[2]

defines = {
    "mtk_wed.c": {
        "MTK_WED_RX_RING_SIZE": "512",
    },
    "mt7915.h": {
        "MT7915_RX_RING_SIZE": "512",
        "MT7915_WED_RX_TOKEN_SIZE": "4096",
    },
}

for filename, entries in defines.items():
    path = root / f"{filename}_after"
    lines = path.read_text().splitlines(keepends=True)

    for name, value in entries.items():
        prefix = rf"[ \t]*#define[ \t]+{re.escape(name)}\b"

        matches = [
            i for i, line in enumerate(lines)
            if re.match(prefix, line)
        ]

        if len(matches) != 1:
            raise SystemExit(
                f"错误：{filename} 中 {name} "
                f"匹配到 {len(matches)} 次，预期为 1 次"
            )

        index = matches[0]

        pattern = re.compile(
            rf"^([ \t]*#define[ \t]+{re.escape(name)}[ \t]+)"
            rf"\d+([^\r\n]*)(\r?\n?)$"
        )

        match = pattern.match(lines[index])

        if not match:
            raise SystemExit(
                f"错误：无法识别 {filename} 中 {name} 的定义"
            )

        lines[index] = (
            match.group(1) + value +
            match.group(2) + match.group(3)
        )

    path.write_text("".join(lines))

# mtk_eth_soc.c：
# 官方 OpenWrt 应用修改；
# MediaTek SDK 检查其自身补丁是否已经包含修改。
path = root / "mtk_eth_soc.c_after"
text = path.read_text()

pattern = re.compile(
    r"^([ \t]*)if \(mtk_page_pool_enabled\(eth\)\) \{$",
    re.MULTILINE
)

if source == "openwrt":
    text, count = pattern.subn(
        lambda m: (
            m.group(1) +
            "if (mtk_page_pool_enabled(eth) && "
            "rcu_access_pointer(eth->prog)) {"
        ),
        text
    )

    if count != 1:
        raise SystemExit(
            f"错误：mtk_eth_soc.c 匹配到 {count} 次，预期为 1 次"
        )

else:
    expected = re.compile(
        r"^[ \t]*if \(mtk_page_pool_enabled\(eth\) && "
        r"rcu_access_pointer\(eth->prog\)\) \{$",
        re.MULTILINE
    )

    count = len(expected.findall(text))

    if count != 1:
        print(
            "::warning::MediaTek SDK 的 mtk_eth_soc.c "
            "未找到预期修改，请检查 SDK 补丁"
        )
    else:
        print("MediaTek SDK 已包含 mtk_eth_soc.c 预期修改。")

path.write_text(text)
PY

# 生成最小化补丁
PATCH="$REF_DIR/mtk-wed-mt76.patch"
: > "$PATCH"

for file in "${FILES[@]}"; do
  name="${file##*/}"

  if diff -u \
    --label "a/$file" \
    --label "b/$file" \
    "$REF_DIR/${name}_before" \
    "$REF_DIR/${name}_after" >> "$PATCH"; then
    :
  else
    status=$?

    if (( status != 1 )); then
      echo "::error::生成补丁失败：$file"
      exit "$status"
    fi
  fi
done

# 检查并应用补丁
if [[ -s "$PATCH" ]]; then
  patch --dry-run --batch -p1 -d "$LINUX_DIR" < "$PATCH"
  patch --batch -p1 -d "$LINUX_DIR" < "$PATCH"
else
  echo "无需修改，所有目标文件已经符合要求。"
fi

# 保存实际应用后的文件
for file in "${FILES[@]}"; do
  name="${file##*/}"
  cp "$LINUX_DIR/$file" "$REF_DIR/${name}_after"
done

echo "===== Generated patch ====="
cat "$PATCH"

echo "===== Reference files ====="
ls -lh "$REF_DIR"
