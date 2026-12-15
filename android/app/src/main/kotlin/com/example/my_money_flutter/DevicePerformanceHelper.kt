package com.example.my_money_flutter

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES20
import android.os.Build
import android.os.PowerManager
import android.view.Display
import kotlin.math.abs

/**
 * Inspects display refresh-rate modes, Battery Saver state, RAM, and GPU tier
 * (GL_RENDERER via a cached 1x1 offscreen EGL query) and switches the Activity
 * window between 60Hz and the highest supported refresh rate (>= 90Hz).
 */
object DevicePerformanceHelper {
    private const val PREFS_NAME = "device_perf_prefs"
    private const val KEY_CACHED_GPU = "cached_gpu_renderer"
    private const val KEY_CACHED_FP = "cached_build_fp"

    private val LOW_TIER_GPU_REGEX = Regex(
        pattern = "(adreno\\s*(\\(tm\\))?\\s*(2\\d\\d|3\\d\\d|4\\d\\d|5\\d\\d|610|612|616)\\b" +
            "|mali-?(t\\d+|g31|g51|g52|g57)\\b" +
            "|powervr\\s*(ge8|gm9|rogue)" +
            "|swiftshader|llvmpipe|android emulator)",
        option = RegexOption.IGNORE_CASE
    )

    fun getDisplayCapabilities(activity: Activity): Map<String, Any> {
        val modes = getMatchingResolutionModes(activity)
        val highestMode = modes.maxByOrNull { it.refreshRate }
        val maxHz = highestMode?.refreshRate?.toDouble() ?: 60.0
        val supportsHigh = highestMode != null && highestMode.refreshRate >= 89.0f

        val gpuName = getGpuRenderer(activity)
        val totalRamMb = getTotalRamMb(activity)
        val gpuRecommended = isGpuRecommendedFor120Hz(gpuName, totalRamMb)
        val powerSaveMode = isBatterySaverActive(activity)

        return mapOf(
            "maxRefreshRate" to maxHz,
            "supportsHighRefreshRate" to supportsHigh,
            "gpuName" to gpuName,
            "totalRamMb" to totalRamMb,
            "isGpuRecommendedFor120Hz" to gpuRecommended,
            "isPowerSaveMode" to powerSaveMode
        )
    }

    fun applyTargetRefreshRate(activity: Activity, targetHz: Int): Double {
        val modes = getMatchingResolutionModes(activity)
        val highestMode = modes.maxByOrNull { it.refreshRate }
        val mode60 = modes
            .filter { it.refreshRate in 58.0f..62.5f }
            .minByOrNull { abs(it.refreshRate - 60.0f) }

        var appliedHz = 60.0
        var chosenModeId = 0

        if (targetHz >= 90 && highestMode != null && highestMode.refreshRate >= 89.0f) {
            chosenModeId = highestMode.modeId
            appliedHz = highestMode.refreshRate.toDouble()
        } else if (mode60 != null) {
            chosenModeId = mode60.modeId
            appliedHz = mode60.refreshRate.toDouble()
        }

        if (chosenModeId != 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val params = activity.window.attributes
            if (params.preferredDisplayModeId != chosenModeId) {
                params.preferredDisplayModeId = chosenModeId
                activity.window.attributes = params
            }
        }

        // Android 14+ (API 34+): hint frame-rate category safely via reflection.
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                val category = if (appliedHz >= 89.0) 2 /* HIGH */ else 1 /* NORMAL */
                val method = activity.window.javaClass.getMethod(
                    "setFrameRateCategory",
                    Int::class.javaPrimitiveType
                )
                method.invoke(activity.window, category)
            } catch (_: Throwable) {
            }
        }

        return appliedHz
    }

    internal fun isGpuRecommendedFor120Hz(gpuName: String, totalRamMb: Long): Boolean {
        // <= 4GB RAM devices typically report ~3600-4096MB; guard against budget thermal throttling.
        if (totalRamMb in 1..4900) {
            return false
        }
        val trimmed = gpuName.trim()
        if (trimmed.isEmpty() || trimmed.equals("unknown", ignoreCase = true)) {
            return true
        }
        return !LOW_TIER_GPU_REGEX.containsMatchIn(trimmed)
    }

    private fun isBatterySaverActive(context: Context): Boolean {
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isPowerSaveMode == true
        } catch (_: Throwable) {
            false
        }
    }

    private fun getTotalRamMb(context: Context): Long {
        return try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                ?: return 0L
            val info = ActivityManager.MemoryInfo()
            am.getMemoryInfo(info)
            info.totalMem / (1024L * 1024L)
        } catch (_: Throwable) {
            0L
        }
    }

    private fun getMatchingResolutionModes(activity: Activity): List<Display.Mode> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()

        val display: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display
        } else {
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay
        }
        if (display == null) return emptyList()

        val allModes = display.supportedModes.toList()
        val activeMode = display.mode ?: return allModes
        val sameRes = allModes.filter {
            it.physicalWidth == activeMode.physicalWidth &&
                it.physicalHeight == activeMode.physicalHeight
        }
        return if (sameRes.isNotEmpty()) sameRes else allModes
    }

    private fun getGpuRenderer(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val cachedFp = prefs.getString(KEY_CACHED_FP, null)
        val cachedGpu = prefs.getString(KEY_CACHED_GPU, null)
        if (cachedFp == Build.FINGERPRINT && !cachedGpu.isNullOrBlank()) {
            return cachedGpu
        }

        val queried = queryEglGpuRenderer()
        if (queried.isNotBlank() && !queried.equals("Unknown", ignoreCase = true)) {
            prefs.edit()
                .putString(KEY_CACHED_FP, Build.FINGERPRINT)
                .putString(KEY_CACHED_GPU, queried)
                .apply()
        }
        return queried
    }

    private fun queryEglGpuRenderer(): String {
        var display = EGL14.EGL_NO_DISPLAY
        var context = EGL14.EGL_NO_CONTEXT
        var surface = EGL14.EGL_NO_SURFACE
        return try {
            display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (display == EGL14.EGL_NO_DISPLAY) return "Unknown"

            val version = IntArray(2)
            if (!EGL14.eglInitialize(display, version, 0, version, 1)) return "Unknown"

            val configAttribs = intArrayOf(
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            if (!EGL14.eglChooseConfig(display, configAttribs, 0, configs, 0, 1, numConfigs, 0) ||
                numConfigs[0] <= 0 ||
                configs[0] == null
            ) {
                return "Unknown"
            }

            val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            context = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            if (context == null || context == EGL14.EGL_NO_CONTEXT) return "Unknown"

            val surfAttribs = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
            surface = EGL14.eglCreatePbufferSurface(display, configs[0], surfAttribs, 0)
            if (surface == null || surface == EGL14.EGL_NO_SURFACE) return "Unknown"

            if (!EGL14.eglMakeCurrent(display, surface, surface, context)) return "Unknown"
            GLES20.glGetString(GLES20.GL_RENDERER)?.trim()?.takeIf { it.isNotEmpty() } ?: "Unknown"
        } catch (_: Throwable) {
            "Unknown"
        } finally {
            if (display != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(
                    display,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT
                )
                if (surface != EGL14.EGL_NO_SURFACE) {
                    EGL14.eglDestroySurface(display, surface)
                }
                if (context != EGL14.EGL_NO_CONTEXT) {
                    EGL14.eglDestroyContext(display, context)
                }
                EGL14.eglTerminate(display)
            }
        }
    }
}
