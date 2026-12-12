
#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-}"
SOURCE="${2:-}"

case "$MODE" in
  generate|apply) ;;
  *)
    echo "::error::用法：$0 {generate|apply} {openwrt|mediatek-sdk}"
    exit 1
    ;;
esac

case "$SOURCE" in
  openwrt)
    SCHEME="openwrt"
    ;;
  mediatek-sdk)
    SCHEME="mtk"
    ;;
  *)
    echo "::error::不支持的源码方案：$SOURCE"
    exit 1
    ;;
esac

TOPDIR="$(pwd)"
REPO_DIR="${GITHUB_WORKSPACE:?缺少 GITHUB_WORKSPACE}"
PATCH_REPO_DIR="$REPO_DIR/scripts/patches/$SCHEME"
REF_DIR="$TOPDIR/wed-patch-reference/$SCHEME"

WED_PATH="drivers/net/ethernet/mediatek/mtk_wed.c"
ETH_PATH="drivers/net/ethernet/mediatek/mtk_eth_soc.c"
MT7915_PATH="mt7915/mt7915.h"

KERNEL_PATCHVER="$(
  sed -n 's/^KERNEL_PATCHVER:=//p' \
    target/linux/mediatek/Makefile | head -n 1
)"

if [[ -z "$KERNEL_PATCHVER" ]]; then
  echo "::error::无法确定 KERNEL_PATCHVER"
  exit 1
fi

KERNEL_PATCH_DIR="target/linux/mediatek/patches-$KERNEL_PATCHVER"
MT76_PATCH_DIR="package/kernel/mt76/patches"

# 返回目录中 999-NNN-*.patch 的最大序号。
max_patch_number() {
  local dir="$1"
  local file
  local number
  local max=0

  [[ -d "$dir" ]] || {
    echo 0
    return
  }

  while IFS= read -r file; do
    if [[ "$file" =~ ^999-([0-9]{3})-.*\.patch$ ]]; then
      number=$((10#${BASH_REMATCH[1]}))
      (( number > max )) && max="$number"
    fi
  done < <(find "$dir" -maxdepth 1 -type f -name '*.patch' -printf '%f\n')

  echo "$max"
}

# 分配下一个 999-NNN 序号。
next_patch_number() {
  local next
  next=$(($(max_patch_number "$1") + 1))

  if (( next > 999 )); then
    echo "::error::补丁序号已超过 999：$1"
    exit 1
  fi

  printf '%03d' "$next"
}

# 生成单文件补丁。
make_patch() {
  local source_file="$1"
  local target_file="$2"
  local patch_file="$3"
  local label="$4"
  local status

  if diff -u \
    --label "a/$label" \
    --label "b/$label" \
    "$source_file" "$target_file" > "$patch_file"; then
    rm -f "$patch_file"
    echo "无需生成补丁：$label"
  else
    status=$?

    if (( status != 1 )); then
      echo "::error::生成补丁失败：$label"
      exit "$status"
    fi

    echo "已生成补丁：$patch_file"
  fi
}

# 安装补丁，并确保其序号排在现有补丁之后。
install_patch() {
  local source_file="$1"
  local target_dir="$2"
  local target_file="$target_dir/${source_file##*/}"
  local sequence
  local max

  mkdir -p "$target_dir"

  if [[ -f "$target_file" ]]; then
    if cmp -s "$source_file" "$target_file"; then
      echo "补丁已存在：$target_file"
      return
    fi

    echo "::error::目标补丁已存在且内容不同：$target_file"
    exit 1
  fi

  if [[ "${source_file##*/}" =~ ^999-([0-9]{3})-.*\.patch$ ]]; then
    sequence=$((10#${BASH_REMATCH[1]}))
  else
    echo "::error::补丁文件名不符合序号规则：$source_file"
    exit 1
  fi

  max=$(max_patch_number "$target_dir")

  if (( sequence <= max )); then
    echo "::error::补丁顺序冲突：$source_file"
    echo "::error::目标目录已有序号为 $max 或更高的补丁"
    exit 1
  fi

  cp "$source_file" "$target_file"
  echo "已安装：$target_file"
}

generate() {
  local linux_dir
  local mt76_dir
  local wed_file
  local eth_file
  local mt7915_file
  local kernel_seq
  local mt76_seq
  local temp_dir

  echo "===== 准备 Linux 内核源码 ====="
  make target/linux/prepare -j1

  echo "===== 准备 mt76 软件包源码 ====="
  make package/kernel/mt76/prepare -j1

  # 定位 Linux 内核源码。
  wed_file="$(
    find build_dir/target-* -type f \
      -path "*/$WED_PATH" -print -quit
  )"

  if [[ -z "$wed_file" ]]; then
    echo "::error::找不到已经准备好的 Linux 内核源码"
    exit 1
  fi

  linux_dir="${wed_file%/$WED_PATH}"

  # 定位独立的 mt76 软件包源码。
  mt7915_file="$(
    find build_dir/target-* -type f \
      -path '*/mt76-*/mt7915/mt7915.h' -print -quit
  )"

  if [[ -z "$mt7915_file" ]]; then
    echo "::error::找不到已经准备好的 mt76 软件包源码"
    exit 1
  fi

  mt76_dir="${mt7915_file%/$MT7915_PATH}"

  eth_file="$linux_dir/$ETH_PATH"

  if [[ ! -f "$eth_file" ]]; then
    echo "::error::内核文件不存在：$ETH_PATH"
    exit 1
  fi

  echo "Linux 源码目录：$linux_dir"
  echo "mt76 源码目录：$mt76_dir"

  # 清理当前源码方案的旧补丁和参考文件。
  rm -rf "$PATCH_REPO_DIR" "$REF_DIR"
  mkdir -p "$PATCH_REPO_DIR" "$REF_DIR"

  # 保存修改前的文件。
  cp "$wed_file" "$REF_DIR/mtk_wed.c_before"
  cp "$eth_file" "$REF_DIR/mtk_eth_soc.c_before"
  cp "$mt7915_file" "$REF_DIR/mt7915.h_before"

  # 修改参考文件，不直接修改源码。
  cp "$wed_file" "$REF_DIR/mtk_wed.c_after"
  cp "$eth_file" "$REF_DIR/mtk_eth_soc.c_after"
  cp "$mt7915_file" "$REF_DIR/mt7915.h_after"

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

# 官方 OpenWrt 修改 mtk_eth_soc.c；
# SDK 只检查，不修改。
path = root / "mtk_eth_soc.c_after"
text = path.read_text()

original = re.compile(
    r"^([ \t]*)if \(mtk_page_pool_enabled\(eth\)\) \{$",
    re.MULTILINE
)

expected = re.compile(
    r"^[ \t]*if \(mtk_page_pool_enabled\(eth\) && "
    r"rcu_access_pointer\(eth->prog\)\) \{$",
    re.MULTILINE
)

if source == "openwrt":
    count = len(original.findall(text))
    expected_count = len(expected.findall(text))

    if count == 1:
        text = original.sub(
            lambda m: (
                m.group(1) +
                "if (mtk_page_pool_enabled(eth) && "
                "rcu_access_pointer(eth->prog)) {"
            ),
            text
        )
    elif expected_count != 1:
        raise SystemExit(
            "错误：mtk_eth_soc.c 未找到唯一的原始条件或预期修改"
        )

    path.write_text(text)

else:
    count = len(expected.findall(text))

    if count != 1:
        print(
            "::warning::MediaTek SDK 的 mtk_eth_soc.c "
            "未找到预期修改，请检查 SDK 补丁"
        )
    else:
        print("MediaTek SDK 已包含 mtk_eth_soc.c 预期修改。")
PY

  # 根据准备完成后的补丁目录分配序号。
  kernel_seq=$(next_patch_number "$KERNEL_PATCH_DIR")
  mt76_seq=$(next_patch_number "$MT76_PATCH_DIR")

  temp_dir=$(mktemp -d)
  trap 'rm -rf "$temp_dir"' RETURN

  # Linux 内核补丁：WED。
  make_patch \
    "$REF_DIR/mtk_wed.c_before" \
    "$REF_DIR/mtk_wed.c_after" \
    "$temp_dir/999-${kernel_seq}-${SCHEME}-mtk-wed.patch" \
    "$WED_PATH"

  # mt76 软件包补丁：MT7915。
  make_patch \
    "$REF_DIR/mt7915.h_before" \
    "$REF_DIR/mt7915.h_after" \
    "$temp_dir/999-${mt76_seq}-${SCHEME}-mt7915.patch" \
    "$MT7915_PATH"

  # 仅官方 OpenWrt 生成以太网驱动补丁。
  if [[ "$SOURCE" == "openwrt" ]]; then
    kernel_seq=$(printf '%03d' "$((10#$kernel_seq + 1))")

    make_patch \
      "$REF_DIR/mtk_eth_soc.c_before" \
      "$REF_DIR/mtk_eth_soc.c_after" \
      "$temp_dir/999-${kernel_seq}-${SCHEME}-mtk-eth.patch" \
      "$ETH_PATH"
  fi

  # 验证补丁可应用，并应用到准备好的源码。
  shopt -s nullglob
  local_patches=("$temp_dir"/*.patch)

  for patch_file in "${local_patches[@]}"; do
    if [[ "$patch_file" == *"-mt7915.patch" ]]; then
      target_dir="$mt76_dir"
    else
      target_dir="$linux_dir"
    fi

    patch --dry-run --batch -p1 -d "$target_dir" < "$patch_file"
    patch --batch -p1 -d "$target_dir" < "$patch_file"

    cp "$patch_file" "$PATCH_REPO_DIR/"
  done

  # 保存实际修改后的参考文件。
  cp "$linux_dir/$WED_PATH" "$REF_DIR/mtk_wed.c_after"
  cp "$linux_dir/$ETH_PATH" "$REF_DIR/mtk_eth_soc.c_after"
  cp "$mt76_dir/$MT7915_PATH" "$REF_DIR/mt7915.h_after"

  echo "===== 生成的补丁 ====="
  if compgen -G "$PATCH_REPO_DIR/*.patch" > /dev/null; then
    for patch_file in "$PATCH_REPO_DIR"/*.patch; do
      echo "----- ${patch_file##*/} -----"
      cat "$patch_file"
    done
  else
    echo "所有目标文件已经符合要求，无需生成补丁。"
  fi

  echo "===== 参考文件 ====="
  ls -lh "$REF_DIR"
}

apply() {
  local found=0
  local patch_file

  shopt -s nullglob
  local patches=("$PATCH_REPO_DIR"/*.patch)

  if (( ${#patches[@]} == 0 )); then
    echo "::warning::没有找到 $SCHEME 对应的 WED / mt76 补丁，跳过应用"
    return 0
  fi

  for patch_file in "${patches[@]}"; do
    case "$patch_file" in
      *-mtk-wed.patch|*-mtk-eth.patch)
        install_patch "$patch_file" "$KERNEL_PATCH_DIR"
        found=1
        ;;
      *-mt7915.patch)
        install_patch "$patch_file" "$MT76_PATCH_DIR"
        found=1
        ;;
      *)
        echo "::error::无法识别补丁文件：$patch_file"
        exit 1
        ;;
    esac
  done

  if (( found )); then
    echo "WED / mt76 补丁安装完成。"
  fi
}

case "$MODE" in
  generate)
    generate
    ;;
  apply)
    apply
    ;;
esac
