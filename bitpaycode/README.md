# 校园支付码（BitPayCode）

把「钉钉 → 我的北理 → 一卡通 → 支付码」压缩成桌面上的一个图标，点一下直达动态付款码。

## 原理

- 真实页面：`https://dkykt.info.bit.edu.cn/virtualcard/openVirtualcard?openid=...&displayflag=1&id=1`
- 该页面的鉴权依赖钉钉 WebView 里的会话，普通浏览器（Edge/Chrome）直接打开会 302 到「资源受限，页面丢失」。
- **会话会过期**：直接打开付款码页在过期后会 404。可靠路径是先打开平台首页 `home/openHomePage` 获取登录态，再打开付款码页；第二跳需 `FLAG_ACTIVITY_MULTIPLE_TASK` 新开 WebView，否则会被投递到当前实例而不跳转。
- App 逻辑：距上次**首页刷新** ≤20 分钟（`SESSION_SAFE_MS`）直接进付款码页；否则首页 → 等 3s（`LOGIN_WAIT_MS`，覆盖钉钉冷启动约 1s）→ 付款码页。实测服务端会话空闲 20 分钟仍有效、30 分钟已过期，故取 20 分钟阈值、留 10 分钟余量；快路径不续期，保证最多 20 分钟必刷新一次。两个常量在 `MainActivity.java`。
- 链接格式：`dingtalk://dingtalkclient/page/link?url=<页面URL>&pc_slide=false`。
- 实测：钉钉进程被强停时，链接也能拉起（冷启动约 1 秒）。

## 背景

钉钉支付码页「…」菜单里的「添加到桌面」会生成一个 pinned shortcut（名称会变成「快捷入口生成页」），系统桌面只允许「移除」、不能重命名，且登录态会过期，所以改为自建这个 App。

- 包名：`com.github.sxcccccccc.bitpay`；应用名：校园支付码
- 图标：源文件 `icon.svg`

## 配置 openid

1. 在钉钉中打开「校园移动服务平台」的支付码页，点右上角「… → 复制链接」。
2. 从链接里取出 `openid=` 后面那串。
3. 复制 `app\local.properties.example` 为 `app\local.properties`，填入 `openid=你的值`；如果 Android SDK 不在 `ANDROID_HOME`，在同一文件里加一行 `sdk.dir=你的 SDK 路径`。该文件已被 `.gitignore` 忽略，不会进仓库。

## 构建

```powershell
.\build.ps1
```

- 构建脚本会从 `app\local.properties` 生成 `build\gen-src\...\OpenId.java`；生成物不要提交。
- 依赖：JDK（javac/keytool）、Python 3、Android SDK（build-tools + platforms）。
- SDK 路径：优先 `app\local.properties` 的 `sdk.dir`，其次 `ANDROID_HOME` / `ANDROID_SDK_ROOT`；build-tools 优先 36.0.0、platform 优先 android-36，缺失时自动取最新可用版本。
- 产物：`out\BitPayCode.apk`；安装：`adb install -r out\BitPayCode.apk`。

## 维护

- **openid 换号**：在钉钉支付码页点右上角「… → 复制链接」，把 URL 里 `openid=` 的值更新到 `app\local.properties`，重新构建。
- **改应用名**：`app\res\values\strings.xml` 的 `app_name`。
- **改图标**：图标源文件为 `icon.svg`；改完用它重新渲染各密度前景 PNG。PNG 在 `app\res\mipmap-*\ic_launcher_foreground.png`，自适应图标配置在 `app\res\mipmap-anydpi-v26\ic_launcher.xml`，背景色在 `app\res\values\colors.xml`。
- **包名**：`com.github.sxcccccccc.bitpay`。
