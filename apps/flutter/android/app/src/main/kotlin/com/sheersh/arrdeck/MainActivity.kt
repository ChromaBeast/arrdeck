package com.sheersh.arrdeck

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pipChannel: MethodChannel? = null
    private var playbackOwner: Int? = null
    private var enterOnLeave = false
    private var stopped = false

    private val supportsPip: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "arrdeck/player_pip")
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(supportsPip)
                "setPlayback" -> {
                    val owner = call.argument<Int>("owner")
                    if (owner == null) {
                        result.error("missing_owner", "Playback owner is required.", null)
                    } else {
                        playbackOwner = owner
                        enterOnLeave = call.argument<Boolean>("playing") == true
                        updateAutoEntry()
                        result.success(null)
                    }
                }
                "release" -> {
                    if (playbackOwner == call.argument<Int>("owner")) {
                        playbackOwner = null
                        enterOnLeave = false
                        updateAutoEntry()
                    }
                    result.success(null)
                }
                "enter" -> result.success(
                    playbackOwner == call.argument<Int>("owner") && enterPip(),
                )
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pipChannel?.setMethodCallHandler(null)
        pipChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(enterOnLeave)
        }
        return builder.build()
    }

    private fun updateAutoEntry() {
        if (!supportsPip || Build.VERSION.SDK_INT < Build.VERSION_CODES.S || isFinishing) return
        try {
            setPictureInPictureParams(pipParams())
        } catch (_: IllegalStateException) {
            // The activity can be closing as playback changes state.
        } catch (_: SecurityException) {
            // Android can restrict PiP in the device settings.
        }
    }

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !supportsPip || !enterOnLeave || stopped || isFinishing || isInPictureInPictureMode
        ) return false
        return try {
            enterPictureInPictureMode(pipParams())
        } catch (_: IllegalStateException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onStart() {
        super.onStart()
        stopped = false
    }

    override fun onStop() {
        stopped = true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isInPictureInPictureMode) {
            pauseBackgroundPlayback()
        }
        super.onStop()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, configuration: Configuration) {
        super.onPictureInPictureModeChanged(inPip, configuration)
        pipChannel?.invokeMethod("modeChanged", inPip)
        if (!inPip && stopped) pauseBackgroundPlayback()
    }

    private fun pauseBackgroundPlayback() {
        playbackOwner?.let { pipChannel?.invokeMethod("backgrounded", it) }
    }
}
