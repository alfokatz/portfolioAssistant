package com.portfolioassistant.app.widget

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import android.util.Base64

/**
 * El logo de una empresa (PNG en base64 del snapshot) recortado en círculo, o
 * un círculo con su inicial. RemoteViews no recorta imágenes por su cuenta.
 */
object PortyLogoBitmap {
    private const val SIDE = 72

    /** `null` = sin logo o ilegible. */
    fun logo(base64: String?): Bitmap? {
        base64 ?: return null
        return try {
            val bytes = Base64.decode(base64, Base64.DEFAULT)
            val source = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
            val scale = SIDE.toFloat() / minOf(source.width, source.height)
            val fill = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            fill.setLocalMatrix(
                Matrix().apply {
                    setScale(scale, scale)
                    postTranslate((SIDE - source.width * scale) / 2f, (SIDE - source.height * scale) / 2f)
                },
            )
            circle(Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { shader = fill }).first
        } catch (e: Exception) {
            null
        }
    }

    fun initial(text: String, background: Int, foreground: Int): Bitmap {
        val (bitmap, canvas) = circle(Paint(Paint.ANTI_ALIAS_FLAG).apply { color = background })
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = foreground
            textSize = SIDE * 0.46f
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
        }
        val y = SIDE / 2f - (paint.ascent() + paint.descent()) / 2f
        canvas.drawText(text, SIDE / 2f, y, paint)
        return bitmap
    }

    private fun circle(paint: Paint): Pair<Bitmap, Canvas> {
        val bitmap = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawCircle(SIDE / 2f, SIDE / 2f, SIDE / 2f, paint)
        return bitmap to canvas
    }
}
