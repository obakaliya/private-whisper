import unittest

from private_whisper.proofread import is_safe, words


class ProofreadTests(unittest.TestCase):
    def test_words_normalize_contractions(self):
        self.assertEqual(words("You're ready"), ["you're", "ready"])

    def test_accepts_same_word_family(self):
        self.assertTrue(is_safe("This is good", "This are good"))

    def test_rejects_rewording(self):
        self.assertFalse(is_safe("Please start", "Please begin"))


if __name__ == "__main__":
    unittest.main()
