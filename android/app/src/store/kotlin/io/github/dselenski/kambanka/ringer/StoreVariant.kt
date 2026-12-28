package io.github.dselenski.kambanka.ringer

import org.json.JSONObject

/** Изданието няма нищо в повече и не ползва подаденото. */
@Suppress("UNUSED_PARAMETER")
internal fun createVariant(
    open: Disk,
    guarded: () -> Disk?,
    time: PhoneTime,
): RingerVariant = StoreVariant

private object StoreVariant : RingerVariant {
    override fun onStep(
        path: RingPath,
        step: Int,
    ) = Unit

    override fun onTime(
        time: RingTime,
        ms: Long,
    ) = Unit

    override fun call(
        method: String,
        arguments: JSONObject,
    ): JSONObject? = null
}
