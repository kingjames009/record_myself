package com.example.record_myself

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class UsageBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "record_myself/usage"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasUsageAccess" -> result.success(hasUsageAccess())
            "openUsageAccessSettings" -> {
                val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(null)
            }
            "queryDailyUsage" -> {
                val start = call.argument<Number>("startMillis")?.toLong()
                val end = call.argument<Number>("endMillis")?.toLong()
                if (start == null || end == null) {
                    result.error("bad_args", "startMillis/endMillis required", null)
                    return
                }
                Thread {
                    try {
                        val data = queryDailyUsage(start, end)
                        mainHandler.post { result.success(data) }
                    } catch (error: Exception) {
                        mainHandler.post {
                            result.error("usage_query_failed", error.message, null)
                        }
                    }
                }.start()
            }
            else -> result.notImplemented()
        }
    }

    private fun hasUsageAccess(): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun queryDailyUsage(startMillis: Long, endMillis: Long): Map<String, Any?> {
        val manager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val launches = HashMap<String, Int>()
        val firstUsed = HashMap<String, Long>()
        val lastUsed = HashMap<String, Long>()
        var unlockCount = 0
        var firstUnlock: Long? = null
        var lastUnlock = 0L
        var screenOnStart = -1L
        var screenOnMillis = 0L

        val events = manager.queryEvents(startMillis, endMillis)
        val event = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val stamp = event.timeStamp
            val pkg = event.packageName ?: ""
            when (event.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED,
                UsageEvents.Event.MOVE_TO_FOREGROUND -> {
                    launches[pkg] = (launches[pkg] ?: 0) + 1
                    if (!firstUsed.containsKey(pkg) || stamp < firstUsed[pkg]!!) firstUsed[pkg] = stamp
                    if (!lastUsed.containsKey(pkg) || stamp > lastUsed[pkg]!!) lastUsed[pkg] = stamp
                }
                UsageEvents.Event.KEYGUARD_HIDDEN -> {
                    if (stamp - lastUnlock >= 2000) {
                        unlockCount += 1
                        lastUnlock = stamp
                        if (firstUnlock == null || stamp < firstUnlock!!) firstUnlock = stamp
                    }
                }
                UsageEvents.Event.SCREEN_INTERACTIVE -> {
                    if (screenOnStart < 0) screenOnStart = stamp
                }
                UsageEvents.Event.SCREEN_NON_INTERACTIVE -> {
                    if (screenOnStart >= 0) {
                        screenOnMillis += (stamp - screenOnStart).coerceAtLeast(0)
                        screenOnStart = -1
                    }
                }
            }
        }
        if (screenOnStart >= 0) {
            screenOnMillis += (endMillis - screenOnStart).coerceAtLeast(0)
        }

        val apps = ArrayList<Map<String, Any?>>()
        val aggregate = manager.queryAndAggregateUsageStats(startMillis, endMillis)
        for ((pkg, stats) in aggregate) {
            val millis = stats.totalTimeInForeground
            if (millis < 60_000L) continue
            val label = try {
                val info = context.packageManager.getApplicationInfo(pkg, 0)
                context.packageManager.getApplicationLabel(info).toString()
            } catch (_: Exception) {
                pkg
            }
            apps.add(
                mapOf(
                    "package" to pkg,
                    "label" to label,
                    "foregroundMillis" to millis,
                    "launchCount" to (launches[pkg] ?: 0),
                    "firstUsedAtMillis" to firstUsed[pkg],
                    "lastUsedAtMillis" to lastUsed[pkg],
                ),
            )
        }
        apps.sortByDescending { (it["foregroundMillis"] as Long) }

        return mapOf(
            "unlockCount" to unlockCount,
            "screenOnMinutes" to if (screenOnMillis > 0) (screenOnMillis / 60_000L).toInt() else null,
            "firstUnlockAtMillis" to firstUnlock,
            "apps" to apps.take(100),
        )
    }
}
