# 校园支付码 APK 构建脚本（不依赖 Gradle）
$ErrorActionPreference = 'Stop'

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = $scriptRoot
$isWin = ($env:OS -eq 'Windows_NT')

# aapt2 在 Windows 上打不开非 ASCII 路径；项目放在中文目录时，自动建一个 ASCII 联结来构建
if ($isWin -and $scriptRoot -match '[^\x00-\x7F]') {
    $linkRoot = Join-Path $env:TEMP 'bitpaycode-build-link'
    $linkItem = Get-Item $linkRoot -ErrorAction SilentlyContinue
    if ($linkItem) {
        $linkTarget = @($linkItem.Target) -join ';'
        if ($linkTarget -ne $scriptRoot) { cmd /c rmdir "$linkRoot" | Out-Null }
    }
    if (-not (Test-Path $linkRoot)) {
        New-Item -ItemType Junction -Path $linkRoot -Target $scriptRoot | Out-Null
    }
    $root = $linkRoot
}

$proj = Join-Path $root 'app'
$build = Join-Path $root 'build'
$out = Join-Path $root 'out'
$apk = Join-Path $out 'BitPayCode.apk'

New-Item -ItemType Directory -Force $build, (Join-Path $build 'gen'), (Join-Path $build 'classes'), (Join-Path $build 'dex'), $out | Out-Null

# ---- 读取本地配置：openid（必填）与 sdk.dir（可选） ----
$localProps = Join-Path $proj 'local.properties'
if (-not (Test-Path $localProps)) {
    throw '缺少 app\local.properties。请复制 app\local.properties.example 为 app\local.properties，并填入你自己的 openid。'
}
$props = @{}
Get-Content $localProps -Encoding UTF8 | ForEach-Object {
    if ($_ -match '^\s*([^#][^=]*)=(.*)$') { $props[$matches[1].Trim()] = $matches[2].Trim() }
}
$openid = $props['openid']
if (-not $openid -or $openid -eq 'YOUR_OPENID_HERE') {
    throw 'app\local.properties 里的 openid 未填写。'
}

# ---- 定位 Android SDK、build-tools、platform ----
$sdk = $props['sdk.dir']
if (-not $sdk) { $sdk = $env:ANDROID_HOME }
if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
if (-not $sdk -or -not (Test-Path $sdk)) {
    throw '未找到 Android SDK：请在 app\local.properties 设置 sdk.dir=...，或设置环境变量 ANDROID_HOME / ANDROID_SDK_ROOT。'
}
$sdk = (Resolve-Path $sdk).Path

$btRoot = Join-Path $sdk 'build-tools'
$bt = Join-Path $btRoot '36.0.0'
if (-not (Test-Path $bt)) {
    $bt = Get-ChildItem $btRoot -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $bt) { throw "SDK 中找不到 build-tools：$btRoot" }

$androidJar = Join-Path $sdk 'platforms\android-36\android.jar'
if (-not (Test-Path $androidJar)) {
    $androidJar = Get-ChildItem (Join-Path $sdk 'platforms') -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending |
        ForEach-Object { Join-Path $_.FullName 'android.jar' } |
        Where-Object { Test-Path $_ } |
        Select-Object -First 1
}
if (-not $androidJar) { throw "SDK 中找不到平台 android.jar：$(Join-Path $sdk 'platforms')" }

$exe = if ($isWin) { '.exe' } else { '' }
$aapt2 = Join-Path $bt "aapt2$exe"
$zipalign = Join-Path $bt "zipalign$exe"
$d8 = Join-Path $bt $(if ($isWin) { 'd8.bat' } else { 'd8' })
$apksigner = Join-Path $bt $(if ($isWin) { 'apksigner.bat' } else { 'apksigner' })
foreach ($tool in @($aapt2, $zipalign, $d8, $apksigner)) {
    if (-not (Test-Path $tool)) { throw "缺少构建工具：$tool" }
}

# ---- 定位 JDK 工具与 Python ----
$javac = (Get-Command javac -ErrorAction SilentlyContinue).Source
if (-not $javac -and $env:JAVA_HOME) {
    foreach ($candidate in @((Join-Path $env:JAVA_HOME 'bin\javac.exe'), (Join-Path $env:JAVA_HOME 'bin/javac'))) {
        if (Test-Path $candidate) { $javac = $candidate; break }
    }
}
if (-not $javac) { throw '找不到 javac：请安装 JDK 并加入 PATH，或设置 JAVA_HOME。' }

$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { $python = (Get-Command python3 -ErrorAction SilentlyContinue).Source }
if (-not $python) { throw '找不到 python：请安装 Python 3 并加入 PATH。' }

# ---- 生成 OpenId.java（local.properties 不入库） ----
$genSrc = Join-Path $build 'gen-src\com\github\sxcccccccc\bitpay'
New-Item -ItemType Directory -Force $genSrc | Out-Null
$openIdJava = Join-Path $genSrc 'OpenId.java'
@"
package com.github.sxcccccccc.bitpay;

/** 由 build.ps1 从 app\local.properties 生成，请勿提交。 */
public final class OpenId {
    public static final String VALUE = "$openid";
    private OpenId() {}
}
"@ | Set-Content -Path $openIdJava -Encoding utf8

& $aapt2 compile --dir (Join-Path $proj 'res') -o (Join-Path $build 'res.zip')
if ($LASTEXITCODE -ne 0) { throw 'aapt2 compile failed' }

& $aapt2 link -o (Join-Path $build 'app-unsigned.apk') -I $androidJar --manifest (Join-Path $proj 'AndroidManifest.xml') --java (Join-Path $build 'gen') (Join-Path $build 'res.zip')
if ($LASTEXITCODE -ne 0) { throw 'aapt2 link failed' }

& $javac -source 1.8 -target 1.8 -encoding UTF-8 -classpath $androidJar -d (Join-Path $build 'classes') (Join-Path $build 'gen\com\github\sxcccccccc\bitpay\R.java') $openIdJava (Join-Path $proj 'src\com\github\sxcccccccc\bitpay\MainActivity.java')
if ($LASTEXITCODE -ne 0) { throw 'javac failed' }

$classes = Get-ChildItem (Join-Path $build 'classes\com\github\sxcccccccc\bitpay') -Filter *.class | ForEach-Object { $_.FullName }
Remove-Item (Join-Path $build 'dex\classes.dex') -Force -ErrorAction SilentlyContinue
& $d8 --release --min-api 26 --lib $androidJar --output (Join-Path $build 'dex') $classes
if ($LASTEXITCODE -ne 0) { throw 'd8 failed' }

Copy-Item (Join-Path $build 'app-unsigned.apk') (Join-Path $build 'app-withdex.apk') -Force
$apkWithDex = Join-Path $build 'app-withdex.apk'
$dexFile = Join-Path $build 'dex\classes.dex'
& $python -X utf8 -c "import sys,zipfile;z=zipfile.ZipFile(sys.argv[1],'a');z.write(sys.argv[2],'classes.dex');z.close()" $apkWithDex $dexFile
if ($LASTEXITCODE -ne 0) { throw 'zip failed' }

& $zipalign -f 4 (Join-Path $build 'app-withdex.apk') (Join-Path $build 'app-aligned.apk')
if ($LASTEXITCODE -ne 0) { throw 'zipalign failed' }

$ks = Join-Path $build 'paycode.jks'
if (-not (Test-Path $ks)) {
    $keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source
    if (-not $keytool -and $env:JAVA_HOME) {
        foreach ($candidate in @((Join-Path $env:JAVA_HOME 'bin\keytool.exe'), (Join-Path $env:JAVA_HOME 'bin/keytool'))) {
            if (Test-Path $candidate) { $keytool = $candidate; break }
        }
    }
    if (-not $keytool -and $isWin) {
        $keytool = Get-ChildItem "$env:ProgramFiles\Java" -Recurse -Filter keytool.exe -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $keytool) { throw '找不到 keytool：请安装 JDK 并加入 PATH，或设置 JAVA_HOME。' }
    & $keytool -genkeypair -keystore $ks -alias paycode -keyalg RSA -keysize 2048 -validity 10000 -storepass bitpaycode -keypass bitpaycode -dname "CN=BitPayCode,OU=Personal,O=Personal,L=Beijing,ST=Beijing,C=CN"
    if ($LASTEXITCODE -ne 0) { throw 'keytool failed' }
}

& $apksigner sign --ks $ks --ks-pass pass:bitpaycode --key-pass pass:bitpaycode --out $apk (Join-Path $build 'app-aligned.apk')
if ($LASTEXITCODE -ne 0) { throw 'apksigner failed' }

& $apksigner verify $apk
Write-Host "OK -> $(Join-Path $scriptRoot 'out\BitPayCode.apk')"
