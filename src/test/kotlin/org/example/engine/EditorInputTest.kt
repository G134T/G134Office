package org.example.engine

import javafx.application.Platform
import javafx.scene.Scene
import javafx.scene.canvas.Canvas
import javafx.scene.input.KeyCode
import javafx.scene.input.KeyEvent
import javafx.scene.input.MouseButton
import javafx.scene.input.MouseEvent
import javafx.scene.layout.Pane
import javafx.scene.layout.StackPane
import org.junit.jupiter.api.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Drive the real JavaFX editor event handlers, not a second implementation of the editor. */
class EditorInputTest {
    @Test
    fun `typing Latin Cyrillic and spaces one character at a time`() = onFx { editor, _ ->
        val text = "Hello, Привет мир! 123"
        for (char in text) {
            if (char == ' ') editor.key(KeyCode.SPACE)
            editor.type(char.toString())
        }
        editor.expect(text, text.length)
    }

    @Test
    fun `ordinary Backspace Delete and insertion in the middle`() = onFx { editor, _ ->
        editor.type("Привет!")
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("Привет", 6)
        editor.key(KeyCode.HOME)
        editor.key(KeyCode.RIGHT)
        editor.key(KeyCode.DELETE)
        editor.expect("Пивет", 1)
        editor.type("р")
        editor.expect("Привет", 2)
    }

    @Test
    fun `Enter and deletion join paragraphs in either direction`() = onFx { editor, _ ->
        editor.type("Первая")
        editor.key(KeyCode.ENTER)
        editor.type("Вторая")
        editor.expect("Первая\nВторая", 13)
        editor.key(KeyCode.HOME)
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("ПерваяВторая", 6)
        editor.key(KeyCode.ENTER)
        editor.key(KeyCode.LEFT)
        editor.key(KeyCode.DELETE)
        editor.expect("ПерваяВторая", 6)
    }

    @Test
    fun `Shift selection replacement and Ctrl A deletion`() = onFx { editor, _ ->
        editor.type("alpha beta")
        repeat(4) { editor.key(KeyCode.LEFT, shift = true) }
        editor.type("мир")
        editor.expect("alpha мир", 9)
        editor.key(KeyCode.A, ctrl = true)
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("", 0)
    }

    @Test
    fun `selection across paragraphs deletes and can be undone`() = onFx { editor, _ ->
        editor.loadPlain("abc\ndef\nghi")
        editor.selectRange(2, 9)
        editor.key(KeyCode.DELETE)
        editor.expect("abhi", 2)
        editor.key(KeyCode.Z, ctrl = true)
        editor.expect("abc\ndef\nghi", 9)
        assertEquals(2 until 9, editor.selectedRange())
    }

    @Test
    fun `Undo Redo restore text caret and selection direction`() = onFx { editor, _ ->
        editor.type("abcdef")
        editor.key(KeyCode.BACK_SPACE)
        editor.key(KeyCode.Z, ctrl = true)
        editor.expect("abcdef", 6)
        editor.key(KeyCode.Z, ctrl = true, shift = true)
        editor.expect("abcde", 5)
        editor.key(KeyCode.Z, ctrl = true)
        editor.type("!")
        editor.expect("abcdef!", 7)
        editor.selectRange(5, 2)
        editor.type("Ж")
        editor.expect("abЖf!", 3)
        editor.key(KeyCode.Z, ctrl = true)
        editor.expect("abcdef!", 2)
        assertEquals(2 until 5, editor.selectedRange())
        editor.key(KeyCode.Y, ctrl = true)
        editor.expect("abЖf!", 3)
        assertNull(editor.selectedRange())
    }

    @Test
    fun `no-op deletion does not consume undo or invalidate redo`() = onFx { editor, _ ->
        editor.type("X")
        editor.key(KeyCode.END, ctrl = true)
        editor.key(KeyCode.DELETE)
        editor.key(KeyCode.Z, ctrl = true)
        editor.expect("", 0)
        editor.key(KeyCode.BACK_SPACE)
        editor.key(KeyCode.DELETE)
        editor.key(KeyCode.Y, ctrl = true)
        editor.expect("X", 1)
    }

    @Test
    fun `grapheme navigation and deletion handle emoji flags ZWJ and accents`() = onFx { editor, _ ->
        for (cluster in listOf("😀", "е\u0301", "👩‍💻", "🇳🇱", "👍🏽", "1️⃣")) {
            editor.loadPlain("А${cluster}Б")
            editor.key(KeyCode.HOME, ctrl = true)
            editor.key(KeyCode.RIGHT)
            editor.expect("А${cluster}Б", 1)
            editor.key(KeyCode.RIGHT)
            editor.expect("А${cluster}Б", 1 + cluster.length)
            editor.key(KeyCode.LEFT)
            editor.expect("А${cluster}Б", 1)
            editor.key(KeyCode.DELETE)
            editor.expect("АБ", 1)
            editor.key(KeyCode.Z, ctrl = true)
            editor.key(KeyCode.RIGHT)
            editor.key(KeyCode.BACK_SPACE)
            editor.expect("АБ", 1)
        }
    }

    @Test
    fun `partial external selection expands to full grapheme in either direction`() = onFx { editor, _ ->
        editor.loadPlain("A👩‍💻B")
        editor.selectRange(2, 3)
        assertEquals(1 until 6, editor.selectedRange())
        editor.selectRange(3, 2)
        assertEquals(1 until 6, editor.selectedRange())
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("AB", 1)
        editor.selectRange(99, 99)
        editor.expect("AB", 2)
    }

    @Test
    fun `inserting a combining or joiner character keeps the caret at a legal boundary`() = onFx { editor, _ ->
        editor.loadPlain("👩💻")
        editor.key(KeyCode.HOME, ctrl = true)
        editor.key(KeyCode.RIGHT)
        editor.type("\u200D")
        editor.expect("👩‍💻", 5)
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("", 0)
    }

    @Test
    fun `Ctrl Backspace and Ctrl Delete delete words and skip whole clusters`() = onFx { editor, _ ->
        editor.type("one two")
        editor.key(KeyCode.BACK_SPACE, ctrl = true)
        editor.expect("one ", 4)
        editor.key(KeyCode.Z, ctrl = true)
        editor.key(KeyCode.HOME, ctrl = true)
        editor.key(KeyCode.DELETE, ctrl = true)
        editor.expect("two", 0)
        editor.loadPlain("е\u0301ж мир")
        editor.key(KeyCode.HOME, ctrl = true)
        editor.key(KeyCode.DELETE, ctrl = true)
        editor.expect("мир", 0)
    }

    @Test
    fun `Ctrl Home and End move even when there is an active selection`() = onFx { editor, _ ->
        editor.loadPlain("Привет мир\nВторая")
        editor.selectRange(0, 6)
        editor.key(KeyCode.END, ctrl = true)
        editor.expect("Привет мир\nВторая", 17)
        assertNull(editor.selectedRange())
        editor.selectRange(2, 6)
        editor.key(KeyCode.HOME, ctrl = true)
        assertEquals(0, editor.caretOffset())
        assertNull(editor.selectedRange())
    }

    @Test
    fun `copy cut and paste retain selected Russian text`() = onFx { editor, _ ->
        editor.type("Привет мир")
        editor.selectRange(0, 6)
        editor.key(KeyCode.C, ctrl = true)
        editor.key(KeyCode.END, ctrl = true)
        editor.key(KeyCode.V, ctrl = true)
        editor.expect("Привет мирПривет", 16)
        editor.selectRange(10, 16)
        editor.key(KeyCode.X, ctrl = true)
        editor.expect("Привет мир", 10)
        editor.key(KeyCode.V, ctrl = true)
        editor.expect("Привет мирПривет", 16)
    }

    @Test
    fun `formatting survives typing deletion and undo`() = onFx { editor, _ ->
        editor.type("abc")
        editor.key(KeyCode.B, ctrl = true)
        editor.type("Ж")
        assertTrue(editor.document.paragraphs[0].runs.last().bold)
        editor.key(KeyCode.BACK_SPACE)
        editor.expect("abc", 3)
        assertFalse(editor.document.paragraphs[0].runs.last().bold)
        editor.key(KeyCode.Z, ctrl = true)
        editor.expect("abcЖ", 4)
        assertTrue(editor.document.paragraphs[0].runs.last().bold)
    }

    @Test
    fun `End stays on current soft wrapped row and Home returns to its start`() = onFx { editor, _ ->
        val doc = Document.fromText(List(30) { "слово" }.joinToString(" ")).apply {
            pageWidthPt = 280.0
            marginLeftPt = 36.0
            marginRightPt = 36.0
        }
        editor.loadDocument(doc)
        editor.key(KeyCode.END)
        val end = editor.caretOffset()
        assertTrue(end > 0 && end < editor.plainText().length)
        assertEquals(1, editor.caretPlace().line)
        editor.key(KeyCode.HOME)
        editor.expect(editor.plainText(), 0)
        editor.key(KeyCode.END)
        editor.key(KeyCode.DOWN)
        assertEquals(2, editor.caretPlace().line)
        editor.key(KeyCode.ENTER)
        editor.key(KeyCode.Z, ctrl = true)
        assertEquals(2, editor.caretPlace().line)
    }

    @Test
    fun `clicking whitespace to the right of a line keeps caret on that row`() = onFx { editor, root ->
        editor.loadPlain("Коротко\nДругая строка\nПоследняя")
        root.layout()
        val canvas = (editor.content as Pane).children.filterIsInstance<Canvas>().single()
        val laid = Layout.build(editor.document)
        val first = laid.pages.first().lines.first()
        val ox = ((editor.content.layoutBounds.width - laid.pageWidth) / 2.0).coerceAtLeast(12.0)
        val x = ox + laid.pageWidth - 10.0 - canvas.layoutX
        val y = 12.0 + first.y + first.height / 2.0 - canvas.layoutY
        canvas.fireEvent(MouseEvent(MouseEvent.MOUSE_PRESSED, x, y, x, y, MouseButton.PRIMARY, 1,
            false, false, false, false, true, false, false, false, false, true, null))
        assertEquals("Коротко".length, editor.caretOffset())
        assertEquals(1, editor.caretPlace().line)
    }

    @Test
    fun `large document remains editable with viewport sized drawing surface`() = onFx { editor, root ->
        val text = (1..800).joinToString("\n") { "Строка $it содержит русский и English текст." }
        editor.loadPlain(text)
        editor.key(KeyCode.END, ctrl = true)
        editor.type("!")
        editor.expect("$text!", text.length + 1)
        editor.key(KeyCode.BACK_SPACE)
        editor.expect(text, text.length)
        root.layout()
        val canvas = (editor.content as Pane).children.filterIsInstance<Canvas>().single()
        assertTrue(canvas.height <= editor.viewportBounds.height + 1)
    }

    @Test
    fun `500 random editing operations match independent text and caret model`() = onFx { editor, _ ->
        val rng = Random(134)
        val expected = StringBuilder()
        var cursor = 0
        repeat(500) { step ->
            when (rng.nextInt(7)) {
                0, 1 -> {
                    val char = "abвг 123"[rng.nextInt(8)].toString()
                    editor.type(char)
                    expected.insert(cursor++, char)
                }
                2 -> {
                    editor.key(KeyCode.BACK_SPACE)
                    if (cursor > 0) expected.deleteCharAt(--cursor)
                }
                3 -> {
                    editor.key(KeyCode.DELETE)
                    if (cursor < expected.length) expected.deleteCharAt(cursor)
                }
                4 -> {
                    editor.key(KeyCode.LEFT)
                    cursor = (cursor - 1).coerceAtLeast(0)
                }
                5 -> {
                    editor.key(KeyCode.RIGHT)
                    cursor = (cursor + 1).coerceAtMost(expected.length)
                }
                6 -> {
                    editor.key(KeyCode.ENTER)
                    expected.insert(cursor++, '\n')
                }
            }
            assertEquals(expected.toString(), editor.plainText(), "text after step $step")
            assertEquals(cursor, editor.caretOffset(), "caret after step $step")
        }
    }

    private fun EditorCanvas.type(text: String) = fireEvent(
        KeyEvent(KeyEvent.KEY_TYPED, text, "", KeyCode.UNDEFINED, false, false, false, false)
    )

    private fun EditorCanvas.key(code: KeyCode, ctrl: Boolean = false, shift: Boolean = false) = fireEvent(
        KeyEvent(KeyEvent.KEY_PRESSED, "", "", code, shift, ctrl, false, false)
    )

    private fun EditorCanvas.expect(text: String, caret: Int) {
        assertEquals(text, plainText())
        assertEquals(caret, caretOffset())
        for (paragraph in document.paragraphs) assertEquals(paragraph.text, paragraph.runs.joinToString("") { it.text })
    }

    private fun onFx(block: (EditorCanvas, StackPane) -> Unit) {
        val finished = CountDownLatch(1)
        var failure: Throwable? = null
        val action = Runnable {
            try {
                val editor = EditorCanvas()
                val root = StackPane(editor)
                Scene(root, 1000.0, 720.0)
                root.applyCss()
                root.layout()
                block(editor, root)
            } catch (error: Throwable) {
                failure = error
            } finally {
                finished.countDown()
            }
        }
        try { Platform.startup(action) } catch (_: IllegalStateException) { Platform.runLater(action) }
        assertTrue(finished.await(40, TimeUnit.SECONDS), "JavaFX test timed out")
        failure?.let { throw it }
    }
}
