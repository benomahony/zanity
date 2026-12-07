import unittest


class LinkCountAfter(unittest.TestCase):
    def test_new_sample_starts_without_links(self):
        links = {}
        self.assertEqual(len(links), 0)
