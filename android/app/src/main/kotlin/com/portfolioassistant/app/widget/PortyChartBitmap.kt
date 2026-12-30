package com.portfolioassistant.app.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader

/**
 * Dibuja el gráfico del día (`v2.chart`, ya normalizado a 0..1) en un Bitmap
 * chico para `setImageViewBitmap` (RemoteViews no admite vistas custom): la
 * línea y un relleno que se apaga hacia abajo, de borde a borde.
 * Tamaños acotados (<= 600x160 px) por el límite de memoria de RemoteViews.
 * Es una forma, no un valor: no hay ejes ni números.
 */
object PortyChartBitmap {
    private fun dims(size: WidgetSize): Pair<Int, Int> = when (size) {
        WidgetSize.SMALL -> 280 to 84
        WidgetSize.MEDIUM -> 480 to 120
        WidgetSize.LARGE -> 600 to 160
    }

    fun render(chart: PortyFeedPicker.Chart, size: WidgetSize, lineColor: Int): Bitmap {
        val (w, h) = dims(size)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val stroke = h / 32f + 2f
        fun x(i: Int) = w.toFloat() * i / (chart.points.size - 1).coerceAtLeast(1)
        // 1.0 arriba: el eje Y de Canvas crece hacia abajo.
        fun y(v: Double) = stroke + (h - 2 * stroke) * (1f - v.coerceIn(0.0, 1.0).toFloat())

        val line = Path()
        chart.points.forEachIndexed { i, v ->
            if (i == 0) line.moveTo(x(i), y(v)) else line.lineTo(x(i), y(v))
        }
        val area = Path(line).apply {
            lineTo(w.toFloat(), h.toFloat())
            lineTo(0f, h.toFloat())
            close()
        }
        val clear = lineColor and 0x00FFFFFF
        // El relleno acompaña la opacidad de la línea (datos viejos = a la mitad).
        val fillAlpha = (lineColor ushr 24) * 22 / 100
        canvas.drawPath(
            area,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, 0f, h.toFloat(), clear or (fillAlpha shl 24), clear, Shader.TileMode.CLAMP,
                )
            },
        )
        canvas.drawPath(
            line,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = lineColor
                style = Paint.Style.STROKE
                strokeWidth = stroke
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            },
        )
        return bmp
    }
}
