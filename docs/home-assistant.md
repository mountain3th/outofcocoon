# Home Assistant 接入

ReadHub 暴露一个只读为主的 HTTP API，默认绑定 `127.0.0.1:8787`。本机 Home Assistant 使用 host 网络，可直接访问 `http://127.0.0.1:8787`。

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

## 2. 传感器：最新推送与待发数量

```yaml
# configuration.yaml
sensor:
  - platform: rest
    name: ReadHub 最新推送
    unique_id: readhub_latest_digest
    resource: http://127.0.0.1:8787/api/v1/digests/latest
    headers:
      Authorization: !secret readhub_authorization
    value_template: "{{ value_json.item_count }}"
    json_attributes:
      - subject
      - summary
      - sent_at
    scan_interval: 1800

  - platform: rest
    name: ReadHub 待发数量
    unique_id: readhub_pending_items
    resource: http://127.0.0.1:8787/healthz
    value_template: "{{ value_json.pending }}"
    json_attributes:
      - lastIngestAt
      - lastDigestAt
    scan_interval: 300
```

- `sensor.readhub_latest_digest` 的 state 是最新一封邮件的条目数，属性里有综述和发送时间。
- 首次发信前 `/api/v1/digests/latest` 返回 404，REST 传感器会显示 unavailable，属正常。

## 3. 手动触发一封推送

```yaml
# configuration.yaml
rest_command:
  readhub_send_digest:
    url: http://127.0.0.1:8787/api/v1/digests/run
    method: POST
    headers:
      Authorization: !secret readhub_authorization
```

按钮/脚本：

```yaml
script:
  readhub_send_now:
    alias: ReadHub 立即推送
    sequence:
      - action: rest_command.readhub_send_digest
```

接口是异步的：返回 202 表示已开始，实际结果看日志或 `sensor.readhub_latest_digest` 的更新。运行中重复触发返回 409。

## 4. 自动化示例

### 收到新推送时通知手机

```yaml
automation:
  - alias: ReadHub 新推送通知
    trigger:
      - platform: state
        entity_id: sensor.readhub_latest_digest
    condition:
      - condition: template
        value_template: "{{ trigger.to_state.state not in ['unknown', 'unavailable'] }}"
    action:
      - action: notify.mobile_app_your_phone
        data:
          title: "ReadHub · {{ state_attr('sensor.readhub_latest_digest', 'subject') }}"
          message: "{{ state_attr('sensor.readhub_latest_digest', 'summary') }}"
```

### 每天早上确认采集是否正常

```yaml
automation:
  - alias: ReadHub 采集异常提醒
    trigger:
      - platform: time
        at: "09:00:00"
    condition:
      - condition: template
        value_template: >
          {{ state_attr('sensor.readhub_pending_items', 'lastIngestAt') is none
             or (as_timestamp(now()) - as_timestamp(state_attr('sensor.readhub_pending_items', 'lastIngestAt'))) > 7200 }}
    action:
      - action: notify.mobile_app_your_phone
        data:
          message: "ReadHub 超过 2 小时没有成功采集，检查 docker logs readhub-digest。"
```

## 5. 网络说明

- 当前 `docker-compose.yml` 把 `8787` 绑定到宿主机 `127.0.0.1`，只有宿主机和 host 网络的容器能访问。
- 如果你的 HA 使用 bridge 网络，需要把端口映射改为 `"8787:8787"`（或绑定到宿主机 LAN IP），并在防火墙/反代层加访问控制；不要把无 Token 的接口直接暴露公网。
- 如果 HA 与 ReadHub 不在同一台机器，建议用 WireGuard/Tailscale，而不是开放公网端口。

## 6. 以后可扩展

- `GET /api/v1/items?since=<ISO>` 可做「最近更新」列表卡片。
- 如需事件驱动，可在 `service.runDigest` 成功后加 MQTT publish（例如 `readhub/digest/sent`），当前未实现，避免过度设计。
