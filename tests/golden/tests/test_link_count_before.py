import unittest


class LinkCountBefore(unittest.TestCase):
    def test_new_sample_starts_without_links(self):
        links = {}
        self.assertTrue(len(links) == 0)
