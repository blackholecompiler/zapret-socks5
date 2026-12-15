import socket
import threading

PAYLOAD = b"zapret-socks5 udp check"


def echo(server):
    while True:
        data, address = server.recvfrom(65535)
        server.sendto(data.upper(), address)


# Bind synchronously so a port conflict fails the test immediately.
server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
server.bind(("0.0.0.0", 9999))
threading.Thread(target=echo, args=(server,), daemon=True).start()

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
    client.settimeout(1)
    for _ in range(10):
        client.sendto(PAYLOAD, ("127.0.0.1", 15353))
        try:
            reply, _ = client.recvfrom(65535)
        except TimeoutError:
            continue
        if reply != PAYLOAD.upper():
            raise AssertionError(f"unexpected reply {reply!r}")
        break
    else:
        raise TimeoutError("no response from gost UDP relay")

print("UDP relay over TCP: PASS")
