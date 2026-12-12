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
 * 为了不在每次启动都等首页，用上次启动时间做判断：
 *  - 20 分钟内再次启动：会话仍然有效（服务端 30 分钟空闲过期），直接进付款码页（快路径）
 *  - 否则：首页 → 等 1.5s → 付款码页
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

    /** 首页到付款码页之间等待登录态建立 */
    private static final long LOGIN_WAIT_MS = 1500;

    private final Handler handler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        long now = System.currentTimeMillis();
        SharedPreferences sp = getSharedPreferences("state", MODE_PRIVATE);
        long last = sp.getLong("last_open", 0L);
        boolean sessionLikelyValid = last > 0 && (now - last) < SESSION_SAFE_MS;
        sp.edit().putLong("last_open", now).apply();

        if (sessionLikelyValid) {
            openUrl(PAY_PAGE, false);
            finish();
        } else {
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
