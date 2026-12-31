"""在本机直接试玩 Web 压缩包。仅从包里读取站点文件，不展开到工程目录。"""
from argparse import ArgumentParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit
import webbrowser
from zipfile import ZipFile

TYPES = {
    ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
    ".js": "text/javascript; charset=utf-8", ".wasm": "application/wasm", ".woff2": "font/woff2",
    ".pck": "application/octet-stream", ".mp4": "video/mp4",
    ".jpg": "image/jpeg", ".png": "image/png", ".webp": "image/webp",
    ".svg": "image/svg+xml", ".txt": "text/plain; charset=utf-8",
}


def default_zip():
    folder = Path(__file__).resolve().parent
    adjacent = list(folder.glob("Railweft-*-web.zip"))
    if len(adjacent) == 1:
        return adjacent[0]
    project = folder.parent / "project.godot"
    if project.is_file():
        version = re.search(r'(?m)^config/version="([^"]+)"', project.read_text("utf-8"))
        if version:
            v = version[1]
            return project.parent / "build" / v / f"Railweft-{v}-web.zip"


def span(header, length):
    """浏览器在快进预告片时会请求一段视频。返回左闭右开区间。"""
    if not header:
        return 0, length
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", header)
    if not match or not (match[1] or match[2]):
        raise ValueError
    start = int(match[1]) if match[1] else max(0, length - int(match[2]))
    end = min(int(match[2]) + 1, length) if match[1] and match[2] else length
    if not 0 <= start < end <= length:
        raise ValueError
    return start, end


class Preview(BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.serve(False)

    def do_GET(self):
        self.serve(True)

    def serve(self, body):
        if self.headers.get("Host", "") != f"127.0.0.1:{self.server.server_port}":
            self.send_error(403)
            return
        name = unquote(urlsplit(self.path).path).removeprefix("/") or "index.html"
        kind = TYPES.get(Path(name).suffix)
        if not kind or not re.fullmatch(r"[\w.-]+", name) or name not in self.server.files:
            self.send_error(404)
            return
        size = self.server.files[name].file_size
        section = self.headers.get("Range")
        try:
            start, end = span(section, size)
        except ValueError:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.end_headers()
            return
        self.send_response(206 if section else 200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(end - start))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", "no-store")
        if section:
            self.send_header("Content-Range", f"bytes {start}-{end-1}/{size}")
        self.end_headers()
        if not body:
            return
        with self.server.package.open(name) as file:
            file.seek(start)
            remaining = end - start
            try:
                while remaining:
                    data = file.read(min(256 * 1024, remaining))
                    if not data:
                        break
                    self.wfile.write(data)
                    remaining -= len(data)
            except (ConnectionResetError, ConnectionAbortedError, BrokenPipeError):
                pass  # 页面或视频已经关闭。


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("package", nargs="?", type=Path, default=default_zip())
    parser.add_argument("--port", type=int, default=8171)
    parser.add_argument("--no-open", action="store_true")
    args = parser.parse_args()
    if not args.package or not args.package.is_file():
        parser.error("请提供 Railweft 的 Web 压缩包路径。")
    with ZipFile(args.package) as archive:
        files = {item.filename: item for item in archive.infolist()}
        if not {"index.html", "play.html", "play.wasm", "play.pck"} <= files.keys():
            parser.error("文件不完整，请使用完整的 Web 压缩包。")
        try:
            server = ThreadingHTTPServer(("127.0.0.1", args.port), Preview)
        except OSError as error:
            parser.error(f"无法启动本地预览，请检查端口 {args.port}。{error}")
        with server:
            server.package, server.files = archive, files
            address = f"http://127.0.0.1:{server.server_port}/"
            print(address, flush=True)
            print("按 Ctrl+C 结束本地试玩。", flush=True)
            if not args.no_open:
                webbrowser.open(address)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass


if __name__ == "__main__":
    main()
