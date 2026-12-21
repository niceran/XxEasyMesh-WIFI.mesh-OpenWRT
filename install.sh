#!/bin/sh
# =============================================================================
# install.sh - 把本文件夹里的 XxEasyMesh 源码装进 OpenWrt/ImmortalWrt 编译树
#
# 用法：
#   ./install.sh /path/to/openwrt
# 或：
#   ./install.sh /path/to/openwrt /path/to/config.seed
#
# 参数 1: OpenWrt 源码根目录（含 rules.mk 的那层）
# 参数 2: 可选，追加编译选项的目标（一般是 <repo>/bt-r320.config 或 .config）
#
# 做了什么：
#   1. packages/xxeasymesh、packages/luci-app-xxeasymesh -> <openwrt>/package/
#   2. files/ 兼容层 overlay -> <openwrt>/files/（若已存在则按文件覆盖）
#   3. 可选：向 config 追加 CONFIG_PACKAGE_* 三行（已存在则不重复）
#   4. 所有 .sh/.init/.config/.json 脚本统一转 LF，避免 bad interpreter
#   5. 二进制 xxeasymeshd 只复制 + chmod，不做任何换行转换
# =============================================================================
set -e

KIT_DIR=$(cd "$(dirname "$0")" && pwd)
OWRT="$1"
CONFIG_SEED="$2"

if [ -z "$OWRT" ] || [ ! -f "$OWRT/rules.mk" ]; then
    echo "用法: $0 <openwrt源码根目录> [config文件]" >&2
    echo "错误: 未找到有效的 OpenWrt 根目录 (rules.mk): $OWRT" >&2
    exit 1
fi

echo "==> XxEasyMesh kit: $KIT_DIR"
echo "==> OpenWrt tree : $OWRT"

# 1) 源码包 -> openwrt/package/
for pkg in xxeasymesh luci-app-xxeasymesh; do
    [ -d "$KIT_DIR/packages/$pkg" ] || { echo "缺少源码包: $pkg" >&2; exit 1; }
    rm -rf "$OWRT/package/$pkg"
    mkdir -p "$OWRT/package"
    cp -r "$KIT_DIR/packages/$pkg" "$OWRT/package/$pkg"
    echo "    [OK] package/$pkg"
done

# 2) files overlay -> openwrt/files/（逐文件覆盖，不删用户已有文件）
mkdir -p "$OWRT/files"
cp -r "$KIT_DIR/files/." "$OWRT/files/"
echo "    [OK] files/ overlay (xxeasymesh-compat)"

# 3) 换行规范化：只对文本脚本，绝不动二进制
find "$OWRT/package/xxeasymesh" "$OWRT/package/luci-app-xxeasymesh" \
     -type f \( -name '*.sh' -o -name '*.init' -o -name '*.config' -o -name '*.json' -o -name 'Makefile' -o -name '*.js' \) \
     -exec sed -i 's/\r$//' {} + 2>/dev/null || true
echo "    [OK] CRLF -> LF (scripts only)"

# 4) 二进制权限
chmod +x "$OWRT/package/xxeasymesh/src/xxeasymeshd" 2>/dev/null || true

# 5) 可选：追加编译选项
if [ -n "$CONFIG_SEED" ] && [ -f "$CONFIG_SEED" ]; then
    for opt in \
        'CONFIG_PACKAGE_xxeasymesh=y' \
        'CONFIG_PACKAGE_luci-app-xxeasymesh=y' \
        'CONFIG_PACKAGE_kmod-nft-bridge=y'; do
        grep -qxF "$opt" "$CONFIG_SEED" || echo "$opt" >> "$CONFIG_SEED"
    done
    echo "    [OK] config 选项已追加到 $CONFIG_SEED"
fi

echo "==> 完成。下一步：make defconfig && make -j，或触发你的云编译 workflow。"
