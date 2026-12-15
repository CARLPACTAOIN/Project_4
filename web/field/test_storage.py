from types import SimpleNamespace
from unittest import mock

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import SimpleTestCase
from vercel.blob import BlobNotFoundError, BlobUnknownError

from field.storage import VercelBlobStorage


@mock.patch("field.storage.blob")
class VercelBlobStorageTests(SimpleTestCase):
    def setUp(self):
        self.storage = VercelBlobStorage()

    def test_save_uploads_privately_and_keeps_the_suffixed_name(self, blob):
        blob.put_blob.return_value = SimpleNamespace(pathname="observations/2026/12/leaf-a1b2.jpg")
        upload = SimpleUploadedFile("leaf.jpg", b"jpeg-bytes", content_type="image/jpeg")

        name = self.storage.save("observations/2026/12/leaf.jpg", upload)

        self.assertEqual(name, "observations/2026/12/leaf-a1b2.jpg")
        blob.put_blob.assert_called_once_with("observations/2026/12/leaf.jpg", b"jpeg-bytes", access="private",
                                              add_random_suffix=True, content_type="image/jpeg")
        blob.head_blob.assert_not_called()

    def test_open_reads_the_private_blob(self, blob):
        blob.get_blob.return_value = SimpleNamespace(body=b"jpeg-bytes")

        with self.storage.open("observations/leaf.jpg") as stream:
            self.assertEqual(stream.read(), b"jpeg-bytes")
        blob.get_blob.assert_called_once_with("observations/leaf.jpg", access="private")

    def test_missing_blob_is_file_not_found(self, blob):
        blob.get_blob.side_effect = BlobNotFoundError()
        blob.head_blob.side_effect = BlobNotFoundError()

        with self.assertRaises(FileNotFoundError):
            self.storage.open("observations/gone.jpg")
        self.assertFalse(self.storage.exists("observations/gone.jpg"))
        self.storage.delete("observations/gone.jpg")

    def test_blob_failures_become_os_errors_for_the_retryable_upload_answer(self, blob):
        blob.put_blob.side_effect = BlobUnknownError()

        with self.assertRaises(OSError):
            self.storage.save("observations/leaf.jpg", SimpleUploadedFile("leaf.jpg", b"x"))
