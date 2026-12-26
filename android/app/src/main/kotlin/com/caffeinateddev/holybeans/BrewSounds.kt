package com.caffeinateddev.holybeans

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool

/** Decode Alba's short cues ahead of time so a weight alert can play immediately. */
internal class BrewSounds(context: Context) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val pool = SoundPool.Builder()
        .setMaxStreams(1)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()

    // Keys match BrewSound.name on the device channel.
    private val samples = mapOf(
        "countdown" to R.raw.alba_countdown,
        "step" to R.raw.alba_step,
        "target" to R.raw.alba_target,
        "drawdown" to R.raw.alba_drawdown,
        "finish" to R.raw.alba_finish,
        "crust" to R.raw.alba_crust,
        "tasting" to R.raw.alba_tasting,
    ).mapValues { (_, resource) -> pool.load(context, resource, 1) }

    fun play(cue: String?) {
        val sample = samples[cue] ?: return
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
        // A scheduled step must not cut off a simultaneous weight alert.
        val priority = when (cue) {
            "finish" -> 3
            "target" -> 2
            else -> 1
        }
        pool.play(sample, 1f, 1f, priority, 0, 1f)
    }

    fun release() = pool.release()
}
