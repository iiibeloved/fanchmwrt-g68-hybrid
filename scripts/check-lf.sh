#!/bin/sh
# 强制 LF 守卫：.gitattributes + 工作区 + git index 三重校验。
# 用法: sh scripts/check-lf.sh
#
# 只检查本仓库维护的文本路径（与 .gitattributes 一致），不触碰上游源码树的
# 历史 CRLF 文件。无论本地 core.autocrlf 是 true/false，守护目标都是：
#   1) 真正提交进仓库的 blob 是 LF（index 校验）；
#   2) CI/本地读到的维护文件是 LF（工作区校验）；
#   3) 仓库带 .gitattributes，从源头阻止 checkout 转换。
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
FAIL=0
ok()  { printf '  [OK]   %s\n' "$*"; }
bad() { printf '  [FAIL] %s\n' "$*"; FAIL=$((FAIL+1)); }

# 本仓库维护路径（与 .gitattributes 的 eol=lf 规则一一对应）
FILTER='^(\.gitattributes|README\.md|docs/.*\.md|docs/baseline\.sha256|feeds\.lock|configs/.*\.config|defconfig/.*\.config|scripts/.*\.(sh|py)|\.github/workflows/.*\.yml|device/.*|files/.*)$'

# 1) 仓库级属性
if [ ! -f .gitattributes ]; then
	bad ".gitattributes 缺失（无法在所有平台强制 LF）"
else
	grep -Eq '^\*[[:space:]]+text=auto([[:space:]]|$)' .gitattributes \
		&& ok ".gitattributes: * text=auto" \
		|| bad ".gitattributes 缺少 '* text=auto'"
	grep -Eq '^scripts/\*\.sh[[:space:]]+text[[:space:]]+eol=lf([[:space:]]|$)' .gitattributes \
		&& ok ".gitattributes: scripts/*.sh text eol=lf" \
		|| bad ".gitattributes 缺少 scripts/*.sh text eol=lf"
	grep -Eq '^\.github/workflows/\*\.yml[[:space:]]+text[[:space:]]+eol=lf([[:space:]]|$)' .gitattributes \
		&& ok ".gitattributes: workflows text eol=lf" \
		|| bad ".gitattributes 缺少 workflow 的 eol=lf"
fi

# 2) 工作区：维护路径不得含 CR。
# 用 grep -U（--binary）避免 MSYS grep 把 CR 当行尾吞掉；不用 xargs（部分 Windows
# 环境 xargs 会因环境块过大而静默失败）。git grep 不如逐文件可靠，这里文件数有限。
CR=$(printf '\r')
LIST=$(git ls-files 2>/dev/null | grep -E "$FILTER" || true)
N=0
BAD_WT=''
while IFS= read -r f; do
	[ -n "$f" ] || continue
	N=$((N + 1))
	if grep -qU "$CR" "$f" 2>/dev/null; then
		BAD_WT="$BAD_WT$f
"
	fi
done <<EOF
$LIST
EOF
if [ -n "$BAD_WT" ]; then
	while IFS= read -r f; do
		[ -n "$f" ] && bad "工作区 $f 含 CRLF（.gitattributes 要求 LF）"
	done <<EOF
$BAD_WT
EOF
else
	ok "工作区 $N 个维护文件均无 CR"
fi

# 3) git index：真正提交的内容必须是 LF（不受 checkout 转换影响）
BAD_INDEX=$(git ls-files --eol 2>/dev/null \
	| grep -E '^i/(crlf|mixed)[[:space:]]' | cut -f2- \
	| grep -E "$FILTER" || true)
if [ -n "$BAD_INDEX" ]; then
	while IFS= read -r line; do bad "index 中含 CRLF/mixed: $line"; done <<EOF
$BAD_INDEX
EOF
else
	ok "维护路径的 git index 全部 LF"
fi

if [ "$FAIL" -ne 0 ]; then
	printf 'LF 守卫失败：%d 项\n' "$FAIL" >&2
	exit 1
fi
ok "LF 强制机制校验通过"
