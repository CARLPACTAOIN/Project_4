import hashlib
import secrets
from datetime import timedelta

from django.contrib.auth import authenticate
from django.utils import timezone
from rest_framework.authentication import BaseAuthentication
from rest_framework.exceptions import AuthenticationFailed
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView, exception_handler

from .models import Session


def role(user):
    if user.is_superuser:
        return "Administrator"
    roles = list(user.groups.filter(name__in=["Field Enumerator", "Farm Operator"]).values_list("name", flat=True))
    return roles[0] if len(roles) == 1 else None


class Bearer(BaseAuthentication):
    def authenticate_header(self, request):
        return "Bearer"

    def authenticate(self, request):
        parts = request.headers.get("Authorization", "").split()
        if len(parts) != 2 or parts[0].lower() != "bearer":
            raise AuthenticationFailed("Sign in to continue.")
        digest = hashlib.sha256(parts[1].encode()).hexdigest()
        session = Session.objects.select_related("user").filter(pk=digest, expires_at__gt=timezone.now(), user__is_active=True).first()
        if not session:
            raise AuthenticationFailed("Sign in again to sync.")
        return session.user, session


def api_errors(exc, context):
    """Give errors raised by DRF the same code and message body as the views' own errors."""
    response = exception_handler(exc, context)
    if response is None:
        return None
    if response.status_code == 401:
        response.data = {"code": "session_invalid", "message": "Sign in again to sync."}
    else:
        detail = getattr(exc, "detail", None)
        code = {400: "validation_error", 403: "forbidden", 404: "record_not_found"}.get(
            response.status_code, getattr(detail, "code", "error"))
        response.data = {"code": code, "message": str(detail or "The request could not be completed.")}
    return response


class MobileView(APIView):
    authentication_classes = [Bearer]


class Login(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]

    def post(self, request):
        data = request.data if hasattr(request.data, "get") else {}
        username, password = data.get("username"), data.get("password")
        valid = isinstance(username, str) and isinstance(password, str)
        # PostgreSQL does not accept null characters in text.
        valid = valid and "\x00" not in username
        user = authenticate(username=username, password=password) if valid else None
        if not user or not role(user):
            return Response({"code": "session_invalid", "message": "Check your username and password."}, status=401)
        token = secrets.token_urlsafe(40)
        expires = timezone.now() + timedelta(days=7)
        Session.objects.create(digest=hashlib.sha256(token.encode()).hexdigest(), user=user, expires_at=expires)
        return Response({"token": token, "expires_at": expires, "account_id": user.pk, "role": role(user)})


class Logout(MobileView):
    def post(self, request):
        request.auth.delete()
        return Response(status=204)
