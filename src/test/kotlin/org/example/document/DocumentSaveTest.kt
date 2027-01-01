package org.example.document

import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.apache.poi.xwpf.usermodel.XWPFDocument
import java.io.IOException
import java.nio.file.Files
import java.nio.file.Path
import java.util.zip.ZipFile
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class DocumentSaveTest {
    @TempDir
    lateinit var directory: Path

    @Test
    fun `partial write failure preserves original and removes temporary file`() {
        val target = directory.resolve("original.docx").toFile()
        val original = byteArrayOf(0, 1, 2, 127, -1)
        target.writeBytes(original)

        assertFailsWith<IOException> {
            AtomicFileSave.write(target) { temporary ->
                temporary.writeText("partial content")
                throw IOException("Simulated disk write failure")
            }
        }

        assertContentEquals(original, target.readBytes())
        assertEquals(listOf("original.docx"), directory.toFile().list()!!.toList())
    }

    @Test
    fun `failed new save leaves no document`() {
        assertFailsWith<IOException> {
            AtomicFileSave.write(directory.resolve("new.txt").toFile()) {
                it.writeText("partial")
                throw IOException("Simulated failure")
            }
        }
        assertEquals(0, directory.toFile().list()!!.size)
    }

    @Test
    fun `failed replacement preserves destination and cleans temporary file`() {
        val target = Files.createDirectory(directory.resolve("occupied.txt"))
        Files.writeString(target.resolve("keep.txt"), "original")
        assertFailsWith<IOException> {
            AtomicFileSave.write(target.toFile()) { it.writeText("replacement") }
        }
        assertEquals("original", Files.readString(target.resolve("keep.txt")))
        assertEquals(listOf("occupied.txt"), directory.toFile().list()!!.toList())
    }

    @Test
    fun `docx saves empty text and preserves blank and trailing paragraphs`() {
        val target = directory.resolve("document.docx").toFile()
        for (text in listOf("", "Текст", "Первая\n\nПоследняя\n")) {
            DocumentFormats.write(target, text)
            assertEquals(text, DocumentFormats.read(target))
        }
        assertEquals(listOf("document.docx"), directory.toFile().list()!!.toList())
    }

    @Test
    fun `text save creates directories and replaces existing content`() {
        val target = directory.resolve("nested/document.txt").toFile()
        DocumentFormats.write(target, "old")
        DocumentFormats.write(target, "Новый текст\n")
        assertEquals("Новый текст\n", DocumentFormats.read(target))
    }

    @Test
    fun `odt html and fb2 save nonempty text and trailing empty paragraph`() {
        val text = "Текст\n"
        for (extension in listOf("odt", "html", "fb2")) {
            val target = directory.resolve("document.$extension").toFile()
            DocumentFormats.write(target, text)
            val content = if (extension == "odt") {
                ZipFile(target).use { zip ->
                    zip.getInputStream(zip.getEntry("content.xml")).bufferedReader().use { it.readText() }
                }
            } else target.readText()
            assertTrue(content.contains("Текст"))
            val emptyParagraph = if (extension == "odt") "<text:p text:style-name=\"Standard\"></text:p>" else "<p></p>"
            assertTrue(content.contains(emptyParagraph))
        }
    }

    @Test
    fun `unsupported format preserves existing file`() {
        val target = directory.resolve("original.doc").toFile()
        target.writeText("original")
        assertFailsWith<IllegalArgumentException> { DocumentFormats.write(target, "new") }
        assertEquals("original", target.readText())
        assertEquals(listOf("original.doc"), directory.toFile().list()!!.toList())
    }

    @Test
    fun `rtf html and pdf keep cyrillic and extra pages`() {
        val text = "Заголовок\nПривет, мир\n"
        val rtf = directory.resolve("note.rtf").toFile()
        DocumentFormats.write(rtf, text)
        assertTrue(DocumentFormats.read(rtf).contains("Привет"))

        val html = directory.resolve("note.html").toFile()
        DocumentFormats.write(html, "# Заголовок\nТекст")
        val htmlText = DocumentFormats.read(html)
        assertTrue(htmlText.contains("Заголовок"))
        assertTrue(htmlText.contains("Текст"))

        val pdf = directory.resolve("note.pdf").toFile()
        val many = (1..48).joinToString("\n") { "Строка $it кириллица" }
        DocumentFormats.write(pdf, many)
        val pdfText = DocumentFormats.read(pdf)
        assertTrue(pdfText.contains("Строка 1"))
        assertTrue(pdfText.contains("Строка 48"))
    }

    @Test
    fun `docx headings round trip as markdown prefixes`() {
        val target = directory.resolve("head.docx").toFile()
        DocumentFormats.write(target, "# Заголовок\nОбычный")
        val read = DocumentFormats.read(target)
        assertTrue(read.contains("Заголовок"))
        assertTrue(read.contains("Обычный"))
    }

    @Test
    fun `docx import keeps text from multiple runs and table cells`() {
        val target = directory.resolve("complex.docx").toFile()
        XWPFDocument().use { doc ->
            val paragraph = doc.createParagraph()
            paragraph.createRun().setText("Первая ")
            paragraph.createRun().setText("часть")
            val table = doc.createTable(2, 2)
            table.getRow(0).getCell(0).text = "А1"
            table.getRow(0).getCell(1).text = "Б1"
            table.getRow(1).getCell(0).text = "А2"
            table.getRow(1).getCell(1).text = "Б2"
            target.outputStream().use { doc.write(it) }
        }
        val result = DocumentFormats.read(target)
        assertTrue(result.contains("Первая часть"))
        assertTrue(result.contains("А1\tБ1"))
        assertTrue(result.contains("А2\tБ2"))
    }

    @Test
    fun `windows-1251 text is detected without bom`() {
        val target = directory.resolve("cp1251.txt").toFile()
        val encoded = "Привет".toByteArray(java.nio.charset.Charset.forName("windows-1251"))
        target.writeBytes(encoded)
        assertEquals("Привет", DocumentFormats.read(target))
    }

    @Test
    fun `text opens and saves UTF16 with BOM and Windows line endings`() {
        val target = directory.resolve("unicode.txt").toFile()
        val bom = byteArrayOf(-1, -2)
        val charset = Charsets.UTF_16LE
        target.writeBytes(bom + "Привет\r\nМир\r\n".toByteArray(charset))
        val doc = DocumentFormats.readDocument(target)
        assertEquals("Привет\nМир\n", doc.toPlainText())
        doc.replaceRange(0, 6, "Текст")
        DocumentFormats.write(target, doc)
        assertContentEquals(bom + "Текст\r\nМир\r\n".toByteArray(charset), target.readBytes())
    }

    @Test
    fun `legacy text preserves encoding and rejects lossy edits`() {
        val target = directory.resolve("legacy.txt").toFile()
        val charset = java.nio.charset.Charset.forName("windows-1251")
        target.writeBytes("Привет\r\nМир".toByteArray(charset))
        DocumentFormats.write(target, "Новый\nМир")
        val expected = "Новый\r\nМир".toByteArray(charset)
        assertContentEquals(expected, target.readBytes())
        assertFailsWith<IllegalArgumentException> { DocumentFormats.write(target, "Привет 🌍") }
        assertContentEquals(expected, target.readBytes())
    }

    @Test
    fun `office binary formats are never treated as plain text`() {
        for (extension in listOf("xlsx", "xls", "ods", "pptx", "ppt", "odp")) {
            val file = directory.resolve("file.$extension").toFile()
            val original = byteArrayOf(1, 2, 0, -1)
            file.writeBytes(original)
            assertFailsWith<IllegalArgumentException> { DocumentFormats.readDocument(file) }
            assertFailsWith<IllegalArgumentException> { DocumentFormats.write(file, "new") }
            assertContentEquals(original, file.readBytes())
        }
        assertEquals("docx", DocumentFormats.suggestedWritableExtension(directory.resolve("legacy.doc").toFile()))
        assertEquals("odt", DocumentFormats.suggestedWritableExtension(directory.resolve("template.ott").toFile()))
    }

    @Test
    fun `editable document formats reopen after a text edit`() {
        for (extension in listOf("docx", "odt", "rtf", "html", "txt")) {
            val file = directory.resolve("edit.$extension").toFile()
            DocumentFormats.write(file, org.example.engine.Document.fromText("Привет, мир"))
            val document = DocumentFormats.readDocument(file)
            assertTrue(document.toPlainText().contains("Привет, мир"), extension)
            document.replaceRange(0, 6, "Здравствуй")
            DocumentFormats.write(file, document)
            assertTrue(DocumentFormats.readDocument(file).toPlainText().contains("Здравствуй, мир"), extension)
        }
    }

    @Test
    fun `legacy doc extension imports known alternative containers and preserves originals`() {
        for (extension in listOf("docx", "rtf", "html")) {
            val actual = directory.resolve("real.$extension").toFile()
            DocumentFormats.write(actual, org.example.engine.Document.fromText("Привет, мир"))
            val legacy = directory.resolve("legacy-$extension.doc").toFile()
            actual.copyTo(legacy)
            val original = legacy.readBytes()
            assertTrue(DocumentFormats.readDocument(legacy).toPlainText().contains("Привет, мир"), extension)
            assertTrue(DocumentFormats.requiresSaveAs(legacy))
            assertFailsWith<IllegalArgumentException> { DocumentFormats.write(legacy, "edited") }
            assertContentEquals(original, legacy.readBytes())
        }
    }

    @Test
    fun `UTF8 BOM survives editing and save`() {
        val target = directory.resolve("bom.txt").toFile()
        val bom = byteArrayOf(-17, -69, -65)
        target.writeBytes(bom + "Текст".toByteArray())
        assertEquals("Текст", DocumentFormats.read(target))
        DocumentFormats.write(target, "Новый текст")
        assertContentEquals(bom + "Новый текст".toByteArray(), target.readBytes())
    }

    @Test
    fun `pdf session rotates and keeps page after save`() {
        val source = directory.resolve("book.pdf").toFile()
        DocumentFormats.write(source, (1..5).joinToString("\n") { "Стр$it" })
        val session = PdfSession()
        session.open(source)
        assertEquals(true, session.pageCount >= 1)
        session.rotatePage(0, 90)
        session.insertBlank(1)
        val copy = directory.resolve("book-out.pdf").toFile()
        session.save(copy)
        assertTrue(copy.exists() && copy.length() > 0)
        assertTrue(session.pageCount >= 2)
        session.close()
    }
}
