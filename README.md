# VPSUsage

macOS 菜单栏小工具：从 Vultr API 读取实例带宽，并显示订阅剩余天数与剩余流量。

## 使用

```bash
swift run VPSUsage
```

首次启动会打开配置窗口。

## 菜单栏格式

`x天|yGB(z%)`

- `x`：剩余天数（按当前实现推导的订阅周期）
- `y`：剩余流量（GB，四舍五入为整数）
- `z`：剩余流量 / 总流量配额（百分比，保留 1 位小数）

下拉菜单里的“用量”行同样展示**剩余可用流量占比**（与菜单栏 `z%` 口径一致），并附带已用/总量明细。

## 配置存储

- Token：Keychain（`service=com.xz.vpsusage`，`account=vultr-api-token`）
- Instance ID / 刷新间隔：`UserDefaults`（`instance_id`、`refresh_interval_minutes`）

## 安装到 `/Applications`

```bash
chmod +x scripts/install.sh
./scripts/install.sh
```

常用参数：`--force`（覆盖安装）、`--skip-build`（不重新编译）。

## API 权限

Token 至少需能调用：

- `GET /v2/account/bandwidth`
- `GET /v2/instances/{instance-id}`
- `GET /v2/instances/{instance-id}/bandwidth`

## 调试脚本（可选）

见 `tools/vultr-api-debug/`（需要自行提供 Token，勿把 Token 写进仓库或截图）。
