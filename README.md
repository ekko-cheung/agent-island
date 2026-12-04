# AgentIsland

在 MacBook 刘海区域显示 agent 状态的原生 macOS 应用（菜单栏常驻，无 Dock 图标）。

## 运行
    scripts/bundle.sh && open build/AgentIsland.app     # 或 swift build 后直接运行二进制
菜单栏图标 → Settings… 可一键设置/移除 Claude Code 与 Codex 的 hooks（分别修改 ~/.claude/settings.json 和 ~/.codex/hooks.json，已备份）、修改监听端口（重启后生效）。

## 接口（127.0.0.1:47800，可在设置中修改）
- `POST /v1/events` — `{"agent","session_id","title","state","message","cwd","pid","shared_backend","tool_use_id"}`；
  state ∈ running | waiting | question | idle | done | error | ended（ended 即移除）
- `POST /v1/permissions` — 长轮询：`{"agent","session_id","tool_name","tool_input"}`，阻塞直到用户在刘海里点击，返回 `{"decision":"allow|deny|ask","updated_input":{…}}`（`ask` = 交还给 agent 自己的终端提示；110 秒无人处理也返回 `ask`；连接断开则自动撤销）
- `GET /v1/sessions` · `DELETE /v1/sessions/{id}` · `GET /health`

示例：
    curl -XPOST 127.0.0.1:47800/v1/events -d '{"agent":"my-agent","session_id":"a1","state":"running","message":"working"}'

## 交互
多个会话只显示当前一个；鼠标悬停刘海展开，点击底部条目或在刘海上左右滑动切换；
有 agent 进入 waiting 时自动切换到它（菜单栏可关闭）。带 `pid` 的会话在进程退出后自动清理，其余 12 小时无事件清理。
Codex 调用 `request_user_input` 时，刘海会显示问题预览。开启自动切换时，问题会自动展开 8 秒。请在 Codex 界面回答。
Codex 使用共享后台进程时，空闲或已完成的卡片约 5 秒后自动收起，新事件会重新显示卡片。用 `codex --no-daemon` 启动时，卡片跟随终端进程退出清理。

## License

MIT — see [LICENSE](LICENSE).
