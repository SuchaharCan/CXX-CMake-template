#!/usr/bin/env bash
# =============================================================================
# cmake/iwyu_summary.sh — IWYU 头文件启用/排除摘要
# 用法: bash cmake/iwyu_summary.sh [builddir]     (默认 build)
# 输出: 逐文件列出「实质启用(应添加)」与「排除(应移除)」的头文件 + 汇总计数
# =============================================================================
set -uo pipefail

builddir="${1:-build}"
db="$builddir/compile_commands.json"
tool="$(command -v iwyu_tool.py 2>/dev/null || command -v iwyu-tool 2>/dev/null || true)"

printf '\n\033[1;33m━━━━━━━━━━━━━━━━━━━━  IWYU 头文件治理摘要  ━━━━━━━━━━━━━━━━━━━━\033[0m\n'
if [ -z "$tool" ]; then
  echo "缺少 iwyu_tool.py（brew install include-what-you-use）— 跳过摘要"
  exit 0
fi
if [ ! -f "$db" ]; then
  echo "缺少 $db — 先执行一次 CMake configure"
  exit 0
fi

"$tool" -p "$builddir" 2>&1 | awk '
  / should add these lines:/ { sub(/ should add these lines:.*/, ""); file=$0; mode="add"; next }
  / should remove these lines:/ { sub(/ should remove these lines:.*/, ""); file=$0; mode="del"; next }
  / has correct #includes\/fwd-decls/ { sub(/^\(/,""); sub(/ has correct #includes\/fwd-decls\)$/,""); clean[file=$0]=1; next }
  /^The full include-list for/ { mode=""; next }
  /^---/ || /^$/ { mode=""; next }
  mode == "add" {
    sub(/^[ \t]+/, ""); sub(/[ \t]+\/\/.*/, ""); sub(/[ \t]+$/, "")
    if ($0 != "") { add[file] = add[file] (add[file] ? ", " : "") $0; addn++ }
    next
  }
  mode == "del" {
    sub(/^- /, ""); sub(/[ \t]+\/\/.*/, ""); sub(/[ \t]+$/, "")
    if ($0 != "") { del[file] = del[file] (del[file] ? ", " : "") $0; deln++ }
    next
  }
  END {
    for (f in add)  printf "[启用] %s\n        + %s\n", f, add[f]
    for (f in del)  printf "[排除] %s\n        - %s\n", f, del[f]
    for (f in clean) printf "[无建议] %s\n", f
    printf "\n汇总: 启用(新增) %d 项 | 排除(移除) %d 项 | 无建议文件 %d 个\n",
      addn + 0, deln + 0, length(clean) + 0
  }'
