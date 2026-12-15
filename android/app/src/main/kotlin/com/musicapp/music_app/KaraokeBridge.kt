package com.musicapp.music_app

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.AudioFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Karaoke: pasa audio comprimido (m4a/webm de las descargas) a WAV de 16 bits
 * para separar la voz, y guarda las pistas separadas en m4a (AAC) para que
 * ocupen poco. Canal "musicapp/karaoke" (ver lib/features/music/karaoke/).
 */
object KaraokeBridge {
    private const val CHANNEL = "musicapp/karaoke"
    private val executor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "karaoke").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            val input = call.argument<String>("input")
            val output = call.argument<String>("output")
            if (input == null || output == null) {
                result.error("args", "Faltan los archivos", null)
                return@setMethodCallHandler
            }
            val work: (() -> Unit)? = when (call.method) {
                "decode" -> { { decodeToWav(input, output) } }
                "encode" -> { { encodeWavToM4a(input, output) } }
                else -> null
            }
            if (work == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            executor.execute {
                try {
                    work()
                    main.post { result.success(null) }
                } catch (e: Throwable) {
                    File(output).delete()
                    val msg = "${e.javaClass.simpleName}: ${e.message}"
                    main.post { result.error("karaoke", msg, null) }
                }
            }
        }
    }

    /** Decodifica el primer audio de [input] a WAV PCM de 16 bits. */
    private fun decodeToWav(input: String, output: String) {
        val extractor = MediaExtractor()
        extractor.setDataSource(input)
        val track = (0 until extractor.trackCount).firstOrNull {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                ?.startsWith("audio/") == true
        } ?: throw IllegalStateException("El archivo no tiene audio")
        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        // Pedimos PCM de 16 bits (algunos decodificadores dan float si no).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            format.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
        }
        codec.configure(format, null, null, 0)
        codec.start()

        val out = RandomAccessFile(output, "rw")
        out.setLength(0)
        out.write(ByteArray(44)) // cabecera, se completa al final
        var dataBytes = 0L
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        try {
            while (!outputDone) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val buf = codec.getInputBuffer(i)!!
                        val size = extractor.readSampleData(buf, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10_000)
                when {
                    o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val f = codec.outputFormat
                        rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    o >= 0 -> {
                        if (info.size > 0) {
                            val buf = codec.getOutputBuffer(o)!!
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            val bytes = ByteArray(info.size)
                            buf.get(bytes)
                            out.write(bytes)
                            dataBytes += info.size
                        }
                        codec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                        }
                    }
                }
            }
            out.seek(0)
            out.write(wavHeader(rate, channels, dataBytes))
        } finally {
            out.close()
            codec.stop()
            codec.release()
            extractor.release()
        }
    }

    /** Comprime un WAV de 16 bits a m4a (AAC, 192 kbps). */
    private fun encodeWavToM4a(input: String, output: String) {
        val wav = RandomAccessFile(input, "r")
        val header = ByteArray(44)
        wav.readFully(header)
        val h = ByteBuffer.wrap(header).order(ByteOrder.LITTLE_ENDIAN)
        val channels = h.getShort(22).toInt()
        val rate = h.getInt(24)
        val total = wav.length() - 44

        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, channels)
        format.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        format.setInteger(MediaFormat.KEY_BIT_RATE, 192_000)
        format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
        File(output).delete()
        val muxer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var muxTrack = -1
        val info = MediaCodec.BufferInfo()
        var read = 0L
        var inputDone = false
        var outputDone = false
        val bytesPerFrame = 2L * channels
        try {
            while (!outputDone) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val buf = codec.getInputBuffer(i)!!
                        buf.clear()
                        val want = minOf(buf.capacity().toLong(), total - read)
                            .let { it - it % bytesPerFrame }.toInt()
                        val time = read / bytesPerFrame * 1_000_000L / rate
                        if (want <= 0) {
                            codec.queueInputBuffer(i, 0, 0, time, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            val bytes = ByteArray(want)
                            wav.readFully(bytes)
                            buf.put(bytes)
                            codec.queueInputBuffer(i, 0, want, time, 0)
                            read += want
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10_000)
                when {
                    o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        muxTrack = muxer.addTrack(codec.outputFormat)
                        muxer.start()
                    }
                    o >= 0 -> {
                        val buf = codec.getOutputBuffer(o)!!
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (info.size > 0 && !config && muxTrack >= 0) {
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            muxer.writeSampleData(muxTrack, buf, info)
                        }
                        codec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                        }
                    }
                }
            }
        } finally {
            wav.close()
            codec.stop()
            codec.release()
            if (muxTrack >= 0) muxer.stop()
            muxer.release()
        }
    }

    private fun wavHeader(rate: Int, channels: Int, dataBytes: Long): ByteArray {
        val b = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray())
        b.putInt((36 + dataBytes).toInt())
        b.put("WAVE".toByteArray())
        b.put("fmt ".toByteArray())
        b.putInt(16)
        b.putShort(1)
        b.putShort(channels.toShort())
        b.putInt(rate)
        b.putInt(rate * channels * 2)
        b.putShort((channels * 2).toShort())
        b.putShort(16)
        b.put("data".toByteArray())
        b.putInt(dataBytes.toInt())
        return b.array()
    }
}
