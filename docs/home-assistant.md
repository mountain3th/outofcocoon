# Home Assistant 接入

后端暴露 HTTP API，默认绑定 `127.0.0.1:8787`。本机 Home Assistant 使用 host 网络，可直接访问 `http://127.0.0.1:8787`。

## 1. 准备 Token

`.env` 中的 `API_TOKEN` 就是 Bearer Token：

```bash
grep '^API_TOKEN=' .env
```

推荐在 HA 的 `secrets.yaml` 中保存完整的 Authorization 头：

```yaml
# secrets.yaml
readhub_authorization: "Bearer 你的API_TOKEN"
```

## 2. 传感器：采集状态与最新条目

```yaml
# configuration.yaml
sensor:
  - platform: rest
    name: readhub_last_ingest
    unique_id: readhub_last_ingest
    resource: http://127.0.0.1:8787/healthz
    value_template: "{{ value_json.lastIngestAt }}"
    json_attributes:
      - feeds
    scan_interval: 300

  - platform: rest
    name: readhub_latest_item
    unique_id: readhub_latest_item
    resource: http://127.0.0.1:8787/api/v1/items?limit=1
    headers:
      Authorization: !secret readhub_authorization
    value_template: "{{ value_json.items[0].title if value_json.items else '无条目' }}"
    json_attributes:
      - items
    scan_interval: 300
```

- `healthz` 返回 `lastIngestAt` 和每个 feed 的 `lastError` / `lastSuccessAt` / `itemCount`。
- `/api/v1/items?limit=1` 返回最新条目（`title`、`url`、`author`、`excerpt` 等）。
- 邮件日报已移除，不再有 `latest_digest` / `pending` 传感器和 `/api/v1/digests/*` 接口。

## 3. 自动化示例

### 采集异常提醒

```yaml
automation:
  - alias: ReadHub 采集异常提醒
    trigger:
      - platform: time
        at: "09:00:00"
    condition:
      - condition: template
        value_template: >
          {{ states('sensor.readhub_last_ingest') in ['unknown', 'unavailable', 'None', ''] }}
    action:
      - action: notify.mobile_app_your_phone
        data:
          message: "ReadHub 看起来没有正常采集，检查 docker logs readhub-digest。"
```

## 4. 网络说明

- 当前 `docker-compose.yml` 把 `8787` 绑定到宿主机 `127.0.0.1`，只有宿主机和 host 网络的容器能访问。
- 如果你的 HA 使用 bridge 网络，需要把端口映射改为 `"8787:8787"`（或绑定到宿主机 LAN IP），并在防火墙/反代层加访问控制；不要把无 Token 的接口直接暴露公网。
- 如果 HA 与 ReadHub 不在同一台机器，建议用 WireGuard/Tailscale，而不是开放公网端口。

## 5. 以后可扩展

- `GET /api/v1/items?since=<ISO>` 可做「最近更新」列表卡片。
