package com.github.sxcccccccc.bitpay;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.widget.Toast;

import java.net.URLEncoder;

/**
 * 校园支付码。
 *
 * 平台只认钉钉 WebView，且登录态会过期：直接打开付款码页在会话过期后会 404（资源受限）。
 * 可靠路径是先打开平台首页获取登录态，再打开付款码页。
 * 为了不在每次启动都等首页，用「上次首页刷新时间」做判断：
 *  - 20 分钟内：会话仍然有效（服务端 30 分钟空闲过期），直接进付款码页（快路径）
 *  - 否则：首页 → 等 3s（覆盖钉钉冷启动）→ 付款码页
 */
public class MainActivity extends Activity {

    /** 平台首页：用 openid 换取登录态（openid 由 build.ps1 从 app/local.properties 生成） */
    private static final String HOME_PAGE =
            "https://dkykt.info.bit.edu.cn/home/openHomePage?openid=" + OpenId.VALUE;

    /** 一卡通付款码页 */
    private static final String PAY_PAGE =
            "https://dkykt.info.bit.edu.cn/virtualcard/openVirtualcard"
            + "?openid=" + OpenId.VALUE + "&displayflag=1&id=1";

    /** 服务端会话空闲超时实测为 30 分钟（20 分钟仍有效、30 分钟已过期），取 20 分钟阈值留 10 分钟余量 */
    private static final long SESSION_SAFE_MS = 20 * 60 * 1000L;

    /** 首页到付款码页之间等待登录态建立；钉钉冷启动约 1s，留足 3s */
    private static final long LOGIN_WAIT_MS = 3000;

    private final Handler handler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        long now = System.currentTimeMillis();
        SharedPreferences sp = getSharedPreferences("state", MODE_PRIVATE);
        long lastRefresh = sp.getLong("last_refresh", 0L);
        boolean sessionLikelyValid = lastRefresh > 0 && (now - lastRefresh) < SESSION_SAFE_MS;

        if (sessionLikelyValid) {
            openUrl(PAY_PAGE, false);
            finish();
        } else {
            // 只在真正刷新登录态时记录时间；快路径不续期，保证最多 20 分钟必有一次首页刷新
            sp.edit().putLong("last_refresh", now).apply();
            openUrl(HOME_PAGE, false);
            handler.postDelayed(() -> {
                openUrl(PAY_PAGE, true);
                finish();
            }, LOGIN_WAIT_MS);
        }
    }

    private void openUrl(String page, boolean newInstance) {
        try {
            String encoded = URLEncoder.encode(page, "UTF-8");
            Uri uri = Uri.parse(
                    "dingtalk://dingtalkclient/page/link?url=" + encoded + "&pc_slide=false");
            Intent intent = new Intent(Intent.ACTION_VIEW, uri);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            if (newInstance) {
                intent.addFlags(Intent.FLAG_ACTIVITY_MULTIPLE_TASK);
            }
            startActivity(intent);
        } catch (Exception e) {
            Toast.makeText(this, "打开钉钉失败：" + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }
}
