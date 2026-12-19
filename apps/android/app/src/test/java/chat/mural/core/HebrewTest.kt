package chat.mural.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HebrewTest {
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
