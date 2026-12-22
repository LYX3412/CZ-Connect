package com.adnogpu.newclass

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri

/**
 * 只负责把学校官方电费入口交给支付宝或系统浏览器。
 *
 * 不接收调用方传入的 URL，也不访问、保存或转发缴费账户和支付凭据。
 */
internal object ElectricityPayment {
    private const val PORTAL_URL =
        "http://218.23.237.236:8088/H5/#/pages/Portal/Portal"
    private const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"

    fun open(activity: Activity, preferAlipay: Boolean): String {
        if (preferAlipay) {
            val alipayUri = Uri.parse(
                "alipays://platformapi/startapp?appId=20000067&url=" +
                    Uri.encode(PORTAL_URL),
            )
            val alipay = Intent(Intent.ACTION_VIEW, alipayUri)
                .setPackage(ALIPAY_PACKAGE)
            try {
                activity.startActivity(alipay)
                return "alipay"
            } catch (_: ActivityNotFoundException) {
                // 没有安装支付宝，继续尝试系统浏览器。
            } catch (_: SecurityException) {
                // 个别定制系统限制外部应用，浏览器仍可打开官方入口。
            }
        }

        val browser = Intent(Intent.ACTION_VIEW, Uri.parse(PORTAL_URL))
        return try {
            activity.startActivity(browser)
            if (preferAlipay) "browser" else "browserOpened"
        } catch (_: ActivityNotFoundException) {
            "failed"
        } catch (_: SecurityException) {
            "failed"
        }
    }
}
