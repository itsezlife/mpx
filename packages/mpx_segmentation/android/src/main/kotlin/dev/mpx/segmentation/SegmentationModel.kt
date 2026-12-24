package dev.mpx.segmentation

import android.content.Context
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter

/**
 * The model Play services holds: whether it is there, and its download.
 * Main thread only.
 */
class SegmentationModel(
    private val context: Context,
    private val client: () -> SubjectSegmenter,
    private val onProgress: (Double) -> Unit,
) {
    private var look: Look? = null

    /**
     * Looks for the model and downloads it when it is missing; [answer] gets
     * the outcome. A look that is running takes [answer] too, so a second
     * download never starts beside the first.
     */
    fun prepare(answer: (ModelAnswer) -> Unit) {
        look?.let {
            it.waiting += answer
            return
        }
        val services = GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context)
        ModelAnswer.ofPlayServices(services)?.let { return answer(it) }
        look = Look().also {
            it.waiting += answer
            it.start()
        }
    }

    /** Ends a running look without an answer; the download is Play services' and goes on. */
    fun close() {
        look?.waiting?.clear()
        look?.end(ModelAnswer.PREPARING)
    }

    private inner class Look {
        val waiting = mutableListOf<(ModelAnswer) -> Unit>()
        private val installer = ModuleInstall.getClient(context)
        private val segmenter = client()
        private val listener = InstallStatusListener { update ->
            update.progressInfo?.let {
                if (it.totalBytesToDownload > 0) {
                    onProgress(it.bytesDownloaded.toDouble() / it.totalBytesToDownload)
                }
            }
            ModelAnswer.ofInstall(update.installState)?.let(::end)
        }

        fun start() {
            val request = ModuleInstallRequest.newBuilder()
                .addApi(segmenter)
                .setListener(listener)
                .build()
            installer.installModules(request)
                // The request was taken, no more: unless the model was
                // there already, the listener tells the rest.
                .addOnSuccessListener { if (it.areModulesAlreadyInstalled()) end(ModelAnswer.AVAILABLE) }
                .addOnFailureListener { error ->
                    val code = (error as? ApiException)?.statusCode ?: CommonStatusCodes.ERROR
                    end(ModelAnswer.ofFailure(code))
                }
        }

        // The listener and the request's own answer can both end it.
        fun end(answer: ModelAnswer) {
            if (look !== this) return
            look = null
            installer.unregisterListener(listener)
            segmenter.close()
            waiting.toList().forEach { it(answer) }
        }
    }
}
