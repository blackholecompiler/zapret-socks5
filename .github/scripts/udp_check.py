import socket
import threading

PAYLOAD = b"zapret-socks5 udp check"


def echo():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("0.0.0.0", 9999))
    while True:
        d, a = s.recvfrom(65535)
        s.sendto(d.upper(), a)


threading.Thread(target=echo, daemon=True).start()

c = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
c.settimeout(10)
c.sendto(PAYLOAD, ("127.0.0.1", 15353))
d, _ = c.recvfrom(65535)
assert d == PAYLOAD.upper(), f"unexpected reply {d!r}"
print("UDP relay over TCP: PASS")
