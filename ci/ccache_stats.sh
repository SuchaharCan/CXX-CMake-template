#!/usr/bin/env bash
# =============================================================================
# ci/ccache_stats.sh — 简洁 ccache 统计：命中率 + 估算节省构建时间
# 用法: bash ci/ccache_stats.sh [builddir]     (默认 build)
# 原理: 命中数 × 平均单 TU 编译时长(来自 Ninja .ninja_log 最近一次构建)
# =============================================================================
set -uo pipefail

builddir="${1:-build}"

if ! command -v ccache >/dev/null 2>&1; then
  echo "ccache 未安装，无法显示缓存统计（brew install ccache）"
  exit 0
fi

ccache_out="$(ccache -s 2>/dev/null || true)"

total="$(printf '%s\n' "$ccache_out" \
  | awk '/^Cacheable calls:/{v=$2; gsub(/[^0-9]/,"",v); print v}' | head -n1)"
total="${total:-0}"

# Local storage 段的 Hits/Misses 是累计值（全局段是本次统计窗口）
hits="$(printf '%s\n' "$ccache_out" \
  | awk '/^Local storage:/{ls=1;next} ls&&/^  Hits:/{v=$2; gsub(/[^0-9]/,"",v); print v; exit}')"
misses="$(printf '%s\n' "$ccache_out" \
  | awk '/^Local storage:/{ls=1;next} ls&&/^  Misses:/{v=$2; gsub(/[^0-9]/,"",v); print v; exit}')"
hits="${hits:-0}"
misses="${misses:-0}"
direct="$(printf '%s\n' "$ccache_out" \
  | awk '/^    Direct:/{v=$2; gsub(/[^0-9]/,"",v); print v}' | head -n1)"
preprocessed="$(printf '%s\n' "$ccache_out" \
  | awk '/^    Preprocessed:/{v=$2; gsub(/[^0-9]/,"",v); print v}' | head -n1)"
direct="${direct:-0}"
preprocessed="${preprocessed:-0}"

size="$(printf '%s\n' "$ccache_out" \
  | awk '/Cache size/{for(i=1;i<=NF;i++) if($i ~ /^[0-9]/) {print $i; exit}}' | head -n1)"

sum=$((hits + misses))
if [ "$sum" -gt 0 ]; then
  rate="$(awk -v h="$hits" -v s="$sum" 'BEGIN{printf "%.1f", h*100/s}')"
else
  rate="0.0"
fi

# 最近一次 Ninja 构建的平均单编译单元耗时（.ninja_log: start_ms end_ms mtime output）
avg_ms=0
tu_count=0
if [ -f "$builddir/.ninja_log" ]; then
  read -r avg_ms tu_count <<< "$(
    awk '$4 ~ /\.o$/ && $2 > $1 {sum += $2-$1; n++} END {if(n>0) printf "%d %d", sum/n, n; else printf "0 0"}' \
      "$builddir/.ninja_log")"
fi

printf '\n\033[1;33m━━━━━━━━━━━━━━━━━━━━  ccache 构建缓存统计  ━━━━━━━━━━━━━━━━━━━━\033[0m\n'
printf '缓存命中: %s（直接 %s / 预处理 %s）   未命中: %s   命中率: %s%%\n' \
  "$hits" "$direct" "$preprocessed" "$misses" "$rate"
if [ -n "$size" ]; then
  size="$(awk -v v="$size" 'BEGIN{printf "%.2f", v}')"
  unit="$(printf '%s\n' "$ccache_out" \
    | sed -nE 's/.*Cache size \(([^)]*)\).*/\1/p' | head -n1)"
  printf '缓存体积: %s %s\n' "$size" "${unit:-GiB}"
fi
if [ "$avg_ms" -gt 0 ] && [ "$tu_count" -gt 0 ]; then
  avg_s="$(awk -v m="$avg_ms" 'BEGIN{printf "%.2f", m/1000}')"
  saved="$(awk -v h="$hits" -v m="$avg_ms" 'BEGIN{printf "%.1f", h*m/1000}')"
  printf '最近构建: %s 个编译单元，平均单 TU 编译 %ss\n' "$tu_count" "$avg_s"
  printf '≈ 估算节省构建时间: %ss（%s 命中 × %ss）\n' "$saved" "$hits" "$avg_s"
else
  printf '估算节省构建时间: 暂无 .ninja_log 数据（首次构建后可见）\n'
fi
