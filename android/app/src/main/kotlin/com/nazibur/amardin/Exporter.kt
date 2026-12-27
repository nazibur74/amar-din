package com.nazibur.amardin

import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Turns tables into Excel, PDF or zipped CSV. Input: [{name, rows:[[text]]}] */
object Exporter {
    private class Table(val name: String, val rows: List<List<String>>)

    fun make(format: String, json: String): ByteArray {
        val list = JSONArray(json)
        val tables = (0 until list.length()).map { i ->
            val t: JSONObject = list.getJSONObject(i)
            val rows = t.getJSONArray("rows")
            Table(t.getString("name"), (0 until rows.length()).map { r ->
                val row = rows.getJSONArray(r)
                (0 until row.length()).map { row.getString(it) }
            })
        }
        return when (format) {
            "xlsx" -> excel(tables)
            "pdf" -> pdf(tables)
            else -> csv(tables)
        }
    }

    private fun zip(files: List<Pair<String, String>>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z ->
            for ((name, text) in files) {
                z.putNextEntry(ZipEntry(name))
                z.write(text.toByteArray(Charsets.UTF_8))
                z.closeEntry()
            }
        }
        return out.toByteArray()
    }

    private fun csv(tables: List<Table>) = zip(tables.map { t ->
        // The first character tells Excel that the file is UTF-8.
        "${t.name}.csv" to "\uFEFF" + t.rows.joinToString("\r\n") { row ->
            row.joinToString(",") { "\"" + it.replace("\"", "\"\"") + "\"" }
        }
    })

    private fun xml(s: String) = s
        .filter { it >= ' ' || it == '\n' || it == '\t' }
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    private fun cell(text: String): String {
        // Plain numbers stay numbers, so they can be added up in Excel.
        val number = Regex("-?(0|[1-9]\\d{0,14})(\\.\\d+)?").matches(text)
        return if (number) "<c><v>$text</v></c>"
        else "<c t=\"inlineStr\"><is><t xml:space=\"preserve\">${xml(text)}</t></is></c>"
    }

    private fun excel(tables: List<Table>): ByteArray {
        val head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
        val main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        val rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        val pack = "http://schemas.openxmlformats.org/package/2006"
        val type = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        val files = ArrayList<Pair<String, String>>()
        files.add("[Content_Types].xml" to "$head<Types xmlns=\"$pack/content-types\">" +
            "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
            "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
            "<Override PartName=\"/xl/workbook.xml\" ContentType=\"$type.sheet.main+xml\"/>" +
            tables.indices.joinToString("") {
                "<Override PartName=\"/xl/worksheets/sheet${it + 1}.xml\" ContentType=\"$type.worksheet+xml\"/>"
            } + "</Types>")
        files.add("_rels/.rels" to "$head<Relationships xmlns=\"$pack/relationships\">" +
            "<Relationship Id=\"rId1\" Type=\"$rel/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>")
        files.add("xl/workbook.xml" to "$head<workbook xmlns=\"$main\" xmlns:r=\"$rel\"><sheets>" +
            tables.withIndex().joinToString("") { (i, t) ->
                "<sheet name=\"${xml(t.name.take(31))}\" sheetId=\"${i + 1}\" r:id=\"rId${i + 1}\"/>"
            } + "</sheets></workbook>")
        files.add("xl/_rels/workbook.xml.rels" to "$head<Relationships xmlns=\"$pack/relationships\">" +
            tables.indices.joinToString("") {
                "<Relationship Id=\"rId${it + 1}\" Type=\"$rel/worksheet\" Target=\"worksheets/sheet${it + 1}.xml\"/>"
            } + "</Relationships>")
        tables.forEachIndexed { i, t ->
            files.add("xl/worksheets/sheet${i + 1}.xml" to "$head<worksheet xmlns=\"$main\"><sheetData>" +
                t.rows.joinToString("") { r -> "<row>" + r.joinToString("") { cell(it) } + "</row>" } +
                "</sheetData></worksheet>")
        }
        return zip(files)
    }

    private fun pdf(tables: List<Table>): ByteArray {
        val wide = 842
        val high = 595 // A4, sideways
        val margin = 36f
        val doc = PdfDocument()
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 9f }
        val bold = Paint(text).apply { typeface = Typeface.DEFAULT_BOLD }
        val title = Paint(bold).apply { textSize = 15f }
        var number = 0
        for (t in tables) {
            val columns = t.rows.maxOfOrNull { it.size } ?: continue
            val step = (wide - 2 * margin) / columns
            var line = 0
            do {
                number++
                val page = doc.startPage(PdfDocument.PageInfo.Builder(wide, high, number).create())
                page.canvas.drawText("Amar Din: ${t.name}", margin, margin + 8, title)
                var y = margin + 32
                fun draw(row: List<String>, paint: Paint) {
                    row.forEachIndexed { i, s ->
                        val fits = paint.breakText(s, true, step - 6, null)
                        val shown = if (fits < s.length) s.take(maxOf(0, fits - 1)) + "…" else s
                        page.canvas.drawText(shown, margin + i * step, y, paint)
                    }
                    y += 14
                }
                draw(t.rows.first(), bold)
                while (line + 1 < t.rows.size && y < high - margin - 14) {
                    draw(t.rows[line + 1], text)
                    line++
                }
                page.canvas.drawText("Page $number", margin, high - 18f, text)
                doc.finishPage(page)
            } while (line + 1 < t.rows.size)
        }
        val out = ByteArrayOutputStream()
        doc.writeTo(out)
        doc.close()
        return out.toByteArray()
    }
}
