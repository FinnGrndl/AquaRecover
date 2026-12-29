package io.github.finngrndl.aquarecover

import android.graphics.Bitmap
import androidx.annotation.OptIn
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.ColorLut

/**
 * Colour tables along a clip, blended between their times, so a long video
 * follows the light. Media3's `SingleColorLut` holds one table for all frames.
 *
 * [tables] hold ARGB values in .cube order (red fastest), [timesSeconds] count
 * from the start of the exported range. Media3 calls the overrides on its GL
 * thread only.
 */
@OptIn(UnstableApi::class)
class TrackColorLut(
    private val size: Int,
    private val tables: List<IntArray>,
    timesSeconds: DoubleArray,
) : ColorLut {
    private val timesUs = LongArray(timesSeconds.size) { (timesSeconds[it] * 1_000_000).toLong() }
    private var bitmap: Bitmap? = null
    private var textureId = NOT_CREATED
    private var shownStep = -1

    override fun getLength(presentationTimeUs: Long): Int = size

    override fun getLutTextureId(presentationTimeUs: Long): Int {
        // Whole steps between two tables: finer ones would only cost uploads.
        val step = stepAt(presentationTimeUs)
        if (step != shownStep) {
            show(step)
            shownStep = step
        }
        return textureId
    }

    override fun release() {
        if (textureId != NOT_CREATED) GlUtil.deleteTexture(textureId)
        textureId = NOT_CREATED
        shownStep = -1
        bitmap?.recycle()
        bitmap = null
    }

    private fun stepAt(timeUs: Long): Int {
        if (timeUs <= timesUs.first()) return 0
        if (timeUs >= timesUs.last()) return (timesUs.size - 1) * STEPS
        var next = 1
        while (timesUs[next] <= timeUs) next++
        val from = timesUs[next - 1]
        return (next - 1) * STEPS + ((timeUs - from) * STEPS / (timesUs[next] - from)).toInt()
    }

    private fun show(step: Int) {
        val from = tables[step / STEPS]
        val weight = step % STEPS
        val to = if (weight == 0) from else tables[step / STEPS + 1]
        // Media3 reads the colour for (r, g, b) at x = b, y = r * size + g.
        val pixels = IntArray(size * size * size)
        var index = 0
        for (b in 0 until size) {
            for (g in 0 until size) {
                for (r in 0 until size) {
                    pixels[(r * size + g) * size + b] = blend(from[index], to[index], weight)
                    index++
                }
            }
        }
        val target = bitmap
            ?: Bitmap.createBitmap(size, size * size, Bitmap.Config.ARGB_8888).also { bitmap = it }
        target.setPixels(pixels, 0, size, 0, 0, size, size * size)
        if (textureId == NOT_CREATED) {
            textureId = GlUtil.createTexture(target)
        } else {
            GlUtil.setTexture(textureId, target)
        }
    }

    private fun blend(from: Int, to: Int, weight: Int): Int {
        if (from == to) return from
        fun channel(shift: Int): Int {
            val a = from shr shift and 0xFF
            val b = to shr shift and 0xFF
            return (a * (STEPS - weight) + b * weight + STEPS / 2) / STEPS shl shift
        }
        return (0xFF shl 24) or channel(16) or channel(8) or channel(0)
    }

    private companion object {
        const val NOT_CREATED = -1
        const val STEPS = 64
    }
}
