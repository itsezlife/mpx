package dev.mpx.segmentation

import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusCodes
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState

/**
 * What a look for the model came to; [wire] is what Dart reads.
 *
 * [PREPARING] is a fetch that fell through for a reason that can pass (no
 * network, no room): the caller looks again. [UNAVAILABLE] is a device that
 * cannot have the model.
 */
enum class ModelAnswer(val wire: String) {
    AVAILABLE("available"),
    PREPARING("preparing"),
    UNAVAILABLE("unavailable");

    companion object {
        /** The answer Play services' own state already gives, or null to go on and ask for the model. */
        fun ofPlayServices(connectionResult: Int): ModelAnswer? = when (connectionResult) {
            ConnectionResult.SUCCESS -> null
            ConnectionResult.SERVICE_UPDATING -> PREPARING
            else -> UNAVAILABLE
        }

        /** The answer of a request for the model that failed with [statusCode]. */
        fun ofFailure(statusCode: Int): ModelAnswer = when (statusCode) {
            CommonStatusCodes.API_NOT_CONNECTED,
            ModuleInstallStatusCodes.UNKNOWN_MODULE,
            ModuleInstallStatusCodes.NOT_ALLOWED_MODULE,
            ModuleInstallStatusCodes.MODULE_NOT_FOUND -> UNAVAILABLE
            else -> PREPARING
        }

        /** The answer an install in [state] ends with, or null while it runs. */
        fun ofInstall(@InstallState state: Int): ModelAnswer? = when (state) {
            InstallState.STATE_COMPLETED -> AVAILABLE
            InstallState.STATE_CANCELED, InstallState.STATE_FAILED -> PREPARING
            else -> null
        }
    }
}
