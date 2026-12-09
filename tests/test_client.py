"""Client tests against a local fake QLC+ WebSocket server (stdlib only)."""

import base64
import hashlib
import socket
import struct
import threading
import time

import pytest

import qlcplus
from qlcplus import MODES, REACTIVE_CHASER_ID, QLCPlusClient, QLCPlusError, set_mode

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

REPLIES = {
    "QLC+API|getFunctionStatus|2": "QLC+API|getFunctionStatus|Running",
    "QLC+API|getFunctionsList": "QLC+API|getFunctionsList|0|mode_off|2|mode_red",
    "QLC+API|getWidgetStatus|7": "QLC+API|getWidgetStatus|PLAY(Step: 2)",
}


class FakeQLC:
    """Accepts one client at a time, records every text frame it receives and
    answers the queries in REPLIES. `sent_binary` makes it answer in binary
    frames, which websocket-client hands back as bytes."""

    def __init__(self, reply_binary=False):
        self.messages: list[str] = []
        self.connections = 0
        self.reply_binary = reply_binary
        self._listener = socket.create_server(("127.0.0.1", 0))
        self.port = self._listener.getsockname()[1]
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def close(self):
        self._listener.close()

    def wait_for(self, count, timeout=2.0):
        """Block until `count` messages have arrived (sends are fire-and-forget)."""
        deadline = time.monotonic() + timeout
        while len(self.messages) < count and time.monotonic() < deadline:
            time.sleep(0.005)
        return self.messages

    def _serve(self):
        while True:
            try:
                conn, _ = self._listener.accept()
            except OSError:
                return
            self.connections += 1
            with conn:
                try:
                    self._handshake(conn)
                    while (message := self._read_frame(conn)) is not None:
                        self.messages.append(message)
                        if message in REPLIES:
                            self._write_frame(conn, REPLIES[message])
                except OSError:
                    pass

    @staticmethod
    def _read_exact(conn, n):
        data = b""
        while len(data) < n:
            chunk = conn.recv(n - len(data))
            if not chunk:
                raise ConnectionError("peer closed")
            data += chunk
        return data

    def _handshake(self, conn):
        request = b""
        while b"\r\n\r\n" not in request:
            request += self._read_exact(conn, 1)
        key = next(
            line.split(":", 1)[1].strip()
            for line in request.decode().split("\r\n")
            if line.lower().startswith("sec-websocket-key:")
        )
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
        conn.sendall(
            (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\nConnection: Upgrade\r\n"
                f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
            ).encode()
        )

    def _read_frame(self, conn):
        """One client frame; None on close. Client frames are always masked."""
        try:
            opcode = self._read_exact(conn, 1)[0] & 0x0F
            length = self._read_exact(conn, 1)[0] & 0x7F
            if length == 126:
                length = struct.unpack(">H", self._read_exact(conn, 2))[0]
            mask = self._read_exact(conn, 4)
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(self._read_exact(conn, length)))
        except ConnectionError:
            return None
        return payload.decode() if opcode == 0x1 else None

    def _write_frame(self, conn, text):
        payload = text.encode()
        opcode = 0x2 if self.reply_binary else 0x1
        conn.sendall(bytes([0x80 | opcode, len(payload)]) + payload)


@pytest.fixture
def server(monkeypatch):
    fake = FakeQLC()
    monkeypatch.setenv("QLCPLUS_HOST", "127.0.0.1")
    monkeypatch.setenv("QLCPLUS_WS_PORT", str(fake.port))
    yield fake
    fake.close()


def _closed_port():
    with socket.create_server(("127.0.0.1", 0)) as s:
        return s.getsockname()[1]


def stop(function_id):
    return f"QLC+API|setFunctionStatus|{function_id}|0"


def start(function_id):
    return f"QLC+API|setFunctionStatus|{function_id}|1"


def test_set_mode_stops_every_other_mode_then_starts_the_target(server):
    assert set_mode("red") is True

    expected = len(MODES) + 1  # every other mode + reactive stopped, then one start
    messages = server.wait_for(expected)

    assert len(messages) == expected
    assert messages[-1] == start(MODES["red"])
    assert set(messages[:-1]) == {stop(REACTIVE_CHASER_ID)} | {
        stop(fid) for name, fid in MODES.items() if name != "red"
    }
    assert stop(MODES["red"]) not in messages


def test_set_mode_reactive_stops_every_static_mode(server):
    assert set_mode("reactive") is True

    expected = len(MODES) + 2
    messages = server.wait_for(expected)

    assert messages[-1] == start(REACTIVE_CHASER_ID)
    assert {stop(fid) for fid in MODES.values()} <= set(messages)


def test_unknown_mode_returns_false_without_connecting(server):
    assert set_mode("no-such-mode") is False
    assert server.connections == 0


@pytest.mark.parametrize(
    ("call", "message"),
    [
        (lambda c: c.start_function(2), "QLC+API|setFunctionStatus|2|1"),
        (lambda c: c.set_channel(universe=1, channel=3, value=255), "CH|3|255"),
        (lambda c: c.set_widget_value(7, 255), "7|255"),
        (lambda c: c.cuelist_play(7), "7|PLAY"),
        (lambda c: c.cuelist_next(7), "7|NEXT"),
        (lambda c: c.cuelist_step(7, 4), "7|STEP|4"),
    ],
)
def test_every_command_connects_on_first_use(server, call, message):
    client = QLCPlusClient()
    try:
        call(client)  # no connect() first
        assert server.wait_for(1) == [message]
    finally:
        client.disconnect()


def test_cuelist_stop_toggles_only_when_playing(server):
    with QLCPlusClient() as client:
        client.cuelist_stop(7)
        assert server.wait_for(2) == ["QLC+API|getWidgetStatus|7", "7|PLAY"]


def test_queries_parse_the_reply(server):
    with QLCPlusClient() as client:
        assert client.get_function_status(2) == "Running"
        assert client.get_functions_list() == {0: "mode_off", 2: "mode_red"}


def test_binary_reply_is_returned_as_str(monkeypatch):
    fake = FakeQLC(reply_binary=True)
    try:
        with QLCPlusClient("127.0.0.1", fake.port) as client:
            assert client.get_function_status(2) == "Running"
    finally:
        fake.close()


@pytest.mark.parametrize(
    "call",
    [
        lambda c: c.connect(),
        lambda c: c.start_function(2),
        lambda c: c.set_channel(1, 1, 0),
        lambda c: c.cuelist_next(7),
    ],
)
def test_refused_connection_raises_qlcplus_error(call):
    client = QLCPlusClient("127.0.0.1", _closed_port(), timeout=1)
    with pytest.raises(QLCPlusError):
        call(client)


def test_silent_server_fails_within_the_timeout(monkeypatch):
    # Listening but never accepting: the kernel completes the TCP connect, the
    # WebSocket handshake gets no answer. Only the timeout ends the call.
    with socket.create_server(("127.0.0.1", 0), backlog=1) as silent:
        monkeypatch.setenv("QLCPLUS_HOST", "127.0.0.1")
        monkeypatch.setenv("QLCPLUS_WS_PORT", str(silent.getsockname()[1]))

        started = time.monotonic()
        with pytest.raises(QLCPlusError):
            set_mode("red", timeout=0.3)
        elapsed = time.monotonic() - started

    assert 0.25 <= elapsed < 1.5, elapsed


def test_default_timeout_is_the_clients(monkeypatch):
    seen = {}

    class Recorder(QLCPlusClient):
        def __init__(self, **kwargs):
            seen.update(kwargs)
            raise QLCPlusError("stop here")

    monkeypatch.setattr(qlcplus, "QLCPlusClient", Recorder)
    with pytest.raises(QLCPlusError):
        set_mode("red")
    assert seen == {"timeout": QLCPlusClient.DEFAULT_TIMEOUT}
