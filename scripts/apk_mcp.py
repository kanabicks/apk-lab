"""Read-only MCP tools for APK inventory and selected reports."""

import hashlib
import os
import re
import stat
import subprocess
import zipfile
from contextlib import contextmanager
from pathlib import Path
from typing import BinaryIO, Iterator, TypedDict

from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import ToolAnnotations
from starlette.requests import Request
from starlette.responses import PlainTextResponse

APK_DIRECTORY = Path("/apk")
REPORT_DIRECTORY = Path("/reports/mcp")
APK_SUFFIXES = frozenset({".apk"})
REPORT_SUFFIXES = frozenset({".md", ".txt", ".json"})
MAX_REPORT_BYTES = 64 * 1024
SIGNER_SHA256 = re.compile(r"^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})$", re.I | re.M)

server = MCPServer("APK Lab")
read_only = ToolAnnotations(readOnlyHint=True, destructiveHint=False, openWorldHint=False)


class APKMetadata(TypedDict):
    name: str
    size_bytes: int
    sha256: str
    abis: list[str]
    signature_verified: bool
    signer_certificate_sha256: list[str]


@contextmanager
def open_directory(directory: Path) -> Iterator[int]:
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        yield fd
    finally:
        os.close(fd)


def list_files(directory: Path, suffixes: frozenset[str]) -> list[str]:
    try:
        with open_directory(directory) as folder_fd, os.scandir(folder_fd) as entries:
            return sorted(
                entry.name for entry in entries
                if Path(entry.name).suffix.lower() in suffixes and entry.is_file(follow_symlinks=False)
            )
    except FileNotFoundError:
        return []
    except OSError as exc:
        raise ToolError("The configured directory could not be read.") from exc


@contextmanager
def open_file(directory: Path, name: str, suffixes: frozenset[str]) -> Iterator[BinaryIO]:
    if Path(name).name != name or Path(name).suffix.lower() not in suffixes or "\0" in name:
        raise ToolError("Use a file name returned by the corresponding list tool.")

    try:
        with open_directory(directory) as folder_fd:
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=folder_fd)
    except OSError as exc:
        raise ToolError("The requested file could not be opened.") from exc

    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ToolError("The requested entry is not a regular file.")
        with os.fdopen(fd, "rb", closefd=False) as file:
            yield file
    finally:
        os.close(fd)


@server.tool(annotations=read_only)
def list_apks() -> list[str]:
    """List APK file names in the shared APK folder."""
    return list_files(APK_DIRECTORY, APK_SUFFIXES)


@server.tool(annotations=read_only)
def apk_metadata(name: str) -> APKMetadata:
    """Read a listed APK's size, SHA-256, native ABIs, and signing certificate fingerprints."""
    with open_file(APK_DIRECTORY, name, APK_SUFFIXES) as apk:
        initial = os.fstat(apk.fileno())
        try:
            with zipfile.ZipFile(apk) as archive:
                abis = set()
                for entry in archive.infolist():
                    parts = entry.filename.split("/")
                    if len(parts) == 3 and parts[0] == "lib" and parts[1] and parts[2].endswith(".so"):
                        abis.add(parts[1])
        except zipfile.BadZipFile as exc:
            raise ToolError("The file is not a readable APK archive.") from exc

        apk.seek(0)
        sha256 = hashlib.file_digest(apk, "sha256").hexdigest()
        try:
            signature = subprocess.run(
                ["/usr/bin/apksigner", "verify", "--print-certs", f"/proc/self/fd/{apk.fileno()}"],
                pass_fds=(apk.fileno(),),
                capture_output=True,
                text=True,
                errors="replace",
                timeout=30,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise ToolError("APK signature verification timed out.") from exc

        final = os.fstat(apk.fileno())
        if (initial.st_size, initial.st_mtime_ns) != (final.st_size, final.st_mtime_ns):
            raise ToolError("The APK changed during inspection. Retry after copying finishes.")

    return {
        "name": name,
        "size_bytes": initial.st_size,
        "sha256": sha256,
        "abis": sorted(abis),
        "signature_verified": signature.returncode == 0,
        "signer_certificate_sha256": sorted(set(SIGNER_SHA256.findall(signature.stdout)))
        if signature.returncode == 0 else [],
    }


@server.tool(annotations=read_only)
def list_reports() -> list[str]:
    """List Markdown, text, and JSON reports selected for MCP in reports/mcp."""
    return list_files(REPORT_DIRECTORY, REPORT_SUFFIXES)


@server.tool(annotations=read_only)
def read_report(name: str) -> str:
    """Read a listed report, limited to 64 KiB of UTF-8 text."""
    with open_file(REPORT_DIRECTORY, name, REPORT_SUFFIXES) as report:
        content = report.read(MAX_REPORT_BYTES + 1)
    if len(content) > MAX_REPORT_BYTES:
        raise ToolError("The selected report exceeds 64 KiB.")
    try:
        return content.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ToolError("The selected report is not UTF-8 text.") from exc


@server.custom_route("/health", methods=["GET"])
async def health(_request: Request) -> PlainTextResponse:
    return PlainTextResponse("ok")


if __name__ == "__main__":
    server.run(
        transport="streamable-http",
        host="0.0.0.0",
        port=8765,
        stateless_http=True,
        json_response=True,
        transport_security=TransportSecuritySettings(
            allowed_hosts=["127.0.0.1:*", "localhost:*", "lab:8765"],
            allowed_origins=["http://127.0.0.1:*", "http://localhost:*"],
        ),
    )
