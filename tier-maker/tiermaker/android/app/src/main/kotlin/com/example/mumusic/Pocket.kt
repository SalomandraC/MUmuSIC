package com.example.mumusic

import android.content.Context
import androidx.annotation.Keep
import java.io.File

@Keep
object Pocket {
    init { System.loadLibrary("pocket") }
    private external fun generate(file: String, text: ByteArray): ByteArray

    @Synchronized
    fun title(context: Context, command: String): String {
        val model = File(context.noBackupFilesDir, "pocket-a281c127.gguf")
        if (model.length() != 191896672L) {
            val temp = File.createTempFile("pocket", ".part", context.noBackupFilesDir)
            try {
                context.assets.open("pocket/model.gguf").use { input ->
                    temp.outputStream().use { input.copyTo(it) }
                }
                check(temp.length() == 191896672L && temp.renameTo(model))
            } finally { temp.delete() }
        }
        return generate(model.path, command.toByteArray()).decodeToString()
    }
}
