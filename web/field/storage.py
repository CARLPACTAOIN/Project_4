"""Photo storage in a private Vercel Blob store, used when BLOB_READ_WRITE_TOKEN is set.

Vercel Functions cannot keep files on disk, so observation photos go to Blob.
The store is private: photos are only reachable through the app's own
permission-checked views (review.photo and api.ObservationPhoto).
"""

from django.core.files.base import ContentFile
from django.core.files.storage import Storage
from django.utils.deconstruct import deconstructible
from vercel.blob import BlobError, BlobNotFoundError
from vercel.blob import sync as blob


@deconstructible
class VercelBlobStorage(Storage):
    """Blob errors surface as OSError, which the upload view already answers with a retryable 503."""

    access = "private"

    def _save(self, name, content):
        content.seek(0)
        try:
            result = blob.put_blob(name, content.read(), access=self.access, add_random_suffix=True,
                                   content_type=getattr(content, "content_type", None))
        except BlobError as exc:
            raise OSError(f"Photo upload failed: {exc}") from exc
        return result.pathname

    def _open(self, name, mode="rb"):
        try:
            result = blob.get_blob(name, access=self.access)
        except BlobNotFoundError as exc:
            raise FileNotFoundError(name) from exc
        except BlobError as exc:
            raise OSError(f"Photo download failed: {exc}") from exc
        return ContentFile(result.body, name=name)

    def delete(self, name):
        if not name:
            return
        try:
            blob.delete_blob(name)
        except BlobNotFoundError:
            pass
        except BlobError as exc:
            raise OSError(f"Photo delete failed: {exc}") from exc

    def exists(self, name):
        try:
            blob.head_blob(name)
        except BlobNotFoundError:
            return False
        except BlobError as exc:
            raise OSError(f"Photo lookup failed: {exc}") from exc
        return True

    def size(self, name):
        try:
            return blob.head_blob(name).size
        except BlobError as exc:
            raise OSError(f"Photo lookup failed: {exc}") from exc

    def get_available_name(self, name, max_length=None):
        # Blob appends a random suffix on upload, so skip Django's exists() round trips.
        return name

    def url(self, name):
        # Private store: there is no public URL. Photos are served by the app's views.
        raise NotImplementedError("Private photos are served through the app's photo views.")
