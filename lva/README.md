# LVA on CT100 — 部署记录

把 Linux Voice Assistant（LVA）接到小智音箱，先在 CT100（Debian 12）跑通，
之后再打包成 HAOS addon。

## 架构

```
音箱 :9000 (8ch/16k S16)  ──mic_bridge.py──►  /run/lva/mic.pipe  ──►  PulseAudio source "xiaozhi_in"
                                                                          │
                                                                     LVA (16k mono)
                                                                          │
音箱 :9001 (2ch/48k S16)  ◄──spk_bridge.py──  /run/lva/spk.pipe  ◄──  PulseAudio sink "xiaozhi_out"
                                                                          ▲
                                                             LVA / mpv (48k stereo)
```

关键点：

- PulseAudio 以 `--system` 模式跑在容器/主机里，只用 `module-pipe-source` / `module-pipe-sink`，不需要真实声卡
- FIFO 必须由 PulseAudio 自己创建（`module-pipe-*` 会 mkfifo，预先创建会报 `File exists`）
- 顺序：先起 pulse → 等 socket + FIFO → 再起两个 bridge → 最后起 LVA
- 音箱侧播放参数要改成 `SND_RATE=48000 SND_CHANNELS=2`（写进 `/userdata/xiaozhi-mic/config.env`）

## 实测参数

| 项 | 值 |
|---|---|
| 输入设备（LVA 参数） | `Unix FIFO source /run/lva/mic.pipe` |
| 输出设备（LVA 参数） | `pulse/xiaozhi_out` |
| 唤醒词 | `okay_nabu`（microWakeWord 内置） |
| ESPHome API | `192.168.101.56:6053` |
| Peripheral API（按键/LED） | `:6055` |
| 服务 | `lva-xiaozhi.service`（systemd，Restart=always） |

## 踩过的坑

1. **官方 Docker 镜像不可用**：`ghcr.io/ohf-voice/linux-voice-assistant:latest` 拉下来后
   系统 python 是 3.9，缺 numpy/soundcard，`/app/docker-entrypoint.sh` 也不存在。
   → 改为源码安装（仓库不在 PyPI，必须从 GitHub tarball）。
2. **LXC 里 `docker run` 起不来**：`open sysctl net.ipv4.ip_unprivileged_port_start: permission denied`。
   → CT100 上直接用 venv 跑，绕过容器。
3. **`wakewords` 目录安装后为空**：pip 打包没带模型文件。
   → 手动把 `src/wakewords` 和 `src/sounds` 复制到 `site-packages`。
4. **`--host 0.0.0.0` 会让 mDNS 广播 0.0.0.0**，HA 连不上。
   → 不传 `--host`，让它自动检测网卡 IP。
5. **`--enable-sendspin-bridge` 默认开**，没有 sendspin player 时报 CRITICAL。
   → 显式 `--enable-sendspin-bridge 0`。
6. **HA 没有自动发现**：mDNS 未到 HA。
   → 用 REST `POST /api/config/config_entries/flow`（handler=esphome）手动添加，host=192.168.101.56:6053。

## 验证结果（2026-11-30）

- `pactl list short sources` → `xiaozhi_in ... RUNNING`
- `parec` 抓 2 秒：32000 样本（16k×2s），rms≈24，非静音底噪
- `paplay` 写 1 秒静音 → spk_bridge 连上音箱 9001，ESTAB
- HA：`assist_satellite.xiaozhi_lva_assist_satellite = idle`，15 个实体全部创建
- LVA 日志：`✅ Connected to Home Assistant - Configuration handshake completed`

## 已知待办

- 按键 / LED：用 LVA 的 Peripheral API（`:6055`，WS 协议），键码需实测（音箱在家时按 4 个键抓 event）
- HA 的 ESPHome 选项「Allow the device to perform Home Assistant actions」需要开启，否则定时器不可用
- 回声：LVA 播放时没有自动闭麦，`mic_bridge` 可在 spk 有流量时压低/静音上行
