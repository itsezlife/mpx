package dev.mpx.segmentation

import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusCodes
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState
import org.junit.Assert.assertEquals
import org.junit.Test

class ModelAnswerTest {
    @Test
    fun `Play services that are not there leave nothing to wait for`() {
        val table = mapOf(
            ConnectionResult.SUCCESS to null,
            ConnectionResult.SERVICE_UPDATING to ModelAnswer.PREPARING,
            ConnectionResult.SERVICE_MISSING to ModelAnswer.UNAVAILABLE,
            ConnectionResult.SERVICE_DISABLED to ModelAnswer.UNAVAILABLE,
            ConnectionResult.SERVICE_INVALID to ModelAnswer.UNAVAILABLE,
            ConnectionResult.SERVICE_VERSION_UPDATE_REQUIRED to ModelAnswer.UNAVAILABLE,
        )
        table.forEach { (state, answer) -> assertEquals("$state", answer, ModelAnswer.ofPlayServices(state)) }
    }

    @Test
    fun `a request that can work later keeps preparing`() {
        val table = mapOf(
            CommonStatusCodes.NETWORK_ERROR to ModelAnswer.PREPARING,
            CommonStatusCodes.ERROR to ModelAnswer.PREPARING,
            ModuleInstallStatusCodes.INSUFFICIENT_STORAGE to ModelAnswer.PREPARING,
            CommonStatusCodes.API_NOT_CONNECTED to ModelAnswer.UNAVAILABLE,
            ModuleInstallStatusCodes.UNKNOWN_MODULE to ModelAnswer.UNAVAILABLE,
            ModuleInstallStatusCodes.NOT_ALLOWED_MODULE to ModelAnswer.UNAVAILABLE,
            ModuleInstallStatusCodes.MODULE_NOT_FOUND to ModelAnswer.UNAVAILABLE,
        )
        table.forEach { (code, answer) -> assertEquals("$code", answer, ModelAnswer.ofFailure(code)) }
    }

    @Test
    fun `an install answers when it ends`() {
        val table = mapOf(
            InstallState.STATE_PENDING to null,
            InstallState.STATE_DOWNLOADING to null,
            InstallState.STATE_DOWNLOAD_PAUSED to null,
            InstallState.STATE_INSTALLING to null,
            InstallState.STATE_COMPLETED to ModelAnswer.AVAILABLE,
            InstallState.STATE_CANCELED to ModelAnswer.PREPARING,
            InstallState.STATE_FAILED to ModelAnswer.PREPARING,
        )
        table.forEach { (state, answer) -> assertEquals("$state", answer, ModelAnswer.ofInstall(state)) }
    }
}
