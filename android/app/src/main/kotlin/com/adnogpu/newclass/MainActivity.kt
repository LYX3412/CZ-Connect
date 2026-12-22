package com.adnogpu.newclass

import android.Manifest
import android.content.ContentValues
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.provider.OpenableColumns
import android.provider.CalendarContract
import com.adnogpu.newclass.update.UpdateJobs
import com.adnogpu.newclass.widget.TodayScheduleWidgetProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.ArrayDeque

class MainActivity : FlutterActivity() {
    private val permissionIntents = ArrayDeque<Intent>()
    private val permissionRequestCode = 2001
    private val taskImages = TaskImages()
    private val widgetImages = com.adnogpu.newclass.widget.WidgetImages()
    private val locationListeners = mutableListOf<LocationListener>()
    private val locationHandler = Handler(Looper.getMainLooper())
    private var locationTimeout: Runnable? = null
    private var locationResult: MethodChannel.Result? = null
    private val locationRequestCode = 2006
    private var reminderPermissionResult: MethodChannel.Result? = null
    private val reminderPermissionRequestCode = 2007
    private var importScheduleResult: MethodChannel.Result? = null
    private val importScheduleRequestCode = 2008
    private var calendarResult: MethodChannel.Result? = null
    private var calendarEvents: List<Map<String, Any?>> = emptyList()
    private val calendarRequestCode = 2009

    override fun onResume() {
        super.onResume()
        // Reconcile missed midnight/end-of-lesson alarms without a network sync.
        sendBroadcast(TodayScheduleWidgetProvider.refreshIntent(this))
    }

    override fun onNewIntent(intent: Intent) {
        // The widget stream may still be starting when Android restores a task.
        setIntent(intent)
        super.onNewIntent(intent)
        taskImages.receive(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(com.adnogpu.newclass.friends.FriendsPlugin())
        flutterEngine.plugins.add(WallpaperImages())
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "newclass/campus-login-webview",
            CampusLoginWebViewFactory(),
        )
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "czconnect/shiguang-adapter-webview",
            ShiguangAdapterWebViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.plugins.add(com.adnogpu.newclass.backup.BackupBridge())
        taskImages.attach(this, messenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "newclass/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "addToSystemCalendar" -> {
                        @Suppress("UNCHECKED_CAST")
                        val events = call.arguments as? List<Map<String, Any?>>
                        if (events.isNullOrEmpty()) {
                            result.error("bad_args", "没有可写入的课程", null)
                        } else if (calendarResult != null) {
                            result.error("busy", "正在写入系统日历，请稍候", null)
                        } else if (checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED &&
                            checkSelfPermission(Manifest.permission.WRITE_CALENDAR) == PackageManager.PERMISSION_GRANTED) {
                            writeCalendarEvents(events, result)
                        } else {
                            calendarEvents = events
                            calendarResult = result
                            requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR), calendarRequestCode)
                        }
                    }
                    "ocrCaptcha" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("bad_args", "missing bytes", null)
                        } else {
                            CaptchaOcrEngine.recognize(
                                applicationContext,
                                bytes,
                                onSuccess = { result.success(it) },
                                onError = { error ->
                                    result.error("ocr_failed", error.message, null)
                                },
                            )
                        }
                    }
                    "updateCacheInfo", "updateStatus", "startUpdate", "cancelUpdate", "clearUpdate", "installApk", "openUpdateWebsite" ->
                        UpdateJobs.handle(this, call, result)
                    "appVersion" -> {
                        try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            val code = if (Build.VERSION.SDK_INT >= 28) {
                                info.longVersionCode.toInt()
                            } else {
                                @Suppress("DEPRECATION")
                                info.versionCode
                            }
                            result.success(
                                mapOf(
                                    "code" to code,
                                    "name" to (info.versionName ?: ""),
                                ),
                            )
                        } catch (error: Exception) {
                            result.error("version_failed", error.message, null)
                        }
                    }
                    "openCampusIdentity", "pinCampusIdentity" -> CampusShortcuts.handle(this, call, result)
                    "backgroundDiagnostics", "openDiagnosticSettings" -> BackgroundDiagnostics.handle(this, call, result)
                    "pickTaskImage" -> taskImages.pick(this, result)
                    "pickWidgetImage" -> widgetImages.pick(this, result)
                    "shareSemesterReport" -> SemesterReportShare.handle(this, call, result)
                    "openElectricityPayment" ->
                        result.success(ElectricityPayment.open(this, preferAlipay = true))
                    "openElectricityPortalInBrowser" ->
                        result.success(ElectricityPayment.open(this, preferAlipay = false))
                    "currentCoordinates" -> resolveCurrentLocation(result)
                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")
                        if (url == null || !url.startsWith("https://")) {
                            result.error("bad_url", "仅支持 HTTPS 链接", null)
                        } else {
                            result.success(
                                runCatching {
                                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                                    true
                                }.getOrDefault(false),
                            )
                        }
                    }
                    "openWeCom" -> result.success(openWeCom())
                    "performHapticFeedback" -> result.success(performHapticFeedback())
                    "requestHapticPermission" -> {
                        if (checkSelfPermission(Manifest.permission.VIBRATE) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else {
                            requestPermissions(arrayOf(Manifest.permission.VIBRATE), 2008)
                            result.success(true)
                        }
                    }
                    "openWeatherSource" -> {
                        val url = if (call.argument<Boolean>("license") == true)
                            "https://creativecommons.org/licenses/by/4.0/" else "https://open-meteo.com/"
                        result.success(runCatching {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            true
                        }.getOrDefault(false))
                    }
                    "saveExport" -> saveExport(call.argument("name"), call.argument("bytes"), result)
                    "pickScheduleImport" -> pickScheduleImport(result)
                    "openAppSettings" -> {
                        try {
                            val intent = Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName"),
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("settings_failed", error.message, null)
                        }
                    }
                    "requestStartupPermissions" -> {
                        requestStartupPermissions()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "newclass/reminders")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(
                        com.adnogpu.newclass.reminders.CourseReminderScheduler.status(this),
                    )
                    "requestPermission" -> requestReminderPermission(result)
                    "sync" -> {
                        val payload = call.argument<String>("payload")
                        if (payload == null) {
                            result.error("bad_args", "缺少提醒计划", null)
                        } else {
                            try {
                                result.success(
                                    com.adnogpu.newclass.reminders.CourseReminderScheduler.sync(this, payload),
                                )
                            } catch (error: Exception) {
                                result.error("reminder_sync", error.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestReminderPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (reminderPermissionResult != null) {
            result.error("busy", "正在请求通知权限", null)
            return
        }
        reminderPermissionResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), reminderPermissionRequestCode)
    }

    private var exportRequest: Pair<ByteArray, MethodChannel.Result>? = null

    private fun pickScheduleImport(result: MethodChannel.Result) {
        if (importScheduleResult != null) {
            result.error("busy", "正在读取课表文件", null)
            return
        }
        importScheduleResult = result
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                    "application/json", "text/plain", "application/octet-stream",
                ))
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
            }, importScheduleRequestCode)
        } catch (_: Exception) {
            importScheduleResult = null
            result.error("import", "设备没有可用的文件选择器", null)
        }
    }

    private fun readScheduleImport(uri: Uri, result: MethodChannel.Result) {
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > 2 * 1024 * 1024) throw IllegalStateException("文件超过 2 MB")
                        output.write(buffer, 0, read)
                    }
                    output.toByteArray()
                } ?: throw IllegalStateException("无法读取文件")
                val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { cursor ->
                        if (cursor.moveToFirst()) cursor.getString(0) else null
                    } ?: "课程导入.json"
                val text = bytes.toString(Charsets.UTF_8).trimStart('\uFEFF')
                runOnUiThread { result.success(mapOf("name" to name, "text" to text)) }
            } catch (error: Exception) {
                runOnUiThread { result.error("import", error.message ?: "文件读取失败", null) }
            }
        }.start()
    }

    private fun openWeCom(): Boolean {
        for (packageName in listOf("com.tencent.wework", "com.tencent.weworklocal")) {
            val launch = runCatching {
                packageManager.getLaunchIntentForPackage(packageName)
                    ?: Intent(Intent.ACTION_MAIN)
                        .addCategory(Intent.CATEGORY_LAUNCHER)
                        .setPackage(packageName)
            }.getOrNull() ?: continue
            if (launch.resolveActivity(packageManager) == null) continue
            launch.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED,
            )
            if (runCatching { startActivity(launch) }.isSuccess) return true
        }
        // Do not report the store or a browser fallback as a successful app
        // launch. The UI shows a clear "install enterprise WeChat" message.
        return false
    }

    private fun performHapticFeedback(): Boolean {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)
                ?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator == null || !vibrator.hasVibrator()) return false
        return runCatching {
            // A slightly longer, explicit tick is distinguishable even on
            // phones whose default motor amplitude is weak for very short pulses.
            // Two short pulses are felt much more reliably than a single
            // 20 ms tick on vivo/OriginOS and similar vendor ROMs.
            vibrator.vibrate(
                VibrationEffect.createWaveform(longArrayOf(0L, 32L, 36L, 52L), -1),
            )
            true
        }.getOrDefault(false)
    }

    private fun resolveCurrentLocation(result: MethodChannel.Result) {
        if (locationResult != null) {
            result.error("busy", "正在获取定位", null)
            return
        }
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        if (fine != PackageManager.PERMISSION_GRANTED && coarse != PackageManager.PERMISSION_GRANTED) {
            locationResult = result
            requestPermissions(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION,
                ),
                locationRequestCode,
            )
            return
        }
        val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (manager == null) {
            result.error("location_unavailable", "设备不支持定位", null)
            return
        }
        val providers = listOf(
            LocationManager.NETWORK_PROVIDER,
            LocationManager.GPS_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )
        var latest: Location? = null
        for (provider in providers) {
            try {
                val location = manager.getLastKnownLocation(provider)
                if (location != null && (latest == null || location.time > latest.time)) {
                    latest = location
                }
            } catch (_: Exception) {
            }
        }
        if (latest != null && System.currentTimeMillis() - latest.time <= 30 * 60 * 1000L) {
            result.success(mapOf("latitude" to latest.latitude, "longitude" to latest.longitude))
            return
        }
        locationResult = result
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) = finishLocation(location)
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        for (provider in listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)) {
            try {
                if (manager.isProviderEnabled(provider)) {
                    manager.requestSingleUpdate(provider, listener, Looper.getMainLooper())
                    locationListeners.add(listener)
                }
            } catch (_: Exception) {
            }
        }
        if (locationListeners.isEmpty()) {
            locationResult = null
            if (latest != null) {
                result.success(mapOf("latitude" to latest.latitude, "longitude" to latest.longitude))
            } else {
                result.error("location_unavailable", "请开启系统定位服务", null)
            }
            return
        }
        val timeout = Runnable {
            val pending = locationResult
            locationResult = null
            stopLocationRequests(manager)
            if (latest != null) {
                pending?.success(mapOf("latitude" to latest.latitude, "longitude" to latest.longitude))
            } else {
                pending?.error("location_unavailable", "暂时无法获取当前位置", null)
            }
        }
        locationTimeout = timeout
        locationHandler.postDelayed(timeout, 8000)
    }

    private fun finishLocation(location: Location) {
        val pending = locationResult ?: return
        locationResult = null
        stopLocationRequests(getSystemService(Context.LOCATION_SERVICE) as? LocationManager)
        pending.success(mapOf("latitude" to location.latitude, "longitude" to location.longitude))
    }

    private fun stopLocationRequests(manager: LocationManager?) {
        locationTimeout?.let { locationHandler.removeCallbacks(it) }
        locationTimeout = null
        for (listener in locationListeners) {
            try {
                manager?.removeUpdates(listener)
            } catch (_: Exception) {
            }
        }
        locationListeners.clear()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == calendarRequestCode) {
            val pending = calendarResult
            val events = calendarEvents
            calendarResult = null
            calendarEvents = emptyList()
            if (pending != null) {
                if (grantResults.size >= 2 && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) {
                    writeCalendarEvents(events, pending)
                } else {
                    pending.error("permission_denied", "未授予日历权限", null)
                }
            }
            return
        }
        if (requestCode == reminderPermissionRequestCode) {
            val pending = reminderPermissionResult
            reminderPermissionResult = null
            pending?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode != locationRequestCode) return
        val pending = locationResult ?: return
        locationResult = null
        if (grantResults.any { it == PackageManager.PERMISSION_GRANTED } ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        ) {
            resolveCurrentLocation(pending)
        } else {
            pending.error("permission_denied", "未授予定位权限", null)
        }
    }

    private fun writeCalendarEvents(events: List<Map<String, Any?>>, result: MethodChannel.Result) {
        try {
            var calendarId = -1L
            contentResolver.query(
                CalendarContract.Calendars.CONTENT_URI,
                arrayOf(CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL, CalendarContract.Calendars.IS_PRIMARY),
                "${CalendarContract.Calendars.VISIBLE}=1 AND ${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL}>=500",
                null,
                "${CalendarContract.Calendars.IS_PRIMARY} DESC",
            )?.use { cursor -> if (cursor.moveToFirst()) calendarId = cursor.getLong(0) }
            if (calendarId < 0) {
                result.error("no_calendar", "请先在系统日历中登录一个可写日历", null)
                return
            }
            var written = 0
            for (event in events) {
                val start = (event["startMillis"] as? Number)?.toLong() ?: continue
                val end = (event["endMillis"] as? Number)?.toLong() ?: continue
                if (end <= start) continue
                val values = ContentValues().apply {
                    put(CalendarContract.Events.CALENDAR_ID, calendarId)
                    put(CalendarContract.Events.TITLE, event["title"] as? String ?: "课程")
                    put(CalendarContract.Events.DTSTART, start)
                    put(CalendarContract.Events.DTEND, end)
                    put(CalendarContract.Events.EVENT_TIMEZONE, "Asia/Shanghai")
                    put(CalendarContract.Events.DESCRIPTION, event["description"] as? String ?: "")
                    put(CalendarContract.Events.EVENT_LOCATION, event["location"] as? String ?: "")
                    put(CalendarContract.Events.HAS_ALARM, 1)
                }
                val uri = contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
                val id = uri?.lastPathSegment?.toLongOrNull() ?: continue
                val minutes = (event["reminderMinutes"] as? Number)?.toInt() ?: 10
                if (minutes >= 0) {
                    contentResolver.insert(
                        CalendarContract.Reminders.CONTENT_URI,
                        ContentValues().apply {
                            put(CalendarContract.Reminders.EVENT_ID, id)
                            put(CalendarContract.Reminders.MINUTES, minutes)
                            put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
                        },
                    )
                }
                written++
            }
            result.success(written)
        } catch (error: Exception) {
            result.error("calendar", "写入系统日历失败：${error.message ?: "未知错误"}", null)
        }
    }

    private fun saveExport(name: String?, bytes: ByteArray?, result: MethodChannel.Result) {
        val mime = when (name?.substringAfterLast('.')) {
            "ics" -> "text/calendar"
            "png" -> "image/png"
            "json" -> "application/json"
            "txt" -> if (name == "czconnect-diagnostics.txt" && bytes != null && bytes.size <= 8192 &&
                bytes.toString(Charsets.UTF_8).startsWith("CZConnect 诊断报告\n")) "text/plain"
                else return result.error("format", "诊断报告格式无效", null)
            else -> return result.error("format", "不支持的文件类型", null)
        }
        if (bytes == null || bytes.isEmpty() || exportRequest != null) {
            return result.error("export", "无法保存课表", null)
        }
        exportRequest = bytes to result
        try {
            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mime
                putExtra(Intent.EXTRA_TITLE, name)
            }, 2004)
        } catch (_: Exception) {
            exportRequest = null
            result.error("export", "设备没有可用的文件选择器", null)
        }
    }

    private fun requestStartupPermissions() {
        permissionIntents.clear()
        val powerManager = getSystemService(PowerManager::class.java)
        if (powerManager != null &&
            !powerManager.isIgnoringBatteryOptimizations(packageName)
        ) {
            permissionIntents.add(
                Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    Uri.parse("package:$packageName"),
                ),
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val alarmManager = getSystemService(AlarmManager::class.java)
            if (alarmManager != null && !alarmManager.canScheduleExactAlarms()) {
                permissionIntents.add(
                    Intent(
                        Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                        Uri.parse("package:$packageName"),
                    ),
                )
            }
        }
        launchNextPermission()
    }

    private fun launchNextPermission() {
        val intent = permissionIntents.pollFirst() ?: return
        try {
            startActivityForResult(intent, permissionRequestCode)
        } catch (_: Exception) {
            launchNextPermission()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == com.adnogpu.newclass.widget.WidgetImages.REQUEST) {
            widgetImages.finish(this, if (resultCode == RESULT_OK) data?.data else null)
            return
        }
        if (requestCode == TaskImages.REQUEST) {
            taskImages.finish(this, if (resultCode == RESULT_OK) data?.data else null)
        } else if (requestCode == 2004) {
            val (bytes, result) = exportRequest ?: return
            exportRequest = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) return result.success(false)
            Thread {
                try {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
                    runOnUiThread { result.success(true) }
                } catch (_: Exception) {
                    runOnUiThread { result.error("export", "文件写入失败", null) }
                }
            }.start()
        } else if (requestCode == importScheduleRequestCode) {
            val result = importScheduleResult ?: return
            importScheduleResult = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                result.success(null)
            } else {
                readScheduleImport(uri, result)
            }
        } else if (requestCode == permissionRequestCode) {
            launchNextPermission()
        }
    }

    // The OCR session is process-scoped. Closing it from onDestroy can race an
    // in-flight inference when the activity is recreated; let the process own it.
}
