#!/usr/bin/env bash
# =============================================================================
#  SUSFS 补丁源获取脚本
#
#  功能:
#    - 支持通过输入栏自定义 SUSFS 源仓库与分支/标签/commit
#    - 未指定分支时自动按优先级探测: oki-<android>-<kernel> -> oki-<kernel>
#      -> <android>-<kernel> -> main -> master -> 仓库默认分支
#    - 自动在源仓库中定位适配当前内核版本的 SUSFS 主补丁
#      (50_add_susfs_in_gki-*.patch / 50_add_susfs_in_kernel-*.patch)
#
#  环境变量:
#    SUSFS_REPO        源仓库, 支持完整 URL / owner/repo 简写
#                      默认: https://github.com/cctv18/susfs4oki
#    SUSFS_REF         分支/标签/commit; 留空或 auto 表示自动探测
#    ANDROID_VERSION   例如 android16
#    KERNEL_VERSION    例如 6.12
#
#  用法:
#    bash scripts/susfs_fetch.sh <输出目录>
#    成功后会生成 <输出目录>/susfs.env，供 build.sh source 使用
# =============================================================================
set -euo pipefail

DEST="${1:?用法: susfs_fetch.sh <输出目录>}"
DEST="$(mkdir -p "$DEST" && cd "$DEST" && pwd)"
SRC="$DEST/src"

SUSFS_REPO="${SUSFS_REPO:-https://github.com/cctv18/susfs4oki}"
SUSFS_REF="${SUSFS_REF:-}"
ANDROID_VERSION="${ANDROID_VERSION:-android16}"
KERNEL_VERSION="${KERNEL_VERSION:-6.12}"

log()  { printf '[SUSFS] %s\n' "$*"; }
warn() { printf '[SUSFS][WARN] %s\n' "$*"; }
die()  { printf '[SUSFS][FAIL] %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 规范化仓库地址: 支持 owner/repo 简写
# ---------------------------------------------------------------------------
if [[ "$SUSFS_REPO" == /* || "$SUSFS_REPO" == ./* || "$SUSFS_REPO" == ../* || -d "$SUSFS_REPO" ]]; then
  # 本地路径 / 本地镜像仓库
  SUSFS_REPO="$(cd "$SUSFS_REPO" && pwd)"
elif [[ "$SUSFS_REPO" != http://* && "$SUSFS_REPO" != https://* && "$SUSFS_REPO" != git@* && "$SUSFS_REPO" != ssh://* ]]; then
  # owner/repo 简写
  SUSFS_REPO="https://github.com/${SUSFS_REPO}"
fi
log "SUSFS 源仓库: $SUSFS_REPO"
if [[ -n "$SUSFS_REF" && "$SUSFS_REF" != "auto" ]]; then
  log "指定分支/标签/commit: $SUSFS_REF"
else
  log "未指定分支，自动探测 (优先 oki-${ANDROID_VERSION}-${KERNEL_VERSION})"
fi

# ---------------------------------------------------------------------------
# 克隆源仓库
# ---------------------------------------------------------------------------
rm -rf "$SRC"
REF_USED=""

clone_with_ref() { # clone_with_ref <ref>
  local ref="$1"
  log "尝试克隆分支/标签: $ref"
  if git clone --depth=1 -b "$ref" "$SUSFS_REPO" "$SRC" >/dev/null 2>&1; then
    REF_USED="$ref"
    return 0
  fi
  rm -rf "$SRC"
  return 1
}

if [[ -n "$SUSFS_REF" && "$SUSFS_REF" != "auto" ]]; then
  # 用户显式指定: 失败直接报错，避免静默使用了别的版本
  clone_with_ref "$SUSFS_REF" || die "无法从 $SUSFS_REPO 克隆指定分支/标签/commit: $SUSFS_REF"
else
  for ref in "oki-${ANDROID_VERSION}-${KERNEL_VERSION}" \
             "oki-${KERNEL_VERSION}" \
             "${ANDROID_VERSION}-${KERNEL_VERSION}" \
             "${ANDROID_VERSION}" \
             "main" "master"; do
    if clone_with_ref "$ref"; then break; fi
  done
  if [[ -z "$REF_USED" ]]; then
    log "候选分支均不存在，尝试仓库默认分支"
    if git clone --depth=1 "$SUSFS_REPO" "$SRC" >/dev/null 2>&1; then
      REF_USED="$(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null || echo default)"
    else
      rm -rf "$SRC"
      die "SUSFS 源仓库克隆失败: $SUSFS_REPO"
    fi
  fi
fi

SUSFS_COMMIT="$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo unknown)"
SUSFS_DESC="${SUSFS_REPO}#${REF_USED}@${SUSFS_COMMIT}"
log "已获取: $SUSFS_DESC"

# ---------------------------------------------------------------------------
# 定位 kernel_patches 目录（兼容仓库根目录/一级子目录两种布局）
# ---------------------------------------------------------------------------
KDIR=""
for cand in "$SRC/kernel_patches" "$SRC"/*/kernel_patches; do
  if [[ -d "$cand" && -d "$cand/fs" ]]; then
    KDIR="$cand"
    break
  fi
done
[[ -n "$KDIR" ]] || die "SUSFS 源中找不到 kernel_patches 目录（需要包含 fs/ 与 include/linux/ 的补丁目录）"
log "补丁目录: $KDIR"

# ---------------------------------------------------------------------------
# 自动定位适配当前内核的 SUSFS 主补丁
# ---------------------------------------------------------------------------
pick_patch() {
  local dir="$1"
  local c
  # 1) 精确匹配
  for c in \
    "$dir/50_add_susfs_in_gki-${ANDROID_VERSION}-${KERNEL_VERSION}.patch" \
    "$dir/50_add_susfs_in_gki-${KERNEL_VERSION}.patch" \
    "$dir/50_add_susfs_in_kernel-${KERNEL_VERSION}.patch" \
    "$dir/50_add_susfs_in_gki-${KERNEL_VERSION}-*.patch"; do
    [[ -f "$c" ]] && { printf '%s\n' "$c"; return 0; }
  done
  # 2) 模糊匹配: 优先 gki 且含内核版本号
  c="$(find "$dir" -maxdepth 1 -type f -name '*add_susfs*gki*.patch' 2>/dev/null | grep -F "${KERNEL_VERSION}" | sort | head -n1 || true)"
  [[ -n "$c" ]] && { printf '%s\n' "$c"; return 0; }
  c="$(find "$dir" -maxdepth 1 -type f -name '*add_susfs*.patch' 2>/dev/null | grep -F "${KERNEL_VERSION}" | sort | head -n1 || true)"
  [[ -n "$c" ]] && { printf '%s\n' "$c"; return 0; }
  # 3) 兜底: 任意 SUSFS 主补丁
  c="$(find "$dir" -maxdepth 1 -type f -name '50_add_susfs*.patch' 2>/dev/null | sort | head -n1 || true)"
  [[ -n "$c" ]] && { printf '%s\n' "$c"; return 0; }
  return 1
}

SUSFS_MAIN="$(pick_patch "$KDIR" || true)"
[[ -n "$SUSFS_MAIN" ]] || die "在 $KDIR 中未找到 SUSFS 主补丁 (50_add_susfs_*.patch)，请检查 SUSFS 源"
if [[ "$(basename "$SUSFS_MAIN")" != *"${KERNEL_VERSION}"* ]]; then
  warn "所选补丁文件名不含内核版本 ${KERNEL_VERSION}，可能不适用于当前内核: $(basename "$SUSFS_MAIN")"
fi
log "选用主补丁: $(basename "$SUSFS_MAIN")"

# fs / include 源码目录必须存在
[[ -d "$KDIR/fs" ]] || die "SUSFS 源缺少 kernel_patches/fs 目录"
[[ -d "$KDIR/include/linux" ]] || die "SUSFS 源缺少 kernel_patches/include/linux 目录"

# ---------------------------------------------------------------------------
# 写出环境文件
# ---------------------------------------------------------------------------
cat > "$DEST/susfs.env" <<EOF
SUSFS_SRC='$SRC'
SUSFS_KDIR='$KDIR'
SUSFS_MAIN='$SUSFS_MAIN'
SUSFS_REF_USED='$REF_USED'
SUSFS_COMMIT='$SUSFS_COMMIT'
SUSFS_DESC='$SUSFS_DESC'
EOF
log "完成，已写入 $DEST/susfs.env"
