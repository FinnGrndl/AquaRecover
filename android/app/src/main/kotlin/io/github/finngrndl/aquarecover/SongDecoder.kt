package io.github.finngrndl.aquarecover

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.nio.ByteOrder

/**
 * Decodes a song to mono float samples for the Dart beat detector
 * (`SongSampleReader`), on the device only. Channels are averaged and the
 * rate is reduced by averaging the source samples that fall into each output
 * sample, which keeps cymbals from folding into the bass.
 */
object SongDecoder {
    fun decode(path: String, sampleRate: Int, maxSeconds: Double): FloatArray {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val trackIndex = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalStateException("The file has no sound.")
            extractor.selectTrack(trackIndex)
            val format = extractor.getTrackFormat(trackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            var sourceRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var floatPcm = false
            val decoder = MediaCodec.createDecoderByType(mime)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            val maxOut = (sampleRate * maxSeconds).toLong().coerceAtLeast(1)
            var out = FloatArray(sampleRate * 30)
            var outCount = 0
            var sourceIndex = 0L
            var bin = 0L
            var binSum = 0.0
            var binCount = 0
            fun push(value: Float) {
                val target = sourceIndex * sampleRate / sourceRate
                sourceIndex++
                if (target != bin) {
                    if (binCount > 0) {
                        if (outCount == out.size) out = out.copyOf(out.size * 2)
                        out[outCount++] = (binSum / binCount).toFloat()
                    }
                    bin = target
                    binSum = 0.0
                    binCount = 0
                }
                binSum += value
                binCount++
            }

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            while (!outputDone && outCount < maxOut) {
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(10_000)
                    if (inIndex >= 0) {
                        val buffer = decoder.getInputBuffer(inIndex)!!
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIndex, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIndex = decoder.dequeueOutputBuffer(info, 10_000)
                when {
                    outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val changed = decoder.outputFormat
                        sourceRate = changed.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = changed.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        floatPcm = changed.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                            changed.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    }
                    outIndex >= 0 -> {
                        val buffer = decoder.getOutputBuffer(outIndex)!!
                        buffer.position(info.offset)
                        buffer.limit(info.offset + info.size)
                        val ordered = buffer.order(ByteOrder.nativeOrder())
                        if (floatPcm) {
                            val floats = ordered.asFloatBuffer()
                            while (floats.remaining() >= channels) {
                                var sum = 0f
                                for (c in 0 until channels) sum += floats.get()
                                push(sum / channels)
                            }
                        } else {
                            val shorts = ordered.asShortBuffer()
                            while (shorts.remaining() >= channels) {
                                var sum = 0f
                                for (c in 0 until channels) sum += shorts.get() / 32768f
                                push(sum / channels)
                            }
                        }
                        decoder.releaseOutputBuffer(outIndex, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                    }
                }
            }
            if (binCount > 0 && outCount < maxOut) {
                if (outCount == out.size) out = out.copyOf(out.size + 1)
                out[outCount++] = (binSum / binCount).toFloat()
            }
            return out.copyOf(minOf(outCount.toLong(), maxOut).toInt())
        } finally {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            codec?.release()
            extractor.release()
        }
    }
}
