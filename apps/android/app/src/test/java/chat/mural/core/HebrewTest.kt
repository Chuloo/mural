package chat.mural.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HebrewTest {
    @Test fun mixedScriptVocabularyStaysHiddenWithEitherAccentEncoding() {
        val text = "קפה café"
        val session = SessionRecord(languageID = "he")
        session.append(Fragment(id = "coffee", speaker = Speaker.user, text = text, startMS = 0, endMS = 1000))
        val passage = session.passages.single()
        val word = WordProposal(text, "coffee", text, EvidenceKind.independent, 0.95, listOf("coffee"), text, "he")
        session.assessments += Assessment(passage.id, passage.revisionKey, Outcome.success, 2,
            "Order a drink", "Names a drink", listOf(word))

        val sessions = listOf(session)
        val id = LearningEngine.project(sessions, "he").words.single().id
        for (hiddenId in listOf(id, "he|קפה café|coffee", "he|קפה cafe\u0301|coffee")) {
            assertTrue(LearningEngine.project(sessions, "he", hiddenWords = listOf(hiddenId)).words.isEmpty())
        }
    }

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
