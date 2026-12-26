package com.jiumi.inventory

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UPDATE_CHANNEL,
        ).setMethodCallHandler(::handleUpdateMethodCall)
    }

    private fun handleUpdateMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getSupportedAbis" -> {
                result.success(Build.SUPPORTED_ABIS.toList())
            }
            "canRequestPackageInstalls" -> {
                result.success(canInstallFromUnknownSources())
            }
            "openUnknownSourcesSettings" -> {
                result.success(openUnknownSourcesSettingsScreen())
            }
            "installApk" -> {
                val apkPath = call.argument<String>("apkPath")?.trim()
                if (apkPath.isNullOrEmpty()) {
                    result.error("INVALID_APK_PATH", "APK path is empty.", null)
                    return
                }
                installVerifiedApk(apkPath, result)
            }
            "openExternalUrl" -> {
                val url = call.argument<String>("url")?.trim()
                if (url.isNullOrEmpty()) {
                    result.success(false)
                    return
                }
                result.success(openExternalBrowserUrl(url))
            }
            else -> result.notImplemented()
        }
    }

    private fun canInstallFromUnknownSources(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openUnknownSourcesSettingsScreen(): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            )
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS)
        }.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    private fun installVerifiedApk(apkPath: String, result: MethodChannel.Result) {
        val apkFile = File(apkPath)
        if (!apkFile.exists() || !apkFile.isFile) {
            result.error("APK_NOT_FOUND", "APK file not found at $apkPath", null)
            return
        }

        if (!canInstallFromUnknownSources()) {
            result.success("permissionRequired")
            return
        }

        try {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.update_file_provider",
                apkFile,
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, APK_MIME_TYPE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            result.success("launched")
        } catch (error: IllegalArgumentException) {
            result.error("INVALID_APK_URI", error.message, null)
        } catch (error: ActivityNotFoundException) {
            result.error("INSTALLER_UNAVAILABLE", error.message, null)
        } catch (error: SecurityException) {
            result.error("INSTALL_SECURITY_ERROR", error.message, null)
        }
    }

    private fun openExternalBrowserUrl(url: String): Boolean {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    companion object {
        private const val UPDATE_CHANNEL = "com.jiumi.inventory/update_installer"
        private const val APK_MIME_TYPE = "application/vnd.android.package-archive"
    }
}
