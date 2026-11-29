package dev.mpx.transfer

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Whether the envelope's notification can show, and the one prompt that
 * asks for it: the app's notification permission on Android 13 and later
 * (`POST_NOTIFICATIONS`), which the host declares and asks for when its
 * policy says. The package never asks by itself.
 *
 * The access names are the Dart side's `TransferNotificationAccess`
 * ([EnvelopeRules.notificationAccessOf]).
 */
class EnvelopeNotificationAccess(private val context: Context) {
    companion object {
        /** The request code of the permission prompt. */
        const val REQUEST_CODE = 0x6d70

        private const val PERMISSION = "android.permission.POST_NOTIFICATIONS"
        private const val PREFS = "dev.mpx.transfer.notifications"
        private const val PREF_ASKED = "asked"
    }

    // Answers waiting for the prompt that is up; one prompt serves them all.
    private val waiting = mutableListOf<(Map<String, Any?>) -> Unit>()

    /** The access now, as seen from [activity] (null: none attached). */
    fun accessOf(activity: Activity?): String = EnvelopeRules.notificationAccessOf(
        sdkInt = Build.VERSION.SDK_INT,
        enabled = context.getSystemService(NotificationManager::class.java)
            ?.areNotificationsEnabled() ?: false,
        granted = Build.VERSION.SDK_INT < EnvelopeRules.NOTIFICATION_PERMISSION_MIN_SDK ||
            context.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED,
        asked = prefs().getBoolean(PREF_ASKED, false),
        rationale = Build.VERSION.SDK_INT >= EnvelopeRules.NOTIFICATION_PERMISSION_MIN_SDK &&
            activity?.shouldShowRequestPermissionRationale(PERMISSION) == true,
    )

    /**
     * Prompts from [activity] when the access is `askable`, and answers
     * `{access, prompted}` once the user answered; answers at once
     * otherwise, and with no activity to prompt from.
     */
    fun request(activity: Activity?, answer: (Map<String, Any?>) -> Unit) {
        val access = accessOf(activity)
        if (access != "askable" || activity == null) {
            return answer(mapOf("access" to access, "prompted" to false))
        }
        waiting += answer
        if (waiting.size > 1) return
        prefs().edit().putBoolean(PREF_ASKED, true).apply()
        activity.requestPermissions(arrayOf(PERMISSION), REQUEST_CODE)
    }

    /** The prompt's result reached [activity]; true when it was ours. */
    fun onResult(activity: Activity?, requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        answerWaiting(activity)
        return true
    }

    /** The activity went away with the prompt up: answer what it left. */
    fun detached() = answerWaiting(null)

    /** Opens the system's settings of the app's notifications. */
    fun openSettings(activity: Activity?) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", context.packageName, null))
        }
        if (activity != null) {
            activity.startActivity(intent)
        } else {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    private fun answerWaiting(activity: Activity?) {
        val answer = mapOf("access" to accessOf(activity), "prompted" to true)
        val answers = waiting.toList()
        waiting.clear()
        answers.forEach { it(answer) }
    }

    private fun prefs() = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
