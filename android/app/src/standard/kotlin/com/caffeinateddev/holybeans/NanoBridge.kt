package com.caffeinateddev.holybeans

import io.flutter.plugin.common.BinaryMessenger

// The ML Kit dependency is present only in the opt-in Android prototype.
internal class NanoBridge {
    fun install(messenger: BinaryMessenger) {}
    fun close() {}
}
