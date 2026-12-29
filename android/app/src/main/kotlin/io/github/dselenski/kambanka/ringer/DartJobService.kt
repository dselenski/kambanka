package io.github.dselenski.kambanka.ringer

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context

/** Еднократна задача за Dart, когато без точен час услуга не може да има (BR4.12). */
class DartJobService : JobService() {
    override fun onStartJob(parameters: JobParameters): Boolean {
        RingerRuntime.get(this).dart.start { jobFinished(parameters, false) }
        return true
    }

    /** Причините са на диска и идват пак със следващото събуждане. */
    override fun onStopJob(parameters: JobParameters): Boolean = false

    internal companion object {
        private const val JOB_ID = 1

        fun schedule(context: Context) {
            val job = JobInfo.Builder(JOB_ID, ComponentName(context, DartJobService::class.java)).setExpedited(true).build()
            val result = context.getSystemService(JobScheduler::class.java).schedule(job)
            if (result != JobScheduler.RESULT_SUCCESS) SystemLog.add(LogCode.JOB_REFUSED)
        }
    }
}
