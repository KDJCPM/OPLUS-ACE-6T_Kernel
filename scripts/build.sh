#!/usr/bin/env bash
# =============================================================================
#  OPLUS-ACE-6T_Kernel 内核构建脚本
#  设备: 一加 ACE 6T (PLR110 / sm8845 / canoe)  内核: 6.12.38
#
#  仅在 GitHub Actions 中运行（不要求本地编译）。
#  用法: 由 .github/workflows/build.yml 调用，通过环境变量控制功能。
#
#  主要环境变量:
#    KSU_TYPE            ksunext | ksu | none          (默认 ksunext)
#    SUSFS_ENABLE        true | false                  (默认 true, ksunext 时必开)
#    DROIDSPACES_MODE    full | false                  (默认 full)
#    CGROUP_PIDS         true | false                  (默认 true)
#    CGROUP_DEVICE       true | false                  (默认 true)
#    NET_EXT             true | false                  (默认 true)
#    LZ4_ENABLE          true | false                  (默认 true)
#    ADIOS_ENABLE        true | false                  (默认 true)
#    BBR_ENABLE          false | true | default        (默认 false)
#    KERNEL_RELEASE      自定义 uname 后缀              (默认官方 6.12.38 后缀)
#    SOURCE_REF          内核源码分支/commit            (默认 OnePlusOSS ace_6t 分支)
# =============================================================================
set -euo pipefail

# ----------------------------- 日志辅助 --------------------------------------
log()  { printf '\n\033[1;36m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*"; }
ok()   { printf '\033[1;32m[ OK ] %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[WARN] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[FAIL] %s\033[0m\n' "$*" >&2; exit 1; }

# ----------------------------- 参数解析 --------------------------------------
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT}"
BW="$WORKSPACE/kernel_workspace"
COMMON="$BW/common"
PATCHES="$ROOT/patches"
CONFIGS="$ROOT/configs"

KSU_TYPE="${KSU_TYPE:-ksunext}"
# 指定内置 KernelSU 管理器源码的 commit/tag/分支（留空=跟随上游最新）
KSU_COMMIT="${KSU_COMMIT:-}"
KSU_COMMIT_RESOLVED=""
SUSFS_ENABLE="${SUSFS_ENABLE:-true}"
# SUSFS 补丁源（可通过 workflow 输入栏自定义）
SUSFS_REPO="${SUSFS_REPO:-https://github.com/cctv18/susfs4oki}"
SUSFS_REF="${SUSFS_REF:-}"
DROIDSPACES_MODE="${DROIDSPACES_MODE:-full}"
CGROUP_PIDS="${CGROUP_PIDS:-true}"
CGROUP_DEVICE="${CGROUP_DEVICE:-true}"
NET_EXT="${NET_EXT:-true}"
LZ4_ENABLE="${LZ4_ENABLE:-true}"
ADIOS_ENABLE="${ADIOS_ENABLE:-true}"
BBR_ENABLE="${BBR_ENABLE:-false}"

SOURCE_OWNER="${SOURCE_OWNER:-OnePlusOSS}"
SOURCE_REPO="${SOURCE_REPO:-android_kernel_common_oneplus_sm8845}"
SOURCE_REF="${SOURCE_REF:-oneplus/sm8845_b_16.0.0_ace_6t}"
TOOLCHAIN_TAG="${TOOLCHAIN_TAG:-LLVM-Clang19-r536225}"
TOOLCHAIN_BASE="https://github.com/cctv18/oneplus_sm8650_toolchain/releases/download/${TOOLCHAIN_TAG}"

# 官方 6.12.38 OKI 内核的 uname 后缀（vendor_dlkm 内厂商模块的 vermagic 必须完全一致）
DEFAULT_RELEASE="android16-5-g8c67d4274c0a-ab14275539-4k"
KERNEL_RELEASE="${KERNEL_RELEASE:-$DEFAULT_RELEASE}"
KERNEL_SUFFIX_USER="${KERNEL_SUFFIX:-}"

ANDROID_VERSION="android16"
KERNEL_VERSION="6.12"
SUB_VERSION="38"

export ARCH=arm64
export SUBARCH=arm64

# ----------------------------- 前置校验 --------------------------------------
log "任务参数"
echo "  设备            : 一加 ACE 6T (sm8845)"
echo "  内核版本        : ${KERNEL_VERSION}.${SUB_VERSION}"
echo "  内核源码        : ${SOURCE_OWNER}/${SOURCE_REPO}@${SOURCE_REF}"
echo "  Droidspaces     : ${DROIDSPACES_MODE}"
echo "  KernelSU        : ${KSU_TYPE}"
echo "  KSU 版本锁定    : ${KSU_COMMIT:-最新(跟随上游)}"
echo "  SUSFS           : ${SUSFS_ENABLE}"
echo "  SUSFS 源        : ${SUSFS_REPO} (ref=${SUSFS_REF:-auto})"
echo "  CGROUP_PIDS     : ${CGROUP_PIDS}"
echo "  CGROUP_DEVICE   : ${CGROUP_DEVICE}"
echo "  网络增强        : ${NET_EXT}"
echo "  ADIOS           : ${ADIOS_ENABLE}"
echo "  LZ4/zstd        : ${LZ4_ENABLE} (源码已内置时自动跳过补丁)"
echo "  BBR             : ${BBR_ENABLE}"
echo "  uname 后缀      : ${KERNEL_RELEASE}${KERNEL_SUFFIX_USER:+-$KERNEL_SUFFIX_USER}"

# SURFS 为可选项：KernelSU Next / BakaSU 等在关闭 SUSFS 时分别使用 tracepoint /
# 自身默认 hook 模式（本内核已启用 CONFIG_KPROBES/KRETPROBES）。
if [[ "$SUSFS_ENABLE" != "true" ]]; then
  warn "未启用 SUSFS：将按各管理器的非 SUSFS 模式构建（KernelSU Next→tracepoint hook，BakaSU→tracepoint hook）"
fi
if [[ "$KSU_TYPE" != "ksunext" && "$KSU_TYPE" != "bakasu" && "$KSU_TYPE" != "sukisu" && "$KSU_TYPE" != "ksu" && "$KSU_TYPE" != "none" ]]; then
  die "KSU_TYPE 只能是 ksunext / bakasu / sukisu / ksu / none"
fi
# 允许 commit 哈希 / tag / 分支名；禁止空白和 shell 特殊字符
if [[ -n "$KSU_COMMIT" && ! "$KSU_COMMIT" =~ ^[A-Za-z0-9._/@-]+$ ]]; then
  die "KSU_COMMIT 只能是 commit 哈希 / tag / 分支名（当前值: ${KSU_COMMIT}）"
fi
if [[ "$KSU_TYPE" == "none" && -n "$KSU_COMMIT" ]]; then
  warn "ksu_type=none 时 KSU_COMMIT 将被忽略"
  KSU_COMMIT=""
fi

mkdir -p "$BW"
cd "$BW"

# ----------------------------- 工具函数 --------------------------------------
fetch() { # fetch <url> <outfile>
  local url="$1" out="$2"
  if [[ -s "$out" ]]; then ok "已存在 $out，跳过下载"; return 0; fi
  log "下载 $(basename "$out")"
  if command -v aria2c >/dev/null 2>&1; then
    aria2c -s16 -x16 -k1M --retry-wait=5 -m5 -o "$(basename "$out")" -d "$(dirname "$out")" "$url" \
      || curl -L --retry 5 --retry-delay 5 -o "$out" "$url"
  else
    curl -L --retry 5 --retry-delay 5 -o "$out" "$url"
  fi
  [[ -s "$out" ]] || die "下载失败: $url"
}

apply_patch_required() { # apply_patch_required <file>
  local f="$1"; local name; name="$(basename "$f")"
  log "应用补丁(必须): $name"
  patch -p1 -F3 --no-backup-if-mismatch < "$f" || die "关键补丁应用失败: $name"
  ok "补丁应用成功: $name"
}

apply_patch_besteffort() { # apply_patch_besteffort <file>
  local f="$1"; local name; name="$(basename "$f")"
  log "应用补丁(尽力): $name"
  # 已经应用过（反向可打）则跳过
  if patch -p1 -F3 --dry-run --reverse --silent < "$f" >/dev/null 2>&1; then
    ok "补丁已存在(已应用)，跳过: $name"; return 0
  fi
  # 先整体 dry-run，必须在当前源码上完全可打才真正应用，避免半套补丁污染源码
  if patch -p1 -F3 --dry-run --silent < "$f" >/dev/null 2>&1; then
    patch -p1 -F3 --no-backup-if-mismatch < "$f" >/dev/null
    ok "补丁应用成功: $name"
  else
    warn "补丁与当前源码不匹配（可能已内置/版本不同），整体跳过: $name"
  fi
}

# 校验 KernelSU 仓库是否切换到了用户指定的 commit/tag/分支
check_ksu_pin() { # check_ksu_pin <期望ref(可为空)> <仓库目录>
  local want="$1" dir="$2" have want_sha
  [[ -z "$want" ]] && return 0
  have="$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)"
  [[ -n "$have" ]] || die "无法读取 KernelSU 仓库 HEAD: $dir"
  want_sha="$(git -C "$dir" rev-parse "${want}^{commit}" 2>/dev/null || true)"
  if [[ -n "$want_sha" && "$want_sha" == "$have" ]]; then
    KSU_COMMIT_RESOLVED="$(git -C "$dir" rev-parse --short=12 HEAD)"
    ok "KernelSU 已锁定到指定版本: ${want} (${KSU_COMMIT_RESOLVED})"
    return 0
  fi
  die "KernelSU 未能切换到指定版本 ${want}（当前 HEAD: ${have}），请检查 commit/tag/分支是否存在"
}

# =============================================================================
# 0. 依赖检查
# =============================================================================
log "步骤 0/9: 检查构建依赖"
for bin in git make bc bison flex zip unzip curl python3; do
  command -v "$bin" >/dev/null 2>&1 || die "缺少依赖命令: $bin"
done
ok "依赖检查通过"

# =============================================================================
# 1. 下载内核源码
# =============================================================================
log "步骤 1/9: 获取内核源码 ${SOURCE_OWNER}/${SOURCE_REPO}@${SOURCE_REF}"
if [[ ! -d "$COMMON" ]]; then
  if [[ "$SOURCE_REF" =~ ^[0-9a-f]{7,40}$ ]]; then
    SRC_URL="https://codeload.github.com/${SOURCE_OWNER}/${SOURCE_REPO}/zip/${SOURCE_REF}"
  else
    SRC_URL="https://codeload.github.com/${SOURCE_OWNER}/${SOURCE_REPO}/zip/refs/heads/${SOURCE_REF}"
  fi
  fetch "$SRC_URL" "$BW/kernel_src.zip"
  log "解压内核源码..."
  ( cd "$BW" && unzip -q kernel_src.zip )
  SRC_DIR="$(find "$BW" -maxdepth 1 -type d -name 'android_kernel_*' | head -n1)"
  [[ -n "$SRC_DIR" ]] || die "源码解压目录未找到"
  mv "$SRC_DIR" "$COMMON"
  rm -f "$BW/kernel_src.zip"
fi
ok "内核源码就绪: $COMMON"
echo "源码大小: $(du -sh "$COMMON" | cut -f1)"

# =============================================================================
# 2. 下载 Clang 19 / Rust 1.82 / build-tools 工具链
# =============================================================================
log "步骤 2/9: 获取编译工具链"
fetch "$TOOLCHAIN_BASE/clang-r536225.zip" "$BW/clang.zip"
fetch "$TOOLCHAIN_BASE/rust.zip" "$BW/rust.zip"
fetch "$TOOLCHAIN_BASE/build-tools.zip" "$BW/build-tools.zip"

run_parallel_downloads() {
  ( [[ -x "$BW/clang19/bin/clang" ]] || { mkdir -p "$BW/clang19" && unzip -q "$BW/clang.zip" -d "$BW/clang19"; } ) &
  P1=$!
  ( [[ -x "$BW/rust/bin/rustc" ]] || { mkdir -p "$BW/rust" && unzip -q "$BW/rust.zip" -d "$BW/rust"; } ) &
  P2=$!
  ( [[ -x "$BW/build-tools/bin/lz4" || -d "$BW/build-tools" ]] || unzip -q "$BW/build-tools.zip" -d "$BW" ) &
  P3=$!
  wait $P1 $P2 $P3
}
run_parallel_downloads
# build-tools 压缩包顶层目录名可能不是 build-tools
if [[ ! -d "$BW/build-tools" ]]; then
  BT_DIR="$(find "$BW" -maxdepth 1 -type d -name 'build-tools*' | head -n1)"
  if [[ -n "$BT_DIR" && "$BT_DIR" != "$BW/build-tools" ]]; then
    ln -sfn "$BT_DIR" "$BW/build-tools"
  fi
fi
[[ -x "$BW/clang19/bin/clang" ]] || die "Clang 工具链解压失败"
ok "工具链就绪: $("$BW/clang19/bin/clang" --version | head -n1)"

# 去除源码 -dirty 后缀，避免内核版本号被污染
for f in "$COMMON/scripts/setlocalversion"; do
  sed -i 's/ -dirty//g' "$f"
done

# =============================================================================
# 3. 集成 KernelSU (可选)
# =============================================================================
log "步骤 3/9: 集成 KernelSU (${KSU_TYPE})"
cd "$BW"
KSU_VERSION=""
case "$KSU_TYPE" in
  ksunext)
    KSU_REF="${KSU_COMMIT:-dev-susfs}"
    if [[ -n "$KSU_COMMIT" ]]; then
      log "KernelSU Next: 按指定版本构建 (${KSU_COMMIT})"
    fi
    curl -LSs "https://raw.githubusercontent.com/pershoot/KernelSU-Next/refs/heads/dev-susfs/kernel/setup.sh" | bash -s "$KSU_REF" \
      || die "KernelSU-Next setup.sh 执行失败"
    cd "$BW/KernelSU-Next"
    check_ksu_pin "$KSU_COMMIT" "$BW/KernelSU-Next"
    if [[ -n "$KSU_COMMIT" ]]; then
      # 指定了版本: 用本地 git 历史计算版本号
      KSU_VERSION="$(expr "$(git rev-list --count HEAD 2>/dev/null || echo 1)" + 30000 2>/dev/null)" || KSU_VERSION=33497
    else
      KSU_VERSION="$(expr $(curl -sI "https://api.github.com/repos/pershoot/KernelSU-Next/commits?sha=dev&per_page=1" | grep -i "link:" | sed -n 's/.*page=\([0-9]*\)>; rel="last".*/\1/p') + 30000)" || KSU_VERSION=33497
    fi
    [[ "$KSU_VERSION" =~ ^[0-9]+$ ]] || KSU_VERSION=33497
    [[ -n "$KSU_COMMIT" ]] || KSU_COMMIT_RESOLVED="$(git rev-parse --short=12 HEAD 2>/dev/null || true)"
    if [[ -f kernel/Kbuild ]]; then
      sed -i "s/KSU_VERSION_FALLBACK := 1/KSU_VERSION_FALLBACK := $KSU_VERSION/g" kernel/Kbuild
      KSU_GIT_TAG="$(curl -sL "https://api.github.com/repos/KernelSU-Next/KernelSU-Next/tags" | grep -o '"name": *"[^"]*"' | head -n 1 | sed 's/"name": "//;s/"//')"
      if [[ -n "${KSU_GIT_TAG:-}" ]]; then
        sed -i "s/KSU_VERSION_TAG_FALLBACK := v0.0.1/KSU_VERSION_TAG_FALLBACK := $KSU_GIT_TAG/g" kernel/Kbuild
      fi
    fi
    rm -rf .git
    # 为 KernelSU Next 增加 WildKSU / pershoot 管理器签名支持
    if [[ -f "$COMMON/drivers/kernelsu/apk_sign.c" ]]; then
      ( cd "$COMMON/drivers/kernelsu" && patch -p2 -N -F3 < "$PATCHES/misc/apk_sign.patch" ) || warn "apk_sign 补丁未应用（非致命）"
    fi
    ;;
  bakasu|sukisu)
    # 参考 cctv18/oppo_oplus_realme_sm8850: 由于 SukiSU 长期未维护，
    # sukisu 选项与 bakasu 使用同一套源码（BakaSU，前身 ReSukiSU），
    # 且 BakaSU 管理器兼容 SukiSU Ultra 管理器。
    if [[ "$KSU_TYPE" == "sukisu" ]]; then
      warn "SukiSU Ultra 已长期未维护，按参考工程做法重定向到 BakaSU 源码（兼容 SukiSU 管理器）"
    fi
    log "配置 BakaSU（KernelSU 分支，内置 SUSFS inline hook 支持）..."
    curl -LSs "https://raw.githubusercontent.com/Baka-SU/BakaSU/refs/heads/main/kernel/setup.sh" | bash -s "${KSU_COMMIT:-main}" \
      || die "BakaSU setup.sh 执行失败"
    cd "$BW/KernelSU"
    check_ksu_pin "$KSU_COMMIT" "$BW/KernelSU"
    if [[ -n "$KSU_COMMIT" ]]; then
      KSU_VERSION="$(expr "$(git rev-list --count HEAD 2>/dev/null || echo 1)" + 30700 2>/dev/null)" || KSU_VERSION=30700
    else
      KSU_VERSION="$(expr "$(git rev-list --count main 2>/dev/null || echo 1)" + 30700 2>/dev/null)" || KSU_VERSION=30700
    fi
    [[ "$KSU_VERSION" =~ ^[0-9]+$ ]] || KSU_VERSION=30700
    [[ -n "$KSU_COMMIT" ]] || KSU_COMMIT_RESOLVED="$(git rev-parse --short=12 HEAD 2>/dev/null || true)"
    ;;
  ksu)
    curl -LSs "https://raw.githubusercontent.com/tiann/KernelSU/refs/heads/main/kernel/setup.sh" | bash -s "${KSU_COMMIT:-main}" \
      || die "KernelSU setup.sh 执行失败"
    cd "$BW/KernelSU"
    check_ksu_pin "$KSU_COMMIT" "$BW/KernelSU"
    if [[ -n "$KSU_COMMIT" ]]; then
      KSU_VERSION="$(expr "$(git rev-list --count HEAD 2>/dev/null || echo 1)" + 30000 2>/dev/null)" || KSU_VERSION=30000
    else
      KSU_VERSION="$(expr $(curl -sI "https://api.github.com/repos/tiann/KernelSU/commits?sha=main&per_page=1" | grep -i "link:" | sed -n 's/.*page=\([0-9]*\)>; rel="last".*/\1/p') + 30000)" || KSU_VERSION=30000
    fi
    [[ "$KSU_VERSION" =~ ^[0-9]+$ ]] || KSU_VERSION=30000
    [[ -n "$KSU_COMMIT" ]] || KSU_COMMIT_RESOLVED="$(git rev-parse --short=12 HEAD 2>/dev/null || true)"
    sed -i "s/DKSU_VERSION=16/DKSU_VERSION=${KSU_VERSION}/" kernel/Kbuild 2>/dev/null || true
    rm -rf .git
    ;;
  none)
    ok "不集成 KernelSU"
    ;;
esac
# KernelSU-Next (dev-susfs) 新版本把 uapi/ 放在仓库根目录，其 Kbuild 通过
# -I$(KSU_KERNEL_DIR)/.. 引用；在 O=out 构建时该相对路径会解析到错误位置，
# 这里补两条软链接保证 uapi/ 与 include/ 能被正确找到（不影响内核源码）。
if [[ -d "$BW/KernelSU-Next/uapi" ]]; then
  ln -sfn KernelSU-Next/uapi "$BW/uapi"
fi
if [[ -d "$BW/KernelSU/uapi" ]]; then
  ln -sfn KernelSU/uapi "$BW/uapi"
fi
if [[ -d "$COMMON/drivers" && ! -e "$BW/drivers" ]]; then
  ln -sfn common/drivers "$BW/drivers"
fi
ok "KernelSU 配置完成 (版本: ${KSU_VERSION:-none}, 提交: ${KSU_COMMIT_RESOLVED:-未知})"

# =============================================================================
# 4. SUSFS 补丁 (自动获取)
# =============================================================================
log "步骤 4/9: SUSFS"
if [[ "$SUSFS_ENABLE" == "true" ]]; then
  if [[ "$KSU_TYPE" == "none" ]]; then
    warn "未内置 KernelSU，无法使用 SUSFS，自动跳过"
    SUSFS_ENABLE="false"
  else
    # 获取 SUSFS 源（支持 workflow 输入栏自定义仓库/分支，自动探测适配版本）
    log "获取 SUSFS 补丁源: ${SUSFS_REPO} (ref=${SUSFS_REF:-auto})"
    SUSFS_REPO="$SUSFS_REPO" \
    SUSFS_REF="$SUSFS_REF" \
    ANDROID_VERSION="$ANDROID_VERSION" \
    KERNEL_VERSION="$KERNEL_VERSION" \
      bash "$ROOT/scripts/susfs_fetch.sh" "$BW/susfs" \
      || die "SUSFS 补丁源获取失败 (repo=${SUSFS_REPO}, ref=${SUSFS_REF:-auto})"
    # shellcheck disable=SC1091
    source "$BW/susfs/susfs.env"
    log "SUSFS 来源: ${SUSFS_DESC}"

    cd "$COMMON"
    cp -a "$SUSFS_KDIR/fs/." "$COMMON/fs/"
    cp -a "$SUSFS_KDIR/include/linux/." "$COMMON/include/linux/"
    apply_patch_required "$SUSFS_MAIN"

    if [[ "$KSU_TYPE" == "ksu" ]]; then
      KSU_SUSFS_PATCH="$SUSFS_KDIR/KernelSU/10_enable_susfs_for_ksu.patch"
      if [[ -f "$KSU_SUSFS_PATCH" ]]; then
        cp "$KSU_SUSFS_PATCH" "$BW/KernelSU/"
        if ( cd "$BW/KernelSU" && patch -p1 -F3 --dry-run --silent < 10_enable_susfs_for_ksu.patch >/dev/null 2>&1 ); then
          ( cd "$BW/KernelSU" && patch -p1 -F3 < 10_enable_susfs_for_ksu.patch )
          ok "原版 KernelSU 的 SUSFS 补丁应用成功"
        else
          warn "原版 KernelSU (tiann) 的 SUSFS 补丁与当前上游源码不兼容，自动回退为「无 SUSFS」构建"
          warn "如需 SUSFS，请使用 ksu_type=ksunext (KernelSU Next)"
          SUSFS_ENABLE="false"
        fi
      else
        warn "当前 SUSFS 源不含 KernelSU/10_enable_susfs_for_ksu.patch，原版 KernelSU 回退为「无 SUSFS」构建"
        SUSFS_ENABLE="false"
      fi
    fi
    ok "SUSFS 集成完成: $(basename "$SUSFS_MAIN")"
  fi
else
  ok "未启用 SUSFS"
fi

# =============================================================================
# 5. 应用 Droidspaces / 内核补丁
# =============================================================================
log "步骤 5/9: 应用内核补丁"
cd "$COMMON"

if [[ "$DROIDSPACES_MODE" == "full" ]]; then
  # 5.1 fulldocker GKI 6.12 大补丁: ABI 安全的 cgroup devices/pids/misc/perf +
  #     netns / nftables / netfilter 结构体布局重排，是“完整内核要求”得以满足的关键
  apply_patch_required "$PATCHES/core/0001-fulldocker-gki-6.12.patch"
  # 针对 6.12.38 较新源码的版本适配修正（上游新增的 READ_ONCE 访问点）
  for fix in "$PATCHES"/core/*-fixup*.patch; do
    if [[ -f "$fix" ]]; then apply_patch_required "$fix"; fi
  done
elif [[ "$DROIDSPACES_MODE" == "standard" ]]; then
  # 保守模式: 仅开启命名空间，不启用 device/pids cgroup（无 ABI 风险）
  apply_patch_besteffort "$PATCHES/droidspaces/fix_sysvipc_kabi_a16-6.12.patch"
  if [[ "$CGROUP_PIDS" == "true" ]]; then
    apply_patch_required "$PATCHES/cgroup/fix_cgroup_limits_kabi_6.12.38.patch"
  fi
else
  ok "未启用 Droidspaces 支持，跳过核心补丁"
fi

# 5.2 一加平台侧的稳定性修复（Droidspaces 容器场景下会触发 oplus 私有代码 bug）
if [[ "$DROIDSPACES_MODE" != "false" ]]; then
  apply_patch_besteffort "$PATCHES/droidspaces/fix_oplus_bsp_midas.patch"
  apply_patch_besteffort "$PATCHES/droidspaces/ddl_hit_hook.patch"
  apply_patch_besteffort "$PATCHES/droidspaces/ntsync_compat_android16-6.12.patch"
fi

# 5.3 ADIOS I/O 调度器（config.gz 基线中包含，保证“不少于”）
if [[ "$ADIOS_ENABLE" == "true" ]]; then
  apply_patch_besteffort "$PATCHES/optional/adios.patch"
fi

# 5.4 zram lz4/zstd 算法更新（新源码可能已内置，脚本会自动识别）
if [[ "$LZ4_ENABLE" == "true" ]]; then
  apply_patch_besteffort "$PATCHES/optional/001-lz4.patch"
  apply_patch_besteffort "$PATCHES/optional/002-zstd.patch"
fi

# 5.5 隐藏 config_data 中的 CONFIG_IP6_NF_NAT，绕过部分机型 vintf 兼容性检测
if [[ "$NET_EXT" == "true" ]]; then
  apply_patch_besteffort "$PATCHES/misc/config.patch"
fi

# =============================================================================
# 6. 生成内核配置
# =============================================================================
log "步骤 6/9: 生成内核配置"
DEFCONFIG="$COMMON/arch/arm64/configs/gki_defconfig"
cp "$DEFCONFIG" "$BW/gki_defconfig.orig"

cfg_add() { # cfg_add <line>...
  local line
  for line in "$@"; do
    printf '%s\n' "$line" >> "$DEFCONFIG"
  done
}

if [[ "$DROIDSPACES_MODE" == "full" ]]; then
  log "追加 Droidspaces 完整支持配置片段"
  cat "$CONFIGS/droidspaces.config" >> "$DEFCONFIG"
else
  cfg_add "CONFIG_PID_NS=y" "CONFIG_IPC_NS=y" "CONFIG_UTS_NS=y" "CONFIG_USER_NS=y" \
          "CONFIG_NET_NS=y" "CONFIG_SYSVIPC=y" "CONFIG_POSIX_MQUEUE=y" \
          "CONFIG_DEVTMPFS=y" "CONFIG_NAMESPACES=y" "CONFIG_OVERLAY_FS=y"
fi

# Network 增强（ipset / iptables / UFW / fail2ban）
if [[ "$NET_EXT" == "true" ]]; then
  log "追加网络增强配置"
  cfg_add \
    "CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y" \
    "CONFIG_NETFILTER_XT_MATCH_RECENT=y" \
    "CONFIG_NETFILTER_XT_TARGET_LOG=y" \
    "CONFIG_IP_SET=y" "CONFIG_IP_SET_MAX=65534" \
    "CONFIG_IP_SET_HASH_IP=y" "CONFIG_IP_SET_HASH_NET=y" \
    "CONFIG_NETFILTER_XT_SET=y" \
    "CONFIG_IP_NF_TARGET_REJECT=y" "CONFIG_IP6_NF_TARGET_REJECT=y" \
    "CONFIG_IP6_NF_NAT=y" "CONFIG_IP6_NF_TARGET_MASQUERADE=y"
fi

# ADIOS
if [[ "$ADIOS_ENABLE" == "true" ]]; then
  cfg_add "CONFIG_MQ_IOSCHED_ADIOS=y" "CONFIG_MQ_IOSCHED_DEFAULT_ADIOS=y"
fi

# BBR / 拥塞控制算法
if [[ "$BBR_ENABLE" != "false" ]]; then
  cfg_add \
    "CONFIG_TCP_CONG_ADVANCED=y" \
    "CONFIG_TCP_CONG_BBR=y" "CONFIG_TCP_CONG_CUBIC=y" \
    "CONFIG_TCP_CONG_WESTWOOD=y" "CONFIG_TCP_CONG_HTCP=y" \
    "CONFIG_TCP_CONG_VEGAS=y" "CONFIG_TCP_CONG_NV=y"
  if [[ "$BBR_ENABLE" == "default" ]]; then
    cfg_add "CONFIG_DEFAULT_TCP_CONG=bbr"
  else
    cfg_add "CONFIG_DEFAULT_TCP_CONG=cubic"
  fi
fi

# KernelSU / SUSFS 配置
if [[ "$KSU_TYPE" == "bakasu" || "$KSU_TYPE" == "sukisu" ]]; then
  # BakaSU 管理器里显示的版本全名格式（参考工程同样会写入此项）
  cfg_add 'CONFIG_KSU_FULL_NAME_FORMAT="%TAG_NAME%-%COMMIT_SHA%@OPLUS-ACE-6T"'
fi
if [[ "$KSU_TYPE" != "none" ]]; then
  cfg_add "CONFIG_KSU=y"
else
  cfg_add "# CONFIG_KSU is not set"
fi
if [[ "$SUSFS_ENABLE" == "true" ]]; then
  cfg_add \
    "CONFIG_KSU_SUSFS=y" \
    "CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT=y" \
    "CONFIG_KSU_SUSFS_SUS_PATH=y" \
    "CONFIG_KSU_SUSFS_SUS_MOUNT=y" \
    "CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT=y" \
    "CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT=y" \
    "CONFIG_KSU_SUSFS_SUS_KSTAT=y" \
    "CONFIG_KSU_SUSFS_TRY_UMOUNT=y" \
    "CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT=y" \
    "CONFIG_KSU_SUSFS_SPOOF_UNAME=y" \
    "CONFIG_KSU_SUSFS_ENABLE_LOG=y" \
    "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y" \
    "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y" \
    "CONFIG_KSU_SUSFS_OPEN_REDIRECT=y" \
    "CONFIG_KSU_SUSFS_SUS_MAP=y"
elif [[ "$KSU_TYPE" != "none" ]]; then
  cfg_add "# CONFIG_KSU_SUSFS is not set"
fi

# cgroup 开关（standard 模式下有效；full 模式必须 4 项全开，由配置片段保证）
if [[ "$DROIDSPACES_MODE" == "standard" ]]; then
  if [[ "$CGROUP_PIDS" == "true" ]]; then cfg_add "CONFIG_CGROUP_PIDS=y"; fi
  if [[ "$CGROUP_DEVICE" == "true" ]]; then cfg_add "CONFIG_CGROUP_DEVICE=y"; fi
fi

# 关闭 defconfig 检查（GKI 构建配置要求，否则不匹配会报错）
sed -i 's/check_defconfig//' "$COMMON/build.config.gki"

# 内核 uname 后缀（必须与官方内核一致，否则 vendor_dlkm 内的厂商模块因
# vermagic 不匹配而拒绝加载，导致无法开机）
# 6.12 的 scripts/setlocalversion 直接输出 "${KERNELVERSION}${CONFIG_LOCALVERSION}...",
# 因此把后缀写入 CONFIG_LOCALVERSION 即可得到 6.12.38-<后缀>。
REL_SUFFIX="${KERNEL_RELEASE}"
if [[ -n "$KERNEL_SUFFIX_USER" ]]; then REL_SUFFIX="${KERNEL_RELEASE}-${KERNEL_SUFFIX_USER}"; fi
log "设置内核版本后缀: -${REL_SUFFIX}"
sed -i "s|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=\"-${REL_SUFFIX}\"|" "$DEFCONFIG"
sed -i 's/^CONFIG_LOCALVERSION_AUTO=.*/CONFIG_LOCALVERSION_AUTO=n/' "$DEFCONFIG"
rm -f "$COMMON/.scmversion"

# =============================================================================
# 7. 编译内核
# =============================================================================
log "步骤 7/9: 编译内核镜像 (Image)"
cd "$COMMON"
export PATH="$BW/clang19/bin:$BW/build-tools/bin:$BW/rust/bin:$PATH"
export CLANG_DIR="$BW/clang19/bin"
export RUSTC="rustc"
export BINDGEN="bindgen"
export LIBCLANG_PATH="$BW/clang19/lib"
export HOSTCC=clang HOSTLD=ld.lld
export LLVM=1 LLVM_IAS=1
export LD=ld.lld AR=llvm-ar NM=llvm-nm AS=clang READELF=llvm-readelf
export OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump OBJSIZE=llvm-size STRIP=llvm-strip
export CROSS_COMPILE=aarch64-linux-gnu-

# 6.12 内核带 Rust，gendwarfksyms 无法处理绝对路径，必须做路径重映射，
# 否则内核符号 CRC 会大面积出错
COMMON_REAL_PATH="$(pwd -P)"
ROOT_REAL_PATH="$(dirname "$COMMON_REAL_PATH")"
KCFLAGS+=" -fdebug-prefix-map=$ROOT_REAL_PATH=."
KCFLAGS+=" -fmacro-prefix-map=$ROOT_REAL_PATH=."
KCFLAGS+=" -ffile-prefix-map=$ROOT_REAL_PATH=."
KCFLAGS+=" -no-canonical-prefixes -O2 -pipe -Wno-error -fno-stack-protector"
# 与 cctv18 参考工程一致：本项目不主动生成 usr/include（省 1~2 分钟编译时间）。
# 新版 susfs4oki 补丁会在 fs/exec.c 里调用 KernelSU 的 preinit 接口：
#   - KernelSU-Next / 原版 KernelSU：缺 usr/include 时其 KSU 侧会关闭 preinit，
#     因此内核侧也要定义 KSU_NO_PREINIT，避免链接期未定义符号；
#   - BakaSU/SukiSU：其 Kbuild 会自动执行 headers_install 来启用 preinit，
#     内核侧不能定义 KSU_NO_PREINIT（否则 preinit.c 会与静态内联定义冲突）。
if [[ "$KSU_TYPE" == "ksunext" || "$KSU_TYPE" == "ksu" ]]; then
  KCFLAGS+=" -DKSU_NO_PREINIT"
fi
KCFLAGS+=" -D__ANDROID_COMMON_KERNEL__"
export KCFLAGS

echo "编译器信息:"
clang --version | head -n1
ld.lld --version | head -n1
rustc -V 2>/dev/null | head -n1 || warn "rustc 不可用"
bindgen --version 2>/dev/null | head -n1 || warn "bindgen 不可用"
pahole --version 2>/dev/null | head -n1 || warn "pahole 不可用"

log "运行 make gki_defconfig"
make -j"$(nproc)" LLVM=1 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O=out gki_defconfig
log "运行 make olddefconfig"
make -j"$(nproc)" LLVM=1 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O=out olddefconfig

# 保存最终配置，供校验与产物诊断
cp out/.config "$BW/final.config"

log "开始编译 Image (日志: build.log)"
set +e
make -j"$(nproc --all)" LLVM=1 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     OBJCOPY=llvm-objcopy O=out Image 2>&1 | tee "$BW/build.log"
BUILD_RC=${PIPESTATUS[0]}
set -e
if [[ $BUILD_RC -ne 0 ]]; then
  warn "编译失败，最后 200 行日志："
  tail -n 200 "$BW/build.log" || true
  die "内核编译失败 (exit=$BUILD_RC)"
fi
[[ -f out/arch/arm64/boot/Image ]] || die "未生成 out/arch/arm64/boot/Image"
ok "内核编译完成: $(du -h out/arch/arm64/boot/Image | cut -f1)"

echo "实际内核版本: $(strings out/arch/arm64/boot/Image | grep -m1 "^${KERNEL_VERSION}.${SUB_VERSION}-" || echo '未找到版本串')"

# =============================================================================
# 8. 校验内核配置（要求项 + 不少于 stock 基线）
# =============================================================================
log "步骤 8/9: 校验内核配置"
python3 "$ROOT/scripts/verify_config.py" \
  --config "$BW/final.config" \
  --requirement "$CONFIGS/requirements.txt" \
  --stock "$CONFIGS/stock.config.gz" \
  --report "$BW/config_report.txt" \
  --strict-requirement || warn "配置校验存在未满足项，请查看报告"

cat "$BW/config_report.txt" || true

# =============================================================================
# 9. 打包 AnyKernel3
# =============================================================================
log "步骤 9/9: 打包 AnyKernel3 刷机包"
AK3="$BW/AnyKernel3"
rm -rf "$AK3"
cp -a "$ROOT/AK3" "$AK3"
cp out/arch/arm64/boot/Image "$AK3/Image"

# 生成 AK3 描述信息
if [[ "$KSU_TYPE" == "ksunext" ]]; then
  KSU_NAME="KernelSU-Next"
elif [[ "$KSU_TYPE" == "bakasu" ]]; then
  KSU_NAME="BakaSU"
elif [[ "$KSU_TYPE" == "sukisu" ]]; then
  KSU_NAME="SukiSU"
elif [[ "$KSU_TYPE" == "ksu" ]]; then
  KSU_NAME="KernelSU"
else
  KSU_NAME="none"
fi
BUILD_TIME="$(TZ='Asia/Shanghai' date +'%Y%m%d-%H%M%S')"
BUILD_TIME_FMT="$(TZ='Asia/Shanghai' date +'%Y-%m-%d %H:%M:%S')"
AK3_NAME="AK3_OP-ACE-6T_${ANDROID_VERSION}-${KERNEL_VERSION}.${SUB_VERSION}_${KSU_NAME}_SUSFS${SUSFS_ENABLE}_${BUILD_TIME}.zip"

cat > "$AK3/ak3-build-info.txt" <<EOF
设备            : 一加 ACE 6T (PLR110 / sm8845 / canoe)
内核版本        : ${KERNEL_VERSION}.${SUB_VERSION}
源码            : ${SOURCE_OWNER}/${SOURCE_REPO}@${SOURCE_REF}
编译时间        : ${BUILD_TIME_FMT}
KernelSU        : ${KSU_NAME} ${KSU_VERSION:-}
KSU 提交        : ${KSU_COMMIT_RESOLVED:-未知}${KSU_COMMIT:+ (按输入锁定: ${KSU_COMMIT})}
SUSFS           : ${SUSFS_ENABLE}
SUSFS 源        : ${SUSFS_DESC:-未启用}
Droidspaces     : ${DROIDSPACES_MODE}
CGROUP_DEVICE   : ${CGROUP_DEVICE}
CGROUP_PIDS     : ${CGROUP_PIDS}
网络增强        : ${NET_EXT}
ADIOS           : ${ADIOS_ENABLE}
LZ4/zstd        : ${LZ4_ENABLE} (源码已内置时自动跳过补丁)
BBR             : ${BBR_ENABLE}
uname           : ${KERNEL_VERSION}.${SUB_VERSION}-${REL_SUFFIX}
EOF
cp "$BW/config_report.txt" "$AK3/config_report.txt"

( cd "$AK3" && zip -q -r9 "$BW/$AK3_NAME" ./* )
[[ -f "$BW/$AK3_NAME" ]] || die "AK3 打包失败"
ok "AK3 打包完成: $AK3_NAME ($(du -h "$BW/$AK3_NAME" | cut -f1))"

# 输出 GitHub Actions 变量
if [[ -n "${GITHUB_ENV:-}" ]]; then
  {
    echo "AK3_NAME=$AK3_NAME"
    echo "KSU_VERSION=$KSU_VERSION"
    echo "KSU_NAME=$KSU_NAME"
    echo "KERNEL_FULL_VERSION=${KERNEL_VERSION}.${SUB_VERSION}-${REL_SUFFIX}"
  } >> "$GITHUB_ENV"
fi
printf '%s\n' "$AK3_NAME" > "$BW/AK3_NAME.txt"

log "全部完成"
echo "产物目录: $BW"
ls -lh "$BW"/*.zip
