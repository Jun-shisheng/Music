# 个人版 Spotify（自托管音乐库）

> 目标：用开源项目搭建一套长期可用、原生客户端体验的个人音乐库。
> 选型结论：**Go 轻量化听歌栈 —— Navidrome + Subsonic 协议 + Feishin / Symfonium**，
> 外加一层**自动化抓取/点歌服务**（搜一个名字 → 自动下载入库）。

---

## 1. 总体架构

```
┌──────────────── 找歌 / 抓取层（点歌台 + 桌面工具）────────────────┐
│  主力：lxserver（Docker，Web「搜歌台」+ API）                      │
│    · 聚合搜索（自定义音源 + 扩展源：Apple Music / Deezer /        │
│      YouTube Music / Spotify / 汽水音乐 等）                      │
│    · 「仅下载模式」：按命名模板把文件写进 music/<用户>/…          │
│    · 智能选源、本地曲库兜底、定时下载                             │
│  备用：洛雪音乐 LX Music / MusicFree（桌面端手动搜 + 下载）       │
│  进阶：Lidarr + slskd / DroppedNeedle（追歌手、自动补全专辑）     │
└──────────────────────────┬──────────────────────────────────────┘
                           │ 文件落盘到共享目录 music/
                           ▼
┌────────────────── 服务器（Linux + Docker）─────────────────────┐
│  Navidrome（听歌后端，Go + SQLite + ffmpeg）                    │
│   · 定时扫描 music/（或由 Subsonic startScan 接口触发）          │
│   · 读取 ID3/Vorbis 标签、封面、.lrc 歌词                        │
│   · 对外提供 Subsonic / OpenSubsonic API                         │
│   · 按需转码（弱网/流量场景）                                    │
└──────────────────────────┬────────────────────────────────────┘
                           │ HTTPS + Subsonic API
        ┌──────────────────┼────────────────────┬───────────────┐
        ▼                  ▼                    ▼               ▼
   桌面端              安卓端                iOS            兜底
   Feishin            Symfonium            Amperfy        浏览器 PWA
   Supersonic         substreamer          音流
```

核心理念：

- **听歌后端只要"库 + 协议"**：Navidrome 专注扫盘、存储、转码、提供 Subsonic API。
- **体验由原生客户端决定**：播放队列、歌词、离线缓存、媒体键、Android Auto 等系统集成都不在网页里。
- **抓取与听歌解耦**：抓取层只负责"搜到 → 下到 `music/`"，文件就是唯一的交互契约。
- **点歌入口与听歌入口分离**：Feishin / Symfonium 的搜索只搜已有曲库；"搜一个新名字"发生在 lxserver 的搜歌台（网页/手机浏览器/API）里，下载完成后自动出现在客户端曲库中。

---

## 2. 技术栈选型

### 2.1 服务端（听歌）：Navidrome

| 项 | 选择 |
|---|---|
| 语言 / 运行时 | Go（单二进制） |
| 数据库 | SQLite（单文件，位于 `/data`） |
| 媒体处理 | ffmpeg（按需转码） |
| 对外协议 | Subsonic / OpenSubsonic |
| 部署形态 | Docker（`deluan/navidrome`） |
| 默认端口 | 4533 |

选它的理由：

- 专为音乐设计，扫描快、资源占用低、运维成本几乎为零。
- 社区和生态最大，Subsonic 协议意味着客户端可以随便换。
- 原生支持：多用户、歌单、智能歌单、ReplayGain、Last.fm / ListenBrainz scrobble、转码、`.lrc` 歌词。
- 自带 Web UI / PWA，作为兜底入口即可，不是主力。

选型前提：

- Navidrome 本身**不找歌、不下载**，曲库来源由抓取层负责。
- 体验高度依赖元数据质量：标签、内嵌封面、曲目号齐全，界面才整齐。

### 2.2 协议：Subsonic / OpenSubsonic

- 事实标准，几乎全部第三方音乐客户端都支持。
- 约束：选服务端≈选协议，选协议≈选客户端；Subsonic 生态最厚。
- 附带能力：`startScan` 接口可被外部触发，用来在下载完成后立刻刷新曲库（否则等定时扫描）。

### 2.3 客户端

| 平台 | 首选 | 备选 | 技术栈 |
|---|---|---|---|
| Windows / macOS / Linux | **Feishin**（开源） | Supersonic（开源，Qt 原生，更轻更快） | Electron / Qt QML |
| Android | **Symfonium**（买断付费，体验最好） | substreamer（开源免费，React Native） | 原生 Kotlin / React Native |
| iOS | Amperfy（开源）、音流 | — | Swift / 原生 |
| 兜底 | Navidrome Web（可装 PWA） | — | Web |

> 待确认：主力手机是 Android 还是 iPhone，决定重点适配哪个客户端。

### 2.4 自动化抓取层（搜名字 → 自动入库）

需求：像正常音乐软件一样，输入歌名/歌手，就能把歌"抓"进曲库。拆成两种模式：

#### 模式 A：请求式「点歌台」（主方案，已选定，响应"我搜一个名字"）

**lxserver（XCQ0607/lxserver，LX Music 同步服务增强版）** 兼任抓取前端：

| 能力 | 说明 |
|---|---|
| 聚合搜索 | 自定义音源（LX 音源脚本）+ 扩展源（Apple Music / Deezer / YouTube Music / Spotify / 汽水音乐等），支持智能选源、本地曲库兜底（已存在则不重复下） |
| 服务端下载 | 「仅下载模式」按命名模板写入 `music/<用户>/…`，区分 cache（播放缓存）与 music（下载目录） |
| 命名模板 | 可视化模板，支持多级目录与变量（如 `{platform}/{singer}/{albumName\|单曲}`），分平台独立规则 |
| 定时下载 | 支持按计划自动下载（配合歌单/订阅） |
| 接口 | 自带 Web 搜歌台 + `/api/v1` API，可做脚本/机器人入口 |
| 部署 | 单容器，镜像 `xcq0607/lxserver`，默认端口 9527 |

在本方案中的分工：**lxserver 只当抓取/点歌前端**（它的 Web 播放器和 Subsonic 接口可不用），
下载目录 `music/` 同时以只读方式挂给 Navidrome 当曲库。项目 Issue #90 讨论的就是
「lxserver 下载到 music 目录 → Navidrome 设为音乐库 → 音流连接」这条完整链路。

用户感受：打开搜歌台 → 输入名字 → 点下载 →（秒级~分钟级）Feishin / Symfonium 里就能听。

> 选定路线：**从零开始就按模式 A 走**。服务器上不需要先有音乐文件——初始曲库为空是正常状态，
> 所有歌曲都通过 lxserver 搜歌台搜到、下载、落盘到 `music/`，再由 Navidrome 扫描入库。
> 桌面端手动下载 + 同步仅作为应急备用。

#### 模式 B：监控式「愿望单」（进阶，后续再评估，追歌手/专辑自动补全）

| 方案 | 组成 | 说明 |
|---|---|---|
| **Lidarr 路线** | Lidarr（≥ 3.1.6.5079，稳定版支持插件）+ **Lidarr.Plugin.Slskd** + slskd（0.26.0+，建议 0.26.1）+ Prowlarr + qBittorrent/NZBGet | 加入歌手/专辑后自动监控、抓取、整理入库；Soulseek 资源全（不走 Prowlarr，slskd 直接配成 indexer + download client）；需要同时启用 Slskd 协议 Delay Profile |
| **DroppedNeedle 路线** | DroppedNeedle（原 Musicseerr，v2+）+ slskd + SABnzbd | 去掉了 Lidarr，原生库扫描/打标签/指纹识别，**支持按专辑或单曲下载**，内置 Newznab 不再需要 Prowlarr |
| 其他 | soularr（Lidarr ↔ slskd 桥接脚本）、naviseerr（Seerr + Navidrome + Lidarr + Soulseek 一体）、Tubifarry（Lidarr 插件，含 Spotify/YouTube/Soulseek） | 按需评估，不默认上 |

定位：模式 A 解决"临时想听一首"，模式 B 解决"我喜欢的歌手发新专自动出现在库里"。两者可共存，都往同一个 `music/` 落盘。

#### 模式 A 首次填充曲库流程（从空库到有声）

> 触发时机：服务部署完成之后。未部署前曲库为空是预期状态。

1. `docker compose up -d` 启动 Navidrome + lxserver，确认两者健康。
2. 打开 `http://<服务器>:9527/admin`，用 `ADMIN_PASSWORD` 登录；创建个人账号，修改默认密码。
3. 在管理后台的「自定义源」页面导入 LX 音源脚本（来源见参考资料），确认音源已启用。
4. 开启「仅下载模式」，下载目录指向容器内 `/server/music`（对应宿主机 `./music`）。
   *具体开关名称以所拉镜像版本的界面/文档为准。*
5. 打开搜歌台 `http://<服务器>:9527/`，输入歌名或歌手，选音源，点下载。
6. 在服务器确认文件已落盘：`ls ~/personal-music/music` 能看到新文件/目录。
7. 等 Navidrome 下一轮扫描（`ND_SCANSCHEDULE: 5m`），或点网页上的扫描按钮立即扫描。
8. 在 Feishin / Symfonium 刷新曲库，歌曲出现，流程闭环。

排查顺序（若仍为空白）：确认 `./music` 路径与 compose 同目录 → `chown -R 1000:1000 ./music`
→ `docker exec navidrome ls /music` 看容器内可见性 → `docker logs navidrome` 看扫描结果。

#### 模式 C：自建微服务（兜底，暂不默认）

若现成工具都不满足（例如要深度定制搜索/选源逻辑），再考虑用 Node.js 或 Python 写一个
"搜索 → 解析 → 下载 → 打标签 → 写 `music/` → 调 startScan"的小服务，搜索/解析逻辑复用
LX 自定义音源或 MusicFree 插件，下载可退回 yt-dlp。开发成本明显更高，先跑通 A，不够再说。

#### 已知限制与风险

- 第三方音源脚本由社区维护，**接口随时可能失效/限速/变动**，需要换源；不是真正的"永久免费"。
- 免费源音质参差（无损/高码率不稳定），元数据、封面、歌词可能缺失，入库质量低于正规渠道。
- 重复下载：依赖 lxserver 的本地曲库兜底 + Navidrome 侧歌单去重；命名模板决定目录整洁度。
- 版权与合规：仅限个人自用，抓取内容的合法性取决于来源与当地法律。
- 扫描延迟：Navidrome 默认每小时扫一次；要"下完就能听"就把 `ND_SCANSCHEDULE` 调短（如 5m）或在下载完成后调 Subsonic `startScan`。

---

## 3. 仓库结构与部署

仓库文件：

```
Music/
├── README.md                 # 本文件：架构与技术选型
├── docker-compose.yml        # navidrome + lxserver + caddy(edge profile)
├── Caddyfile                 # 自动 HTTPS 反向代理（听歌 / 点歌台两个域名）
├── .env.example              # 环境变量模板 → 复制为 .env 填写
├── .gitignore
└── scripts/
    ├── init.sh               # 建目录、修正权限、生成 .env
    ├── trigger-scan.sh       # 通过 Subsonic startScan 立即扫描曲库
    └── backup.sh             # 备份 navidrome-data 与 lxserver/data
```

服务器上的运行时目录（由 `scripts/init.sh` 创建）：

```
navidrome-data/               # Navidrome 数据（SQLite、配置、缓存）
lxserver/
├── data/                     # lxserver 配置、用户、自定义源
└── cache/                    # 播放缓存
music/                        # 共享音乐库：lxserver 写，Navidrome 只读
caddy-data/ caddy-config/     # Caddy 证书与配置（启用 edge 时）
backups/                      # backup.sh 输出
```

### 快速开始（服务器上）

```bash
# 1. 把本目录传到服务器后进入
cd Music
# 2. 初始化目录 + 生成 .env
bash scripts/init.sh
# 3. 编辑 .env，修改所有 change-me 密码
nano .env
# 4. 启动核心服务（局域网直连：4533 听歌 / 9527 点歌台）
docker compose up -d
docker compose logs -f --tail=100
# 5. 有域名时再启用 HTTPS 反代（80/443）
#    先在 .env 填好 MUSIC_HOST / PICK_HOST，并把 BIND_ADDR 改为 127.0.0.1
docker compose --profile edge up -d
```

公网访问说明：

- **听歌域名**（`MUSIC_HOST`）→ Navidrome，Feishin / Symfonium 填这个地址的 HTTPS 域名。
- **点歌台域名**（`PICK_HOST`）→ lxserver，Caddy 自动处理 WebSocket 升级头，无需手写配置。
- 只开 80/443；`BIND_ADDR=127.0.0.1` 可让 4533/9527 不直接暴露公网。
- 下载完成后想立即刷新曲库：`bash scripts/trigger-scan.sh`（需在 `.env` 填 `SUBSONIC_USER` / `SUBSONIC_PASS`）。

---

## 4. 关键约定与调优点

- **元数据**：下载时确保标签完整（标题 / 艺术家 / 专辑 / 曲目号 / 年份 / 内嵌封面），目录建议 `歌手/专辑/曲目`。
- **歌词**：同名 `.lrc` 与音频放一起，Feishin / Symfonium 直接显示滚动歌词。
- **转码**：Navidrome 用 ffmpeg 按需转码，出门弱网时切到 mp3/opus 省流量。
- **音量归一**：开启 ReplayGain，多端音量一致。
- **Scrobble**：配置 Last.fm / ListenBrainz API key，听歌记录同步到账号。
- **备份**：`navidrome-data/`、`lxserver/data/` 和 `music/` 定期备份。
- **权限**：`music/` 的属主/组权限要对 lxserver 容器可写、Navidrome 可读；所有容器统一 `user`/`TZ`。

---

## 5. 待确认事项

- [ ] 服务器硬件与系统版本（Linux 发行版、Docker / Compose 版本）
- [ ] 是否有域名（决定 HTTPS 方式）
- [ ] 主力手机平台：Android / iPhone
- [ ] 现有音乐文件规模与是否已有 NAS 目录
- [x] 抓取层主方案：lxserver 点歌台（模式 A）
- [ ] 模式 B（Lidarr / DroppedNeedle 愿望单）是否列为二期需求
- [ ] 点歌台是否要额外接 Telegram Bot / 脚本入口

---

## 6. 备选方案（不采用，留档）

| 组合 | 技术栈 | 不选原因 |
|---|---|---|
| Jellyfin + Finamp / Streamyfin | C# / .NET | 以后要顺带管电影、照片才值得，对纯音乐偏重 |
| Funkwhale | Python / Django + Postgres + Redis | 面向联邦社交，组件多、运维重 |
| lxserver 单独用（不配 Navidrome） | Node.js + Web 播放器 + Subsonic | 能搜能下能播，但听歌体验以 Web/它的 Subsonic 为主，库管理与长期稳定性不如 Navidrome；本方案只取它的抓取能力 |
| 纯桌面下载 + 手动同步 | LX Music + Syncthing | 没有"搜名字自动入库"的自动化，仅作应急备用，不作为主力 |

---

## 7. 参考资料

- Navidrome：<https://github.com/navidrome/navidrome> · <https://www.navidrome.org/docs/>
- xcq0607/lxserver：<https://github.com/XCQ0607/lxserver> · <https://xcq0607.github.io/lxserver/> · <https://hub.docker.com/r/xcq0607/lxserver>
- lxserver 下载 → Navidrome 曲库讨论（Issue #90）：<https://github.com/XCQ0607/lxserver/issues/90>
- Feishin：<https://github.com/jeffvli/feishin>
- Supersonic：<https://github.com/dweymouth/supersonic>
- Symfonium：<https://symfonium.app/>
- substreamer：<https://github.com/ghenry22/substreamer>
- Amperfy：<https://github.com/Bettehem/Amperfy>
- 洛雪音乐：<https://github.com/lyswhut/lx-music-desktop>
- MusicFree：<https://github.com/maotoumao/MusicFree>
- LX 自定义音源仓库（第三方社区维护，选活跃的用）：<https://github.com/pdone/lx-music-source>
- Lidarr：<https://github.com/Lidarr/Lidarr> · Servarr 插件 Wiki：<https://wiki.servarr.com/en/lidarr/plugins>
- Lidarr.Plugin.Slskd：<https://github.com/allquiet-hub/Lidarr.Plugin.Slskd>
- slskd：<https://github.com/slskd/slskd>
- DroppedNeedle：<https://github.com/DroppedNeedle/DroppedNeedle>
- Prowlarr：<https://github.com/Prowlarr/Prowlarr>
- Subsonic API：<http://www.subsonic.org/pages/api.jsp>
