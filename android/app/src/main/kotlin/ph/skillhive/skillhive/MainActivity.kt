package ph.skillhive.skillhive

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

/**
 * SkillHive on a phone, and the one thing it needs Android itself for: installing its own update.
 *
 * On Windows the app starts the installer and closes so it can be replaced. A phone can't work
 * that way: only Android installs an APK, it asks the person to confirm, and it won't do it at all
 * until they have allowed this app to ask. So the app downloads and checks the file
 * (lib/app/updates.dart) and then hands it over here.
 */
class MainActivity : FlutterActivity() {
    private companion object {
        /** Named the same in lib/app/update_host.dart, which is what calls it. */
        const val CHANNEL = "ph.skillhive/updates"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                // The folder the provider in AndroidManifest.xml shares (res/xml/update_paths.xml).
                "downloadDirectory" -> result.success(cacheDir.absolutePath)
                "installApk" -> installApk(call, result)
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Hands the downloaded APK to Android's package installer. Every refusal is a sentence, because
     * the app shows it to whoever pressed Install now and they are the one who must act on it.
     */
    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val apk = if (path.isNullOrBlank()) null else File(path)
        if (apk == null || !apk.exists()) {
            result.error("no-file", "The downloaded update is no longer on this phone. Press Install now again.", null)
            return
        }

        // Android 8 and later install nothing from an app until the person has allowed that app to
        // ask. Opening the screen for them beats naming a setting they would have to find.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            runCatching {
                startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
            result.error(
                "not-allowed",
                "Android needs your permission to install SkillHive updates. Allow it on the screen that " +
                    "just opened, then press Install now again.",
                null,
            )
            return
        }

        // The provider shares the cache folder and nothing else, so a file saved anywhere else is
        // copied in before it is offered.
        val shared = if (apk.canonicalPath.startsWith(cacheDir.canonicalPath)) {
            apk
        } else {
            val copy = File(cacheDir, apk.name)
            runCatching { apk.copyTo(copy, overwrite = true) }.getOrElse {
                result.error("no-share", "This phone wouldn't keep the update where its installer can read it.", null)
                return
            }
            copy
        }

        // The installer is another app, so it gets a content:// URI (with read permission) rather
        // than a path into this app's storage.
        val uri = runCatching { FileProvider.getUriForFile(this, "$packageName.updates", shared) }.getOrElse {
            result.error("no-share", "This phone wouldn't hand the update to its installer.", null)
            return
        }
        val install = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        runCatching { startActivity(install) }
            .onSuccess { result.success(null) }
            .onFailure { result.error("no-installer", "This phone has no installer to open the update with.", null) }
    }
}
