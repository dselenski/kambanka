package io.github.dselenski.kambanka.ringer

/** Проверката от К1 и BR3.2: никоя карта не връща стари данни и не губи натискане. */
internal object WhatRingsMapGate : MapGate {
    override fun check(
        accepted: RingMap?,
        lastPressNumber: Int,
        next: RingMap,
    ): ApplyMapCode {
        // Номерата на две бази не се сравняват помежду си.
        if (accepted != null && accepted.dataSetId != next.dataSetId) {
            return if (next.replacesDataSetId == accepted.dataSetId) ApplyMapCode.ACCEPTED else ApplyMapCode.OTHER_DATA_SET
        }
        return when {
            accepted != null && next.mapVersion <= accepted.mapVersion -> ApplyMapCode.OLDER_VERSION
            next.lastPressNumber < lastPressNumber -> ApplyMapCode.MISSING_PRESSES
            else -> ApplyMapCode.ACCEPTED
        }
    }
}
