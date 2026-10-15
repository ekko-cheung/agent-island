# AgentIsland

在 MacBook 刘海区域显示 agent 状态的原生 macOS 应用（菜单栏常驻，无 Dock 图标）。

## 运行
    scripts/bundle.sh && open build/AgentIsland.app     # 或 swift build 后直接运行二进制
    scripts/install-claude-hooks.sh                      # 接入 Claude Code（修改 ~/.claude/settings.json，已备份）

## 接口（127.0.0.1:47800，可用 AGENT_ISLAND_PORT 给 hook 指定端口）
- `POST /v1/events` — `{"agent","session_id","title","state","message","cwd","pid"}`；
  state ∈ running | waiting | idle | done | error | ended（ended 即移除）
- `GET /v1/sessions` · `DELETE /v1/sessions/{id}` · `GET /health`

示例：
    curl -XPOST 127.0.0.1:47800/v1/events -d '{"agent":"my-agent","session_id":"a1","state":"running","message":"working"}'

## 交互
多个会话只显示当前一个；鼠标悬停刘海展开，点击底部条目或在刘海上左右滑动切换；
有 agent 进入 waiting 时自动切换到它（菜单栏可关闭）。带 `pid` 的会话在进程退出后自动清理，其余 12 小时无事件清理。
