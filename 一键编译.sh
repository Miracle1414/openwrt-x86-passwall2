#!/bin/bash
#
# 一键编译：创建 GitHub 仓库 → 推送配置 → 触发 Actions → 轮询结果
# 用法：GITHUB_TOKEN=你的token ./一键编译.sh 你的GitHub用户名
#
# 需要的 token 权限：repo（创建仓库、推送代码）、workflow（触发 workflow）
# 生成地址：https://github.com/settings/tokens  （Classic token，勾选 repo + workflow）
#
set -euo pipefail

TOKEN="${GITHUB_TOKEN:-}"
USER="${1:-}"

if [ -z "$TOKEN" ] || [ -z "$USER" ]; then
  echo "用法: GITHUB_TOKEN=你的token $0 你的GitHub用户名"
  echo "示例: GITHUB_TOKEN=ghp_xxx $0 zhangsan"
  exit 1
fi

REPO="openwrt-x86-passwall2"
WORKFLOW="openwrt-builder.yml"
API="https://api.github.com"

echo "====> [1/4] 创建仓库 $USER/$REPO ..."
CREATE_BODY=$(cat <<JSON
{"name":"$REPO","description":"ImmortalWrt 25.12 x86_64 + Passwall2 xray for UGREEN DXP4800","private":false,"auto_init":false}
JSON
)
HTTP=$(curl -s -o /tmp/create_repo.json -w "%{http_code}" \
  -X POST "$API/user/repos" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "$CREATE_BODY")
if [ "$HTTP" = "201" ]; then
  echo "仓库创建成功"
elif [ "$HTTP" = "422" ]; then
  echo "仓库已存在，继续"
else
  echo "创建失败 (HTTP $HTTP):"; cat /tmp/create_repo.json; exit 1
fi

echo "====> [2/4] 推送编译配置 ..."
git remote remove origin 2>/dev/null || true
git remote add origin "https://x-access-token:${TOKEN}@github.com/${USER}/${REPO}.git"
git push -u origin main --force
# 安全：推送后立即把 remote URL 里的 token 清掉，避免明文留在 .git/config
git remote set-url origin "https://github.com/${USER}/${REPO}.git"
echo "推送完成"

echo "====> [3/4] 触发 Actions 编译 ..."
DISPATCH_BODY='{"ref":"main","inputs":{}}'
HTTP=$(curl -s -o /tmp/dispatch.json -w "%{http_code}" \
  -X POST "$API/repos/$USER/$REPO/actions/workflows/$WORKFLOW/dispatches" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "$DISPATCH_BODY")
if [ "$HTTP" = "204" ]; then
  echo "编译已触发！"
else
  echo "触发失败 (HTTP $HTTP):"; cat /tmp/dispatch.json; exit 1
fi

echo "====> [4/4] 轮询编译状态（每 60 秒查一次，最长 4 小时）..."
echo "你也可以直接在浏览器看进度： https://github.com/$USER/$REPO/actions"
for i in $(seq 1 240); do
  sleep 60
  RUN_JSON=$(curl -s "$API/repos/$USER/$REPO/actions/runs?per_page=1" \
    -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.github+json")
  STATUS=$(echo "$RUN_JSON" | python3 -c 'import sys,json; d=json.load(sys.stdin); r=d.get("workflow_runs",[{}])[0]; print(r.get("status",""))' 2>/dev/null || echo "")
  CONCLUSION=$(echo "$RUN_JSON" | python3 -c 'import sys,json; d=json.load(sys.stdin); r=d.get("workflow_runs",[{}])[0]; print(r.get("conclusion") or "")' 2>/dev/null || echo "")
  echo "[$i] status=$STATUS conclusion=${CONCLUSION:-running}"
  if [ "$STATUS" = "completed" ]; then
    if [ "$CONCLUSION" = "success" ]; then
      echo "====> 编译成功！"
      echo "固件下载： https://github.com/$USER/$REPO/releases"
      echo "或 Actions Artifacts： https://github.com/$USER/$REPO/actions"
      # 尝试下载 release 里的固件到当前目录
      DL=$(curl -s "$API/repos/$USER/$REPO/releases/latest" \
        -H "Authorization: Bearer $TOKEN" \
        -H "Accept: application/vnd.github+json" \
        | grep -o '"browser_download_url":"[^"]*"' | cut -d'"' -f4 | grep -E '\.(img\.gz|img|qcow2|vmdk|vdi)$' || true)
      if [ -n "$DL" ]; then
        echo "====> 下载固件到本地 ..."
        echo "$DL" | while read -r url; do curl -sL -O "$url"; done
        ls -lh ./*.img* ./*.qcow2 ./*.vmdk ./*.vdi 2>/dev/null || true
      fi
      exit 0
    else
      echo "====> 编译失败 (conclusion=$CONCLUSION)"
      echo "查看日志： https://github.com/$USER/$REPO/actions"
      exit 1
    fi
  fi
done
echo "====> 轮询超时，请到浏览器查看： https://github.com/$USER/$REPO/actions"
exit 2
