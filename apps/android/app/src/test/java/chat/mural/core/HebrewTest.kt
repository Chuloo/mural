package chat.mural.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HebrewTest {
    @Test fun presentationFormsShareVocabularyKeys() {
        for ((form, plain) in listOf("\uFB20יר" to "עיר", "\uFB21ור" to "אור", "\uFB4F" to "אל")) {
            val word = WordProposal(form, "test", form, EvidenceKind.independent, 1.0, emptyList(), form, "he")
            assertEquals("he|$plain|test", word.key)
            assertEquals(form, word.quote)
        }
    }

    @Test fun pointingDoesNotSplitVocabularyOrChangeTheSourceText() {
        val pointed = WordProposal("שָׁלוֹם", "hello", "שָׁלוֹם", EvidenceKind.independent,
            0.95, listOf("fragment"), "שָׁלוֹם!", "he")
        assertEquals("he|שלום|hello", pointed.key)
        assertEquals(pointed.copy(lemma = "שלום").key, pointed.key)
        assertEquals(pointed.copy(lemma = "\uFB2Aלום").key, pointed.key)
        assertEquals("שָׁלוֹם!", pointed.quote)
        val hebrew = requireNotNull(LanguageRegistry.get("he"))
        assertTrue(TeachingPolicy.detectedLanguageMatches(hebrew, "iw-IL"))
        val caption = "קפה ב־20 ש״ח?"
        val segments = CaptionWords.segments(caption, "he")
        assertEquals(caption, segments.joinToString("") { it.text })
        assertEquals(listOf("קפה", "ב־20", "ש״ח"), segments.mapNotNull { it.lookup })
    }
}
