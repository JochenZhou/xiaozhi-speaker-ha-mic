# 小智音箱 HA 麦克风桥（xiaozhi-mic）

把 **Glodon 小智音箱（RK3308 / Buildroot）** 变成 Home Assistant 语音助手的
**网络麦克风 + 网络喇叭**：板载 8 麦阵列的原始 PCM 直接从 TCP 送出来，
HA 侧的语音卫星（Wyoming Satellite / Linux Voice Assistant / 自建桥）拿去用。

不刷机、不装 Python、不改只读根分区，全部落在 `/userdata`。

```
音箱 8ch/16kHz ──TCP:9000──► 语音卫星（HA）
音箱喇叭      ◄──TCP:9001──  语音卫星 TTS
```

## 效果

| 能力 | 说明 |
|---|---|
| 麦克风上行 | `:9000` 输出原生 **8 声道 / 16 kHz / S16_LE** 原始 PCM（不做混音，声道选择交给接收端） |
| 喇叭下行 | `:9001` 接收 **22050 Hz / 单声道 / S16_LE** 原始 PCM 并播放 |
| 一键切换 | `start` 抢占麦克风用于 HA，`stop` 恢复原厂音箱功能 |
| 状态查询 | `status` 人读 / `status --json` 给自动化用 |
| 音量调节 | `volume 0-30` 直接控硬件 DAC 输出 |
| 幂等安装 | 重复执行不会堆积进程或配置 |

## 兼容性

- 设备：**Glodon Xiaozhi Speaker**（RK3308，Buildroot 2021.11，IceOS）
- 固件需自带 `arecord` / `aplay` / `inetd` / `amixer`（原厂即有）
- 已在 `fw-baseline-20261124` 实测

## 快速开始

在**任意一台能上网的电脑**上执行（自动下载 → 上传 → 安装 → 立即接管麦克风）：

```sh
cd /tmp && curl -fsSLO https://raw.githubusercontent.com/JochenZhou/xiaozhi-speaker-ha-mic/main/install.sh \
  && curl -fsSLO https://raw.githubusercontent.com/JochenZhou/xiaozhi-speaker-ha-mic/main/xiaozhi-mic.sh \
  && scp install.sh xiaozhi-mic.sh root@192.168.101.254:/tmp/ \
  && ssh root@192.168.101.254 'sh /tmp/install.sh --start'
```

> 音箱自带的 BusyBox `wget` 不支持 https，所以不能直接在音箱上 `curl | sh`，
> 需要借助电脑中转一次。

看到下面输出即成功：

```
mic    :9000   8ch 16000Hz S16_LE (raw)
snd    :9001   1ch 22050Hz S16_LE (raw)
volume 20/30
note   speaker_app stopped - run '.../xiaozhi-mic.sh stop' to restore it
```

已经拿到文件时，只要后两步：

```sh
scp install.sh xiaozhi-mic.sh root@192.168.101.254:/tmp/ && \
ssh root@192.168.101.254 'sh /tmp/install.sh --start'
```

## 常用命令

```sh
M=/userdata/xiaozhi-mic/xiaozhi-mic.sh
$M start      # 抢占麦克风，开放 :9000 / :9001
$M status     # 看端口、客户端数、采集状态、音量
$M stop       # 停止服务，恢复原厂 speaker_app（蓝牙音箱回来）
$M volume 24  # 喇叭音量 0-30
```

配置改 `/userdata/xiaozhi-mic/config.env`（端口、采样率、声道数、设备名），
改完 `restart` 生效。


## 加载项安装（推荐）

在 Home Assistant 里：

1. 「设置 → 加载项 → 加载项商店」右上角 **⋮ → 仓库**，填入
   `https://github.com/JochenZhou/xiaozhi-speaker-ha-mic`
2. 搜索 **Xiaozhi LVA Bridge** → 安装 → 启动
3. 十几秒后会出现 ESPHome 设备 `xiaozhi-lva`（没出现就手动添加：
   主机填 HA 的局域网 IP，端口 6053）
4. 设备页面把 **Assistant** 选成你的语音管道，对音箱说唤醒词即可

加载项内部包含 Linux Voice Assistant、PulseAudio 和两个 TCP 桥，
不需要在主机上装任何东西；音箱侧仍需先执行 `xiaozhi-mic.sh start`。

## 接到 Home Assistant

音箱只提供"哑管道"，上层任选：

| 方案 | 说明 |
|---|---|
| **Linux Voice Assistant** ⭐ | 官方继任方案，本地唤醒词 + ESPHome 协议自动发现。部署见 [`lva/README.md`](lva/README.md)，一键脚本 `lva/install-lva.sh` |
| **Wyoming Satellite** | 卫星进程用 `--mic-command` 连 `:9000` 拉流、`--snd-command` 连 `:9001` 送流；容器/主机需能访问音箱 |
| **自建桥** | 直接读 `:9000`、写 `:9001`，接任意 ASR/唤醒词流水线 |

数据格式固定，无需协商：

```
:9000  8ch 16000Hz S16_LE   每帧 16 字节/声道，帧长 16*8=128 字节
:9001  1ch 22050Hz S16_LE   （Wyoming 模式）
       2ch 48000Hz S16_LE   （LVA 模式，改 config.env 后 restart）
```

> 切到 LVA 时把 `/userdata/xiaozhi-mic/config.env` 写成
> `SND_RATE=48000` / `SND_CHANNELS=2` / `SND_DEVICE=plughw:0,0` /
> `SND_BUFFER=300000` / `SND_PERIOD=50000`，再 `xiaozhi-mic.sh restart`。
>
> **两个关键点**：
> 1. `-D default` 走 `asound.conf` 的 softvol→dmix，dmix 把硬件缓冲锁在
>    85 ms（period 1024 / buffer 4096），WiFi 一抖就断续；必须用 `plughw:0,0`
>    配 `-B` 才能真正拿到大缓冲（300 ms → `buffer_size: 14400`）。
>    注意 aplay 的周期参数是 `-F`，不是 `-P`。
> 2. 加载项的 `spk_bridge` 空闲时会**按声卡速率继续发静音**，让音箱那个常驻
>    `aplay` 永不 XRUN —— 否则下次播放要先重填整个缓冲，听起来就是
>    “爆一声 → 静音 → 停顿 → 正常”。

## FAQ

**Q：为什么必须停原厂 `speaker_app`？**
它独占声卡（`hw:0,0` 的采集和播放都被它持有），别的进程开麦会报
`Device or resource busy`。`start` 会调用 `/etc/init.d/S99speaker.sh stop` 释放设备。

**Q：停了以后还能当蓝牙音箱吗？**
不能。`stop` 会重新拉起 `speaker_app`，蓝牙 A2DP 和本地"你好小智"就回来了。
两者互斥，因为只有一块声卡。

**Q：重启后还在吗？**
**不在。** 根分区是只读 squashfs，`/etc` 不能改，没有开机自启钩子。
重启后需要再执行一次 `start`。可以让 HA 自动化、宿主机 systemd 或容器
entrypoint 通过 SSH 触发（例如 `ssh root@音箱 /userdata/xiaozhi-mic/xiaozhi-mic.sh start`）。

**Q：为什么是 8 声道，不直接给单声道？**
板载是 4 组 × 2 麦阵列，`-c 2` 只读一路，输出接近静音；`-c 8` 才有正常语音。
有效声道是 0/1/6/7，接收端挑一路（Wyoming 卫星用 `--mic-channel-index`）即可。

**Q：能同时接多个客户端吗？**
不能。声卡独占，`:9000` 同时只允许一个读流端；第二个连接会被拒绝或立刻结束。
`:9001` 同理，一次一个播放端。

**Q：安全吗？**
端口无认证，同一局域网内任何主机都能听麦克风。仅限可信内网使用，
必要时用防火墙限制来源 IP。

**Q：音量 `volume` 没反应？**
不同固件混音器控件名可能不同，脚本按 `DAC HPOUT Left/Right Volume` 查找。
用 `amixer -c 0 controls | grep -i hpout` 确认本机名称。

## 原理

```
start
  ├─ /etc/init.d/S99speaker.sh stop     释放 hw:0（采集 + 播放）
  ├─ 生成 inetd.conf                     两条 TCP 服务
  └─ inetd 监听 :9000 / :9001
        ├─ 客户端连 :9000 → fork arecord → 8ch/16k raw 直出
        └─ 客户端连 :9001 → fork aplay   → 22050 mono raw 播放
stop
  ├─ 杀 inetd / arecord / aplay
  └─ /etc/init.d/S99speaker.sh start     原厂守护重新接管
```

为什么用 `inetd`：设备上只有 BusyBox，没有 `nc`/`socat`/`python`，
`inetd` 是唯一能把 socket 直接接给 `arecord`/`aplay` 的现成工具。

文件布局（全部可写区，卸载即清空）：

```
/userdata/xiaozhi-mic/
├── xiaozhi-mic.sh     主脚本
├── config.env         配置
├── inetd.conf         每次 start 重新生成
├── inetd.pid
└── xiaozhi-mic.log
```

## 已知限制

- 无开机自启（只读根分区），需外部触发
- 与原厂语音/蓝牙互斥
- 单客户端
- 无回声消除：播放 TTS 时麦克风会拾到自己的声音，接收端应在播放期间静音上行
- 端口无认证

## 卸载

```sh
sh /tmp/install.sh --uninstall     # 或
/userdata/xiaozhi-mic/xiaozhi-mic.sh stop && rm -rf /userdata/xiaozhi-mic
```

## License

MIT
