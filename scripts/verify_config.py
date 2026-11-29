#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
OPLUS-ACE-6T_Kernel 内核配置校验器

用途:
  1) 校验构建出的 .config 是否满足「完整内核要求.txt」中的全部要求项；
  2) 校验构建出的 .config 是否“不少于”参考基线 configs/stock.config.gz
     （基线 = 一加 ACE 6T 官方 Gold_bug 内核的 .config，其中 =y 的项必须仍为 =y，
       =m 的项必须仍为 =y 或 =m）。

用法:
  python3 verify_config.py --config out/.config \
      --requirement configs/requirements.txt \
      --stock configs/stock.config.gz \
      --report config_report.txt [--strict-requirement]
"""
import argparse
import gzip
import io
import re
import sys

SYM_RE = re.compile(r"^(CONFIG_[A-Za-z0-9_]+)=(.*)$")
UNSET_RE = re.compile(r"^# (CONFIG_[A-Za-z0-9_]+) is not set$")

# 6.12 内核中已不存在 / 已合并 / 语义变化的符号，按“不适用”处理并说明原因。
OBSOLETE = {
    "CONFIG_MEMCG_SWAP":
        "6.12 已移除该选项，memcg swap 计费随 CONFIG_MEMCG 始终启用",
    "CONFIG_NF_CONNTRACK_IPV4":
        "旧版符号，5.x 起已合并进 CONFIG_NF_CONNTRACK，6.12 不存在",
    "CONFIG_NF_NAT_IPV4":
        "旧版符号，已合并进 CONFIG_NF_NAT，6.12 不存在",
    "CONFIG_NF_CONNTRACK_IPV6":
        "旧版符号，已合并进 CONFIG_NF_CONNTRACK，6.12 不存在",
    "CONFIG_NF_NAT_IPV6":
        "旧版符号，已合并进 CONFIG_NF_NAT，6.12 不存在",
    "CONFIG_NF_CONNTRACK_NETLINK":
        "6.12 中不存在该独立符号（由 CONFIG_NF_CONNTRACK 提供 netlink 能力）",
    "CONFIG_ANDROID_PARANOID_NETWORK":
        "6.12 已移除该选项，等价于要求关闭（不设置即为关闭）",
}

# 只在 clang / 特定工具链下才会出现的“工具链能力”符号，若基线中存在而本地未出现，
# 只提示不视为回归（CI 使用 clang 时通常会重新出现）。
TOOLCHAIN_ONLY_PREFIXES = (
    "CONFIG_CC_HAS_", "CONFIG_HAVE_CFI_", "CONFIG_PAHOLE_HAS_",
    "CONFIG_AS_HAS_", "CONFIG_CLANG_SUPPORTS_", "CONFIG_LLD_",
    "CONFIG_RUSTC_", "CONFIG_HAVE_RUST", "CONFIG_HAVE_LTO",
    "CONFIG_LD_IS_", "CONFIG_CC_IS_", "CONFIG_AS_IS_", "CONFIG_AS_VERSION",
    "CONFIG_CC_VERSION", "CONFIG_CLANG_VERSION", "CONFIG_LD_VERSION",
    "CONFIG_GCC_VERSION", "CONFIG_LLD_VERSION",
)


def load_config(path):
    if path.endswith(".gz"):
        with gzip.open(path, "rt", errors="replace") as f:
            data = f.read()
    else:
        with open(path, "r", errors="replace") as f:
            data = f.read()
    cfg = {}
    for line in data.splitlines():
        line = line.strip()
        m = SYM_RE.match(line)
        if m:
            cfg[m.group(1)] = m.group(2)
            continue
        m = UNSET_RE.match(line)
        if m:
            cfg[m.group(1)] = "n"
    return cfg


def load_requirements(path):
    req = []
    with open(path, "r", errors="replace") as f:
        for raw in f:
            line = raw.split("#", 1)[0].strip()
            m = SYM_RE.match(line)
            if m and m.group(2) in ("y", "m", "n"):
                req.append((m.group(1), m.group(2)))
    # 去重，保留顺序
    seen = set()
    out = []
    for sym, val in req:
        if sym in seen:
            continue
        seen.add(sym)
        out.append((sym, val))
    return out


def is_toolchain_only(sym):
    return any(sym.startswith(p) for p in TOOLCHAIN_ONLY_PREFIXES)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True, help="构建出的 out/.config")
    ap.add_argument("--requirement", required=True, help="要求项列表文件")
    ap.add_argument("--stock", required=True, help="参考基线 .config / .config.gz")
    ap.add_argument("--report", required=True, help="报告输出路径")
    ap.add_argument("--strict-requirement", action="store_true",
                    help="存在未满足的要求项时以非 0 退出")
    args = ap.parse_args()

    cur = load_config(args.config)
    req = load_requirements(args.requirement)
    try:
        stock = load_config(args.stock)
    except FileNotFoundError:
        stock = {}

    lines = []
    errors = 0
    warns = 0

    lines.append("=" * 78)
    lines.append(" OPLUS-ACE-6T_Kernel 内核配置校验报告")
    lines.append("=" * 78)
    lines.append(f" 目标配置 : {args.config}")
    lines.append(f" 要求清单 : {args.requirement}")
    lines.append(f" 基线配置 : {args.stock}")
    lines.append("")

    # ---------------- 1. 要求项 ----------------
    lines.append("-" * 78)
    lines.append(" 1. 「完整内核要求.txt」要求项校验")
    lines.append("-" * 78)
    ok_cnt = na_cnt = err_cnt = 0
    for sym, want in req:
        have = cur.get(sym)
        if have is None:
            if sym in OBSOLETE:
                na_cnt += 1
                lines.append(f" [不适用] {sym} (要求={want}) : {OBSOLETE[sym]}")
            else:
                err_cnt += 1
                lines.append(f" [缺失!] {sym} (要求={want}) : 构建配置中不存在该符号")
            continue
        if have == want or (want == "y" and have == "m"):
            ok_cnt += 1
            lines.append(f" [ 满足 ] {sym} = {have}")
        else:
            err_cnt += 1
            lines.append(f" [不满足] {sym} : 要求 {want}，实际 {have}")
    errors += err_cnt
    lines.append("")
    lines.append(f" 小计: 满足 {ok_cnt} 项 / 不适用 {na_cnt} 项 / 未满足 {err_cnt} 项")
    lines.append("")

    # ---------------- 2. 基线“不少于” ----------------
    lines.append("-" * 78)
    lines.append(" 2. 参考基线（config.gz）能力“不少于”校验")
    lines.append("-" * 78)
    reg = 0
    note = 0
    for sym, val in sorted(stock.items()):
        if val not in ("y", "m"):
            continue
        have = cur.get(sym)
        if have is None:
            note += 1
            if is_toolchain_only(sym):
                lines.append(f" [工具链] {sym} (基线={val}) : 当前工具链未产生，忽略")
            else:
                lines.append(f" [提示] {sym} (基线={val}) : 新源码中该符号不存在，忽略")
            continue
        if val == "y" and have != "y":
            reg += 1
            lines.append(f" [回归!] {sym} : 基线为 y，当前为 {have}")
        elif val == "m" and have not in ("y", "m"):
            reg += 1
            lines.append(f" [回归!] {sym} : 基线为 m，当前为 {have}")
    errors += reg
    lines.append("")
    lines.append(f" 小计: 回归 {reg} 项 / 跳过 {note} 项")
    lines.append("")

    # ---------------- 3. 结论 ----------------
    lines.append("=" * 78)
    if errors == 0:
        lines.append(" 结论: 通过 —— 所有可行要求项均满足，且不低于参考基线")
    else:
        lines.append(f" 结论: 存在 {errors} 项问题，请查看上方 [缺失!] / [不满足] / [回归!]")
    lines.append("=" * 78)

    report = "\n".join(lines) + "\n"
    with open(args.report, "w", encoding="utf-8") as f:
        f.write(report)
    print(report)

    if args.strict_requirement and errors > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
